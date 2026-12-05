#!/usr/bin/env python3
"""Verify scoped generated Mermaid runtime evidence and retained notices."""

import argparse
import hashlib
import json
import sys
from collections import Counter
from pathlib import Path

EVIDENCE = Path(__file__).resolve().parent
GRAPHLIB_RECEIPT_SHA = '6309b95d93884fec3f98325c47dec6d9c97ec9659ac0133168ed4bf6b94dc65e'
RECEIPT_SHA = 'c2d8c6a48d2b30245134f232e5b29f234a0350fb994d6e3db484521c5c83b98a'
REVIEWED_RUNTIME_SHA256 = '96b4e6037d2d425ac687b98f668d91502bb4a664497919016e4cd2531b8d95f6'
RESOURCE = Path('MacDown2/Packages/MacDownKit/Sources/DiagramRendering/Resources/mermaid.min.js')


def sha(body):
    return hashlib.sha256(body).hexdigest()


def require(condition, message):
    if not condition:
        raise ValueError(message)


def verify_runtime(root, notices, record, graphlib_record):
    shipped = (root / RESOURCE).read_bytes()
    shipped_sha = sha(shipped)
    splices = []
    if shipped_sha != record['current_sha256']:
        # Bind the reviewed successor to the same pinned publisher bundle.
        sys.path.insert(0, str(EVIDENCE.parents[1] / 'tools'))
        from patch_mermaid_remedies import BASE_SHA, read_manifest, recipe, verify as verify_remedies

        require(record['historical_sha256'] == BASE_SHA,
                'Mermaid generated runtime publisher baseline changed')
        verify_remedies(root, shipped)
        for row in read_manifest(root)['splices']:
            start, end = row['start'], row['end']
            splices.append((start, end, len(recipe(root, row['recipe'])) - (end - start)))
        inventory = json.loads((root / 'compliance/inventory.json').read_bytes())
        owners = [component for component in inventory['components'] if component['id'] == 'mermaid']
        require(len(owners) == 1, 'Mermaid generated runtime requires one inventory owner')
        expected = {'name': RESOURCE.name, 'path': RESOURCE.as_posix(), 'sha256': shipped_sha}
        resources = [item for item in owners[0]['runtime_resources'] if item['path'] == expected['path']]
        require(len(resources) == 1 and all(resources[0].get(key) == value for key, value in expected.items()),
                'Mermaid generated runtime differs from its inventory binding')
        require(shipped_sha == REVIEWED_RUNTIME_SHA256,
                'Mermaid generated runtime successor hash is not reviewed')
    for row in graphlib_record['rows']:
        initializer = row['initializer'].encode()
        start = row['byte_start']
        if splices:
            require(all(end <= start or begin >= start + len(initializer) for begin, end, _ in splices),
                    'Mermaid remedy overlaps a reviewed Graphlib initializer')
            offset = start + sum(delta for _, end, delta in splices if end <= start)
            preserved = shipped[offset:offset + len(initializer)] == initializer
        else:
            preserved = shipped.count(initializer) == 1
        require(preserved, 'Mermaid Graphlib initializer changed: ' + row['source'])
    outer = record['esbuild_outer']
    require(sha(shipped[outer['start']:outer['end']]) == outer['rawSha256'],
            'Mermaid outer esbuild runtime changed')
    for filename, digest in record['notice_hashes'].items():
        require(sha((notices / filename).read_bytes()) == digest, 'Mermaid generated notice changed: ' + filename)
    require(sha((EVIDENCE / 'pnpm-lock.yaml').read_bytes()) == record['jison_pnpm_lock_slice_sha256'],
            'Jison replay lock changed')


