#!/usr/bin/env python3
"""Assemble D2 source-offer revision 10 (browser successor) locally; never publish it.

Revision 10 keeps every revision 9 member, so the native Quick Look library's
Go 1.24.6 sources stay as published, and adds the preferred source of the
Go 1.27.5 browser build that ships as d2.wasm:

- the Go 1.27.5 source tree with the revision 9 edits redone for this release
  (two prose replacements, the amd64 IEEE CRC32 fallback, the unused binary
  omissions) and the compress/flate log2 replacement;
- the revision 9 D2 source with go-mod.patch and dagre-lodash.patch applied;
- the five changed Go modules, in module-proxy layout;
- the patches, evidence, tools and licence texts added since revision 9.

The Go projection is checked against go-source.json and the archive is
written with the same deterministic encoding as revision 9.
"""

import argparse
import base64
import gzip
import hashlib
import io
import json
import subprocess
import tarfile
import tempfile
import zipfile
from pathlib import Path, PurePosixPath

ROOT = Path(__file__).resolve().parents[2]
EVIDENCE = Path('compliance/evidence')
HERE = EVIDENCE / 'd2-browser-offer-r10'
PREVIOUS_SHA = 'ac045a3ec64df0ef3614987857552e05d056bbaa03b004c7b46a6e67289df6a2'
PREVIOUS_NAME = 'mostlytext-1.0.0-r9-d2-source.tar.gz'
GO_COMMIT = 'f5502b774a978526436e7e00b1ddcdd37467d183'
GO_TREE = '7a033dbb44ce2db730b1f2c75706bd1faa8ccdeb'
DAGRE_JS_SHA = '60519ef875b718e65b401033d0ec998a8ab8e69e45d2aee72cf433558f849b97'
DAGRE_BR_SHA = 'da054eab931fcc82dadcff68d417fce5a1ececd4943bc2f061cec6323c6fcac3'
D2_SOURCE = 'preferred-source/mostlytext-d2-source.tar.gz'
CHANGED_MODULES = (
    ('github.com/andybalholm/brotli', 'v1.3.0'),
    ('github.com/yuin/goldmark', 'v1.8.7'),
    ('golang.org/x/image', 'v0.49.0'),
    ('golang.org/x/net', 'v0.65.0'),
    ('golang.org/x/text', 'v0.45.0'),
)
# Repository file -> archive member, added on top of revision 9.
REPO_FILES = {
    'compliance/evidence/d2-browser-go-1.27/go-mod.patch': 'patches/go-mod.patch',
    'compliance/evidence/d2-dagre-lodash-4.18.1/dagre-lodash.patch': 'patches/dagre-lodash.patch',
    'compliance/evidence/d2-browser-go-1.27-origins/go-flate-log2.patch': 'patches/go-flate-log2.patch',
    'compliance/evidence/d2-browser-go-1.27/build-wasm-linux.sh': 'build/build-wasm-linux.sh',
    'compliance/tools/install_d2_go_sdk_files.py': 'build/install_d2_go_sdk_files.py',
    'compliance/tools/refresh_d2_dagre_lodash.py': 'build/refresh_d2_dagre_lodash.py',
    'compliance/tools/prepare_d2_browser_go_notices.py': 'build/prepare_d2_browser_go_notices.py',
    'compliance/tools/prepare_d2_browser_offer.py': 'build/prepare_d2_browser_offer.py',
}
EVIDENCE_DIRS = ('d2-browser-go-1.27', 'd2-browser-go-1.27-origins', 'd2-dagre-lodash-4.18.1', 'd2-browser-offer-r10')
LICENCES = (
    'd2-browser--GO-RUNTIME-LICENSE.txt',
    'd2-browser--GO-STDLIB-SUPPLEMENTAL.txt',
    'd2-browser-build-github.com-andybalholm-brotli--LICENSE.txt',
    'd2-browser-build-github.com-yuin-goldmark--LICENSE.txt',
    'd2-browser-build-golang.org-x-image--LICENSE.txt',
    'd2-browser-build-golang.org-x-net--LICENSE.txt',
    'd2-browser-build-golang.org-x-text--LICENSE.txt',
    'd2-browser-go-klauspost-flate--BSD-3-Clause.txt',
)


def sha(data):
    return hashlib.sha256(data).hexdigest()


def require(condition, message):
    if not condition:
        raise ValueError(message)


def encode_bytes(contents):
    """Revision 9's encoding: sorted PAX members, mode 0644, zero times, gzip level 6 with mtime 0."""
    raw = io.BytesIO()
    with gzip.GzipFile(fileobj=raw, mode='wb', mtime=0, filename='', compresslevel=6) as gz:
        with tarfile.open(fileobj=gz, mode='w', format=tarfile.PAX_FORMAT) as out:
            for name, body in sorted(contents.items()):
                item = tarfile.TarInfo(name)
                item.size, item.mode = len(body), 0o644
                out.addfile(item, io.BytesIO(body))
    return raw.getvalue()


