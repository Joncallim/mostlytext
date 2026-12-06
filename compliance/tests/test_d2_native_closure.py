"""Keep the native D2 module closure tied to shipped notices and source inputs."""

import hashlib
import json
import re
import unittest
from pathlib import Path


ROOT = Path(__file__).resolve().parents[2]
EVIDENCE = ROOT / "compliance/evidence/d2-native-quicklook"


class D2NativeClosureTests(unittest.TestCase):
    def test_every_declared_native_module_has_source_and_notice_coverage(self):
        manifest = json.loads((EVIDENCE / "native-module-closure.json").read_text())
        inventory = json.loads((ROOT / "compliance/inventory.json").read_text())
        historic = json.loads(
            (ROOT / "compliance/evidence/d2-0.1.33/offer-manifest.json").read_text()
        )
        go_mod = (EVIDENCE / "bridge/go.mod").read_text()
        go_sum = (EVIDENCE / "bridge/go.sum").read_text().splitlines()
        declared = dict(re.findall(r"^\s*((?:github\.com|golang\.org|oss\.terrastruct\.com)/\S+)\s+(v\S+)",
                                   go_mod, re.MULTILINE))
        rows = {row["path"]: row for row in manifest["modules"]}
        self.assertEqual({path: row["version"] for path, row in rows.items()}, declared)
        self.assertEqual(manifest["bridge_go_mod_sha256"],
                         hashlib.sha256((EVIDENCE / "bridge/go.mod").read_bytes()).hexdigest())
        remedy = json.loads((EVIDENCE.parent / "d2-font-name-remedy/manifest.json").read_text())
        self.assertEqual(manifest["archive_sha256"], remedy["previous_native_sha256"])
        elk_dir = EVIDENCE.parent / "d2-elk-replacement"
        candidate = json.loads((elk_dir / "candidate-receipt.json").read_text())
        runtime = json.loads((EVIDENCE.parent / "d2-script-correspondence/runtime-receipt.json").read_text())
        self.assertEqual(remedy["native_sha256"], candidate["tested_baseline_sha256"]["libd2.a"])
        successor = json.loads((EVIDENCE.parent / "d2-script-correspondence/dagre-successor.json").read_text())
        self.assertEqual(runtime["universal_archive_sha256"], successor["previous_native_sha256"])
        self.assertEqual(successor["native_archive"]["sha256"], hashlib.sha256(
            (ROOT / "MacDown2/Packages/MacDownKit/Binaries/D2NativeQuickLook.xcframework"
                    "/macos-arm64_x86_64/libd2.a").read_bytes()).hexdigest())

        historical = {row["path"]: row for row in historic["module_order"]}
        components = {row["id"]: row for row in inventory["components"]}
        notices = (ROOT / "compliance/generated/THIRD_PARTY_NOTICES.md").read_text()
        for path, row in rows.items():
            with self.subTest(module=path):
                version = row["version"]
                self.assertIn(f"{path} {version} {row['go_sum']}", go_sum)
                source = row["source"]
                self.assertRegex(source["zip_sha256"], r"^[0-9a-f]{64}$")
                if path in historical:
                    self.assertEqual(source["directory"], historical[path]["directory"])
                    self.assertIn(source["zip_sha256"],
                                  {file["sha256"] for file in historic["files"]})
                    self.assertTrue(any(path in component["name"] for component in components.values()))
                else:
                    self.assertEqual(source["status"],
                                     "native-only module; add to complete version-matched source package")
                    matches = [component for component in components.values()
                               if component["name"].startswith(path + " (")]
                    self.assertEqual(len(matches), 1)
                    component = matches[0]
                    self.assertEqual(component["evidence"],
                                     "compliance/evidence/d2-native-quicklook/native-module-closure.json")
                    for license_text in component["licence_texts"]:
                        body = (ROOT / license_text["path"]).read_bytes()
                        self.assertEqual(license_text["sha256"], hashlib.sha256(body).hexdigest())
                        self.assertEqual(license_text["upstream_archive_sha256"],
                                         source["zip_sha256"])
                        self.assertIn(body.decode().strip(), notices)

        goja = next(component for component in components.values()
                    if component["name"].startswith("github.com/dop251/goja ("))
        self.assertEqual({text["upstream_path"] for text in goja["licence_texts"]},
                         {"LICENSE", "ftoa/LICENSE_LUCENE", "ftoa/internal/fast/LICENSE_V8"})


if __name__ == "__main__":
    unittest.main()