def replay_mappings(root, path, record, graphlib):
    sys.path.insert(0, str(root / 'compliance/tools'))
    from source_map_evidence import mapped_positions

    original = (path / 'mermaid.min.js').read_bytes()
    source_map = (path / 'mermaid.min.js.map').read_bytes()
    require(sha(original) == record['historical_sha256'], 'Original Mermaid npm artifact changed')
    require(sha(source_map) == record['historical_map_sha256'], 'Original Mermaid npm map changed')
    raw = json.loads(source_map)
    rows = record['jison_grammar_reproduction']
    sources = {index: rows[name] for index, name in enumerate(raw['sources']) if name in rows}
    require(len(sources) == 18, 'Jison map source count changed')
    for index, row in sources.items():
        require(sha(raw['sourcesContent'][index].encode()) == row['generated_sha256'],
                'Jison mapped grammar output changed')
    graphlib_sources = {row['source']: row for row in graphlib}
    initializers = {index: graphlib_sources[name] for index, name in enumerate(raw['sources'])
                    if name in graphlib_sources}
    require(len(initializers) == len(graphlib), 'Graphlib map source count changed')
    positions = {index: [] for index in initializers}
    successor = {}
    previous_index = None
    counters = {index: Counter() for index in sources}
    updates = Counter()
    first_map_column = None
    webpack = {item['path']: item for item in record['webpack_prebundle_screen']}
    original_text = original.decode()
    for line, column, index, source_line, source_column in mapped_positions(raw, original_text):
        if previous_index in initializers:
            successor[previous_index] = (line, column, index)
        previous_index = index
        if index in initializers:
            positions[index].append([line, column, source_line, source_column])
        if first_map_column is None:
            require(line == 0, 'Mermaid first generated mapping moved')
            first_map_column = column
        if index in sources:
            for kind, (start, end) in sources[index]['runtime_ranges'].items():
                if start <= source_line < end:
                    counters[index][kind] += 1
        if index is not None and (name := raw['sources'][index]) in webpack:
            start, end = webpack[name]['ranges']
            if start <= source_line < end:
                updates[name] += 1
    require(first_map_column == record['esbuild_outer']['end'], 'Mermaid first mapping moved')
    for index, count in counters.items():
        require(count == sources[index]['runtime_counts'], 'Jison runtime mapping count changed')
    for name, count in updates.items():
        require(count == webpack[name]['counts']['webpack'], 'Webpack prebundle mapping count changed')
    require(updates.keys() == webpack.keys(), 'Webpack prebundle mapping group changed')

    lines = original_text.split('\n')
    for index, row in initializers.items():
        require(sha(raw['sourcesContent'][index].encode()) == row['source_sha256'],
                'Original Graphlib source changed')
        require(positions[index] == row['positions'], 'Graphlib initializer mapping changed')
        line, start, _, _ = row['positions'][0]
        initializer = row['initializer'].encode('utf-16-le')
        end = start + len(initializer) // 2
        require(lines[line].encode('utf-16-le')[start * 2:end * 2] == initializer,
                'Original Graphlib initializer span changed')
        require(all(l == line and start <= c < end for l, c, _, _ in positions[index]),
                'Graphlib source maps outside the generated initializer')
        next_line, next_column, next_index = successor[index]
        require((next_line, next_column) == (line, end) and next_index != index,
                'Unaccounted generated code after the Graphlib initializer')
        prefix = '\n'.join(lines[:line]) + ('\n' if line else '')
        line_prefix = lines[line].encode('utf-16-le')[:start * 2].decode('utf-16-le')
        require(len(prefix.encode()) + len(line_prefix.encode()) == row['byte_start'],
                'Original Graphlib initializer byte address changed')


def verify(root, notices, replay_dir=None):
    receipt = (EVIDENCE / 'scope.json').read_bytes()
    require(sha(receipt) == RECEIPT_SHA, 'Mermaid generated review receipt changed')
    graphlib_receipt = (EVIDENCE / 'graphlib-initializers.json').read_bytes()
    require(sha(graphlib_receipt) == GRAPHLIB_RECEIPT_SHA, 'Mermaid Graphlib initializer receipt changed')
    graphlib_record = json.loads(graphlib_receipt)
    graphlib = graphlib_record['rows']
    notice = notices / 'mermaid-package-dagre-d3-es-7.0.14--1.txt'
    require(sha(notice.read_bytes()) == graphlib_record['notice_sha256'], 'Dagre Graphlib notice changed')
    record = json.loads(receipt)
    verify_runtime(root, notices, record, graphlib_record)
    if replay_dir:
        replay_mappings(root, replay_dir, record, graphlib)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--root', type=Path, default=EVIDENCE.parents[2])
    parser.add_argument('--notices', type=Path)
    parser.add_argument('--replay-maps', type=Path)
    args = parser.parse_args()
    verify(args.root, args.notices or args.root / 'compliance/licenses', args.replay_maps)
    print('Mermaid generated runtime, mapped receipt and notices verified')


if __name__ == '__main__':
    main()
