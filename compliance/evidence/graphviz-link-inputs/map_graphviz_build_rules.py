#!/usr/bin/env python3
"""Narrow Graphviz object candidates using the pinned Automake source rules.

This identifies source *routes*, not object-byte identity or retained code after
optimization. Six repeated basenames need corroborating linker symbols in
addition to the source library's build rule.
"""

import argparse
import hashlib
import json
from pathlib import Path
import tarfile


HERE = Path(__file__).resolve().parent
ARCHIVE_SHA = '36a1de1aaf5a2023b14f95170a5f8f0b12522d1c305b517fc261966597050749'
LINK_MAP_SHA = '89684e9a68fc2cd8d899116b8ac695d8de19f0f6114611a159a9b0db66bc24f6'

# The archive's installed library contains members from the named Automake
# source library, including libgvc's pack/common/label inputs. Only routes
# explicitly listed here are narrowed; stem alone is insufficient.
ROUTES = {
    ('libgvplugin_dot_layout.a', 'acyclic.o'): ('lib/dotgen/acyclic.c', 'lib/dotgen/Makefile.am', 'plugin/dot_layout/Makefile.am'),
    ('libgvplugin_dot_layout.a', 'cluster.o'): ('lib/dotgen/cluster.c', 'lib/dotgen/Makefile.am', 'plugin/dot_layout/Makefile.am'),
    ('libgvplugin_neato_layout.a', 'dijkstra.o'): ('lib/neatogen/dijkstra.c', 'lib/neatogen/Makefile.am', 'plugin/neato_layout/Makefile.am'),
    ('libgvplugin_neato_layout.a', 'block.o'): ('lib/circogen/block.c', 'lib/circogen/Makefile.am', 'plugin/neato_layout/Makefile.am'),
    ('libgvplugin_neato_layout.a', 'constraint.o'): ('lib/neatogen/constraint.c', 'lib/neatogen/Makefile.am', 'plugin/neato_layout/Makefile.am'),
    ('libgvplugin_neato_layout.a', 'lt1-block.o'): ('lib/vpsc/block.cpp', 'lib/vpsc/Makefile.am', None),
    ('libgvplugin_neato_layout.a', 'lt2-constraint.o'): ('lib/vpsc/constraint.cpp', 'lib/vpsc/Makefile.am', None),
    ('libcgraph.a', 'grammar.o'): ('lib/cgraph/grammar.c', 'lib/cgraph/Makefile.am', None),
    ('libcgraph.a', 'node.o'): ('lib/cgraph/node.c', 'lib/cgraph/Makefile.am', None),
    ('libcgraph.a', 'scan.o'): ('lib/cgraph/scan.c', 'lib/cgraph/Makefile.am', None),
    ('libcgraph.a', 'utils.o'): ('lib/cgraph/utils.c', 'lib/cgraph/Makefile.am', None),
    ('libgvc.a', 'ccomps.o'): ('lib/pack/ccomps.c', 'lib/pack/Makefile.am', 'lib/gvc/Makefile.am'),
    ('libgvc.a', 'libcommon_C_la-colxlate.o'): ('lib/common/colxlate.c', 'lib/common/Makefile.am', 'lib/gvc/Makefile.am'),
    ('libgvc.a', 'libcommon_C_la-htmlparse.o'): ('lib/common/htmlparse.c', 'lib/common/Makefile.am', 'lib/gvc/Makefile.am'),
    ('libgvc.a', 'libcommon_C_la-utils.o'): ('lib/common/utils.c', 'lib/common/Makefile.am', 'lib/gvc/Makefile.am'),
    ('libgvc.a', 'node.o'): ('lib/label/node.c', 'lib/label/Makefile.am', 'lib/gvc/Makefile.am'),
}
GENERATED_FROM = {
    'lib/cgraph/grammar.c': 'lib/cgraph/grammar.y',
    'lib/cgraph/scan.c': 'lib/cgraph/scan.l',
    'lib/common/htmlparse.c': 'lib/common/htmlparse.y',
}
RULE_LINKS = {
    'plugin/dot_layout/Makefile.am': 'lib/dotgen/libdotgen_C.la',
    'plugin/neato_layout/Makefile.am': {
        'lib/circogen/': 'lib/circogen/libcircogen_C.la',
        'lib/neatogen/': 'lib/neatogen/libneatogen_C.la',
    },
    'lib/gvc/Makefile.am': {
        'lib/pack/': 'lib/pack/libpack_C.la',
        'lib/common/': 'lib/common/libcommon_C.la',
        'lib/label/': 'lib/label/liblabel_C.la',
    },
}
SYMBOLS = {
    ('libgvplugin_dot_layout.a', 'acyclic.o'): ('reverse_edge', 'reverse_edge'),
    ('libgvplugin_neato_layout.a', 'block.o'): ('initBlocklist', 'initBlocklist'),
    ('libgvplugin_neato_layout.a', 'constraint.o'): ('scAdjust', 'scAdjust'),
    ('libgvplugin_neato_layout.a', 'lt1-block.o'): ('_ZN5BlockC2EP8Variable', 'Block::Block('),
    ('libgvplugin_neato_layout.a', 'lt2-constraint.o'): ('_ZN10ConstraintC2EP8VariableS1_d', 'Constraint::Constraint('),
    ('libgvc.a', 'node.o'): ('RTreeNewNode', 'RTreeNewNode'),
}


