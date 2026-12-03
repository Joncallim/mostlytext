#!/usr/bin/env python3
"""Rebase the reviewed linker source routes onto the current Graphviz link."""

import argparse
import csv
import gzip
import hashlib
import json
from pathlib import Path
import re


def digest(data):
    return hashlib.sha256(data).hexdigest()


def verify(folder, overlay, captures=None):
    captures = captures or folder
    delta = json.loads((folder / 'active-renderer-link-delta.json').read_text())
    previous = json.loads((folder / 'result.json').read_text())['index']
    reviewed = json.loads((folder / 'selected-source-review.json').read_text())['selected_archive_members']
    raw = {}
    for name in ('backend.map', 'why-extract.tsv'):
        with gzip.open(captures / (name + '.gz'), 'rb') as stream:
            raw[name] = stream.read(delta['raw'][name]['bytes'] + 1)
        if {'bytes': len(raw[name]), 'sha256': digest(raw[name])} != delta['raw'][name]:
            raise ValueError(f'Active linker evidence differs: {name}')
    member_pattern = re.compile(r'[^\s()]+[.]a\([^()]+\)')
    extracted = list(csv.DictReader(raw['why-extract.tsv'].decode().splitlines(), delimiter='\t'))
    inputs = [row['extracted'] for row in extracted]
    if not inputs or any(not member_pattern.fullmatch(name) for name in inputs):
        raise ValueError('Unexpected unresolved input in the active link trace')
    index = {
        'map_archive_members': member_pattern.findall(raw['backend.map'].decode()),
        'extracted_archive_members': inputs,
    }
    current = set()
    for label, changes in delta['member_set_delta'].items():
        names = {Path(member).name for member in index[label]}
        historical = {Path(member).name for member in previous[label]}
        if (len(names) != changes['current_count']
                or names - historical != set(changes['added'])
                or historical - names != set(changes['removed'])):
            raise ValueError(f'Unexpected active linker input delta: {label}')
        current.update(names)
    source = {f"{row['archive']}({row['member']})": row.copy() for row in reviewed}
    for old in delta['member_set_delta']['map_archive_members']['removed']:
        del source[old]
    source['libgvc.a(xlabels.o)'].update(
        source_sha256=digest((overlay / 'xlabels.c').read_bytes()), route='active-label-source-overlay')
    source['libgvc.a(spatial.o)'] = {
        'archive': 'libgvc.a', 'member': 'spatial.o', 'source_family': 'graphviz',
        'source_path': 'lib/label/spatial.c', 'source_sha256': digest((overlay / 'spatial.c').read_bytes()),
        'route': 'new-label-index-written-for-MostlyText',
    }
    source['libgvplugin_core.a(gvrender_core_pov.o)'].update(
        source_sha256=digest((overlay / 'gvrender_core_pov.c').read_bytes()),
        route='active-colour-source-overlay')
    patch = json.loads((overlay / 'patch.json').read_text())
    cylinder = patch['cylinder']
    shape = source['libgvc.a(libcommon_C_la-shapes.o)']
    if (shape['source_sha256'] != cylinder['original']
            or digest((overlay / 'cylinder.inc').read_bytes()) != cylinder['fragment']):
        raise ValueError('Graphviz cylinder link source differs')
    shape.update(source_sha256=cylinder['replacement'], route='active-cylinder-source-overlay')
    obstacle_route = patch['obstacle_route']
    path = source['libpathplan.a(shortestpth.o)']
    if (path['source_sha256'] != obstacle_route['original']
            or digest((overlay / 'obstacle-shortest-path.inc').read_bytes()) != obstacle_route['fragment']):
        raise ValueError('Graphviz obstacle route link source differs')
    path.update(source_sha256=obstacle_route['replacement'], route='active-obstacle-route-source-overlay')
    xml = patch['changes'].get('xml.c')
    if xml is not None:
        path = source['libgvplugin_dot_layout.a(libutil_C_la-xml.o)']
        if (path['source_sha256'] != xml['original']
                or digest((overlay / 'xml.c').read_bytes()) != xml['replacement']):
            raise ValueError('Graphviz XML source overlay differs')
        path.update(source_sha256=xml['replacement'], route='active-xml-comment-overlay')
    circuit = patch['changes']['neatogen-circuit.c']
    path = source['libgvplugin_neato_layout.a(circuit.o)']
    if (path['source_sha256'] != circuit['original']
            or digest((overlay / 'neatogen-circuit.c').read_bytes()) != circuit['replacement']
            or {'libgvplugin_neato_layout.a(lu.o)', 'libgvplugin_neato_layout.a(matinv.o)'} & current):
        raise ValueError('Graphviz circuit source overlay or linked solvers differ')
    path.update(source_sha256=circuit['replacement'], route='active-circuit-solver-overlay')
    if len(current) != delta['current_union'] or set(source) != current:
        raise ValueError('The active Graphviz source route set differs')
    return source


def encode_routes(routes):
    lines = ['archive-member\tsource-family\tsource-path\tsha256\tselection']
    for member, row in sorted(routes.items()):
        lines.append('\t'.join([member, row['source_family'], row['source_path'],
                                row['source_sha256'], row['route']]))
    return ('\n'.join(lines) + '\n').encode()


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    for name in ('historical', 'overlay', 'captures'):
        parser.add_argument(name, type=Path)
    parser.add_argument('--routes', type=Path)
    args = parser.parse_args()
    routes = verify(args.historical, args.overlay, args.captures)
    if args.routes and encode_routes(routes) != args.routes.read_bytes():
        raise ValueError('Active linker source-route ledger differs from the capture')
    print(f'{len(routes)} active linker source routes verified')
