#!/usr/bin/env python3
"""Bind Graphviz's original integer width tables to the exact shipped WASM."""

import argparse
import hashlib
import importlib.util
import json
from pathlib import Path
import re
import struct


HERE = Path(__file__).resolve().parent
INTRODUCTION = '80694d324499b9a1cb732c434ef293f47ec5b1fee296f61689e668b151dbe99d'
RELEASE = '80217378185e50ef9d0a756f82d81bc4a59f3d7e6a128085611ac9a9c587ec67'
FACES = ('regular', 'bold', 'italic', 'bold-italic')


def sha(data):
    return hashlib.sha256(data).hexdigest()


def arrays(source, current):
    text = source.decode().split('all_font_metrics[] = {', 1)[1]
    text = text.split('all_font_metrics_len', 1)[0]
    aliases = r'\(const char \*\[\]\)\{([^{}]+)\}' if current else r'"([^"]+)"'
    pattern = aliases + r',\s*(\d+),((?:\s*\{[^{}]+\},){4})'
    result = []
    for names, units, initializers in re.findall(pattern, text):
        table = []
        for initializer in re.findall(r'\{([^{}]+)\}', initializers):
            values = re.sub(r'//[^\n]*', '', initializer)
            numbers = tuple(int(item) for item in re.findall(r'-?\d+', values))
            if len(numbers) != 128:
                raise ValueError('Unexpected glyph width count')
            table.append(numbers)
        result.append((names, int(units), tuple(table)))
    if len(result) != 11:
        raise ValueError('Unexpected font family count')
    return result


def report(introduced, released, wrapper):
    if sha(introduced) != INTRODUCTION or sha(released) != RELEASE:
        raise ValueError('Graphviz source changed')
    early = arrays(introduced, current=False)
    shipped = arrays(released, current=True)
    if [row[1:] for row in early] != [row[1:] for row in shipped]:
        raise ValueError('Release widths differ from upstream contribution')

    spec = importlib.util.spec_from_file_location(
        'graphviz_parser_tables', HERE / 'verify-generated-parsers.py')
    tables = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(tables)
    wasm = tables.wasm_payload(wrapper)
    _, memory = tables.initial_memory(wasm)

    families = []
    for names, units, font in shipped:
        faces = []
        for face, numbers in zip(FACES, font, strict=True):
            table = struct.pack('<128h', *numbers)
            offsets = [m.start() for m in re.finditer(re.escape(table), memory)]
            if not offsets:
                raise ValueError(f'Missing {face} table for {names}')
            faces.append({'face': face, 'sha256': sha(table), 'offsets': offsets})
        families.append({'aliases': re.findall(r'"([^"]+)"', names),
                         'units_per_em': units, 'faces': faces})

    return {'introduced_source_sha256': INTRODUCTION, 'released_source_sha256': RELEASE,
            'wasm_sha256': sha(wasm), 'families': families}


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('introduced', type=Path)
    parser.add_argument('released', type=Path)
    parser.add_argument('wrapper', type=Path)
    args = parser.parse_args()
    result = report(args.introduced.read_bytes(), args.released.read_bytes(),
                    args.wrapper.read_bytes())
    print(json.dumps(result, indent=2))


if __name__ == '__main__':
    main()
