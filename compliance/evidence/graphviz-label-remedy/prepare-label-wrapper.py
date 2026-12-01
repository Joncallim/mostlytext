#!/usr/bin/env python3
"""Prepare the label remedy in a copy of a verified Viz.js context."""
import argparse
import importlib.util
import json
from pathlib import Path
import shutil
import sys

parser = argparse.ArgumentParser(description=__doc__)
for field in ('root','baseline','overlay_tool','overlay','output'):
    parser.add_argument(field,type=Path)
args=parser.parse_args()
sys.path.insert(0,str(args.root/'compliance/tools'))
import rebuild_viz_renderer as renderer
spec=importlib.util.spec_from_file_location('label_overlay', args.overlay_tool)
label_overlay=importlib.util.module_from_spec(spec)
spec.loader.exec_module(label_overlay)
baseline=renderer.descriptor(args.baseline,args.root)
receipt=json.loads((args.baseline/'wrapper-prepared.json').read_text())
if baseline != receipt:
    raise ValueError('Historical renderer preparation changed')
context=args.output/'wrapper-context'
args.output.mkdir()
shutil.copytree(args.baseline/'wrapper-context',context)
original=args.baseline/'wrapper-context/graphviz-16.0.0.tar.gz'
rebuilt=args.output/'graphviz-label-source.tar.gz'
label_overlay.apply(original,args.overlay,rebuilt)
shutil.copyfile(rebuilt,context/'graphviz-16.0.0.tar.gz')
snapshot={
    'archive':renderer.backend.record(rebuilt.read_bytes()),
    'overlay':json.loads((args.overlay/'patch.json').read_text()),
    'inherited_context':baseline['context'],
    'historical_outputs':baseline['expected_outputs'],
    'historical_dependencies':baseline['dependencies'],
}
(args.output/'label-prepared.json').write_text(json.dumps(snapshot,indent=2,sort_keys=True)+'\n')
