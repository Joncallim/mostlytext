#!/usr/bin/env python3
"""Bind compared Webpack bootstrap ranges to retained Mermaid map positions."""

import argparse
import hashlib
import json
from collections import Counter
from pathlib import Path
import sys


def sha(data):
    return hashlib.sha256(data).hexdigest()


def offsets(lines, encoding, unit_size):
    position = 0
    result = []
    for line in lines:
        result.append(position)
        position += len(line.encode(encoding)) // unit_size + 1
    return result


def contains(ranges, position):
    return any(start <= position < end for start, end in ranges)


def bind(root, capture, projection):
    sys.path.insert(0, str(root / 'compliance/tools'))
    import patch_mermaid_remedies as patch
    from source_map_evidence import mapped_positions

    original_bytes = (capture / 'mermaid.min.js').read_bytes()
    outer_map = (capture / 'mermaid.min.js.map').read_bytes()
    shipped = (root / patch.RESOURCE).read_bytes()
    if sha(outer_map) != '43cd977e8e0f351d6c47d31302c564f1c21fdc1e0be0d9e46370ee5e23cea004':
        raise ValueError('Unknown original Mermaid map')
    if patch.apply(root, original_bytes) != shipped:
        raise ValueError('Shipped Mermaid does not match pinned splices')
    original = original_bytes.decode()
    projection = json.loads(projection.read_bytes())
    raw = json.loads(outer_map)
    rows = {raw['sources'].index(row['sourcePath']): row for row in projection['results']}
    source_offsets = {}
    for index, row in rows.items():
        source = raw['sourcesContent'][index]
        if sha(source.encode()) != row['sourceSha256']:
            raise ValueError('Compared Webpack source changed: ' + row['id'])
        source_offsets[index] = offsets(source.split('\n'), 'utf-16-le', 2)
    generated = original.split('\n')
    generated_offsets = offsets(generated, 'utf-8', 1)
    encoded_lines = {}
    counts = {index:Counter() for index in rows}
    reviewed_splices = [(entry['start'], entry['end']) for entry in patch.read_manifest(root)['splices']]
    for gen_line, gen_col, index, source_line, source_column in mapped_positions(raw, original):
        if index not in rows:
            continue
        row = rows[index]
        source_position = source_offsets[index][source_line] + source_column
        table_start, table_end = row['tableRange']
        if contains(row['authoredBodyRanges'], source_position):
            counts[index]['authoredModuleBody'] += 1
            continue
        if not table_start <= source_position < table_end:
            classification = 'bootstrapAndUMD'
        elif contains(row['externalRanges'], source_position):
            classification = 'externalBridge'
        elif contains(row['wrapperRanges'], source_position):
            classification = 'moduleFactoryWrapper'
        else:
            classification = 'moduleTableStructure'
        if gen_line not in encoded_lines:
            encoded_lines[gen_line] = generated[gen_line].encode('utf-16-le')
        line = encoded_lines[gen_line]
        gen_byte = generated_offsets[gen_line] + len(line[:2*gen_col].decode('utf-16-le').encode())
        if contains(reviewed_splices, gen_byte):
            raise ValueError('Webpack generated position intersects a Mermaid splice')
        counts[index][classification] += 1
    return {
        'baseline_sha256':sha(original_bytes),
        'map_sha256':sha(outer_map),
        'shipped_sha256':sha(shipped),
        'row_counts':{row['id']:dict(counts[index]) for index,row in rows.items()},
        'generated_counts':dict(sum(counts.values(), Counter())),
    }


def main():
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument('root', type=Path)
    ap.add_argument('capture', type=Path)
    ap.add_argument('bootstrap_manifest', type=Path)
    args = ap.parse_args()
    print(json.dumps(bind(args.root, args.capture, args.bootstrap_manifest), indent=2))


if __name__ == '__main__':
    main()
