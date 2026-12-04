#!/usr/bin/env python3
"""Project the reviewed D2-only Dagre library for a successor renderer build."""

import argparse
from pathlib import Path

from apply_d2_script_replacements import DAGRE, brotli, checked_file, record


EVIDENCE = Path(__file__).resolve().parents[1] / 'evidence/d2-script-correspondence'
PREDECESSOR = {'bytes': 283987, 'sha256': '39ed0c9b04c5d3d2e9b92ca65616336d1a722dd415f19f77359f47e9d65ccab2'}
CANDIDATE_SHA = '4508e073151b9626ef813a4d4c94fe009ee19567cb00c3259a493e01f632bb3e'
CANDIDATE_BROTLI_SHA = 'edd88807a636858e5cc8dcd4b6fb53e51170275713695bfa7667979ee28a3e72'

# Byte ranges of complete Browser Pack factories in the pinned predecessor.
# Internal consumers of Graphlib algorithms use only pre- and postorder.
QUEUE = (5241, 6261)
DIJKSTRA = (72230, 73664)  # Includes the all-pairs dispatcher.
ALGORITHM_EXPORTS = (74916, 75520)
PRIM = (76055, 76992)
PRIORITY_QUEUE = (78352, 82059)
DAGRE_ALGORITHMS = (
    b'38:[function(require,module,exports){'
    b'module.exports={preorder:require("./preorder"),postorder:require("./postorder")}'
    b'},{"./postorder":40,"./preorder":41}],'
)


def replace_dagre(source):
    original = checked_file(source, PREDECESSOR)
    edits = (
        (QUEUE, (EVIDENCE / 'dagre-queue.js').read_bytes().rstrip()),
        (DIJKSTRA, b''),
        (ALGORITHM_EXPORTS, DAGRE_ALGORITHMS),
        (PRIM, b''),
        (PRIORITY_QUEUE, b''),
    )
    result = original
    for (start, end), body in reversed(edits):
        result = result[:start] + body + result[end:]
    if record(result)['sha256'] != CANDIDATE_SHA:
        raise ValueError('D2 Dagre successor script differs')
    compressed = brotli(result)
    if record(compressed)['sha256'] != CANDIDATE_BROTLI_SHA:
        raise ValueError('D2 Dagre successor Brotli differs')
    return result, compressed


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('source', type=Path, help='Expanded reviewed D2 preferred source')
    parser.add_argument('output', type=Path, help='New directory to receive the two source overlays')
    args = parser.parse_args()
    js, compressed = replace_dagre(args.source / DAGRE)
    args.output.mkdir()
    (args.output / 'dagre.js').write_bytes(js)
    (args.output / 'dagre.js.br').write_bytes(compressed)


if __name__ == '__main__':
    main()
