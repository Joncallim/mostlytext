"""Keep the D2 patch scoped and bound to the exact browser and native assets."""

import json
from pathlib import Path
import sys
import tempfile
import unittest

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT / 'compliance/tools'))

from apply_d2_font_remedy import EVIDENCE, read_patch, verify_builds, verify_originals


class D2FontNameRemedyTests(unittest.TestCase):
    def test_current_renderers_contain_the_bound_replacement_files(self):
        manifest, files = read_patch(ROOT / EVIDENCE)
        kit = ROOT / 'MacDown2/Packages/MacDownKit'
        wasm = kit / 'Sources/D2Rendering/Resources/d2.wasm'
        native = kit / 'Binaries/D2NativeQuickLook.xcframework/macos-arm64_x86_64/libd2.a'
        verify_builds(manifest, files, wasm.read_bytes(), native.read_bytes())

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
