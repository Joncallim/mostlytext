#!/usr/bin/env python3
"""Verify the exact default font inputs retained in the two D2 renderer builds."""

import argparse
import hashlib
import json
from pathlib import Path
import struct
import tarfile

ROOT = Path(__file__).resolve().parents[3]
D2 = 'd2-581c91096b62d644fb5168313142c836b7e68e74/d2renderers/d2fonts/'
PACKAGE = Path('MacDown2/Packages/MacDownKit')
WASM = PACKAGE / 'Sources/D2Rendering/Resources/d2.wasm'
NATIVE = PACKAGE / 'Binaries/D2NativeQuickLook.xcframework/macos-arm64_x86_64/libd2.a'


def sha(data):
    return hashlib.sha256(data).hexdigest()


def tables(ttf):
    return {tag.decode(): ttf[offset:offset + length]
            for tag, _, offset, length in (struct.unpack_from('>4sIII', ttf, 12 + 16 * i)
                                            for i in range(struct.unpack_from('>H', ttf, 4)[0]))}


def names(ttf):
    table = tables(ttf)['name']
    _, count, pool = struct.unpack_from('>HHH', table)
    result = {}
    selected = {0: 'copyright', 1: 'family', 2: 'style', 5: 'version', 13: 'licence', 14: 'licence_url'}
    for i in range(count):
        platform, _, language, key, length, offset = struct.unpack_from('>HHHHHH', table, 6 + 12 * i)
        if platform == 3 and language == 0x409 and key in selected:
            result[selected[key]] = table[pool + offset:pool + offset + length].decode('utf-16-be')
    return result


def verify(root, source_archive, report):
    wasm = (root / WASM).read_bytes()
    native = (root / NATIVE).read_bytes()
    if (sha(wasm) != report['wasm_sha256'] or sha(native) != report['native_sha256']
            or native[:8] != b'\xca\xfe\xba\xbe\0\0\0\2'):
        raise ValueError('D2 renderer identities differ from the font receipt')
    slices = {}
    for i in range(2):
        cpu, _, offset, size, _ = struct.unpack_from('>IIIII', native, 8 + i * 20)
        slices[{0x01000007: 'x86_64', 0x0100000C: 'arm64'}[cpu]] = native[offset:offset + size]
    if set(slices) != {'x86_64', 'arm64'} or any(not body.startswith(b'!<arch>\n') for body in slices.values()):
        raise ValueError('D2 native slice layout differs')
    with tarfile.open(source_archive, 'r:gz') as source:
        expected = {row['name'] for row in report['faces']}
        found = {row.name.removeprefix(D2 + 'ttf/') for row in source.getmembers()
                 if row.isfile() and row.name.startswith(D2 + 'ttf/') and row.name.endswith('.ttf')}
        if expected != found or len(expected) != 10:
            raise ValueError('D2 default font set differs')
        for row in report['faces']:
            name = row['name'].removesuffix('.ttf')
            ttf = source.extractfile(f'{D2}ttf/{name}.ttf').read()
            plain = source.extractfile(f'{D2}encoded/{name}.txt').read()
            compressed = source.extractfile(f'{D2}encoded/{name}.txt.br').read()
            if (sha(ttf) != row['ttf_sha256'] or names(ttf) != row['names']
                    or sha(plain) != row['encoded_sha256'] or sha(compressed) != row['brotli_sha256']
                    or wasm.count(compressed) != 1
                    or any(part.count(ttf) != 1 or part.count(plain) != 1 for part in slices.values())):
                raise ValueError(f'D2 font provenance or installation differs: {name}')


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('archive', type=Path)
    args = parser.parse_args()
    evidence = ROOT / 'compliance/evidence/d2-default-fonts/fonts.json'
    verify(ROOT, args.archive, json.loads(evidence.read_text()))
    print('All 10 D2 default fonts match the browser and both native build slices')
