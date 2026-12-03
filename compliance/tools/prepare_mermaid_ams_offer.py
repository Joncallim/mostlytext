#!/usr/bin/env python3
"""Assemble the local AMS-LaTeX source and distribution evidence for Mermaid."""

import argparse
import gzip
import io
import json
from pathlib import Path
import tarfile

from patch_mermaid_remedies import EVIDENCE as REMEDIES, RESOURCE, ROOT
from patch_mermaid_remedies import amsmath_notice, mermaid_body, sha, verify

EVIDENCE = Path('compliance/evidence/katex-amsmath')
TEXLIVE = {
    'amsmath.tar.xz': 'c23ff41476a579440b237ceadc2d29c619766d58bc2bf6e2ee97d2305a79c018',
    'amsmath.source.tar.xz': 'e3c31d14b601519ca4a68f7bd7d4cd9698958648117643dd7f8666d28961399a',
    'amsmath.doc.tar.xz': '42273d9f4369f9bda0cb788cf5d0855d456572b1199509e07d9b17accdf6d3fa',
}
KATEX_SOURCE_SHA = 'eb14838c385bdedb785304c46c5b8c624ea052e7b002a86020337a1637907426'
KATEX_PUBLISHER_SHA = 'ad2d1ab2f7fcc227019784320e8a2c5218ff6bb333b36df4136d10365ae29375'
LPPL_SHA = 'c1ae6e179a6d28bbd5c483fbacc744acc75e922d598281dc3390aab26126e163'

NOTICE_SHA = 'e4e7a9550ea7c68ab709caef39eab72a77a0ef128fdf9c34720d83081b37e2f1'
SCOPE_SHA = '5e9c8443c51c32bcff3f1dcb1cc5c9fbdf96c398da86fa069c7ce9e4c2bcaca7'
TEXLIVE_MANIFEST_SHA = '05460c40ceb64cdf5fa424a690164100bf750ed8c88d62c1231a469a5aa6ca99'


def checked(path, digest):
    body = path.read_bytes()
    if sha(body) != digest:
        raise ValueError(f'Reviewed input differs: {path.name}')
    return body