def read_tar(data):
    with tarfile.open(fileobj=io.BytesIO(data), mode='r:gz') as archive:
        members = archive.getmembers()
        require(all(m.isfile() for m in members), 'unexpected non-file member')
        return {m.name: archive.extractfile(m).read() for m in members}


def dirhash_h1(files):
    """Go's dirhash.Hash1 over (name, body) pairs."""
    summary = ''.join(f'{sha(body)}  {name}\n' for name, body in sorted(files))
    return 'h1:' + base64.b64encode(hashlib.sha256(summary.encode()).digest()).decode()


def go_sum(body):
    sums = {}
    for line in body.decode().splitlines():
        module, version, value = line.split()
        sums[(module, version)] = value
    return sums


def escape(path):
    return ''.join('!' + c.lower() if c.isupper() else c for c in path)


def module_proxy(download, sums):
    """The changed modules' .info, .mod and .zip, checked against the patched go.sum."""
    files, record = {}, []
    for module, version in CHANGED_MODULES:
        base = download / escape(module) / '@v' / version
        bodies = {ext: Path(f'{base}.{ext}').read_bytes() for ext in ('info', 'mod', 'zip')}
        with zipfile.ZipFile(io.BytesIO(bodies['zip'])) as archive:
            entries = [(i.filename, archive.read(i)) for i in archive.infolist() if not i.is_dir()]
        require(dirhash_h1(entries) == sums[(module, version)], f'module ZIP differs from go.sum: {module}')
        require(dirhash_h1([('go.mod', bodies['mod'])]) == sums[(module, version + '/go.mod')],
                f'module go.mod differs from go.sum: {module}')
        require(json.loads(bodies['info'])['Version'] == version, f'module info differs: {module}')
        for ext, body in bodies.items():
            files[f'preferred-source/go-module-proxy-r10/{escape(module)}/@v/{version}.{ext}'] = body
        record.append({'module': module, 'version': version, 'h1': sums[(module, version)],
                       'zip_sha256': sha(bodies['zip']), 'zip_bytes': len(bodies['zip'])})
    return files, record


def browser_d2_source(previous, root, dagre_br):
    """Revision 9's D2 source with the two browser patches, re-encoded the same way."""
    original = read_tar(previous[D2_SOURCE])
    with tempfile.TemporaryDirectory() as work:
        work = Path(work)
        for name, body in original.items():
            target = work / name
            target.parent.mkdir(parents=True, exist_ok=True)
            target.write_bytes(body)
        for patch in ('compliance/evidence/d2-browser-go-1.27/go-mod.patch',
                      'compliance/evidence/d2-dagre-lodash-4.18.1/dagre-lodash.patch'):
            subprocess.run(['patch', '-p1', '-s', '--no-backup-if-mismatch', '-d', str(work / 'd2-source'),
                            '-i', str(root / patch)], check=True)
        changed = {}
        for name in original:
            body = (work / name).read_bytes()
            if body != original[name]:
                changed[name] = body
        require(sorted(p.rsplit('/', 1)[-1] for p in changed) == ['dagre.js', 'go.mod', 'go.sum'],
                'browser patches changed unexpected files')
    br_name = 'd2-source/d2layouts/d2dagrelayout/dagre.js.br'
    require(sha(changed['d2-source/d2layouts/d2dagrelayout/dagre.js']) == DAGRE_JS_SHA, 'patched dagre.js differs')
    require(sha(dagre_br) == DAGRE_BR_SHA, 'dagre.js.br differs from the Lodash 4.18.1 receipt')
    changed[br_name] = dagre_br
    result = dict(original)
    result.update(changed)
    receipt = {name: {'before_sha256': sha(original[name]), 'after_sha256': sha(body)}
               for name, body in sorted(changed.items())}
    return encode_bytes(result), receipt, go_sum(changed['d2-source/go.sum'])


