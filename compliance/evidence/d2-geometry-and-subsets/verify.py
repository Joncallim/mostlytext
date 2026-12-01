#!/usr/bin/env python3
"""Pin the rebuilt D2 renderer and check removal of the earlier solver."""
import argparse
import json
from pathlib import Path
import subprocess
import sys

HERE = Path(__file__).resolve().parent
tool_root = HERE.parents[1]
sys.path[0:0] = [str(tool_root / area) for area in ('tools', 'build')]
from audit_d2_go_runtime import digest, inspect_wasm

D2 = 'oss.terrastruct.com/d2/'
REMOVED = {D2 + 'lib/geo.' + name for name in ('cubicRoots', 'sortSpecial', 'bezierCoeffs', 'newBezierCurveImpl')}
INSTALLED = {D2 + 'lib/geo.ComputeIntersections', D2 + 'lib/svg.BezierCurveSegment'}


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('wasm', type=Path)
    parser.add_argument('native', type=Path)
    args = parser.parse_args()
    receipt = json.loads((HERE / 'runtime-receipt.json').read_text())
    wasm = args.wasm.read_bytes()
    native = args.native.read_bytes()
    if digest(wasm) != receipt['wasm_sha256'] or digest(native) != receipt['universal_archive_sha256']:
        raise ValueError('Unexpected browser or Quick Look D2 build')
    wasm_symbols = inspect_wasm(wasm, INSTALLED, REMOVED)['runtime_functions']
    native_symbols = {}
    for arch in ('arm64', 'x86_64'):
        lines = subprocess.check_output(['xcrun', 'nm', '-arch', arch, str(args.native)],
                                        text=True, stderr=subprocess.DEVNULL).splitlines()
        parsed = [line.split() for line in lines]
        defined = {columns[2][1:]: int(columns[0], 16)
                   for columns in parsed if len(columns) == 3 and columns[1].lower() == 't'}
        if set(defined) & REMOVED or not INSTALLED <= defined.keys():
            raise ValueError('Unexpected D2 geometry symbols in ' + arch)
        native_symbols[arch] = {symbol: defined[symbol] for symbol in sorted(INSTALLED)}
    print(json.dumps({'browser_defined_bodies': wasm_symbols, 'native_text_symbols': native_symbols},
                     indent=2, sort_keys=True))


if __name__ == '__main__':
    main()
