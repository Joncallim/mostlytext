#!/usr/bin/env python3
"""Verify scoped generated Mermaid runtime evidence and retained notices."""

import argparse
import hashlib
import json
import sys
from collections import Counter
from pathlib import Path

EVIDENCE = Path(__file__).resolve().parent
RECEIPT_SHA = 'c2d8c6a48d2b30245134f232e5b29f234a0350fb994d6e3db484521c5c83b98a'
REVIEWED_REMEDIATED_SHA = '8dbbf63356248acf0a487a0c9fd54350b20752dd0217d4eeec7c5d3c255eba78'
RESOURCE = Path('MacDown2/Packages/MacDownKit/Sources/DiagramRendering/Resources/mermaid.min.js')


def sha(body):
    return hashlib.sha256(body).hexdigest()


def require(condition, message):
    if not condition:
        raise ValueError(message)


def verify_runtime(root, notices, record):
    shipped = (root / RESOURCE).read_bytes()
    shipped_sha = sha(shipped)
    if shipped_sha != record['current_sha256']:
        # Bind the reviewed successor to the same pinned publisher bundle.
        sys.path.insert(0, str(EVIDENCE.parents[1] / 'tools'))
        from patch_mermaid_remedies import BASE_SHA, mermaid_body, verify as verify_remedies

        require(record['historical_sha256'] == BASE_SHA,
                'Mermaid generated runtime publisher baseline changed')
        verify_remedies(root, shipped)
        shipped = mermaid_body(root, shipped)
        require(sha(shipped) == REVIEWED_REMEDIATED_SHA,
                'Mermaid generated runtime resource changed')
    outer = record['esbuild_outer']
    require(sha(shipped[outer['start']:outer['end']]) == outer['rawSha256'],
            'Mermaid outer esbuild runtime changed')
    for filename, digest in record['notice_hashes'].items():
        require(sha((notices / filename).read_bytes()) == digest, 'Mermaid generated notice changed: ' + filename)
    require(sha((EVIDENCE / 'pnpm-lock.yaml').read_bytes()) == record['jison_pnpm_lock_slice_sha256'],
            'Jison replay lock changed')


def replay_mappings(root, path, record):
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
    counters = {index: Counter() for index in sources}
    updates = Counter()
    first_map_column = None
    webpack = {item['path']: item for item in record['webpack_prebundle_screen']}
    for line, column, index, source_line, _ in mapped_positions(raw, original.decode()):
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


def verify(root, notices, replay_dir=None):
    receipt = (EVIDENCE / 'scope.json').read_bytes()
    require(sha(receipt) == RECEIPT_SHA, 'Mermaid generated review receipt changed')
    record = json.loads(receipt)
    verify_runtime(root, notices, record)
    if replay_dir:
        replay_mappings(root, replay_dir, record)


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