def sha(body):
    return hashlib.sha256(body).hexdigest()


def read_source(archive):
    if sha(archive.read_bytes()) != ARCHIVE_SHA:
        raise ValueError('Graphviz source archive differs from the pinned input')
    files = {}
    with tarfile.open(archive, 'r:gz') as tar:
        for member in tar:
            if not member.isfile() or '/' not in member.name:
                continue
            relative = member.name.split('/', 1)[1]
            if relative in files:
                raise ValueError('Duplicate Graphviz source path: ' + relative)
            files[relative] = tar.extractfile(member).read()
    return files


def map_routes(archive):
    files = read_source(archive)
    link_map = (HERE / 'backend.map').read_bytes()
    if sha(link_map) != LINK_MAP_SHA:
        raise ValueError('Captured linker map differs from pinned evidence')
    candidates = json.loads((HERE / 'source-candidates.json').read_text())['members']
    keyed = {(row['archive'], row['member']): row for row in candidates}
    if len(keyed) != len(candidates):
        raise ValueError('Duplicate archive/member candidate')
    selected = []
    for key, (path, rule, parent) in sorted(ROUTES.items()):
        row = keyed[key]
        options = {candidate['path']: candidate['sha256'] for candidate in row['basename_candidates']}
        if len(options) < 2 or options.get(path) != sha(files[path]):
            raise ValueError('Expected ambiguous, digest-matched candidate changed: ' + str(key))
        rule_text = files[rule].decode('utf-8')
        if path.rsplit('/', 1)[-1] not in rule_text:
            raise ValueError('Source missing from its pinned Automake rule: ' + path)
        rules = [{'path': rule, 'sha256': sha(files[rule])}]
        if parent:
            link = RULE_LINKS[parent]
            if isinstance(link, dict):
                link = next(value for prefix, value in link.items() if path.startswith(prefix))
            if link not in files[parent].decode('utf-8'):
                raise ValueError('Source library missing from aggregate rule: ' + parent)
            rules.append({'path': parent, 'sha256': sha(files[parent])})
        entry = {'archive': key[0], 'member': key[1], 'source_path': path,
                 'source_sha256': sha(files[path]), 'build_rules': rules}
        if key in SYMBOLS:
            linker_symbol, source_marker = SYMBOLS[key]
            object_symbol = f'{key[0]}({key[1]}):({linker_symbol})'.encode()
            if object_symbol not in link_map:
                raise ValueError('Expected object symbol missing from pinned linker map: ' + str(key))
            if source_marker.encode() not in files[path]:
                raise ValueError('Expected unique source symbol missing: ' + path)
            if any(source_marker.encode() in files[other] for other in options if other != path):
                raise ValueError('Source symbol is not unique among candidate files: ' + str(key))
            entry['symbol_evidence'] = {'link_map_sha256': sha(link_map),
                                        'linker_symbol': linker_symbol, 'source_marker': source_marker}
        if path in GENERATED_FROM:
            generated = GENERATED_FROM[path]
            if generated not in rule_text:
                raise ValueError('Generator source missing from build rule: ' + generated)
            entry['generated_from'] = {'path': generated, 'sha256': sha(files[generated])}
        selected.append(entry)
    graphviz_multiple = [row for row in candidates
                         if row['source_archive'] == 'graphviz-16.0.0.tar.gz'
                         and len(row['basename_candidates']) > 1]
    unresolved = [{'archive': row['archive'], 'member': row['member']}
                  for row in graphviz_multiple if (row['archive'], row['member']) not in ROUTES]
    if len(graphviz_multiple) != 16 or len(selected) != 16 or unresolved:
        raise ValueError('Graphviz ambiguous-object census changed')
    return {'schema': 1, 'source_archive_sha256': ARCHIVE_SHA,
            'scope': 'pinned Automake source routes; no object-byte or legal conclusion',
            'mapped': selected, 'unresolved': unresolved}


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument('--archive', type=Path, required=True)
    parser.add_argument('--output', type=Path)
    args = parser.parse_args()
    result = map_routes(args.archive)
    if args.output:
        args.output.write_text(json.dumps(result, indent=2) + '\n')
    else:
        print(json.dumps(result, indent=2))


if __name__ == '__main__':
    main()
