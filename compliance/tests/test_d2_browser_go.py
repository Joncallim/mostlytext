"""Keep the Go 1.27.5 browser rebuild evidence bound to the shipped d2.wasm."""
import hashlib
import json
from pathlib import Path
import shutil
import struct
import sys
import tempfile
import unittest

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT / 'compliance/tools'))
sys.path.insert(0, str(ROOT / 'compliance/tests'))
import audit_d2_go_runtime as audit
import osv_watch
import prepare_d2_browser_go_notices as notices
from test_d2_go_runtime import section, uint

EVIDENCE = ROOT / 'compliance/evidence/d2-browser-go-1.27'
LODASH_EVIDENCE = ROOT / 'compliance/evidence/d2-dagre-lodash-4.18.1'
ORIGINS_EVIDENCE = ROOT / 'compliance/evidence/d2-browser-go-1.27-origins'
WASM = ROOT / 'MacDown2/Packages/MacDownKit/Sources/D2Rendering/Resources/d2.wasm'


def sha(body):
    return hashlib.sha256(body).hexdigest()


def go127_fixture(*, reverse_segments=True):
    """A minimal module laid out the way Go 1.27 emits it: plain-index PCs and unsorted data segments."""
    memory = bytearray(400)
    version = b'go1.27.5'
    memory[8:8 + len(version)] = version
    memory[32:40] = b'\xf1\xff\xff\xff\0\0\x01\x08'
    struct.pack_into('<8Q', memory, 40, 3, 1, 0, 96, 0, 0, 0, 224)
    name_offset = 0
    for index, symbol in enumerate(audit.SYMBOLS):
        entry = index + 1
        struct.pack_into('<II', memory, 256 + index * 8, entry, 24 + index * 8)
        struct.pack_into('<Ii', memory, 280 + index * 8, entry, name_offset)
        name = symbol.encode() + b'\0'
        memory[128 + name_offset:128 + name_offset + len(name)] = name
        name_offset += len(name)
    parts = [section(2, b'\0'), section(3, b'\3\0\0\0')]
    parts.append(section(9, b'\1\0\x41\1\x0b\3\2\0\1'))
    body = b'\0\x41\0\x0b'
    parts.append(section(10, uint(3) + (uint(len(body)) + body) * 3))
    halves = [(0, bytes(memory[:200])), (200, bytes(memory[200:]))]
    if reverse_segments:
        halves.reverse()
    segments = b''.join(b'\0\x41' + uint(address) + b'\x0b' + uint(len(data)) + data for address, data in halves)
    parts.append(section(11, uint(2) + segments))
    return b'\0asm\1\0\0\0' + b''.join(parts)


class D2BrowserGoTests(unittest.TestCase):
    def test_receipt_binds_the_shipped_module_and_render_hashes(self):
        receipt = json.loads((EVIDENCE / 'successor.json').read_bytes())
        wasm = WASM.read_bytes()
        # The shipped module is the Go 1.27.5 build with the Lodash 4.18.1 Dagre refresh,
        # compiled with the Go SDK copy that replaces the Stack Overflow log2 routine.
        lodash = json.loads((LODASH_EVIDENCE / 'successor.json').read_bytes())
        current = json.loads((ORIGINS_EVIDENCE / 'successor.json').read_bytes())
        self.assertEqual(lodash['browser_wasm']['before'],
                         {key: receipt['browser_wasm'][key] for key in ('bytes', 'sha256')})
        self.assertEqual(current['browser_wasm']['before'], lodash['browser_wasm']['after'])
        self.assertEqual(current['browser_wasm']['after'], {'bytes': len(wasm), 'sha256': sha(wasm)})
        self.assertEqual(receipt['toolchain']['version'], 'go1.27.5')
        self.assertEqual(current['browser_wasm']['structure'], audit.inspect_wasm(wasm, go_version='go1.27.5'))
        for key in ('go_mod_patch',):
            self.assertEqual(sha((EVIDENCE / receipt['source'][key]).read_bytes()), receipt['source'][key + '_sha256'])
        self.assertEqual(sha((EVIDENCE / receipt['build']['recipe']).read_bytes()), receipt['build']['recipe_sha256'])
        renders = (EVIDENCE / receipt['fixtures']['render_hashes']).read_bytes()
        self.assertEqual(sha(renders), receipt['fixtures']['render_hashes_sha256'])
        fixtures = json.loads((ROOT / receipt['fixtures']['file']).read_bytes())
        self.assertEqual(sha((ROOT / receipt['fixtures']['file']).read_bytes()), receipt['fixtures']['sha256'])
        for mode, rows in json.loads(renders).items():
            self.assertEqual(set(rows), set(fixtures), mode)
            self.assertEqual(receipt['fixtures']['modes'][mode]['compiled_json_identical'], len(fixtures))

    def test_old_toolchain_version_no_longer_matches(self):
        with self.assertRaisesRegex(ValueError, 'version'):
            audit.inspect_wasm(WASM.read_bytes())

    def test_inspector_reads_go_127_layout(self):
        result = audit.inspect_wasm(go127_fixture(), go_version='go1.27.5')
        self.assertEqual(result['runtime_functions']['runtime.main']['table_index'], 1)
        self.assertEqual(result['runtime_functions']['runtime.main']['wasm_function_index'], 2)
        self.assertEqual(result, audit.inspect_wasm(go127_fixture(reverse_segments=False), go_version='go1.27.5'))

    def test_selected_source_notices_are_complete_and_distributed(self):
        report = notices.verify()
        kinds = {group['kind'] for group in report['fragments']}
        self.assertIn('fiat-crypto generated source notice', kinds)
        text = (ROOT / notices.NOTICE).read_text().strip()
        self.assertIn(text, (ROOT / 'compliance/generated/THIRD_PARTY_NOTICES.md').read_text())

    def test_changed_notice_or_ledger_is_rejected(self):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            for name in (notices.LEDGER, notices.MANIFEST, notices.NOTICE):
                (root / name).parent.mkdir(parents=True, exist_ok=True)
                shutil.copyfile(ROOT / name, root / name)
            notices.verify(root)
            (root / notices.NOTICE).write_bytes((root / notices.NOTICE).read_bytes() + b'\n')
            with self.assertRaisesRegex(ValueError, 'notices changed'):
                notices.verify(root)
            (root / notices.LEDGER).write_bytes(b'')
            with self.assertRaisesRegex(ValueError, 'ledger changed'):
                notices.verify(root)

    def test_browser_components_are_watched_for_advisories(self):
        inventory = json.loads((ROOT / 'compliance/inventory.json').read_bytes())
        components = {row['id']: row for row in inventory['components']}
        self.assertEqual(osv_watch.package_for(components['d2-browser-go-runtime']), ('Go', 'stdlib', '1.27.5'))
        self.assertEqual(osv_watch.package_for(components['d2-browser-build-golang.org-x-net']),
                         ('Go', 'golang.org/x/net', '0.65.0'))
        for row in components.values():
            if row['id'].startswith('d2-browser-'):
                self.assertEqual(row.get('embedded_in', 'd2'), 'd2')
                for text in row['licence_texts']:
                    self.assertEqual(sha((ROOT / text['path']).read_bytes()), text['sha256'])


if __name__ == '__main__':
    unittest.main()
