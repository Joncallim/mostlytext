#!/usr/bin/env python3
"""Join every Graphviz linker candidate to a source-route lead and header signals.

This is a review index, not a licence classification or final retention proof.
The upstream source and compiler-image checks remain in the source-offer builder.
"""

import argparse
import hashlib
import json
from pathlib import Path
import re
import tarfile


HERE = Path(__file__).resolve().parent
DIRECT = ('packages/viz/backend/viz.c', 'packages/viz/backend/pre.js',
          'packages/viz/backend/Dockerfile')


def sha(body):
    return hashlib.sha256(body).hexdigest()


def read(name):
    return json.loads((HERE / name).read_text())


def direct_inputs(archive):
    expected = read('../graphviz-backend-reproduction/result.json')['inputs']
    if sha(archive.read_bytes()) != expected['archives']['viz-source-99da545.tar.gz']['sha256']:
        raise ValueError('Pinned Viz.js source archive changed')
    members = {}
    with tarfile.open(archive, 'r:gz') as source:
        for member in source:
            if not member.isfile() or '/' not in member.name:
                continue
            relative = member.name.split('/', 1)[1]
            if relative in DIRECT:
                if relative in members:
                    raise ValueError('Duplicate direct Viz.js source: ' + relative)
                members[relative] = source.extractfile(member).read()
    if set(members) != set(DIRECT):
        raise ValueError('Direct Viz.js source input missing')
    result = []
    for path in DIRECT:
        body = members[path]
        name = path.rsplit('/', 1)[-1]
        # The link-map capture adds an 18-byte diagnostic flag to the recipe.
        # Its original publisher Dockerfile is preserved separately.
        record = expected['original_recipe'] if name == 'Dockerfile' else expected['context'][name]
        if len(body) != record['bytes'] or sha(body) != record['sha256']:
            raise ValueError('Direct Viz.js input differs from reproduced build: ' + path)
        result.append({'path': path, 'bytes': len(body), 'sha256': sha(body),
                       'includes': re.findall(r'^#include\s+[<"]([^>"]+)[>"]',
                                              body.decode('utf-8'), re.M),
                       'status': 'direct build input; header/glue terms require separate review'})
    return result


def select(viz_source):
    candidate_report = read('source-candidates.json')
    union = read('union-review.json')
    signals = read('file-license-signals.json')
    graphviz = read('build-rule-mapping.json')
    sysroot = read('emscripten-build-rule-mapping.json')
    unique = read('unique-build-rule-mapping.json')
    mapped = {}
    for route, report in (('graphviz-build-rule', graphviz),
                          ('emscripten-build-rule', sysroot),
                          ('single-basename-build-rule', unique)):
        for row in report['mapped']:
            key = (row['archive'], row['member'])
            if key in mapped:
                raise ValueError('Duplicate source route: ' + str(key))
            if route == 'single-basename-build-rule' and key[0] == 'libgvplugin_neato_layout.a' \
                    and row['source_path'].startswith('lib/vpsc/'):
                mapped[key] = (row, 'graphviz-source-list-only')
            else:
                mapped[key] = (row, route)
    if len(mapped) != 489 or graphviz['unresolved'] or sysroot['unresolved']:
        raise ValueError('Selected source-route census changed')
    indexed_signals = {(row['family'], row['path']): row for row in signals['files']}
    if len(indexed_signals) != len(signals['files']):
        raise ValueError('Duplicate source signal')
    union_keys = {(row['archive'], row['member']) for row in union['members']}
    if len(union_keys) != 489 or len(candidate_report['members']) != 489:
        raise ValueError('Linker candidate census changed')
    rows = []
    for member in candidate_report['members']:
        key = (member['archive'], member['member'])
        if key not in union_keys:
            raise ValueError('Source candidate absent from link union: ' + str(key))
        options = member['basename_candidates']
        if key in mapped:
            route, reason = mapped[key]
            path = route['source_path']
            options = [option for option in options if option['path'] == path]
            if len(options) != 1 or route['source_sha256'] != options[0]['sha256']:
                raise ValueError('Mapped source differs from candidate: ' + str(key))
        else:
            if len(options) != 1:
                raise ValueError('Unmapped multi-source candidate: ' + str(key))
            reason = 'unique-basename'
        option = options[0]
        family = member['source_archive'].split('-', 1)[0]
        signal = indexed_signals.get((family, option['path']))
        if signal is None or signal['sha256'] != option['sha256']:
            raise ValueError('Selected source header/digest not bound: ' + str(key))
        rows.append({'archive': key[0], 'member': key[1],
                     'source_archive': member['source_archive'], 'source_family': family,
                     'source_path': option['path'], 'source_sha256': option['sha256'],
                     'route': reason, 'spdx_header': signal['spdx_header'],
                     'header_signals': signal['header_signals'],
                     'copyright_header_lines': signal['copyright_header_lines'],
                     'status': ('source-list lead; parent archive route, compiled-object identity and per-file/header terms require independent review'
                                if reason == 'graphviz-source-list-only' else
                                'source-route lead; compiled-object identity and per-file/header terms require independent review')})
    if len(rows) != 489 or len({(row['archive'], row['member']) for row in rows}) != 489:
        raise ValueError('Selected archive/member coverage changed')
    if {(row['archive'], row['member']) for row in rows} != union_keys:
        raise ValueError('Selected source set differs from link union')
    return {'schema': 1, 'scope': '489 pre-optimizer linker archive/member source-route leads plus direct Viz.js build inputs',
            'status': 'technical source-rule index; five VPSC leads lack parent archive linkage; not compiled-object identity, licence clearance or final retention proof',
            'selected_archive_members': sorted(rows, key=lambda row: (row['archive'], row['member'])),
            'direct_build_inputs': direct_inputs(viz_source),
            'unresolved': ['Parent archive linkage for five VPSC source-list leads and compiled-object correspondence for the 489 candidates',
                           'Inline/template header and generated Emscripten JavaScript glue closure',
                           'Per-file terms, exceptions and CPL/EPL interpretation',
                           'Compiled object and post-optimizer byte correspondence',
                           'Independent source/rights review and source-only publication']}


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--viz-source', required=True, type=Path)
    parser.add_argument('--output', required=True, type=Path)
    args = parser.parse_args()
    result = select(args.viz_source)
    args.output.write_text(json.dumps(result, indent=2, sort_keys=True) + '\n')
    print(json.dumps({'selected': len(result['selected_archive_members']),
                      'direct': len(result['direct_build_inputs'])}))


if __name__ == '__main__':
    main()
