#!/usr/bin/env python3
"""Write go-source.json: how the revision 10 Go 1.27.5 source projection is made.

usage: make-go-source-receipt.py GO_TAG_CHECKOUT TOOLCHAIN_ROOT TOOLCHAIN_ZIP OUTPUT

It carries the revision 9 edits and omissions forward to Go 1.27.5 by content:
the same prose segments, the same CRC32 fallback rule, every revision 9 omission
still present, the new race objects and the new opaque ELF test fixtures.
"""

import hashlib
import io
import json
import re
import subprocess
import sys
import tarfile
from pathlib import Path

ROOT = Path(__file__).resolve().parents[3]
sys.path.insert(0, str(ROOT / 'compliance/tools'))
import prepare_d2_browser_offer as offer  # noqa: E402

R9 = ROOT / 'compliance/evidence/d2-script-correspondence'
MAGIC = {b'\x7fELF': 'ELF', b'!<arch>\n': 'ar', b'\xcf\xfa\xed\xfe': 'Mach-O', b'MZ': 'PE'}
# New in Go 1.27 and of the same kind as revision 9's 58 testdata omissions.
NEW_TEST_BINARIES = (
    'go/src/debug/dwarf/testdata/issue57046-clang.elf5',
    'go/src/debug/elf/testdata/gcc-riscv64-linux-exec',
    'go/src/debug/elf/testdata/go-relocation-test-gcc133-ppc.obj',
)


def sha(data):
    return hashlib.sha256(data).hexdigest()


def find_segment(body, length, digest):
    """The one offset, at the start of a line, where the revision 9 segment's bytes recur."""
    starts = [i for i in range(len(body) - length + 1)
              if (i == 0 or body[i - 1] == 10) and sha(body[i:i + length]) == digest]
    if len(starts) != 1:
        raise ValueError('revision 9 segment not found exactly once')
    return starts[0]


def toolchain_comparison(tag, toolchain, zip_path):
    """Every source file in the toolchain the build used is the tag's file, byte for byte."""
    identical, only = 0, []
    for path in sorted(p for p in toolchain.rglob('*') if p.is_file()):
        rel = path.relative_to(toolchain).as_posix()
        if rel.startswith(('bin/', 'pkg/')):
            continue
        original = tag / rel
        if original.is_file():
            if original.read_bytes() != path.read_bytes():
                raise ValueError(f'toolchain file differs from the tag: {rel}')
            identical += 1
        else:
            only.append(rel)
    renamed = [p for p in only if p.endswith('/_go.mod') and (tag / (p[:-7] + 'go.mod')).is_file()]
    generated = sorted(set(only) - set(renamed))
    if any(not re.search(r'/z[a-z]+\.go$', p) for p in generated):
        raise ValueError(f'unexpected toolchain-only files: {generated}')
    zip_bytes = Path(zip_path).read_bytes()
    return {
        'module': 'golang.org/toolchain@v0.0.1-go1.27.5.linux-amd64',
        'url': 'https://proxy.golang.org/golang.org/toolchain/@v/v0.0.1-go1.27.5.linux-amd64.zip',
        'zip_sha256': sha(zip_bytes),
        'h1': 'h1:sPYjVmg/vHAi/rEghTfQ5CSKqd8QbAv6L5gH4KGPkms=',
        'source_files_identical_to_tag': identical,
        'go_mod_files_renamed_to__go.mod': len(renamed),
        'generated_by_make_bash': generated,
        'note': 'The toolchain ZIP leaves out the test/ tree and some testdata; it adds no source of its own.',
    }


