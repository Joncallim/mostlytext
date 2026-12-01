#!/usr/bin/env python3
"""Check all Graphviz colour and HTML entity initializers in renderer bytes."""

import argparse
import hashlib
import importlib.util
import json
from pathlib import Path
import re
import struct
import tarfile

HERE = Path(__file__).resolve().parent
ENTITY_FILES = ('HTMLlat1.ent', 'HTMLsymbol.ent', 'HTMLspecial.ent')
DOTTED_NAMES = ('brewer_colors', 'svgcolor_names', 'color_names')
COMMON = 'graphviz-16.0.0/lib/common/'
POV = 'graphviz-16.0.0/plugin/core/gvrender_core_pov.c'


def sha(body):
    return hashlib.sha256(body).hexdigest()


def read_sources(path):
    with tarfile.open(path) as archive:
        files = {name: archive.extractfile(COMMON + name).read()
                 for name in (*DOTTED_NAMES, 'colortbl.h', 'entities.h', *ENTITY_FILES)}
        files['pov'] = archive.extractfile(POV).read()
        for obsolete in (COMMON + 'entities.html', 'graphviz-16.0.0/tclpkg/gdtclft/demo/entities.html'):
            if obsolete in archive.getnames():
                raise ValueError(f'Historical document copy remains: {obsolete}')
        for name in ENTITY_FILES:
            if archive.extractfile('graphviz-16.0.0/tclpkg/gdtclft/demo/' + name).read() != files[name]:
                raise ValueError(f'Demo entity subset differs: {name}')
    return files


def xorg_colours(data):
    values = {}
    for row in data.splitlines():
        if not row or row.startswith(b'!'):
            continue
        r, g, b, text = row.split(maxsplit=3)
        name = b''.join(text.split()).lower()
        value = tuple(map(int, (r, g, b))) + (255,)
        if values.setdefault(name, value) != value:
            raise ValueError(f'Conflicting X.Org colour name: {name!r}')
    values.update({name: (192, 192, 192, 255) for name in (b'gray', b'grey')})
    values.update({name: (255, 255, 254, 0) for name in (b'invis', b'none', b'transparent')})
    return values


def colour_rows(body):
    return {fields[0]: tuple(map(int, fields[1:])) for row in body.splitlines()
            if row and not row.startswith(b'#') and (fields := row.split())}


def find_initializers(memory, rows, stride):
    first_name, first_values = rows[0]
    candidates = set()
    for name in re.finditer(re.escape(first_name + bytes(1)), memory):
        pattern = struct.pack('<I', name.start()) + first_values
        candidates.update(match.start() for match in re.finditer(re.escape(pattern), memory)
                          if match.start() + len(rows) * stride <= len(memory))
    for start in sorted(candidates):
        for i, (name, value) in enumerate(rows):
            field = start + i * stride
            pointer = struct.unpack_from('<I', memory, field)[0]
            if (memory[pointer:pointer + len(name) + 1] != name + bytes(1)
                    or memory[field + 4:field + 4 + len(value)] != value):
                break
        else:
            yield start


def memory_from(wrapper):
    spec = importlib.util.spec_from_file_location('wasm_tables', HERE / 'verify-generated-parsers.py')
    tables = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(tables)
    wasm = tables.wasm_payload(wrapper.read_bytes())
    return wasm, tables.initial_memory(wasm)[1]


def verify(source, wrapper, xorg_path):
    files = read_sources(source)
    upstream = xorg_path.read_bytes()
    if colour_rows(files['color_names']) != xorg_colours(upstream):
        raise ValueError('Graphviz X.Org colour recipe differs')
    colour_counts = {name: len(colour_rows(files[name])) for name in DOTTED_NAMES}
    if list(colour_counts.values()) != [1689, 147, 679]:
        raise ValueError('Graphviz colour set counts differ')
    expected_colours = {}
    for name in DOTTED_NAMES:
        expected_colours.update(colour_rows(files[name]))
    colour_fields = re.findall(rb'^\{"([^"]+)",([0-9,]+)\},?$', files['colortbl.h'], re.M)
    colours = [(name, bytes(int(value) for value in fields.split(b','))) for name, fields in colour_fields]
    if len(colours) != 2515 or {name: tuple(values[3:]) for name, values in colours} != expected_colours:
        raise ValueError('Compiled colour data differs from Graphviz source records')

    declared = []
    for name in ENTITY_FILES:
        declared.extend(re.findall(rb'^<!ENTITY\s+([^\s]+)\s+CDATA\s+"&#(\d+);"', files[name], re.M))
    generated = re.findall(rb'^\s*\{"([^"]+)",\s*([0-9]+)\},?\s*$', files['entities.h'], re.M)
    if len(generated) != 252 or sorted(declared) != sorted(generated):
        raise ValueError('Generated entity data differs from the W3C declarations')
    entities = [(name, struct.pack('<I', int(value))) for name, value in generated]

    wasm, memory = memory_from(wrapper)
    colour_offsets = list(find_initializers(memory, colours, 12))
    entity_offsets = list(find_initializers(memory, entities, 8))
    if len(colour_offsets) != 1 or len(entity_offsets) != 1:
        raise ValueError('Expected unique complete compiled colour and entity tables')
    if b'POV_COLORS' in files['pov'] or b'pov_knowncolors' in files['pov']:
        raise ValueError('Historical POV-Ray data source is present')
    return {'schema': 1, 'wasm_sha256': sha(wasm), 'sources': {key: sha(data) for key, data in sorted(files.items())},
            'colours': {'rows': colour_counts, 'memory_offset': colour_offsets[0]},
            'html_entities': {'rows': len(entities), 'memory_offset': entity_offsets[0]},
            'xorg_rgb_sha256': sha(upstream)}


def verify_pov_removal(original, preceding_wrapper, current_wrapper):
    with tarfile.open(original) as archive:
        text = archive.extractfile(POV).read()
    previous = text.split(b'#define POV_COLORS', 1)[1].split(b'#define GV_OBJ_EXT', 1)[0]
    entries = [(word, b'') for word in re.findall(rb'"([a-zA-Z0-9_]+)"', previous)]
    old_wasm, old = memory_from(preceding_wrapper)
    new_wasm, new = memory_from(current_wrapper)
    before = list(find_initializers(old, entries, 4))
    after = list(find_initializers(new, entries, 4))
    if len(entries) != 122 or len(before) != 1 or after:
        raise ValueError('Historical POV-Ray colour table did not disappear from the active renderer')
    return {'before_wasm_sha256': sha(old_wasm), 'after_wasm_sha256': sha(new_wasm),
            'old_entries': len(entries), 'old_table_offset': before[0], 'new_table_offsets': after}


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    for name in ('current_source', 'wrapper', 'xorg_rgb'):
        parser.add_argument(name, type=Path)
    parser.add_argument('--original-source', type=Path)
    parser.add_argument('--preceding-wrapper', type=Path)
    args = parser.parse_args()
    result = verify(args.current_source, args.wrapper, args.xorg_rgb)
    if bool(args.original_source) != bool(args.preceding_wrapper):
        parser.error('Supply both historical inputs to verify POV-Ray data removal')
    if args.original_source:
        result['pov_removal'] = verify_pov_removal(args.original_source, args.preceding_wrapper, args.wrapper)
    print(json.dumps(result, indent=2, sort_keys=True))
