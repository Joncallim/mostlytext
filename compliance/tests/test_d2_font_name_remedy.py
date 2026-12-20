"""Keep the D2 patch scoped and bound to the exact browser and native assets."""

import hashlib
import json
from pathlib import Path
import sys
import tempfile
import unittest
import zipfile

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT / 'compliance/tools'))

from apply_d2_font_remedy import EVIDENCE, read_patch, verify_originals, verify_retained_fonts


class D2FontNameRemedyTests(unittest.TestCase):
    def test_current_renderers_contain_the_bound_replacement_files(self):
        _, files = read_patch(ROOT / EVIDENCE)
        current = ROOT / EVIDENCE.parent / 'd2-geometry-and-subsets'
        receipt = json.loads((current.parent / 'd2-script-correspondence/dagre-successor.json').read_text())
        browser = json.loads((current.parent / 'd2-browser-go-1.27/successor.json').read_text())
        lodash = json.loads((current.parent / 'd2-dagre-lodash-4.18.1/successor.json').read_text())
        origins = json.loads((current.parent / 'd2-browser-go-1.27-origins/successor.json').read_text())
        with zipfile.ZipFile(current / 'fonts.zip') as archive:
            files.update({name: archive.read(name) for name in archive.namelist()})
        kit = ROOT / 'MacDown2/Packages/MacDownKit'
        wasm = kit / 'Sources/D2Rendering/Resources/d2.wasm'
        native = kit / 'Binaries/D2NativeQuickLook.xcframework/macos-arm64_x86_64/libd2.a'
        wasm_bytes, native_bytes = wasm.read_bytes(), native.read_bytes()
        self.assertEqual(browser['previous_browser_wasm']['sha256'], receipt['browser_wasm']['sha256'])
        self.assertEqual(lodash['browser_wasm']['before']['sha256'], browser['browser_wasm']['sha256'])
        self.assertEqual(origins['browser_wasm']['before'], lodash['browser_wasm']['after'])
        self.assertEqual(hashlib.sha256(wasm_bytes).hexdigest(), origins['browser_wasm']['after']['sha256'])
        rebuild = json.loads((current.parent / 'd2-native-go-1.27/native-replay.json').read_bytes())
        self.assertEqual(receipt['native_archive']['sha256'], rebuild['previous_native_sha256'])
        self.assertEqual(hashlib.sha256(native_bytes).hexdigest(), rebuild['universal_archive_sha256'])
        verify_retained_fonts(files, wasm_bytes, native_bytes, None)

    def test_refuses_wrong_predecessor(self):
        manifest, files = read_patch(ROOT / EVIDENCE)
        with self.assertRaisesRegex(ValueError, 'original font digest differs'):
            verify_originals(manifest, files.__getitem__)

    def test_refuses_reassigned_patch_member(self):
        evidence = ROOT / EVIDENCE
        with tempfile.TemporaryDirectory() as temporary:
            copy = Path(temporary)
            manifest = json.loads((evidence / 'manifest.json').read_text())
            manifest['files'][0]['path'] = 'd2renderers/d2fonts/ttf/unrelated.ttf'
            (copy / 'manifest.json').write_text(json.dumps(manifest))
            (copy / 'font-files.zip').write_bytes((evidence / 'font-files.zip').read_bytes())
            with self.assertRaisesRegex(ValueError, 'source scope differs'):
                read_patch(copy)
