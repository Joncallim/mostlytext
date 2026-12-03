#!/usr/bin/env python3
"""Assemble the local LaTeX and Mathtools source used by KaTeX in Mermaid."""

import argparse
import gzip
import io
import json
from pathlib import Path
import re
import tarfile

from patch_mermaid_remedies import EVIDENCE as REMEDIES, RESOURCE, ROOT
from patch_mermaid_remedies import distribution_notice, mermaid_body, sha, verify

EVIDENCE = Path('compliance/evidence/katex-amsmath')
RELATED = Path('compliance/evidence/katex-latex-mathtools')
RELATED_INPUTS_SHA = 'd9ea365d584d5ca396379a315672fac53b6c0b7ec47c2261e1bc010d430c2cc1'
TEXLIVE = {
    'amsmath.tar.xz': 'c23ff41476a579440b237ceadc2d29c619766d58bc2bf6e2ee97d2305a79c018',
    'amsmath.source.tar.xz': 'e3c31d14b601519ca4a68f7bd7d4cd9698958648117643dd7f8666d28961399a',
    'amsmath.doc.tar.xz': '42273d9f4369f9bda0cb788cf5d0855d456572b1199509e07d9b17accdf6d3fa',
}
KATEX_SOURCE_SHA = 'eb14838c385bdedb785304c46c5b8c624ea052e7b002a86020337a1637907426'
KATEX_PUBLISHER_SHA = 'ad2d1ab2f7fcc227019784320e8a2c5218ff6bb333b36df4136d10365ae29375'
LPPL_SHA = 'c1ae6e179a6d28bbd5c483fbacc744acc75e922d598281dc3390aab26126e163'

NOTICE_SHA = 'ea666ae9895586b5be824e0baa8f60fc3a765a97fdb8675906f8202f0265f22f'
SCOPE_SHA = 'c4b17271cc4665f866dd48e2dc8d51cc7d1b7a12eee8ce9075fdf007f6bd5637'
TEXLIVE_MANIFEST_SHA = '05460c40ceb64cdf5fa424a690164100bf750ed8c88d62c1231a469a5aa6ca99'


def checked(path, digest):
    body = path.read_bytes()
    if sha(body) != digest:
        raise ValueError(f'Reviewed input differs: {path.name}')
    return body


def checked_offer_notice(root, path, digest, location):
    body = checked(root / path, digest)
    urls = [line for line in body.splitlines() if line.startswith(b'https://mostlytext.app/opensource/')]
    if urls != [location.encode()]:
        raise ValueError(f'KaTeX source offer URL differs in {Path(path).name}')
    return body


def archive_names(data):
    with tarfile.open(fileobj=io.BytesIO(data), mode='r:xz') as archive:
        return {Path(row.name).name for row in archive if row.isfile()}


def related_contents(root, inputs, body, inventory, module):
    input_manifest = checked(root / RELATED / 'package-inputs.json', RELATED_INPUTS_SHA)
    pins = json.loads(input_manifest)
    components = {row['id']: row for row in inventory['components']}
    location = components['katex-amsmath']['source_offer']['location']
    trailer = distribution_notice(root)
    if f' * {location}'.encode() not in trailer.splitlines():
        raise ValueError('KaTeX source package location differs from the renderer notice')

    files = {}
    for path, expected in pins['external'].items():
        data = checked(inputs / path, expected['sha256'])
        if len(data) != expected['bytes']:
            raise ValueError(f'Reviewed input size differs: {path}')
        files[path] = data

    prefix = 'original/latex-base-2014/'
    manifest = files[prefix + 'manifest.txt']
    names = set(re.findall(r'^%\s*([^ \t]+\.[a-z][a-z0-9]+)\s+--', manifest.decode(), re.I | re.M))
    covered = {'00readme.txt'}
    for basename in ('latex.tar.xz', 'latex.source.tar.xz', 'latex.doc.tar.xz'):
        covered |= archive_names(files[prefix + basename])
    if len(names) != 149 or names - covered:
        raise ValueError(f'Incomplete LaTeX2e base work: {sorted(names - covered)}')

    for basename, member in (('mathtools.tar.xz', 'mathtools.sty'),
                             ('mathtools.source.tar.xz', 'mathtools.dtx'),
                             ('mathtools.doc.tar.xz', 'mathtools.pdf')):
        if member not in archive_names(files['original/mathtools-1.21/' + basename]):
            raise ValueError(f'Mathtools work is missing {member}')

    files.update({name: checked(root / RELATED / name, digest)
                  for name, digest in pins['evidence'].items()})
    scope = json.loads(files['scope.json'])
    rendered = json.loads(files['render-readback.json'])
    resource_sha = sha(body + trailer)
    if (scope['mermaid_body_sha256'] != sha(body) or scope['katex_module_sha256'] != sha(module)
            or scope['reviewed_product_sha256'] != resource_sha or rendered['resource_sha256'] != resource_sha
            or rendered['module_sha256'] != scope['katex_module_sha256']):
        raise ValueError('Related KaTeX scope or rendering receipt refers to different bytes')
    for group in scope['outer_map_source_ranges'].values():
        for segment in group['exact_byte_spans']:
            start, stop = segment['shipped_body_bytes']
            if not 0 <= start < stop <= len(body) or sha(body[start:stop]) != segment['sha256']:
                raise ValueError('Mapped related KaTeX range differs from the distributed code')

    for cid in ('katex-latex-base', 'katex-mathtools'):
        notice = f'compliance/licenses/{cid}--NOTICE.txt'
        expected = pins['notices'][notice]
        component = components[cid]
        notice_pins = {row['path']: row['sha256'] for row in component['licence_texts']}
        if (notice_pins != {notice: expected}
                or not component['source_offer']['required']
                or component['source_offer']['location'] != location):
            raise ValueError(f'{cid}: source package notice or location differs from the inventory')
        files[f'licences/{Path(notice).name}'] = checked_offer_notice(root, notice, expected, location)
    for cid in ('katex-plain-tex', 'katex-font-metrics', 'katex-mathjax-mapping-generator'):
        component_notices = {row['path']: row['sha256'] for row in components[cid]['licence_texts']}
        if not component_notices:
            raise ValueError(f'{cid}: source package notice missing')
        for name, expected in component_notices.items():
            if pins['notices'].get(name) != expected:
                raise ValueError(f'{cid}: source package notice differs from the inventory')
            if cid in ('katex-plain-tex', 'katex-font-metrics') and name.endswith('--NOTICE.txt'):
                text = checked_offer_notice(root, name, expected, location)
            else:
                text = checked(root / name, expected)
            files[f'licences/{Path(name).name}'] = text
    expected_notices = {f'licences/{Path(name).name}' for name in pins['notices']}
    if expected_notices - files.keys():
        raise ValueError('Related source package notice coverage differs')
    metrics = json.loads(files['font-metrics/distributed-metrics-receipt.json'])
    if metrics['resource_sha256'] != resource_sha or metrics['publisher_module_sha256'] != sha(module):
        raise ValueError('KaTeX metric receipt refers to different bytes')
    files['package-inputs.json'] = input_manifest
    for name in ('README.md', 'render-check.mjs'):
        files[name] = (root / RELATED / name).read_bytes()
    return files