def go_tree_files(tree):
    head = subprocess.run(['git', '-C', str(tree), 'rev-parse', 'HEAD', 'HEAD^{tree}'],
                          check=True, capture_output=True, text=True).stdout.split()
    require(head == [GO_COMMIT, GO_TREE], 'Go checkout is not the go1.27.5 tag')
    dirty = subprocess.run(['git', '-C', str(tree), 'status', '--porcelain', '--untracked-files=all'],
                           check=True, capture_output=True, text=True).stdout
    require(not dirty, 'Go checkout has local changes')
    listing = subprocess.run(['git', '-C', str(tree), 'ls-files', '-s', '-z'],
                             check=True, capture_output=True).stdout.decode().split('\0')
    files = {}
    for line in filter(None, listing):
        meta, path = line.split('\t', 1)
        mode, blob, _ = meta.split()
        require(mode in ('100644', '100755'), f'unexpected Go tree entry: {path}')
        body = (tree / path).read_bytes()
        require(hashlib.sha1(b'blob %d\0' % len(body) + body).hexdigest() == blob, f'Go file differs: {path}')
        files['go/' + path] = (int(mode, 8) & 0o777, body)
    return files


def crc32_fallback(name, body, portable):
    """Revision 9's selection of Go's own IEEE fallback on amd64, applied to Go 1.27.5."""
    if name.endswith('.go'):
        start = body.index(b'// ieeeCLMUL is defined')
        end = body.index(b'const castagnoliK1', start)
        first = portable.index(b'func archAvailableIEEE()')
        last = portable.index(b'func archAvailableCastagnoli()')
        result = (body[:start] + body[end:body.index(b'func archAvailableIEEE()')]
                  + portable[first:last].rstrip() + b'\n')
    else:
        result = body[:body.index(b'// CRC32 polynomial data\n')].rstrip() + b'\n'
    require(b'ieeeCLMUL' not in result, 'IEEE CLMUL code remains')
    return result


def go_projection(tree, root, receipt, check=True):
    files = go_tree_files(tree)
    previous = root / EVIDENCE / 'd2-script-correspondence'
    scavenge = json.loads((previous / 'go-runtime-source-replay.json').read_bytes())['replaced_comment']
    scavenge_text = (previous / 'go-runtime-source-comment.txt').read_bytes()
    sizeclass = json.loads((previous / 'go-sizeclass-origin.json').read_bytes())['preferred_source_comment']
    replaced = {}
    for record in receipt['replacements']:
        path = record['path']
        mode, body = files[path]
        require(sha(body) == record['upstream_sha256'], f'Go replacement input differs: {path}')
        kind = record['method']
        if kind == 'revision 9 mgcscavenge prose replacement':
            old = record['segment']
            start, length = old['byte_offset'], old['old_bytes']
            require(sha(body[start:start + length]) == scavenge['old_sha256']
                    and length == scavenge['old_bytes'] and sha(scavenge_text) == scavenge['new_sha256'],
                    'mgcscavenge prose differs from revision 9')
            new = body[:start] + scavenge_text + body[start + length:]
        elif kind == 'revision 9 size-class generator paraphrase':
            old = record['segment']
            start, end = old['start'], old['end']
            paraphrase = sizeclass['replacement'].encode()
            require(sha(body[start:end]) == sizeclass['original_sha256']
                    and body[start:end].count(b'\n') == paraphrase.count(b'\n'),
                    'size-class generator comment differs from revision 9')
            new = body[:start] + paraphrase + body[end:]
        elif kind == 'revision 9 amd64 IEEE CRC32 fallback':
            new = crc32_fallback(path, body, files['go/src/hash/crc32/crc32_otherarch.go'][1])
        elif kind == 'go-flate-log2.patch':
            with tempfile.TemporaryDirectory() as work:
                target = Path(work) / path
                target.parent.mkdir(parents=True)
                target.write_bytes(body)
                subprocess.run(['patch', '-p1', '-s', '--no-backup-if-mismatch', '-d', work, '-i',
                                str(root / EVIDENCE / 'd2-browser-go-1.27-origins/go-flate-log2.patch')], check=True)
                new = target.read_bytes()
        else:
            raise ValueError(f'unknown Go replacement: {kind}')
        require(sha(new) == record['replacement_sha256'], f'Go replacement result differs: {path}')
        replaced[path] = (mode, new)
    omitted = receipt['omitted_files']
    for path, record in omitted.items():
        mode, body = files.pop(path)
        require(len(body) == record['size'] and sha(body) == record['sha256'], f'Go omission differs: {path}')
    files.update(replaced)
    raw = io.BytesIO()
    with gzip.GzipFile(fileobj=raw, mode='wb', mtime=0, filename='', compresslevel=6) as gz:
        with tarfile.open(fileobj=gz, mode='w', format=tarfile.PAX_FORMAT) as out:
            for name, (mode, body) in sorted(files.items()):
                item = tarfile.TarInfo(name)
                item.size, item.mode = len(body), mode
                out.addfile(item, io.BytesIO(body))
    data = raw.getvalue()
    if check:
        require(sha(data) == receipt['projection_sha256'], 'Go source projection differs from go-source.json')
        require(len(files) == receipt['projection_files'], 'Go source projection file count differs')
    return data, len(files)


