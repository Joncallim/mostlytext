"""Keep the Lodash 4.18.1 Dagre refresh evidence bound to the shipped browser module."""
import hashlib
import json
from pathlib import Path
import sys
import tempfile
import unittest

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT / 'compliance/tools'))
import refresh_d2_dagre_lodash as refresh

EVIDENCE = ROOT / 'compliance/evidence/d2-dagre-lodash-4.18.1'


def sha(body):
    return hashlib.sha256(body).hexdigest()


class D2DagreLodashTests(unittest.TestCase):
    def test_receipts_agree(self):
        successor = json.loads((EVIDENCE / 'successor.json').read_bytes())
        receipt = json.loads((EVIDENCE / 'refresh.json').read_bytes())
        source = successor['source']
        self.assertEqual(sha((EVIDENCE / source['dagre_patch']).read_bytes()), source['dagre_patch_sha256'])
        self.assertEqual(source['dagre_js']['before'], {key: receipt['predecessor'][key] for key in ('bytes', 'sha256')})
        self.assertEqual(source['dagre_js']['after'], {key: receipt['successor'][key] for key in ('bytes', 'sha256')})
        self.assertEqual(source['dagre_js_br']['after'], receipt['successor']['brotli'])
        self.assertEqual(receipt['lodash']['to'], '4.18.1')
        self.assertEqual(sorted(receipt['added_modules']), ['289', '290'])
        self.assertEqual(len(receipt['changed_modules']), 9)
        self.assertEqual(successor['layouts']['result']['differences'], 0)
        for mode in successor['fixtures']['modes'].values():
            self.assertEqual((mode['compiled_json_identical'], mode['svg_byte_identical'], mode['errors']), (31, 31, 0))

    def test_both_targets_use_the_reviewed_dagre_script(self):
        rows = {row['id']: row for row in json.loads((ROOT / 'compliance/inventory.json').read_bytes())['components']}
        self.assertEqual(rows['d2-browser-js-lodash']['version'], '4.18.1')
        self.assertEqual(rows['d2-js-lodash']['version'], '4.18.1')
        native = json.loads((EVIDENCE.parent / 'd2-native-go-1.27/native-replay.json').read_bytes())
        script = json.loads((EVIDENCE / 'refresh.json').read_bytes())['successor']
        self.assertEqual(native['dagre_js_sha256'], script['sha256'])
        self.assertEqual(native['dagre_br_sha256'], script['brotli']['sha256'])

    def test_refuses_unpinned_predecessor(self):
        with tempfile.TemporaryDirectory() as temporary:
            script = Path(temporary) / 'dagre.js'
            script.write_bytes(b'not the reviewed script')
            with self.assertRaisesRegex(ValueError, 'Unexpected size'):
                refresh.refresh(script, *(script,) * 5, '4.18.1')


if __name__ == '__main__':
    unittest.main()
