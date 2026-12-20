"""Tests for compliance/tools/d2_govulncheck.py, with fake govulncheck output and a fake OSV service.

Nothing here downloads or runs govulncheck.

Run: python3 -m unittest discover -s compliance/tests
"""

from __future__ import annotations

import contextlib
import io
import json
import sys
import unittest
from pathlib import Path

REPO = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(REPO / "compliance" / "tools"))

import d2_govulncheck as vc  # noqa: E402

INVENTORY = {"components": [
    {"id": "d2-go-runtime", "kind": "embedded", "version": "go1.24.6"},
    {"id": "d2-browser-go-runtime", "kind": "embedded", "version": "go1.27.5"},
    {"id": "d2-build-golang.org-x-net", "kind": "attribution", "version": "publisher source-build input v0.35.0",
     "upstream": "https://golang.org/x/net"},
    {"id": "d2-browser-build-golang.org-x-net", "kind": "attribution", "version": "browser build input v0.65.0",
     "upstream": "https://golang.org/x/net"},
    {"id": "d2-native-github.com-dop251-goja", "kind": "attribution", "version": "native build input v0.0.0-1",
     "upstream": "https://github.com/dop251/goja"},
    {"id": "d2-js-lodash", "kind": "attribution", "version": "4.17.15",
     "upstream": "https://registry.npmjs.org/lodash/-/lodash-4.17.15.tgz"},
]}


def message(**kwargs) -> str:
    return json.dumps(kwargs, indent=2)


def frame(module: str, package: str = "", function: str = "", receiver: str = "", version: str = "") -> dict:
    out = {"module": module}
    if version:
        out["version"] = version
    if package:
        out["package"] = package
    if function:
        out["function"] = function
    if receiver:
        out["receiver"] = receiver
    return out


STREAM = "\n".join([
    message(config={"protocol_version": "v1.0.0", "scanner_name": "govulncheck", "scanner_version": "v1.11.0",
                    "db": "https://vuln.go.dev", "go_version": "go1.24.6", "scan_level": "symbol"}),
    message(progress={"message": "Scanning your code..."}),
    message(osv={"id": "GO-2026-1", "aliases": ["CVE-2026-1"], "summary": "XML recursion"}),
    message(osv={"id": "GO-2026-2", "aliases": ["CVE-2026-2"], "summary": "HTTP/2 problem"}),
    message(osv={"id": "GO-2026-3", "aliases": ["CVE-2026-3"], "summary": "TIFF problem"}),
    # GO-2026-1: module, then package, then a called symbol, as govulncheck reports them.
    message(finding={"osv": "GO-2026-1", "fixed_version": "v1.25.0",
                     "trace": [frame("stdlib", version="v1.24.6")]}),
    message(finding={"osv": "GO-2026-1", "fixed_version": "v1.25.0",
                     "trace": [frame("stdlib", "encoding/xml", version="v1.24.6")]}),
    message(finding={"osv": "GO-2026-1", "fixed_version": "v1.25.0",
                     "trace": [frame("stdlib", "encoding/xml", "DecodeElement", "*Decoder", "v1.24.6"),
                               frame("github.com/alecthomas/chroma/v2", "github.com/alecthomas/chroma/v2",
                                     "NewXMLLexer"),
                               frame("mostlytext/d2quicklook", "mostlytext/d2quicklook", "MostlyTextD2Render")]}),
    message(finding={"osv": "GO-2026-2", "fixed_version": "v0.40.0",
                     "trace": [frame("golang.org/x/net", "golang.org/x/net/http2", version="v0.35.0")]}),
    message(finding={"osv": "GO-2026-3", "trace": [frame("golang.org/x/image", version="v0.20.0")]}),
])


class FakeOSV:
    def __init__(self, vulns: dict[str, list[str]], aliases: dict[str, list[str]] | None = None) -> None:
        self.vulns, self.aliases = vulns, aliases or {}

    def __call__(self, url: str, body: dict | None) -> dict:
        if url.endswith("/querybatch"):
            return {"results": [{"vulns": [{"id": vid} for vid in
                                           self.vulns.get(f"{q['package']['name']} {q['version']}", [])]}
                                for q in body["queries"]]}
        vid = url.rsplit("/", 1)[1]
        return {"id": vid, "summary": f"About {vid}", "aliases": self.aliases.get(vid, [])}


