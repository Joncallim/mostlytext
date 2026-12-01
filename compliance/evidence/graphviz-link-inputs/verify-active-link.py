#!/usr/bin/env python3
"""Rebase the reviewed linker source routes onto the current Graphviz link."""

import gzip
import hashlib
import json
from pathlib import Path

from capture_graphviz_link import summarize


def digest(data):
    return hashlib.sha256(data).hexdigest()


def verify(folder, overlay):
    delta = json.loads((folder / 'active-renderer-link-delta.json').read_text())
    previous = json.loads((folder / 'result.json').read_text())['index']
    reviewed = json.loads((folder / 'selected-source-review.json').read_text())['selected_archive_members']
    raw = {}
    for name in ('backend.map', 'why-extract.tsv'):
        with gzip.open(folder / (name + '.gz'), 'rb') as stream:
            raw[name] = stream.read(delta['raw'][name]['bytes'] + 1)
        if {'bytes': len(raw[name]), 'sha256': digest(raw[name])} != delta['raw'][name]:
            raise ValueError(f'Active linker evidence differs: {name}')
    index = summarize(raw['backend.map'], raw['why-extract.tsv'])
    if index['unparsed_extracted_inputs']:
        raise ValueError('Unexpected unresolved input in the active link trace')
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
    if len(current) != delta['current_union'] or set(source) != current:
        raise ValueError('The active Graphviz source route set differs')
    return source