def main(tag, toolchain, zip_path, output):
    tag, toolchain = Path(tag), Path(toolchain)
    files = offer.go_tree_files(tag)
    replacements = []
    scavenge = json.loads((R9 / 'go-runtime-source-replay.json').read_bytes())['replaced_comment']
    body = files['go/src/runtime/mgcscavenge.go'][1]
    start = find_segment(body, scavenge['old_bytes'], scavenge['old_sha256'])
    replacements.append({'path': 'go/src/runtime/mgcscavenge.go', 'method': 'revision 9 mgcscavenge prose replacement',
                         'upstream_sha256': sha(body),
                         'segment': {'byte_offset': start, 'old_bytes': scavenge['old_bytes'],
                                     'old_sha256': scavenge['old_sha256']}})
    sizeclass = json.loads((R9 / 'go-sizeclass-origin.json').read_bytes())['preferred_source_comment']
    length = sizeclass['end'] - sizeclass['start']
    body = files['go/src/runtime/_mkmalloc/mksizeclasses.go'][1]
    start = find_segment(body, length, sizeclass['original_sha256'])
    replacements.append({'path': 'go/src/runtime/_mkmalloc/mksizeclasses.go',
                         'method': 'revision 9 size-class generator paraphrase',
                         'note': 'Moved from src/runtime/mksizeclasses.go in Go 1.25; the quoted excerpt is unchanged.',
                         'upstream_sha256': sha(body),
                         'segment': {'start': start, 'end': start + length,
                                     'original_sha256': sizeclass['original_sha256']}})
    for name in ('crc32_amd64.go', 'crc32_amd64.s'):
        path = 'go/src/hash/crc32/' + name
        replacements.append({'path': path, 'method': 'revision 9 amd64 IEEE CRC32 fallback',
                             'note': 'Go 1.27 adds an AVX-512 path to the same IEEE routine; it goes with it.',
                             'upstream_sha256': sha(files[path][1])})
    replacements.append({'path': 'go/src/compress/flate/token.go', 'method': 'go-flate-log2.patch',
                         'upstream_sha256': sha(files['go/src/compress/flate/token.go'][1])})
    omitted = {}
    for name, reason in (('go-unused-race-objects.json', 'race detector object'),
                         ('go-unused-platform-binaries.json', 'platform binary or kernel excerpt'),
                         ('go-unused-test-binaries.json', 'opaque testdata executable or object')):
        for path in json.loads((R9 / name).read_bytes())['omitted_files']:
            body = files[path][1]
            omitted[path] = {'size': len(body), 'sha256': sha(body), 'reason': reason, 'in_revision_9': True}
    for path, (_, body) in files.items():
        if path.startswith('go/src/runtime/race/') and path.endswith('.syso') and path not in omitted:
            omitted[path] = {'size': len(body), 'sha256': sha(body), 'reason': 'race detector object',
                             'in_revision_9': False}
    for path in NEW_TEST_BINARIES:
        body = files[path][1]
        kind = next(v for k, v in MAGIC.items() if body.startswith(k))
        omitted[path] = {'size': len(body), 'sha256': sha(body), 'reason': 'opaque testdata executable or object',
                         'format': kind, 'in_revision_9': False}
    receipt = {
        'schema': 1,
        'upstream': {'repository': 'https://github.com/golang/go', 'tag': 'go1.27.5',
                     'commit': offer.GO_COMMIT, 'tree': offer.GO_TREE, 'files': len(files)},
        'build_toolchain': toolchain_comparison(tag, toolchain, zip_path),
        'replacements': replacements,
        'omitted_files': dict(sorted(omitted.items())),
        'target_wasm_sha256': 'bdcdf8ceb9026ca0530fcc958848723e001710f42fbbce846bd4716c8a01974e',
        'target_wasm_bytes': 23318462,
    }
    for record in replacements:
        record['replacement_sha256'] = None
    results = projected_results(tag, receipt)
    for record in replacements:
        record['replacement_sha256'] = results[record['path']]
    data, count = offer.go_projection(tag, ROOT, receipt, check=False)
    receipt['projection_sha256'] = sha(data)
    receipt['projection_files'] = count
    Path(output).write_text(json.dumps(receipt, indent=2) + '\n')


def projected_results(tag, receipt):
    """Run the projection with the result check disabled and read the replaced members back."""
    original = offer.require
    offer.require = lambda condition, message: None if message.startswith('Go replacement result differs') \
        else original(condition, message)
    try:
        data, _ = offer.go_projection(tag, ROOT, receipt, check=False)
    finally:
        offer.require = original
    with tarfile.open(fileobj=io.BytesIO(data), mode='r:gz') as archive:
        return {r['path']: sha(archive.extractfile(r['path']).read()) for r in receipt['replacements']}


if __name__ == '__main__':
    if len(sys.argv) != 5:
        raise SystemExit(__doc__)
    main(*sys.argv[1:])
