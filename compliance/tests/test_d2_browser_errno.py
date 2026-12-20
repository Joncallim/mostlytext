"""Keep the D2 browser error-table attribution tied to the distributed build."""
import json
from pathlib import Path
import sys
import unittest

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / 'tools'))
from prepare_current_d2_source import EVIDENCE, ROOT, checked, verify_browser_errno_function
from prepare_d2_source_offer import RESOURCE_PATH


class D2BrowserErrnoTests(unittest.TestCase):
    def test_retained_function_and_exact_licence_are_distributed(self):
        evidence = ROOT / EVIDENCE
        review = json.loads((evidence / 'go-browser-errno-origin.json').read_bytes())
        successor = json.loads((evidence / 'dagre-successor-errno.json').read_bytes())
        # The Go 1.27 browser rebuild keeps the reviewed Go table source unchanged.
        go127 = json.loads((ROOT / 'compliance/evidence/d2-browser-go-1.27/errno.json').read_bytes())
        # The Lodash 4.18.1 Dagre refresh changes only the embedded script, not the table source.
        lodash = json.loads((ROOT / 'compliance/evidence/d2-dagre-lodash-4.18.1/errno.json').read_bytes())
        # The Go SDK copy replaces only compress/flate/token.go, not the table source.
        current = json.loads((ROOT / 'compliance/evidence/d2-browser-go-1.27-origins/errno.json').read_bytes())
        wasm = (ROOT / RESOURCE_PATH / 'd2.wasm').read_bytes()
        self.assertEqual(successor['previous_sha256'], review['wasm']['sha256'])
        self.assertEqual(go127['previous_sha256'], successor['wasm']['sha256'])
        self.assertEqual(lodash['previous_sha256'], go127['wasm']['sha256'])
        self.assertEqual(current['previous_sha256'], lodash['wasm']['sha256'])
        self.assertEqual(go127['go_source']['sha256'], review['recipient']['sha256'])
        self.assertEqual(lodash['go_source'], go127['go_source'])
        self.assertEqual(current['go_source'], go127['go_source'])
        verify_browser_errno_function(wasm, current['wasm'])
        with self.assertRaisesRegex(ValueError, 'differs from the WebAssembly module'):
            verify_browser_errno_function(wasm, {**current['wasm'], 'functions': {}})

        for key in ('donor', 'syscall_donor'):
            donor = review[key]
            checked(evidence / donor['file'], donor['sha256'])
        licence = review['licence']
        terms = checked(ROOT / 'compliance/licenses' / licence['file'], licence['sha256'])
        inventory = json.loads((ROOT / 'compliance/inventory.json').read_bytes())
        components = [row for row in inventory['components'] if row['id'] == 'd2-go-native-client-browser-errno']
        self.assertEqual(len(components), 1)
        component = components[0]
        self.assertEqual(component['embedded_in'], 'd2')
        self.assertEqual(component['licence'], 'BSD-3-Clause')
        self.assertEqual(component['licence_texts'][0]['sha256'], licence['sha256'])
        self.assertIn(terms.strip(), (ROOT / 'compliance/generated/THIRD_PARTY_NOTICES.md').read_bytes())
