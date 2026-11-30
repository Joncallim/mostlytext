#!/usr/bin/env python3
"""Verify the bounded Emscripten startup-template routes in the pinned Viz.js backend."""

import argparse
import hashlib
import json
from pathlib import Path
import re
import sys
import tarfile

REVISION = '263db4cffa6f9fc2ec514a70abac81362ea41849'
BACKEND_SHA = 'd2d18f488ffbf12fd3ae68d3899d6911051b9bfc3b4240eebe9883ca17d58903'
NPM_SHA = '4f52d4bd062b38b9ca66de0a4888633c912b745f1f00b9b224c77a1c7d9f1c92'
SOURCE_SHA = 'd34ff1cb0ab99f74c0aefd4641f7a514754f2f6218d540d135ef1cf8467b08ba'
NOTICE = 'graphviz-emscripten-startup--MIT-HEADERS.txt'
EVIDENCE = 'compliance/evidence/graphviz-link-inputs/js-startup-source-map.json'

# Delimit each emitted routine with its unique reviewed neighbouring marker.
# Selected markers occur in the function/template in the same order.
# This checks source routes and notable behaviour, not exact equality with
# the unprocessed template.
ROUTES = {
    'abort': (
        'src/preamble.js', b'var wasmBinaryFile;', b'#if ASSERTIONS && !(\'$FS\'',
        [b'what = \x60Aborted(\x24{what})\x60;', b'err(what);', b'ABORT = true;',
         b"what += '. Build with -sASSERTIONS for more info.';",
         b'var e = new WebAssembly.RuntimeError(what);', b'readyPromiseReject?.(e);', b'throw e'],
    ),
    'createWasm': (
        'src/preamble.js', b'class ExitStatus', b'#endif // WASM_ESM_INTEGRATION',
        [b'function receiveInstance(instance, module)', b'wasmExports = instance.exports;',
         b'assignWasmExports(wasmExports);', b'updateMemoryViews();', b'return wasmExports',
         b'function receiveInstantiationResult(result)', b"return receiveInstance(result['instance'])",
         b'var info = getWasmImports();', b'wasmBinaryFile ??= findWasmBinary();',
         b'var result = await instantiateAsync(wasmBinary, wasmBinaryFile, info);',
         b'var exports = receiveInstantiationResult(result);', b'return exports'],
    ),
    'initRuntime': (
        'src/preamble.js', b'function postRun()', b'function preMain()',
        [b'runtimeInitialized = true;'],
    ),
    'run': (
        'src/postamble.js', b'var wasmExports;', b'function checkUnflushedContent()',
        [b'if (runDependencies > 0)', b'dependenciesFulfilled = run;', b'preRun();',
         b'if (runDependencies > 0)', b'dependenciesFulfilled = run;',
         b'function doRun()', b"Module['calledRun'] = true;", b'if (ABORT) return;',
         b'initRuntime();', b'readyPromiseResolve?.(Module);', b'postRun()', b'doRun()'],
    ),
    'updateMemoryViews': (
        'src/runtime_common.js', b'function preRun()', b'#if IMPORTED_MEMORY',
        [b'var b = wasmMemory.buffer;', b'HEAP8 = new Int8Array(b);',
         b'HEAP16 = new Int16Array(b);', b'HEAPU8 = new Uint8Array(b);',
         b'HEAPU16 = new Uint16Array(b);', b'HEAP32 = new Int32Array(b);',
         b'HEAPU32 = new Uint32Array(b);', b'HEAPF32 = new Float32Array(b);',
         b'HEAPF64 = new Float64Array(b);', b'HEAP64 = new BigInt64Array(b);',
         b'HEAPU64 = new BigUint64Array(b)'],
    ),
}

HOOKS = {
    'src/lib/libfs.js': [
        ('ATINITS', b"if (!Module['noFSInit'] && !FS.initialized) FS.init();"),
        ('ATPOSTCTORS', b'FS.ignorePermissions = false'),
    ],
    'src/lib/libtty.js': [('ATINITS', b'TTY.init()')],
}


def sha(body):
    return hashlib.sha256(body).hexdigest()


def require(condition, message):
    if not condition:
        raise ValueError(message)


def read(path, members):
    with tarfile.open(path, 'r:gz') as archive:
        output = {}
        for name in members:
            entries = [member for member in archive.getmembers() if member.name == name]
            require(len(entries) == 1 and entries[0].isfile()
                    and entries[0].size < 8 * 1024 * 1024, 'Invalid archive member: ' + name)
            output[name] = archive.extractfile(entries[0]).read()
        return output


def normalize(body):
    # This is only for the reviewed fragments, not a general JS parser.
    return re.sub(rb'\s+', b'', body).replace(b"'", b'"')


def match_ordered(code, markers):
    pos = 0
    normalized = normalize(code)
    for marker in markers:
        value = normalize(marker)
        found = normalized.find(value, pos)
        require(found >= 0, 'Missing or out of order startup marker: ' + marker.decode())
        pos = found + len(value)