def verify_font_metrics_inputs(archive, katex_root, related):
    replay = json.loads(related['font-metrics/source-replay-inputs.json'])
    metrics_receipt = related['font-metrics/distributed-metrics-receipt.json']
    if (replay['actual_mermaid_numeric_readback_sha256'] != sha(metrics_receipt)
            or replay['exact_generated_js_sha256'] != json.loads(metrics_receipt)['metrics_source_sha256']):
        raise ValueError('KaTeX metric source and distributed readback do not match')
    fonts = json.loads(related['font-metrics/ttf-original-metadata.json'])
    inputs = dict(replay['katex_source_generator_files'])
    inputs.update({f'fonts/{name}': facts['sha256'] for name, facts in fonts.items()})
    for name, expected in inputs.items():
        if sha(archive.extractfile(katex_root + name).read()) != expected:
            raise ValueError(f'KaTeX font metrics source differs: {name}')
    tfm_inputs = replay['original_tfm_inputs'].values()
    for filename in sorted({font['archive'] for font in tfm_inputs}):
        data = related['original/font-metrics/' + filename]
        with tarfile.open(fileobj=io.BytesIO(data), mode='r:xz') as original:
            for font in tfm_inputs:
                if font['archive'] == filename and sha(original.extractfile(font['source_path']).read()) != font['sha256']:
                    raise ValueError(f"Original KaTeX TFM differs: {font['source_path']}")


def contents(root, inputs, related_inputs):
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
    publisher_map = json.loads(source_map)
    source_index = scope['katex_map_source_index']
    source_input = publisher_map['sourcesContent'][source_index].encode()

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
    notice = distribution_notice(root)
    files['katex-distribution/src/macros.ts'] = notice + source_macros
    files['katex-distribution/dist/katex.mjs'] = notice + module
    files['katex-distribution/LICENSE'] = source_licence
    files['source-map/katex-binding.json'] = (json.dumps({
        'publisher_package': 'https://registry.npmjs.org/mermaid/-/mermaid-11.17.2.tgz',
        'publisher_map_path': 'package/source-map/mermaid.min.js.map',
        'publisher_map_sha256': sha(source_map),
        'source_index': source_index,
        'source_path': publisher_map['sources'][source_index],
        'source_sha256': sha(source_input),
        'source_bytes': len(source_input),
    }, indent=2) + '\n').encode()
    inventory = json.loads((root / 'compliance/inventory.json').read_bytes())
    component = next((row for row in inventory['components'] if row['id'] == 'katex-amsmath'), None)
    notices = {row['path']: row['sha256'] for row in component['licence_texts']} if component else {}
    licence_path = 'compliance/licenses/katex-amsmath--LPPL-1.3c.txt'
    notice_path = 'compliance/licenses/katex-amsmath--NOTICE.txt'
    if notices != {licence_path: LPPL_SHA, notice_path: NOTICE_SHA}:
        raise ValueError('AMS-LaTeX package notices differ from the distribution inventory')
    files['licences/LPPL-1.3c.txt'] = checked(root / licence_path, LPPL_SHA)
    location = component['source_offer']['location']
    files['licences/NOTICE.txt'] = checked_offer_notice(root, notice_path, NOTICE_SHA, location)
    files['README.md'] = (root / EVIDENCE / 'README.md').read_bytes()
    files['scope.json'] = scope_data
    related = related_contents(root, related_inputs, body, inventory, module)
    with tarfile.open(fileobj=io.BytesIO(source), mode='r:gz') as archive:
        verify_font_metrics_inputs(archive, source_path.removesuffix('src/macros.ts'), related)
    files.update({f'related/{path}': payload for path, payload in related.items()})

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
    parser.add_argument('--related-inputs', type=Path, required=True)
    parser.add_argument('--output', type=Path, required=True)
    parser.add_argument('--verify-only', action='store_true')
    args = parser.parse_args()
    files = contents(ROOT, args.inputs, args.related_inputs)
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