class D2GovulncheckTests(unittest.TestCase):
    def test_parse_stream_reads_concatenated_pretty_printed_objects(self) -> None:
        messages = vc.parse_stream(STREAM)
        self.assertEqual(len(messages), 10)
        self.assertEqual(messages[0]["config"]["scanner_version"], "v1.11.0")

    def test_summarise_keeps_the_strongest_level_and_the_called_trace(self) -> None:
        summary = vc.summarise(vc.parse_stream(STREAM))
        self.assertEqual(summary["go_version"], "go1.24.6")
        results = summary["results"]
        self.assertEqual({vid: e["level"] for vid, e in results.items()},
                         {"GO-2026-1": 3, "GO-2026-2": 2, "GO-2026-3": 1})
        self.assertEqual(results["GO-2026-1"]["example"],
                         "mostlytext/d2quicklook.MostlyTextD2Render → github.com/alecthomas/chroma/v2.NewXMLLexer"
                         " → encoding/xml.Decoder.DecodeElement")
        self.assertEqual(results["GO-2026-1"]["aliases"], ["CVE-2026-1"])
        self.assertEqual(results["GO-2026-2"]["module"], "golang.org/x/net")

    def test_merge_targets_takes_the_highest_level_and_records_each_target(self) -> None:
        arm = vc.summarise(vc.parse_stream(STREAM))
        amd = {"results": {"GO-2026-1": {**arm["results"]["GO-2026-1"], "level": 2}}}
        merged = vc.merge_targets({"darwin/arm64": arm, "darwin/amd64": amd})
        self.assertEqual(merged["GO-2026-1"]["level"], 3)
        self.assertEqual(merged["GO-2026-1"]["targets"], {"darwin/arm64": 3, "darwin/amd64": 2})

    def test_open_advisories_only_use_this_configurations_rows(self) -> None:
        fake = FakeOSV({"stdlib 1.24.6": ["GO-2026-1"], "stdlib 1.27.5": ["GO-2026-9"],
                        "golang.org/x/net 0.35.0": ["GHSA-net"], "lodash 4.17.15": ["GHSA-lodash"]},
                       aliases={"GHSA-net": ["CVE-2026-2"]})
        native = vc.open_go_advisories(INVENTORY, vc.CONFIGS["native"]["inventory"], fake)
        browser = vc.open_go_advisories(INVENTORY, vc.CONFIGS["browser"]["inventory"], fake)
        self.assertEqual(sorted(native), ["GHSA-net", "GO-2026-1"])
        self.assertEqual(sorted(browser), ["GHSA-net", "GO-2026-9"])
        for cfg in ("native", "browser"):
            self.assertTrue(vc.CONFIGS[cfg]["inventory"]("d2-browser-build-golang.org-x-net"))
        self.assertFalse(vc.CONFIGS["native"]["inventory"]("d2-browser-build-github.com-andybalholm-brotli"))
        self.assertEqual(native["GHSA-net"]["packages"], {"golang.org/x/net 0.35.0"})

    def test_classify_matches_through_aliases_and_flags_local_replacements(self) -> None:
        merged = vc.merge_targets({"darwin/arm64": vc.summarise(vc.parse_stream(STREAM))})
        advisories = {
            "GO-2026-1": {"packages": {"stdlib 1.24.6"}, "aliases": set()},
            "GHSA-net": {"packages": {"golang.org/x/net 0.35.0"}, "aliases": {"CVE-2026-2"}},
            "GO-2026-7": {"packages": {"github.com/dop251/goja 0.0.0-1"}, "aliases": set()},
            "GO-2026-8": {"packages": {"stdlib 1.24.6"}, "aliases": set()},
        }
        rows = {r["id"]: r for r in vc.classify(advisories, merged, {"GO-2026-8": [{}]})}
        self.assertEqual(rows["GO-2026-1"]["level"], "called")
        self.assertEqual((rows["GHSA-net"]["go_id"], rows["GHSA-net"]["level"]),
                         ("GO-2026-2", "imported, not called"))
        self.assertEqual(rows["GO-2026-7"]["level"], "not reported")
        self.assertTrue(rows["GO-2026-7"]["local_module"])
        self.assertTrue(rows["GO-2026-8"]["accepted"])
        text = vc.markdown("native", {"darwin/arm64": vc.summarise(vc.parse_stream(STREAM))}, merged,
                           list(rows.values()))
        self.assertIn("Called: **1**", text)
        self.assertIn("| GO-2026-7 | - | github.com/dop251/goja 0.0.0-1 | not checked: local replacement module |",
                      text)
        self.assertIn("not reported (accepted in osv-accepted.json)", text)
        self.assertLess(text.index("| GO-2026-1 |"), text.index("| GHSA-net |"))

    def test_markdown_says_none_when_no_advisories_are_open(self) -> None:
        run = vc.summarise(vc.parse_stream(STREAM))
        text = vc.markdown("browser", {"js/wasm": run}, vc.merge_targets({"js/wasm": run}), [])
        self.assertIn("Go rows\n\nNone.", text)
        self.assertNotIn("Totals", text)

    def test_native_replaces_point_at_the_build_recipe_layout(self) -> None:
        bridge_mod = (REPO / "compliance/evidence/d2-native-go-1.27/bridge/go.mod").read_text()
        self.assertNotIn("replace oss.terrastruct.com/d2", bridge_mod)
        for module in vc.LOCAL_MODULES:
            self.assertIn(f"replace {module} => ../", vc.NATIVE_REPLACES)

    def test_every_pinned_toolchain_is_a_sha256(self) -> None:
        for digest in vc.TOOLCHAINS.values():
            self.assertRegex(digest, r"^[0-9a-f]{64}$")
        self.assertIn((vc.BUILD_GO, "linux-amd64"), vc.TOOLCHAINS)
        self.assertIn((vc.CONFIGS["native"]["go"], "darwin-arm64"), vc.TOOLCHAINS)

    def test_native_refuses_to_run_off_macos(self) -> None:
        if sys.platform == "darwin":
            self.skipTest("only checked off macOS")
        with contextlib.redirect_stderr(io.StringIO()) as err:
            self.assertEqual(vc.main(["--config", "native", "--work", "/nonexistent-d2vc"]), 2)
        self.assertIn("run it on macOS", err.getvalue())


if __name__ == "__main__":
    unittest.main()
