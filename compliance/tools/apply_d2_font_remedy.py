#!/usr/bin/env python3
"""Apply the exact D2 default-font replacements to a disposable source tree."""

import argparse
import hashlib
import io
import json
import struct
from pathlib import Path, PurePosixPath
import zipfile

from audit_d2_go_runtime import Reader

ROOT = Path(__file__).resolve().parents[2]
EVIDENCE = Path('compliance/evidence/d2-font-name-remedy')
FONT_ROOT = PurePosixPath('d2renderers/d2fonts')
FACES = {
    'SourceCodePro-Bold', 'SourceCodePro-Italic', 'SourceSansPro-Bold',
    'SourceSansPro-Italic', 'SourceSansPro-Regular',
}
FILES = {str(FONT_ROOT / 'ttf' / (face + '.ttf')) for face in FACES} | {
    str(FONT_ROOT / 'encoded' / (face + suffix))
    for face in FACES if face.startswith('SourceSansPro')
    for suffix in ('.txt', '.txt.br')
}


def sha(body):
    return hashlib.sha256(body).hexdigest()


def read_patch(evidence):
    manifest = json.loads((evidence / 'manifest.json').read_text())
    bundle = (evidence / 'font-files.zip').read_bytes()
    if manifest['schema'] != 1 or sha(bundle) != manifest['patch_sha256']:
        raise ValueError('D2 font patch digest or schema differs')
    entries = {row['path']: row for row in manifest['files']}
    if set(entries) != FILES or len(entries) != len(manifest['files']):
        raise ValueError('D2 font patch source scope differs')
    with zipfile.ZipFile(io.BytesIO(bundle)) as archive:
        if len(archive.infolist()) != len(FILES) or set(archive.namelist()) != FILES:
            raise ValueError('D2 font patch archive scope differs')
        replacements = {}
        for item in archive.infolist():
            if not 0 < item.file_size <= 1024 * 1024:
                raise ValueError('D2 font patch has an out-of-range file size')
            body = archive.read(item)
            if sha(body) != entries[item.filename]['after_sha256']:
                raise ValueError('D2 font replacement digest differs: ' + item.filename)
            replacements[item.filename] = body
    return manifest, replacements


def verify_originals(manifest, read_file):
    for row in manifest['files']:
        if sha(read_file(row['path'])) != row['before_sha256']:
            raise ValueError('D2 original font digest differs: ' + row['path'])



def wasm_memory(wasm):
    module = Reader(wasm)
    if module.take(8) != b"\0asm\x01\0\0\0":
        raise ValueError('Unexpected D2 WASM header')
    while module.pos < len(wasm):
        section = module.byte()
        payload = module.take(module.uint())
        if section != 11:
            continue
        segments = Reader(payload)
        parts = []
        for _ in range(segments.uint()):
            if segments.uint() != 0:
                raise ValueError('Unexpected D2 WASM data segment')
            address = segments.offset_expression()
            parts.append((address, segments.take(segments.uint())))
        segments.done()
        # Go 1.24 emits active segments in address order; Go 1.27 does not.
        memory = bytearray()
        for address, part in sorted(parts, key=lambda item: item[0]):
            if address < len(memory) or address + len(part) > 64 * 1024 * 1024:
                raise ValueError('Invalid D2 WASM data layout')
            memory.extend(b"\0" * (address - len(memory)))
            memory.extend(part)
        return memory
    raise ValueError('Missing D2 WASM data section')


def native_slices(native):
    if native[:8] != bytes.fromhex('cafebabe00000002'):
        raise ValueError('Unexpected D2 native archive header')
    slices = {}
    for index in range(2):
        cpu, _, offset, size, _ = struct.unpack_from('>IIIII', native, 8 + 20 * index)
        if not 48 <= offset < offset + size <= len(native):
            raise ValueError('Invalid D2 native archive slice')
        slices[cpu] = native[offset:offset + size]
    if set(slices) != {0x1000007, 0x100000c} or any(
            not part.startswith(b'!<arch>\n') for part in slices.values()):
        raise ValueError('Unexpected D2 native architectures')
    return slices.values()


def verify_builds(manifest, replacements, wasm, native, read_original=None):
    if sha(wasm) != manifest['wasm_sha256'] or sha(native) != manifest['native_sha256']:
        raise ValueError('D2 build does not match the font remedy receipt')
    verify_retained_fonts(replacements, wasm, native, read_original)


def verify_retained_fonts(replacements, wasm, native, read_original):
    memory = wasm_memory(wasm)
    slices = native_slices(native)
    for name, body in replacements.items():
        if not name.endswith('.txt') and memory.count(body) != 1:
            raise ValueError('Replacement font is absent or duplicated in browser memory: ' + name)
        if not name.endswith('.br') and any(part.count(body) != 1 for part in slices):
            raise ValueError('Replacement font is absent or duplicated in native archive: ' + name)
        if read_original is not None:
            old = read_original(name)
            if ((not name.endswith('.txt') and old in memory)
                    or (not name.endswith('.br') and any(old in part for part in slices))):
                raise ValueError('Old font bytes remain in a D2 build: ' + name)


def apply(evidence, source):
    manifest, replacements = read_patch(evidence)
    source = source.resolve(strict=True)
    for path in replacements:
        destination = source / path
        if destination.resolve(strict=True) != destination or not destination.is_file():
            raise ValueError('D2 font input is not an ordinary source member: ' + path)
    verify_originals(manifest, lambda name: (source / name).read_bytes())
    for path, body in replacements.items():
        (source / path).write_bytes(body)


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('source', type=Path)
    parser.add_argument('--evidence', type=Path, default=ROOT / EVIDENCE)
    args = parser.parse_args()
    apply(args.evidence, args.source)
