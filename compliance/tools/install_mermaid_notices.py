#!/usr/bin/env python3
"""Install or verify captured Mermaid package notices without executing packages.

The reviewed map is pinned independently of supplied registry data. An optional
full replay proves mapped inclusion; package identity, archive integrity and every
selected notice byte are always checked. Content-only candidates stay qualified;
the specific reproduced publisher input requires its separate pinned proof.
"""
from __future__ import annotations

import argparse
import hashlib
import json
from patch_mermaid_remedies import verify_link
from pathlib import Path
import re

from audit_mermaid_bundle import audit
from source_map_evidence import verified_package_files
from verify_parser_reproduction import verify_installed as checked_reproduction, VSCODE_ARCHIVE, PACKET

ROOT = Path(__file__).resolve().parents[2]
MAP_PATH = 'compliance/evidence/mermaid-11.17.2/module-notice-map.json'
MAP_SHA = '6183e8177380457abbe5522f173ac844da1a4ae6609408c7d5de727a306609cb'
SHIPPED = 'MacDown2/Packages/MacDownKit/Sources/DiagramRendering/Resources/mermaid.min.js'
CANDIDATES = {'vscode-uri', 'path-browserify'}
PREFIX = 'mermaid-package-'
REFRESH_PATH = 'compliance/evidence/mermaid-js-yaml-lodash-refresh/refresh.json'
REFRESH_SHA = 'e6d5cbfe6b4ab05c800423f7941b1ea1c7f025153f4816cc1f4e17d76767d610'
# Historical map rows whose shipped code was refreshed after the reviewed map.
# The map stays the record of the npm artifact; these rows record the bundle.
REFRESHED = {('js-yaml', '4.3.0'): 'mermaid-package-js-yaml-4.3.3',
             ('lodash-es', '4.17.23'): 'mermaid-package-lodash-es-4.18.1-parser-chunk'}
REFRESHED_TEXTS = {'mermaid-package-js-yaml-4.3.3': 'compliance/licenses/mermaid-package-js-yaml-4.3.3--1.txt',
                   'mermaid-package-lodash-es-4.18.1-parser-chunk': 'compliance/licenses/mermaid-package-lodash-es-4.18.1--1.txt'}


def sha(body: bytes) -> str:
    return hashlib.sha256(body).hexdigest()


def package_id(row: dict) -> str:
    return PREFIX + re.sub(r'[^a-zA-Z0-9.-]+', '-', row['name']).strip('-') + '-' + row['version']


def checked_map(root: Path) -> dict:
    body = (root / MAP_PATH).read_bytes()
    if sha(body) != MAP_SHA:
        raise ValueError('Reviewed Mermaid mapping digest changed')
    return json.loads(body)


def extract_text(files: dict[str, bytes], spec: dict) -> bytes:
    body = files[spec['archive_path']]
    if 'byte_start' in spec:
        if sha(body) != spec['archive_file_sha256']:
            raise ValueError('README container digest changed')
        start, end = spec['byte_start'], spec['byte_end_exclusive']
        if not 0 <= start < end <= len(body):
            raise ValueError('Invalid notice byte range')
        body = body[start:end]
    if len(body) != spec['bytes'] or sha(body) != spec['sha256']:
        raise ValueError('Captured notice bytes changed')
    body.decode('utf-8', errors='strict')
    return body


def component(row: dict, texts: list[dict]) -> dict:
    candidate = row['name'] in CANDIDATES
    expression = 'Apache-2.0' if row['name'] == 'dompurify' else row['package_license_expression']
    # The complete verbatim text carries all copyright holders, including texts
    # with several inherited licences. Do not guess authors from package metadata.
    result = {
        'id': package_id(row),
        'name': row['name'] + (' (content-matched reference via Mermaid; original version unresolved)' if candidate else ' (via Mermaid)'),
        'kind': 'attribution',
        'version': ('original unresolved; content matches ' if candidate else '') + row['version'],
        'upstream': row['registry_url'],
        'licence': expression,
        'copyright': ['Copyright holders and original notices are reproduced verbatim in the complete licence text below.'],
        'licence_texts': texts,
        'provenance': 'verified',
        'resolution': 'content-match-only; original resolution unresolved' if candidate else 'exact-mapped-input',
        'lc': ['LC-01', 'LC-07'],
        'evidence': MAP_PATH,
        'notes': 'Mapped generated source, not full package inclusion or complete embedded-code attribution. ' + row['version_authority'],
    }
    if not candidate:
        result['npm'] = row['name'] + '@' + row['version']
    return result