def project(args):
    root = args.root
    previous_data = args.previous.read_bytes()
    require(sha(previous_data) == PREVIOUS_SHA, 'previous archive is not revision 9')
    previous = read_tar(previous_data)
    if args.check_previous_encoding:
        require(sha(encode_bytes(previous)) == PREVIOUS_SHA, 'revision 9 encoding not reproduced')
    receipt = json.loads((root / HERE / 'go-source.json').read_bytes())
    d2_source, d2_changes, sums = browser_d2_source(previous, root, args.dagre_br.read_bytes())
    proxy, modules = module_proxy(args.module_download, sums)
    files = {name: body for name, body in previous.items() if name not in ('README.txt', 'manifest.json')}
    files['preferred-source/go1.27.5-mostlytext.tar.gz'] = go_projection(args.go_tree, root, receipt)[0]
    files['preferred-source/mostlytext-d2-browser-source.tar.gz'] = d2_source
    files.update(proxy)
    for source, member in REPO_FILES.items():
        files[member] = (root / source).read_bytes()
    for folder in EVIDENCE_DIRS:
        for path in sorted((root / EVIDENCE / folder).iterdir()):
            files[f'evidence/{folder}/{path.name}'] = path.read_bytes()
    for name in LICENCES:
        require(f'licences/{name}' not in previous, f'licence already in revision 9: {name}')
        files[f'licences/{name}'] = (root / 'compliance/licenses' / name).read_bytes()
    replay = {
        'schema': 1,
        'browser_wasm_sha256': receipt['target_wasm_sha256'],
        'browser_wasm_bytes': receipt['target_wasm_bytes'],
        'd2_browser_source_sha256': sha(d2_source),
        'd2_browser_source_changes': d2_changes,
        'go_source_sha256': sha(files['preferred-source/go1.27.5-mostlytext.tar.gz']),
        'go_sdk_files': [{k: r[k] for k in ('path', 'upstream_sha256', 'replacement_sha256')}
                         for r in receipt['replacements']],
        'go_toolchain': receipt['build_toolchain'],
        'modules': modules,
    }
    files['preferred-source/browser-replay.json'] = (json.dumps(replay, indent=2, sort_keys=True) + '\n').encode()
    readme = (root / HERE / 'README.txt').read_bytes()
    require(readme.endswith(b'\n'), 'README must end with a newline')
    files['README.txt'] = readme + b'\n' + previous['README.txt']
    collisions = set(previous) & set(files) - {'README.txt'}
    require(all(files[n] == previous[n] for n in collisions), 'a revision 9 member would change')
    manifest = {
        'browser_successor': {
            'd2_browser_source': 'preferred-source/mostlytext-d2-browser-source.tar.gz',
            'go_source': 'preferred-source/go1.27.5-mostlytext.tar.gz',
            'module_proxy': 'preferred-source/go-module-proxy-r10',
            'replay': 'preferred-source/browser-replay.json',
            'wasm_sha256': receipt['target_wasm_sha256'],
        },
        'files': [{'path': n, 'sha256': sha(b), 'size': len(b)} for n, b in sorted(files.items())],
        'previous_public_source_archive_sha256': PREVIOUS_SHA,
        'revision': 10,
        'schema': 1,
        'status': 'versioned corresponding-source package',
    }
    for key in ('module_overrides', 'module_projections', 'runtime'):
        manifest[key] = json.loads(previous['manifest.json'])[key]
    files['manifest.json'] = (json.dumps(manifest, indent=2, sort_keys=True) + '\n').encode()
    return files


def main():
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument('--root', type=Path, default=ROOT)
    parser.add_argument('--previous', type=Path, required=True, help=PREVIOUS_NAME)
    parser.add_argument('--go-tree', type=Path, required=True, help='clean checkout of the go1.27.5 tag')
    parser.add_argument('--module-download', type=Path, required=True,
                        help='GOMODCACHE/cache/download holding the five changed modules')
    parser.add_argument('--dagre-br', type=Path, required=True, help='dagre.js.br from refresh_d2_dagre_lodash.py')
    parser.add_argument('--output', type=Path, required=True)
    parser.add_argument('--check-previous-encoding', action='store_true')
    args = parser.parse_args()
    files = project(args)
    data = encode_bytes(files)
    with args.output.open('xb') as out:
        out.write(data)
    require(read_tar(args.output.read_bytes()) == files, 'written archive differs')
    print(json.dumps({'archive_sha256': sha(data), 'archive_bytes': len(data), 'files': len(files),
                      'manifest_sha256': sha(files['manifest.json'])}, indent=2))


if __name__ == '__main__':
    main()
