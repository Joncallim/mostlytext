"""Local preparation must not let an old source location or renderer pass as revision 11."""

import importlib.util
import json
from pathlib import Path
import struct
import tempfile
import unittest


ROOT = Path(__file__).resolve().parents[2]
SPEC = importlib.util.spec_from_file_location('combined_offer', ROOT / 'compliance/tools/prepare_d2_combined_offer.py')
offer = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(offer)


class CombinedSourceTests(unittest.TestCase):
    def test_input_is_the_exact_unpublished_browser_archive(self):
        proposal = ROOT / 'compliance/evidence/source-offers/revision-10-publication-manifest.json'
        self.assertEqual(offer.R10_SHA, json.loads(proposal.read_bytes())['d2_archive']['sha256'])
        with self.assertRaisesRegex(ValueError, 'pinned revision 10'):
            offer.read_previous(proposal)

    def test_rejects_stale_notices_even_when_one_link_is_correct(self):
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp).resolve()
            for path in set(offer.NOTICE_PATHS.values()):
                (root / path).parent.mkdir(parents=True, exist_ok=True)
                (root / path).write_bytes(offer.LOCATION)
            for path in set(offer.NOTICE_PATHS.values()):
                for stale in (b'd2-r9/', b'd2-r10/'):
                    (root / path).write_bytes(offer.LOCATION + stale)
                    with self.assertRaisesRegex(ValueError, 'wrong corresponding source'):
                        offer.replace_notices(dict.fromkeys(offer.NOTICE_PATHS, b'old'), root)
                (root / path).write_bytes(offer.LOCATION)

    def test_all_three_current_notices_retain_old_copies_only_as_history(self):
        files = dict.fromkeys(offer.NOTICE_PATHS, b'old')
        offer.replace_notices(files, ROOT)
        for name, path in offer.NOTICE_PATHS.items():
            self.assertEqual(files['history/revision-10/' + name], b'old')
            self.assertEqual(files[name], (ROOT / path).read_bytes())
            self.assertIn(offer.LOCATION, files[name])

    def test_merged_targets_match_the_build_receipt(self):
        folder = ROOT / 'compliance' / offer.NATIVE
        native = json.loads((folder / 'native-replay.json').read_bytes())
        browser = json.loads((folder.parent / 'd2-browser-offer-r10/go-source.json').read_bytes())
        self.assertEqual(native['archived_browser_wasm'], browser['target_wasm_sha256'])
        self.assertEqual(native['archived_browser_wasm'], offer.sha((ROOT / offer.RESOURCES / 'd2.wasm').read_bytes()))
        self.assertEqual(native['go_sdk_files'],
                         [{key: item[key] for key in ('path', 'upstream_sha256', 'replacement_sha256')}
                          for item in browser['replacements']])
        library = (ROOT / offer.LIBRARY / 'libd2.a').read_bytes()
        self.assertEqual(native['universal_archive_sha256'], offer.sha(library))
        self.assertEqual(native['architectures'],
                         {s['architecture']: s['slice_sha256'] for s in offer.native_slices(library)})
        self.assertEqual(set(native['architectures']), {'arm64', 'x86_64'})
        header = ROOT / offer.LIBRARY / 'Headers/D2NativeQuickLook.h'
        self.assertEqual(native['header_sha256'], offer.sha(header.read_bytes()))
        self.assertEqual(native['native_bridge'],
                         {name: offer.sha((folder / 'bridge' / name).read_bytes())
                          for name in ('go.mod', 'go.sum', 'main.go')})

    def test_invalid_slice_labels_offsets_and_overlap_are_refused(self):
        def archive(cpu, start):
            return (bytes.fromhex('cafebabe00000002') +
                    struct.pack('>IIIII', 0x1000007, 3, 48, 8, 3) +
                    struct.pack('>IIIII', cpu, 0, start, 8, 3) + b'!<arch>\n' * 2)

        for cpu, offset in ((0x1000007, 56), (0x100000c, 48), (0x100000c, 57)):
            with self.subTest(cpu=cpu, offset=offset), self.assertRaises(ValueError):
                offer.native_slices(archive(cpu, offset))

    def test_browser_checksum_reads_standard_input_on_macos_and_linux(self):
        recipe = ROOT / 'compliance/evidence/d2-browser-offer-r10/replay-linux.sh'
        script = offer.portable_recipe(recipe.read_bytes())
        self.assertTrue(script.endswith(b'| sha256sum -c -\n'))
        self.assertIn(b'build/build-wasm-linux.sh', script)
        with self.assertRaisesRegex(ValueError, 'unexpected browser checksum'):
            offer.portable_recipe(b'changed recipe')

    def test_selected_go_inputs_require_preferred_edits_and_the_generated_source(self):
        source_path = 'go/src/example.go'
        version_path = 'go/src/internal/runtime/sys/zversion.go'
        generated = b'generated'
        upstream, edited = offer.sha(b'upstream'), offer.sha(b'edited')
        sdk = {'go_sdk_files': [
            {'path': source_path, 'upstream_sha256': upstream, 'replacement_sha256': edited}
        ]}
        ledger = (f'src/example.go\tarm64\t6\t{edited}\n'
                  f'{version_path[3:]}\tarm64\t9\t{offer.sha(generated)}\n').encode()
        native = {'stdlib_file_count': 2, 'stdlib_ledger_sha256': offer.sha(ledger),
                  'supplemental_notice_sha256': offer.sha(b'notice')}
        tree = 'preferred-source/go1.27.5-mostlytext.tar.gz'
        files = {
            offer.NATIVE + '/stdlib.tsv': ledger,
            offer.GENERATED: generated,
            'evidence/d2-browser-go-1.27/go-stdlib-wasm.tsv': f'{source_path}\t8\t{upstream}\n'.encode(),
            'licences/' + offer.NATIVE_LICENSE: b'notice',
            tree: offer.r10.encode_bytes({source_path: b'edited'}),
        }
        offer.check_go_sources(files, sdk, native)
        for path, body in [(tree, offer.r10.encode_bytes({source_path: b'upstream'})),
                           (tree, offer.r10.encode_bytes({})), (offer.GENERATED, b'changed'),
                           ('licences/' + offer.NATIVE_LICENSE, b'changed')]:
            with self.subTest(path=path), self.assertRaises(ValueError):
                offer.check_go_sources({**files, path: body}, sdk, native)

    def test_bearssl_notice_is_the_unmodified_publisher_text(self):
        notice = offer.read_source(ROOT / 'compliance/licenses' / offer.BEARSSL)
        self.assertEqual(offer.sha(notice), '771bf18c8633ea69ec9b07d2e604c4b99b7bef41b0f5ce6385d24df4448f61ca')
        self.assertIn(offer.sha(notice), (ROOT / offer.EVIDENCE / 'bearssl.md').read_text())

    def test_new_source_inputs_are_present_and_ordinary(self):
        files = [ROOT / offer.EVIDENCE / 'README.txt', ROOT / offer.EVIDENCE / 'replay-macos.sh',
                 ROOT / 'MacDown2/scripts' / offer.NATIVE_BUILD, ROOT / 'compliance/licenses' / offer.NATIVE_LICENSE]
        files.extend(ROOT / 'compliance' / offer.NATIVE / name for name in offer.NATIVE_INPUTS)
        for path in files:
            with self.subTest(path=path):
                self.assertTrue(offer.read_source(path))


if __name__ == '__main__':
    unittest.main()