def projected_texts(row: dict) -> list[dict]:
    result = []
    for number, spec in enumerate(row['package_license_texts'], 1):
        text = {'path': 'compliance/licenses/' + package_id(row) + '--' + str(number) + '.txt',
                'sha256': spec['sha256'], 'upstream': row['tarball_url'],
                'upstream_path': spec['archive_path'], 'upstream_archive_sha256': row['tarball_sha256']}
        if 'byte_start' in spec:
            text.update({key: spec[key] for key in ('byte_start', 'byte_end_exclusive', 'archive_file_sha256')})
        result.append(text)
    return result


def reproduced_component(row: dict, texts: list[dict], proof: dict) -> dict:
    result = component(row, texts)
    if row['name'] == 'vscode-uri' and row['version'] == '3.1.0':
        if (row.get('tarball_sha256') != VSCODE_ARCHIVE
                or proof.get('vscodeUri') != {'version': '3.1.0', 'archiveSHA256': VSCODE_ARCHIVE}):
            raise ValueError('Reproduced publisher input identity differs')
        result.update(name='vscode-uri (reproduced publisher input via Mermaid)', version='3.1.0',
                      resolution='signed-publisher-input-and-reproduced-parser-build', npm='vscode-uri@3.1.0',
                      evidence=PACKET + '/manifest.json',
                      notes='The signed publisher source, frozen lock and complete byte-identical parser JS/map reproduction establish this outer build input. The original content-only report is retained. This is not full package inclusion or proof of every earlier nested build or licence obligation.')
    return result


def checked_refresh(root: Path, report: dict) -> dict:
    """Bind the refresh record to the reviewed map and the exact shipped splices."""
    from patch_mermaid_remedies import EVIDENCE, read_manifest
    body = (root / REFRESH_PATH).read_bytes()
    if sha(body) != REFRESH_SHA:
        raise ValueError('Mermaid package refresh record changed')
    refresh = json.loads(body)
    if refresh['schema'] != 1 or refresh['bundle']['historical_sha256'] != report['bundle']['sha256']:
        raise ValueError('Mermaid package refresh baseline changed')
    splices = {row['id']: row for row in read_manifest(root)['splices']}
    result = {}
    for package in refresh['packages']:
        key = (package['name'], package['historical_version'])
        rows = [row for row in report['packages'] if (row['name'], row['version']) == key]
        if key not in REFRESHED or len(rows) != 1 or rows[0]['tarball_sha256'] != package['historical_tarball_sha256']:
            raise ValueError('Mermaid package refresh does not match the reviewed map: ' + package['name'])
        mapped = [(item['exact_source_link']['archive_path'], item['sha256']) for item in rows[0]['mapped_sources']]
        if mapped != [(item['archive_path'], item['historical_sha256']) for item in package['modules']]:
            raise ValueError('Mermaid package refresh module set differs: ' + package['name'])
        for item in package['modules']:
            status = item['status']
            if status == 'byte-identical':
                if item['refreshed_sha256'] != item['historical_sha256']:
                    raise ValueError('Refreshed module is not byte-identical: ' + item['archive_path'])
            elif status == 'changed functions replaced from upstream':
                splice = splices.get(item['splice'])
                recipe = root / item['recipe']
                if (splice is None or splice['original_sha256'] != item['historical_span_sha256']
                        or recipe.parent != root / EVIDENCE or sha(recipe.read_bytes()) != item['recipe_sha256']):
                    raise ValueError('Refreshed module splice differs: ' + item['archive_path'])
            elif status != 'comment-only change; identical minified code' or 'minified_sha256' not in item:
                raise ValueError('Unreviewed refreshed module status: ' + item['archive_path'])
        result[key] = package
    if set(result) != set(REFRESHED):
        raise ValueError('Mermaid package refresh is incomplete')
    return result


def refreshed_component(record: dict, row: dict, refresh: dict) -> dict:
    package = refresh.get((row['name'], row['version']))
    if package is None:
        return record
    text = package['licence_text']
    if [(t['upstream_path'], t['sha256']) for t in record['licence_texts']] != [(text['archive_path'], text['sha256'])]:
        raise ValueError('Refreshed package notice differs: ' + row['name'])
    ident = REFRESHED[(row['name'], row['version'])]
    version = package['shipped_version']
    record = dict(record, id=ident, version=version, upstream=package['registry_url'],
                  npm=row['name'] + '@' + version, resolution='refreshed-exact-input',
                  evidence=REFRESH_PATH,
                  licence_texts=[{'path': REFRESHED_TEXTS[ident], 'sha256': text['sha256'],
                                  'upstream': package['tarball_url'], 'upstream_path': text['archive_path'],
                                  'upstream_archive_sha256': package['tarball_sha256']}],
                  notes=package['basis'] + ' The published Mermaid map still names ' + row['version'] + '.')
    return record


