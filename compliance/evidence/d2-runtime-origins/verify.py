#!/usr/bin/env python3
"""Bind the scoped D2 attribution and unresolved code to the exact runtime."""
import argparse
import io
import json
from pathlib import Path
import subprocess
import sys
import tarfile

tool_root = Path(__file__).resolve().parents[2]
sys.path[0:0] = [str(tool_root / area) for area in ('tools', 'build')]
from audit_d2_go_runtime import digest, inspect_wasm

BASE = 'oss.terrastruct.com/d2/'
SOURCES = {
    'lib/font/subsetFont.go': 'lib/font.(*utf8FontFile).GenerateCutFont',
    'lib/font/font.go': 'lib/font.Sfnt2Woff',
    'lib/textmeasure/textmeasure.go': 'lib/textmeasure.(*Ruler).drawBuf',
    'lib/geo/bezier.go': 'lib/geo.ComputeIntersections',
    'lib/log/levelhandler.go': 'lib/log.(*LevelHandler).Enabled',
    'd2renderers/d2svg/code.go': 'd2renderers/d2svg.styleToSVG',
}
PREFIX = 'd2-581c91096b62d644fb5168313142c836b7e68e74/'


def source_records(archive_bytes, subset_notice):
    if digest(archive_bytes) != '91e4234ad509b7e673a19541feda2b66f88311b3c6dd9f8257a0d2e350922391':
        raise ValueError('Unexpected D2 source archive')
    with tarfile.open(fileobj=io.BytesIO(archive_bytes), mode='r:gz') as archive:
        bodies = {}
        for path in SOURCES:
            member = archive.getmember(PREFIX + path)
            if not member.isfile() or not 0 < member.size < 131072:
                raise ValueError(f'Unexpected D2 source member {path}')
            bodies[path] = archive.extractfile(member).read()
    lines = bodies['lib/font/subsetFont.go'].partition(b' */\n')[0].splitlines(keepends=True)
    if b''.join(lines[:1] + lines[3:]) + b' */\n' != subset_notice:
        raise ValueError('D2 font subset notice does not match the original header')
    return {path: {'sha256': digest(body), 'bytes': len(body), 'symbol': BASE + SOURCES[path]}
            for path, body in bodies.items()}


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    for field in ('source', 'wasm', 'native', 'notice'):
        parser.add_argument(field, type=Path)
    args = parser.parse_args()
    sources = source_records(args.source.read_bytes(), args.notice.read_bytes())
    symbols = {entry['symbol'] for entry in sources.values()}
    wasm = args.wasm.read_bytes()
    native = args.native.read_bytes()
    wasm_sha, native_sha = digest(wasm), digest(native)
    if wasm_sha != '7c6891572ba3b3d99e31bc5f46f567877fd0100a5a93bc8f16cfb702a7bdb29a':
        raise ValueError('Unexpected D2 browser WebAssembly')
    if native_sha != 'e393336bf80eeb52e50b3f91f8f82b356d57ef1cd13de6a083453dda3053c56d':
        raise ValueError('Unexpected D2 native archive')
    wasm_functions = inspect_wasm(wasm, symbols)['runtime_functions']
    native_functions = {}
    for arch in ('arm64', 'x86_64'):
        output = subprocess.run(['xcrun', 'nm', '-arch', arch, str(args.native)],
                                check=True, capture_output=True, text=True).stdout
        found = {}
        for line in output.splitlines():
            columns = line.split()
            if len(columns) == 3 and columns[1].lower() == 't' and columns[2][1:] in symbols:
                symbol = columns[2][1:]
                if symbol in found:
                    raise ValueError(f'Duplicate {arch} text symbol {symbol}')
                found[symbol] = int(columns[0], 16)
        if set(found) != symbols:
            raise ValueError(f'{arch} missing defined text symbols: {symbols - set(found)}')
        native_functions[arch] = found
    print(json.dumps({'source': sources, 'wasm_sha256': wasm_sha, 'native_sha256': native_sha,
                      'wasm_functions': wasm_functions, 'native_functions': native_functions},
                     indent=2, sort_keys=True))


if __name__ == '__main__':
    main()
