#!/usr/bin/env python3
"""Verify the current label-index source overlay and all rebuilt Viz.js outputs."""

import argparse
import json
from pathlib import Path

import rebuild_viz_renderer as renderer

ROOT = renderer.ROOT
PACKET = Path('compliance/evidence/graphviz-label-remedy')
RESOURCE = Path('MacDown2/Packages/MacDownKit/Sources/GraphvizRendering/Resources/viz-global.js')
RECEIPT_SHA256 = '42cf4ee476d05a1620feace28b5aef8e76b41901311a94cd4e40c7a74a8dc4b6'


def verify(root=ROOT):
    record = renderer.backend.record
    require = renderer.backend.require
    folder = root / PACKET
    data = (folder / 'result.json').read_bytes()
    require(renderer.backend.sha(data) == RECEIPT_SHA256, 'Current Graphviz receipt changed')
    receipt = json.loads(data)
    manifest = folder / 'source-overlay/patch.json'
    require(record(manifest.read_bytes()) == receipt['overlay'], 'Graphviz overlay manifest changed')
    overlay = json.loads(manifest.read_bytes())
    for name, change in overlay['changes'].items():
        body = manifest.with_name(name).read_bytes()
        require(renderer.backend.sha(body) == change['replacement'], f'Graphviz overlay source changed: {name}')
    require(record((folder / 'renderer-result.json').read_bytes()) == receipt['measurements'],
            'Graphviz fixture receipt changed')
    require(record((folder / 'colour-origin-result.json').read_bytes()) == receipt['colour_origin'],
            'Graphviz colour-origin fixture receipt changed')
    require(record((root / RESOURCE).read_bytes()) == receipt['outputs']['viz-global.js'],
            'Current Graphviz resource changed')
    return receipt


def compare(prepared, built, root=ROOT):
    receipt = verify(root)
    require = renderer.backend.require
    inputs = json.loads((prepared / 'label-prepared.json').read_bytes())
    require(inputs['archive'] == receipt['source'] and inputs['inherited_context'] == receipt['inherited_context'],
            'Rebuilt Graphviz source or pinned context differs')
    source = prepared / 'wrapper-context/graphviz-16.0.0.tar.gz'
    require(renderer.backend.record(source.read_bytes()) == receipt['source'], 'Staged Graphviz source differs')
    result = renderer.compare_files(built, receipt['outputs'])
    require(result['all_outputs_equal'] and [result['measured_versions'][name] for name in ('node', 'npm')] == receipt['versions'],
            'Rebuilt Graphviz output or tool versions differ')
    return result


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--prepared', type=Path)
    parser.add_argument('--built', type=Path)
    args = parser.parse_args()
    if bool(args.prepared) != bool(args.built):
        parser.error('--prepared and --built must be supplied together')
    result = compare(args.prepared, args.built) if args.built else verify()
    print(json.dumps(result, indent=2, sort_keys=True))
