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
        native = json.loads((EVIDENCE.parent / "d2-native-go-1.27/native-replay.json").read_bytes())
        self.assertEqual(successor["native_archive"]["sha256"], native["previous_native_sha256"])
        self.assertEqual(native["universal_archive_sha256"], hashlib.sha256(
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


class D2MacRebuildTests(unittest.TestCase):
    def test_both_targets_query_every_external_module_at_its_built_version(self):
        import sys
        sys.path.insert(0, str(ROOT / "compliance/tools"))
        import d2_govulncheck as scanner
        import osv_watch

        source = EVIDENCE.parent / "d2-native-go-1.27"
        replay = json.loads((source / "native-replay.json").read_bytes())
        for name, sha in replay["native_bridge"].items():
            self.assertEqual(hashlib.sha256((source / "bridge" / name).read_bytes()).hexdigest(), sha)
        native = replay["modules"].copy()
        # The local D2 checkout replaces the nominal module in the bridge.
        self.assertEqual(native.pop("oss.terrastruct.com/d2"), "v0.6.10")
        browser = json.loads((EVIDENCE.parent / "d2-browser-go-1.27/successor.json").read_bytes())
        wasm = {row["module"]: row["version"] for row in browser["wasm_modules"]}
        self.assertEqual((len(native), len(wasm)), (18, 16))
        inventory = json.loads((ROOT / "compliance/inventory.json").read_bytes())
        queries, _ = osv_watch.build_queries(inventory)
        for target, modules in (("browser", wasm), ("native", native)):
            selector = scanner.CONFIGS[target]["inventory"]
            actual = {(q.name, q.version) for q in queries
                      if q.ecosystem == "Go" and any(selector(c) for c in q.components)}
            expected = {(name, v.removeprefix("v").removesuffix("+incompatible"))
                        for name, v in modules.items()}
            self.assertEqual(actual, expected | {("stdlib", "1.27.5")}, target)

    def test_render_comparison_covers_both_architectures_and_error_paths(self):
        source = EVIDENCE.parent / "d2-native-go-1.27"
        runs = json.loads((source / "render.json").read_bytes())["runs"]
        reference = runs["arm64-before"]["cases"]
        self.assertEqual(len(reference), 35)
        self.assertEqual(sum(c["exit"] == 0 for c in reference.values()), 32)
        for arch in ("arm64", "x86_64"):
            for stage in ("before", "after"):
                cases = runs[f"{arch}-{stage}"]["cases"]
                self.assertEqual(set(cases), set(reference))
                for name, case in cases.items():
                    for key in ("exit", "decoded_sha256", "fonts"):
                        self.assertEqual(case[key], reference[name][key], (arch, stage, name, key))
                    self.assertEqual(case["bytes"] > 0, case["exit"] == 0)


if __name__ == "__main__":
    unittest.main()