def verify_installed(root: Path) -> None:
    """Enforce reviewed attribution projection in ordinary offline CI, without raw archives."""
    report = checked_map(root)
    proof = checked_reproduction(root)
    try:
        verify_link(root, (root / SHIPPED).read_bytes(), report['bundle']['sha256'])
    except (OSError, ValueError) as error:
        raise ValueError('Shipped Mermaid changed') from error
    refresh = checked_refresh(root, report)
    records = []
    for row in report['packages']:
        if row['name'] == 'cytoscape':
            continue
        record = refreshed_component(reproduced_component(row, projected_texts(row), proof), row, refresh)
        records.append(record)
        for spec, text in zip(row['package_license_texts'], record['licence_texts']):
            body = (root / text['path']).read_bytes()
            if len(body) != spec['bytes'] or sha(body) != spec['sha256']:
                raise ValueError('Distributed package notice differs: ' + text['path'])
    verify_inventory(json.loads((root / 'compliance/inventory.json').read_text()), records)


def expected(root: Path, evidence: Path, replay: bool = False) -> tuple[list[dict], dict[str, bytes]]:
    report = checked_map(root)
    proof = checked_reproduction(root)
    try:
        verify_link(root, (root / SHIPPED).read_bytes(), report['bundle']['sha256'])
    except (OSError, ValueError) as error:
        raise ValueError('Shipped Mermaid changed') from error
    if replay and audit(evidence, root / SHIPPED) != report:
        raise ValueError('Full source-map replay differs from reviewed mapping')
    refresh = checked_refresh(root, report)
    records, outputs = [], {}
    for row in report['packages']:
        if row['name'] == 'cytoscape':
            continue  # Existing own-code notice is separately checked below.
        folder = evidence / 'npm-packages' / (row['name'].replace('@', '').replace('/', '__') + '@' + row['version'])
        raw = (folder / 'registry.json').read_bytes()
        archive = folder / 'package.tgz'
        if sha(raw) != row['registry_sha256'] or sha(archive.read_bytes()) != row['tarball_sha256']:
            raise ValueError('Pinned package evidence changed: ' + row['name'])
        metadata = json.loads(raw)
        if (metadata['name'], metadata['version']) != (row['name'], row['version']):
            raise ValueError('Package identity changed')
        files = verified_package_files(archive, metadata)
        record = refreshed_component(reproduced_component(row, projected_texts(row), proof), row, refresh)
        for spec, text in zip(row['package_license_texts'], record['licence_texts']):
            outputs[text['path']] = extract_text(files, spec)
        records.append(record)
    if len(records) != 73 or len({r['id'] for r in records}) != 73:
        raise ValueError('Expected 73 distinct additional package notices')
    return records, outputs


def verify_inventory(inventory: dict, records: list[dict]) -> None:
    actual = [c for c in inventory['components'] if c['id'].startswith(PREFIX)]
    if sorted(actual, key=lambda c: c['id']) != sorted(records, key=lambda c: c['id']):
        raise ValueError('Installed nested package records differ from reviewed evidence')
    cyto = [c for c in inventory['components'] if c['id'] == 'cytoscape-via-mermaid']
    if len(cyto) != 1 or cyto[0]['licence_texts'][0]['sha256'] != 'eb319c6e6f233607f71e8e2f450391751883cfc0eeb3ca7ef574c13d1d9c2203':
        raise ValueError('Existing Cytoscape own-code notice must be retained')


def run(root: Path, evidence: Path, write: bool, replay: bool) -> dict:
    records, outputs = expected(root, evidence, replay)
    path = root / 'compliance/inventory.json'
    inventory = json.loads(path.read_text())
    if write:
        for name, body in outputs.items():
            (root / name).write_bytes(body)
        inventory['components'] = [c for c in inventory['components'] if not c['id'].startswith(PREFIX)] + records
        path.write_text(json.dumps(inventory, indent=2, ensure_ascii=False) + '\n')
    verify_inventory(inventory, records)
    for name, body in outputs.items():
        if (root / name).read_bytes() != body:
            raise ValueError('Distributed package notice differs: ' + name)
    return {'new_package_records': len(records), 'retained_cytoscape_records': 1,
            'candidate_notices_with_unresolved_original_version': sum('content-match-only' in r['resolution'] for r in records),
            'complete_text_files': len(outputs), 'text_bytes': sum(map(len, outputs.values())),
            'full_source_map_replay': replay, 'embedded_attribution_complete': False}


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--root', type=Path, default=ROOT)
    parser.add_argument('--evidence-dir', type=Path, required=True)
    parser.add_argument('--write', action='store_true')
    parser.add_argument('--replay', action='store_true')
    args = parser.parse_args()
    print(json.dumps(run(args.root, args.evidence_dir, args.write, args.replay), indent=2))


if __name__ == '__main__':
    main()