def report(root, inputs, emscripten, image_inputs):
    sys.path.insert(0, str(root / 'compliance/tools'))
    import verify_viz_image as image

    npm = inputs / 'viz-3.30.0.tgz'
    require(sha(npm.read_bytes()) == NPM_SHA, 'Viz.js input archive changed')
    require(sha(emscripten.read_bytes()) == SOURCE_SHA, 'Emscripten source archive changed')
    backend = read(npm, ['package/lib/backend.js'])['package/lib/backend.js']
    require(sha(backend) == BACKEND_SHA, 'Viz.js backend changed')
    paths = sorted({spec[0] for spec in ROUTES.values()} | set(HOOKS))
    prefix = 'emscripten-' + REVISION + '/'
    upstream = read(emscripten, [prefix + p for p in [*paths, 'LICENSE']])
    require((root / 'compliance/licenses/renderer-build-emscripten--LICENSE.txt').read_bytes()
            == upstream[prefix + 'LICENSE'], 'Emscripten root grant changed')
    image.verify_installed(root, image_inputs)
    rows = json.loads((root / image.PACKET / 'layer-verification.json').read_text())
    layers = [(r['digest'], image_inputs / (r['digest'].removeprefix('sha256:') + '.tar.gz'))
              for r in rows]
    actual, whiteouts = image.read_selected(layers, {image.PREFIX + p for p in paths})
    require(not whiteouts and set(actual) == {image.PREFIX + p for p in paths},
            'Startup source paths changed in the publisher image')
    texts = {}
    files = []
    for path in paths:
        body = upstream[prefix + path]
        image_body, layer = actual[image.PREFIX + path]
        require(image_body == body, 'Published startup-source and compiler-image bytes differ: ' + path)
        header = body[:body.find(b' */\n') + len(b' */\n')]
        require(header.startswith(b'/**\n * @license\n * Copyright ')
                and b' * SPDX-License-Identifier: MIT\n' in header, 'Unexpected startup header: ' + path)
        texts[path] = header
        files.append({'source': path, 'bytes': len(body), 'sha256': sha(body), 'image_layer': layer})

    routes = []
    emitted = {}
    source_bodies = {}
    for name, (path, following, source_end, markers) in ROUTES.items():
        declaration = re.compile(rb'(?:async )?function ' + name.encode() + rb'\([^)]*\)\{')
        matches = list(declaration.finditer(backend))
        require(len(matches) == 1, 'Missing or ambiguous emitted declaration: ' + name)
        start = matches[0].start()
        end = backend.find(following, matches[0].end())
        require(matches[0].end() < end < start + 1024 and backend[start:end].endswith(b'}'),
                'Changed emitted startup function boundary: ' + name)
        body = backend[start:end]
        emitted[name] = body
        match_ordered(body, markers)
        source = upstream[prefix + path]
        base = b'function ' + name.encode() + b'()' if name != 'abort' else b'function abort(what)'
        start_source = source.index(base)
        end_source = source.index(source_end, start_source + len(base))
        template = source[start_source:end_source]
        source_bodies[name] = template
        match_ordered(template, markers)
        routes.append({'name': name, 'source': path,
                       'source_line': source.count(b'\n', 0, start_source) + 1,
                       'emitted_offset': start, 'emitted_bytes': len(body), 'emitted_sha256': sha(body),
                       'ordered_markers': [m.decode() for m in markers]})

    hooks = []
    for path, slots in HOOKS.items():
        body = upstream[prefix + path]
        for slot, marker in slots:
            callback = 'addAtInit' if slot == 'ATINITS' else 'addAtPostCtor'
            line_matches = [(i, line) for i, line in enumerate(body.splitlines(), 1)
                            if callback.encode() in line and normalize(marker) in normalize(line)]
            require(len(line_matches) == 1 and b'<<< ' + slot.encode() + b' >>>' in source_bodies['initRuntime'],
                    'Unexpected startup hook source: ' + path)
            match_ordered(emitted['initRuntime'], [marker])
            hooks.append({'source': path, 'source_line': line_matches[0][0], 'slot': slot, 'marker': marker.decode()})
    match_ordered(emitted['initRuntime'], [b'runtimeInitialized = true', b'FS.init()', b'TTY.init()',
                                          b'FS.ignorePermissions = false'])

    notice = b'Emscripten startup routes in the Viz.js backend\n' + (
        'Emscripten revision ' + REVISION + ', version 5.0.7.\n'
        'The full MIT text appears in renderer-build-emscripten--LICENSE.txt.\n\n').encode()
    notice += b'\n'.join(path.encode() + b'\n' + texts[path] for path in paths)
    return {
        'schema': 1, 'npm_sha256': NPM_SHA, 'backend_sha256': BACKEND_SHA,
        'emscripten_revision': REVISION, 'source_sha256': SOURCE_SHA, 'files': files,
        'routes': routes, 'init_runtime_hooks': hooks, 'notice_sha256': sha(notice),
        'scope': ('Named startup functions and generated initialization hooks; '
                  'whole backend, exact template preprocessing and native obligations are separate.'),
    }, notice


def verify(root, inputs, emscripten, image_inputs):
    result, notice = report(root, inputs, emscripten, image_inputs)
    require(json.loads((root / EVIDENCE).read_text()) == result, 'Startup source receipt changed')
    require((root / 'compliance/licenses' / NOTICE).read_bytes() == notice,
            'Startup source attribution changed')
    return result


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--root', type=Path, default=Path(__file__).resolve().parents[3])
    parser.add_argument('--inputs', type=Path, required=True)
    parser.add_argument('--emscripten-source', type=Path, required=True)
    parser.add_argument('--image-inputs', type=Path, required=True)
    parser.add_argument('--prepare', type=Path, help='write new review files to a new directory')
    args = parser.parse_args()
    if args.prepare:
        result, notice = report(args.root, args.inputs, args.emscripten_source, args.image_inputs)
        args.prepare.mkdir()
        (args.prepare / 'js-startup-source-map.json').write_text(json.dumps(result, indent=2) + '\n')
        (args.prepare / NOTICE).write_bytes(notice)
    else:
        verify(args.root, args.inputs, args.emscripten_source, args.image_inputs)
    print('Verified five Viz.js startup routes, three init hooks and five MIT-marked compiler sources')
