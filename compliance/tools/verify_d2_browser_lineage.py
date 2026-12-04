#!/usr/bin/env python3
"""Reproduce the shipped D2 browser script from its publisher and preferred inputs."""

import argparse
from contextlib import contextmanager
import hashlib
import io
import json
from pathlib import Path
import re
import subprocess
import tarfile
from tempfile import TemporaryDirectory

from replace_d2_wasm_payload import PUBLISHER_BROWSER_SHA


ROOT = Path(__file__).resolve().parents[2]
EVIDENCE = ROOT / 'compliance/evidence'
BROWSER = (ROOT / 'MacDown2/Packages/MacDownKit/Sources/D2Rendering'
           / 'Resources/d2-browser.js')
WASM_LITERAL = re.compile(rb'(?<=fw=")[A-Za-z0-9+/=]+(?=";function Bf\(\))')
NPM_SHA = 'b84f8fe9b8d4e32223a436a54aa47867179856612174e803c04a725c93834191'
R7_OFFER_SHA = '4e3a5721fdef725918e2e3661b3281b67bc1848dad633ef768680c1d8fe91c97'
FONT_PREDECESSOR_SHA = 'ef6d450712e4356ccdd5e9e3a732c4b9a761ac69ab7a71407012ad36dcf49fd0'
EXPORT = b'export{lw as D2}'
GLOBAL_EXPORT = b'window.D2=lw;'


def sha(data):
    return hashlib.sha256(data).hexdigest()


def read_members(archive, names):
    files = {}
    for member in archive:
        if member.name not in names:
            continue
        if not member.isfile() or member.name in files:
            raise ValueError(f'Expected exactly one regular {member.name}')
        files[member.name] = archive.extractfile(member).read()
    if files.keys() != names:
        raise ValueError(f'Missing archive members: {sorted(names - files.keys())}')
    return files


@contextmanager
def checked_archive(path, expected):
    with path.open('rb') as body:
        if hashlib.file_digest(body, 'sha256').hexdigest() != expected:
            raise ValueError(f'Unexpected archive digest: {path.name}')
        body.seek(0)
        with tarfile.open(fileobj=body, mode='r:gz') as archive:
            yield archive


def without_wasm(browser):
    result, count = WASM_LITERAL.subn(b'', browser)
    if count != 1:
        raise ValueError('Expected exactly one compressed WebAssembly literal')
    return result


def compare_font_predecessor(publisher, predecessor):
    if publisher.count(EXPORT) != 1:
        raise ValueError('Expected exactly one publisher export')
    patched = publisher.replace(EXPORT, GLOBAL_EXPORT)
    if sha(patched) != PUBLISHER_BROWSER_SHA:
        raise ValueError('Publisher export patch differs from the reviewed script')
    normalized = without_wasm(patched)
    if normalized != without_wasm(predecessor):
        raise ValueError('Font predecessor differs outside the WebAssembly literal')
    if sha(predecessor) != FONT_PREDECESSOR_SHA:
        raise ValueError('Font predecessor WebAssembly is not the reviewed build')
    return normalized


def verify(publisher_path, predecessor_path, offer_path, browser_path):
    publisher_name = 'package/dist/browser/index.js'
    with checked_archive(publisher_path, NPM_SHA) as archive:
        publisher = read_members(archive, {publisher_name})[publisher_name]
    predecessor = predecessor_path.read_bytes()
    normalized = compare_font_predecessor(publisher, predecessor)

    replay = json.loads((EVIDENCE / 'd2-elk-replacement/browser-repack.json').read_bytes())
    source_name = 'preferred-source/mostlytext-d2-source.tar.gz'
    with checked_archive(offer_path, R7_OFFER_SHA) as archive:
        preferred = read_members(archive, {source_name})[source_name]
    runtime_path = 'd2-source/d2layouts/d2elklayout'
    with tarfile.open(fileobj=io.BytesIO(preferred), mode='r:gz') as archive:
        source = read_members(archive, {f'{runtime_path}/elk.js', f'{runtime_path}/setup.js'})
    with TemporaryDirectory(prefix='mostlytext-d2-browser-') as work:
        work = Path(work)
        elk = work / 'elk.js'
        setup = work / 'setup.js'
        for name, target in (('elk', elk), ('setup', setup)):
            data = source[f'{runtime_path}/{name}.js']
            if sha(data) != replay['elements'][name + 'JsCompressed']['replacementSourceSha256']:
                raise ValueError(f'Preferred {name}.js differs from the reviewed source')
            target.write_bytes(data)

        split = work / 'split.js'
        split_wasm = work / 'historical.wasm'
        subprocess.run(['node', EVIDENCE / 'd2-runtime-resource/repack_d2_browser.mjs',
                        predecessor_path, split, split_wasm], check=True, stdout=subprocess.DEVNULL)
        rebuilt = work / 'active.js'
        process = subprocess.run(['node', EVIDENCE / 'd2-elk-replacement/repack-browser.cjs',
                                  split, elk, setup, rebuilt], check=True, stdout=subprocess.PIPE)
        receipt = json.loads(process.stdout)
        if receipt != replay:
            raise ValueError('The controlled browser repack differs from its recorded inputs')
        product = browser_path.read_bytes()
        if rebuilt.read_bytes() != product:
            raise ValueError('The rebuilt browser differs from the shipping resource')

    return {
        'publisher_archive_sha256': NPM_SHA,
        'publisher_browser_sha256': sha(publisher),
        'font_predecessor_sha256': FONT_PREDECESSOR_SHA,
        'export_patched_without_wasm_sha256': sha(normalized),
        'export_patched_without_wasm_bytes': len(normalized),
        'public_source_archive_sha256': R7_OFFER_SHA,
        'preferred_source_archive_sha256': sha(preferred),
        'browser_repack': receipt,
    }


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('publisher', type=Path, help='Original D2 npm archive')
    parser.add_argument('predecessor', type=Path, help='Reviewed pre-split browser JavaScript')
    parser.add_argument('offer', type=Path, help='Public revision 7 D2 source archive')
    parser.add_argument('--browser', type=Path, default=BROWSER)
    args = parser.parse_args()
    print(json.dumps(verify(args.publisher, args.predecessor, args.offer, args.browser), indent=2))


if __name__ == '__main__':
    main()