def contents(root, inputs):
    files = {}
    distribution = (root / RESOURCE).read_bytes()
    verify(root, distribution)
    body = mermaid_body(root, distribution)
    scope_data = checked(root / EVIDENCE / 'scope.json', SCOPE_SHA)
    scope = json.loads(scope_data)
    if sha(body) != scope['reviewed_mermaid_body_sha256']:
        raise ValueError('AMS-LaTeX scope refers to a different Mermaid body')
    for section in scope['conservatively_carried_ranges'].values():
        for segment in section['segments']:
            start, stop = segment['range_in_shipped_body']
            if not 0 <= start < stop <= len(body) or sha(body[start:stop]) != segment['range_sha256']:
                raise ValueError('Mapped AMS-LaTeX range differs from the distributed code')
    source_map = checked(inputs / 'mermaid.min.js.map', scope['publisher_map_sha256'])
    source_input = json.loads(source_map)['sourcesContent'][scope['katex_map_source_index']].encode()

    known_paths = set()
    for name, checksum in TEXLIVE.items():
        data = checked(inputs / name, checksum)
        with tarfile.open(fileobj=io.BytesIO(data), mode='r:xz') as archive:
            known_paths.update(Path(row.name).name for row in archive if row.isfile())
        files[f'upstream/texlive-2017/{name}'] = data
    manifest = checked(root / EVIDENCE / 'amsmath-reference-manifest.txt', TEXLIVE_MANIFEST_SHA)
    if missing := set(manifest.decode().splitlines()) - known_paths:
        raise ValueError(f'Incomplete AMS-LaTeX work: {sorted(missing)}')
    files['upstream/amsmath-reference-manifest.txt'] = manifest

    source = checked(inputs / 'katex-source.tar.gz', KATEX_SOURCE_SHA)
    files['upstream/katex-source.tar.gz'] = source
    source_path = f"KaTeX-{scope['katex_source_revision']}/src/macros.ts"
    with tarfile.open(fileobj=io.BytesIO(source), mode='r:gz') as archive:
        source_macros = archive.extractfile(source_path).read()
        source_licence = archive.extractfile(source_path.replace('src/macros.ts', 'LICENSE')).read()
    if sha(source_macros) != scope['katex_macros_source_sha256']:
        raise ValueError('KaTeX editable macro source differs')
    publisher = checked(inputs / 'katex-0.16.47.tgz', KATEX_PUBLISHER_SHA)
    module_path = scope['katex_module_path']
    with tarfile.open(fileobj=io.BytesIO(publisher), mode='r:gz') as archive:
        module = archive.extractfile(module_path).read()
        publisher_licence = archive.extractfile('package/LICENSE').read()
    if module != source_input or sha(module) != scope['katex_module_sha256'] or source_licence != publisher_licence:
        raise ValueError('KaTeX module or licence differs from the build input')
    notice = amsmath_notice(root)
    files['katex-distribution/src/macros.ts'] = notice + source_macros
    files['katex-distribution/dist/katex.mjs'] = notice + module
    files['katex-distribution/LICENSE'] = source_licence
    files['source-map/mermaid.min.js.map'] = source_map
    inventory = json.loads((root / 'compliance/inventory.json').read_bytes())
    component = next((row for row in inventory['components'] if row['id'] == 'katex-amsmath'), None)
    notices = {row['path']: row['sha256'] for row in component['licence_texts']} if component else {}
    licence_path = 'compliance/licenses/katex-amsmath--LPPL-1.3c.txt'
    notice_path = 'compliance/licenses/katex-amsmath--NOTICE.txt'
    if notices != {licence_path: LPPL_SHA, notice_path: NOTICE_SHA}:
        raise ValueError('AMS-LaTeX package notices differ from the distribution inventory')
    files['licences/LPPL-1.3c.txt'] = checked(root / licence_path, LPPL_SHA)
    files['licences/NOTICE.txt'] = checked(root / notice_path, NOTICE_SHA)
    files['README.md'] = (root / EVIDENCE / 'README.md').read_bytes()
    files['scope.json'] = scope_data

    replay = [Path('compliance/tools/patch_mermaid_remedies.py'), REMEDIES / 'spans.json']
    replay += sorted(p.relative_to(root) for p in (root / REMEDIES).iterdir() if p.suffix in ('.js', '.glsl'))
    for path in replay:
        files[path.as_posix()] = (root / path).read_bytes()
    files['overlays.json'] = (json.dumps({
        'katex_source_revision': scope['katex_source_revision'],
        'mermaid_source_revision': scope['mermaid_source_revision'],
        'publisher_bundle_sha256': scope['upstream_mermaid_sha256'],
        'bundled_release_sha256': sha(distribution),
        'edits': [
            {'path': 'katex-distribution/src/macros.ts', 'placement': 'prefix comment', 'input_sha256': sha(source_macros)},
            {'path': 'katex-distribution/dist/katex.mjs', 'placement': 'prefix comment', 'input_sha256': sha(module)},
            {'path': RESOURCE.as_posix(), 'placement': 'licence trailer after reviewed Mermaid splices',
             'input_sha256': sha(body)},
        ],
        'notice_sha256': sha(notice),
    }, indent=2) + '\n').encode()
    return files


def encode(files):
    manifest = {name: {'bytes': len(data), 'sha256': sha(data)} for name, data in sorted(files.items())}
    files = {**files, 'manifest.json': (json.dumps({'files': manifest}, indent=2) + '\n').encode()}
    out = io.BytesIO()
    with gzip.GzipFile(filename='', fileobj=out, mode='wb', mtime=0) as gz:
        with tarfile.open(fileobj=gz, mode='w', format=tarfile.PAX_FORMAT) as archive:
            for name, data in sorted(files.items()):
                entry = tarfile.TarInfo(name)
                entry.size = len(data)
                entry.mode = 0o644
                archive.addfile(entry, io.BytesIO(data))
    return out.getvalue()


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--inputs', type=Path, required=True)
    parser.add_argument('--output', type=Path, required=True)
    parser.add_argument('--verify-only', action='store_true')
    args = parser.parse_args()
    files = contents(ROOT, args.inputs)
    archive = encode(files)
    if args.verify_only:
        if args.output.read_bytes() != archive:
            raise ValueError('Local Mermaid AMS-LaTeX source archive differs')
    else:
        with args.output.open('xb') as stream:
            stream.write(archive)
    print(json.dumps({'archive_sha256': sha(archive), 'bytes': len(archive), 'files': len(files)}, indent=2))


if __name__ == '__main__':
    main()
