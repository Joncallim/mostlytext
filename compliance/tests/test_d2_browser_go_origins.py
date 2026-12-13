"""Keep the Go 1.27.5 outside-origin review bound to the shipped browser module and notices."""
import hashlib
import json
from pathlib import Path
import unittest

ROOT = Path(__file__).resolve().parents[2]
EVIDENCE = ROOT / 'compliance/evidence/d2-browser-go-1.27-origins'
WASM = ROOT / 'MacDown2/Packages/MacDownKit/Sources/D2Rendering/Resources/d2.wasm'


def sha(body):
    return hashlib.sha256(body).hexdigest()


class D2BrowserGoOriginsTests(unittest.TestCase):
    def setUp(self):
        self.successor = json.loads((EVIDENCE / 'successor.json').read_bytes())
        self.origins = json.loads((EVIDENCE / 'origins.json').read_bytes())
        self.rows = {row['id']: row for row in json.loads((ROOT / 'compliance/inventory.json').read_bytes())['components']}

    def test_receipt_binds_the_sdk_change_and_shipped_module(self):
        wasm = WASM.read_bytes()
        self.assertEqual(self.successor['browser_wasm']['after'], {'bytes': len(wasm), 'sha256': sha(wasm)})
        build = self.successor['build']
        self.assertEqual(sha((EVIDENCE / build['prepare_sdk']).read_bytes()), build['prepare_sdk_sha256'])
        self.assertEqual(sha((ROOT / build['recipe']).read_bytes()), build['recipe_sha256'])
        [replacement] = self.successor['sdk_file_replacements']
        patch = (EVIDENCE / replacement['patch']).read_text()
        self.assertEqual(sha(patch.encode()), replacement['patch_sha256'])
        self.assertIn('-// From https://stackoverflow.com/a/28730362.', patch)
        self.assertIn('+\treturn float32(math.Log2(float64(val)))', patch)
        script = (EVIDENCE / build['prepare_sdk']).read_text()
        for digest in (replacement['original_sha256'], replacement['replacement_sha256']):
            self.assertIn(digest, script)
        log2 = self.origins['stack_overflow_log2']
        self.assertEqual((log2['official_sha256'], log2['replacement_sha256']),
                         (replacement['original_sha256'], replacement['replacement_sha256']))
        for mode in self.successor['fixtures']['modes'].values():
            self.assertEqual((mode['compiled_json_identical'], mode['svg_byte_identical'], mode['errors']), (31, 31, 0))

    def test_klauspost_notice_is_distributed_for_the_ported_files(self):
        port = self.origins['compress_flate_port']
        row = self.rows[port['notice']['component']]
        [text] = row['licence_texts']
        licence = (ROOT / text['path']).read_bytes()
        self.assertEqual(sha(licence), text['sha256'])
        self.assertEqual(sha(licence), port['comparison_reference']['licence_sha256'])
        for line in row['copyright']:
            self.assertIn(line.encode(), licence)
        self.assertEqual(row['licence'], 'BSD-3-Clause')
        self.assertEqual(len(port['files']), 14)
        notices = (ROOT / 'compliance/generated/THIRD_PARTY_NOTICES.md').read_text()
        self.assertIn('Copyright (c) 2019 Klaus Post. All rights reserved.', notices)
        ledger = (ROOT / 'compliance/evidence/d2-browser-go-1.27/go-stdlib-wasm.tsv').read_text()
        selected = {line.split('\t')[0]: line.split('\t')[2] for line in ledger.splitlines()}
        for item in port['files']:
            self.assertEqual(selected[item['path']], item['sha256'], item['path'])

    def test_unicode_17_terms_accompany_the_data_notice(self):
        paths = {text['path'] for text in self.rows['d2-go-unicode-data']['licence_texts']}
        self.assertIn('compliance/licenses/d2-go-unicode-bidi-java--Unicode-3.0.txt', paths)
        self.assertIn('UCD 17.0.0', self.rows['d2-go-unicode-data']['version'])


if __name__ == '__main__':
    unittest.main()
