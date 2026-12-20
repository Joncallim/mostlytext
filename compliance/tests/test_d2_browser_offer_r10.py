"""Keep source-offer revision 10 bound to the shipped browser d2.wasm and to revision 9's edits."""
import gzip
import hashlib
import importlib.util
import io
import json
from pathlib import Path
import tarfile
import unittest

ROOT = Path(__file__).resolve().parents[2]
HERE = ROOT / 'compliance/evidence/d2-browser-offer-r10'
R9 = ROOT / 'compliance/evidence/d2-script-correspondence'
ORIGINS = ROOT / 'compliance/evidence/d2-browser-go-1.27-origins'
WASM = ROOT / 'MacDown2/Packages/MacDownKit/Sources/D2Rendering/Resources/d2.wasm'


def sha(body):
    return hashlib.sha256(body).hexdigest()


def load_tool():
    spec = importlib.util.spec_from_file_location('prepare_d2_browser_offer', ROOT / 'compliance/tools/prepare_d2_browser_offer.py')
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


class D2BrowserOfferR10Tests(unittest.TestCase):
    def setUp(self):
        self.receipt = json.loads((HERE / 'go-source.json').read_bytes())
        self.tool = load_tool()

    def test_receipt_targets_the_shipped_module(self):
        wasm = WASM.read_bytes()
        self.assertEqual((self.receipt['target_wasm_sha256'], self.receipt['target_wasm_bytes']), (sha(wasm), len(wasm)))
        successor = json.loads((ORIGINS / 'successor.json').read_bytes())
        self.assertEqual(successor['browser_wasm']['after']['sha256'], sha(wasm))
        self.assertIn(sha(wasm), (HERE / 'README.txt').read_text())

    def test_upstream_matches_the_assembler(self):
        upstream = self.receipt['upstream']
        self.assertEqual((upstream['tag'], upstream['commit'], upstream['tree']), ('go1.27.5', self.tool.GO_COMMIT, self.tool.GO_TREE))
        self.assertEqual(self.receipt['projection_files'], upstream['files'] - len(self.receipt['omitted_files']))

    def test_revision_9_omissions_are_carried_forward(self):
        r9 = {}
        for name in ('go-unused-race-objects.json', 'go-unused-platform-binaries.json', 'go-unused-test-binaries.json'):
            r9.update(json.loads((R9 / name).read_bytes())['omitted_files'])
        self.assertEqual(len(r9), 72)
        omitted = self.receipt['omitted_files']
        self.assertEqual(len(omitted), 77)
        self.assertLessEqual(set(r9), set(omitted))
        for path in set(omitted) - set(r9):
            self.assertTrue(path.endswith(('.syso', '.elf5', '-exec', '.obj')), path)

    def test_replacements_reuse_revision_9_and_the_log2_patch(self):
        by_path = {row['path']: row for row in self.receipt['replacements']}
        self.assertEqual(set(by_path), {
            'go/src/runtime/mgcscavenge.go', 'go/src/runtime/_mkmalloc/mksizeclasses.go',
            'go/src/hash/crc32/crc32_amd64.go', 'go/src/hash/crc32/crc32_amd64.s', 'go/src/compress/flate/token.go'})
        log2 = json.loads((ORIGINS / 'origins.json').read_bytes())['stack_overflow_log2']
        token = by_path['go/src/compress/flate/token.go']
        self.assertEqual((token['upstream_sha256'], token['replacement_sha256']), (log2['official_sha256'], log2['replacement_sha256']))
        replay = json.loads((R9 / 'go-runtime-source-replay.json').read_bytes())
        self.assertIn('mgcscavenge', json.dumps(replay))
        for row in by_path.values():
            self.assertRegex(row['replacement_sha256'], '^[0-9a-f]{64}$')
            self.assertNotEqual(row['upstream_sha256'], row['replacement_sha256'])

    def test_listed_inputs_exist(self):
        for source in self.tool.REPO_FILES:
            self.assertTrue((ROOT / source).is_file(), source)
        for name in self.tool.EVIDENCE_DIRS:
            self.assertTrue((ROOT / 'compliance/evidence' / name).is_dir(), name)
        for path in self.tool.LICENCES:
            self.assertTrue((ROOT / 'compliance/licenses' / path).is_file(), path)

    def test_encoding_matches_revision_9(self):
        contents = {'b.txt': b'two\n', 'a.txt': b'one\n'}
        first = self.tool.encode_bytes(contents)
        self.assertEqual(first, self.tool.encode_bytes(dict(reversed(list(contents.items())))))
        self.assertEqual(first[8], 0)  # gzip XFL byte at compresslevel 6, as in revision 9
        with tarfile.open(fileobj=io.BytesIO(gzip.decompress(first))) as tar:
            members = tar.getmembers()
        self.assertEqual([m.name for m in members], ['a.txt', 'b.txt'])
        self.assertTrue(all(m.mtime == 0 and m.mode == 0o644 for m in members))

    def test_readme_names_the_replay(self):
        readme = (HERE / 'README.txt').read_text()
        self.assertIn('revision 10', readme.lower())
        for member in ('build/install_d2_go_sdk_files.py', 'build/build-wasm-linux.sh', 'preferred-source/browser-replay.json'):
            self.assertIn(member, readme)


if __name__ == '__main__':
    unittest.main()
