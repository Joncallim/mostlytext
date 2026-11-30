#!/usr/bin/env python3
"""Verify the scoped Emscripten JavaScript import and MIT notice evidence."""

import argparse
import hashlib
import json
from pathlib import Path
import re
import sys
import tarfile

ROOT = Path(__file__).resolve().parents[3]
sys.path.insert(0, str(ROOT / 'compliance/tools'))
import verify_viz_image as image


def sha(body):
    return hashlib.sha256(body).hexdigest()


def read(archive, path):
    with tarfile.open(archive, 'r:gz') as package:
        entry = package.getmember(path)
        if not entry.isfile() or entry.size > 8 * 1024 * 1024:
            raise ValueError(f'Invalid source member: {path}')
        return package.extractfile(entry).read()


def verify(root, inputs, emscripten, image_inputs=None):
    report = json.loads((root / 'compliance/evidence/graphviz-link-inputs/js-import-source-map.json').read_text())
    backend = read(inputs / 'viz-3.30.0.tgz', report['npm_file'])
    table = re.findall(rb'\bvar wasmImports=\{([a-zA-Z0-9_:,]+)\}', backend)
    if sha(backend) != report['npm_file_sha256'] or len(table) != 1:
        raise ValueError('Expected single pinned Viz.js import table')
    imports = dict(field.split(':') for field in table[0].decode().split(','))
    if len(imports) != 25 or imports != report['raw_imports']:
        raise ValueError('Viz.js JavaScript import table differs')

    callback = report['viz_errorf']
    viz_source = read(inputs / 'viz-source-99da545.tar.gz', callback['source'])
    symbols = set(imports.values()) - {'viz_errorf'}
    if (sha(viz_source) != callback['source_sha256']
            or viz_source.count(b'viz_errorf') != callback['symbol_count']
            or symbols != set(report['source_candidates'])):
        raise ValueError('Viz.js callback or Emscripten source scope differs')

    prefix = 'emscripten-' + report['emscripten_reference'] + '/'
    root_grant = (root / report['coverage']['root_grant']).read_bytes()
    if root_grant != read(emscripten, prefix + 'LICENSE'):
        raise ValueError('Emscripten root MIT grant differs')
    notices = (root / report['coverage']['notice_path']).read_bytes()
    paths = {row['path']: row for row in report['compiler_image_matches']}
    if len(paths) != 5:
        raise ValueError('Expected five installed Emscripten import libraries')
    sources = {path: read(emscripten, prefix + path) for path in paths}
    for symbol, options in report['source_candidates'].items():
        selected = [row for row in options if row['path'] in sources]
        if len(selected) != 1:
            raise ValueError(f'No unique selected source for {symbol}')
        item = selected[0]
        lines = sources[item['path']].decode().splitlines()
        header = '\n'.join(lines[:lines.index(' */') + 1])
        recorded = '\n'.join(item['header'])
        implementation = re.compile(r'^\s*' + re.escape(symbol[1:]) + r'\s*:')
        if (sha(sources[item['path']]) != item['source_sha256']
                or 'SPDX-License-Identifier: MIT' not in header
                or not '\n'.join(lines).startswith(recorded)
                or [number for number, line in enumerate(lines, 1) if implementation.match(line)]
                   != item['source_lines']
                or (item['path'] + '\n' + header).encode() not in notices):
            raise ValueError(f'Source or scoped MIT attribution differs for {symbol}')
    if ('SYSCALLS.getStreamFromFD(fd)' not in sources['src/lib/libwasi.js'].decode()
            or not re.search(rb'function _fd_write\([^)]*\)\{[^}]*SYSCALLS\.getStreamFromFD\(fd\)', backend)):
        raise ValueError('C-library fd_write discriminator differs')

    if image_inputs:
        image.verify_installed(root, image_inputs)
        layers = json.loads((root / 'compliance/evidence/viz-compiler-image/layer-verification.json').read_text())
        layer_paths = [(row['digest'], image_inputs / (row['digest'].removeprefix('sha256:') + '.tar.gz'))
                       for row in layers]
        actual, events = image.read_selected(layer_paths, {image.PREFIX + path for path in paths})
        expected = {image.PREFIX + path: (sources[path], row['compiler_image_layer'])
                    for path, row in paths.items()}
        if actual != expected or events:
            raise ValueError('The pinned compiler image import libraries differ')
    return report


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--inputs', type=Path, required=True)
    parser.add_argument('--emscripten-source', type=Path, required=True)
    parser.add_argument('--image-inputs', type=Path)
    args = parser.parse_args()
    verify(ROOT, args.inputs, args.emscripten_source, args.image_inputs)
    print('Verified 24 Emscripten MIT import routes and the Viz.js callback')
