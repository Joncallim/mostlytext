"""Tests for compliance/tools/osv_watch.py, with a fake OSV service (no network).

Run: python3 -m unittest discover -s compliance/tests
"""

from __future__ import annotations

import contextlib
import datetime as dt
import io
import json
import sys
import tempfile
import unittest
from pathlib import Path

REPO = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(REPO / "compliance" / "tools"))

import osv_watch  # noqa: E402

TODAY = dt.date(2026, 12, 11)
INVENTORY = {"components": [
    {"id": "mermaid", "kind": "vendored-bundle", "version": "11.17.2", "npm": "mermaid@11.17.2"},
    {"id": "sanitize", "kind": "attribution", "version": "7.1.2", "npm": "@braintree/sanitize-url@7.1.2"},
    {"id": "d2-go-runtime", "kind": "embedded", "version": "go1.24.6"},
    {"id": "tree-sitter", "kind": "swiftpm", "version": "0.25.10+mostlytext.1884982a",
     "upstream": "https://github.com/Joncallim/tree-sitter"},
    {"id": "sparkle", "kind": "swiftpm", "version": "2.10.1", "upstream": "https://github.com/sparkle-project/Sparkle"},
    {"id": "neon", "kind": "swiftpm", "version": "e0d2f7fb", "upstream": "https://github.com/Joncallim/Neon"},
    {"id": "expat", "kind": "embedded", "version": "2.8.4"},
    {"id": "font", "kind": "font", "version": "1.0"},
    {"id": "d2-js-lodash", "kind": "attribution", "version": "4.17.15",
     "upstream": "https://registry.npmjs.org/lodash/-/lodash-4.17.15.tgz"},
    {"id": "d2-build-golang.org-x-net", "kind": "attribution", "version": "publisher source-build input v0.35.0",
     "upstream": "https://golang.org/x/net"},
    {"id": "d2-native-go-amd64-memmove", "kind": "attribution", "version": "Go 1.24.6, Darwin x86_64",
     "upstream": "https://github.com/golang/go/blob/go1.24.6/src/runtime/memmove_amd64.s"},
]}


class FakeOSV:
    def __init__(self, vulns: dict[str, list[str]], paged: dict[str, list[str]] | None = None) -> None:
        self.vulns, self.paged, self.calls = vulns, paged or {}, []

    def __call__(self, url: str, body: dict | None) -> dict:
        self.calls.append((url, body))
        if url.endswith("/querybatch"):
            results = []
            for query in body["queries"]:
                name = query["package"]["name"]
                result = {"vulns": [{"id": vid} for vid in self.vulns.get(name, [])]}
                if name in self.paged:
                    result["next_page_token"] = "page-2"
                results.append(result)
            return {"results": results}
        if url.endswith("/query"):
            assert body["page_token"] == "page-2"
            return {"vulns": [{"id": vid} for vid in self.paged[body["package"]["name"]]]}
        vid = url.rsplit("/", 1)[1]
        return {"id": vid, "summary": f"Problem | in {vid}", "aliases": ["CVE-2026-0001", "GHSA-x"]}


class OSVWatchTests(unittest.TestCase):
    def setUp(self) -> None:
        self.tmp = tempfile.TemporaryDirectory()
        self.dir = Path(self.tmp.name)
        self.inventory = self.dir / "inventory.json"
        self.inventory.write_text(json.dumps(INVENTORY))
        self.accepted = self.dir / "accepted.json"

    def tearDown(self) -> None:
        self.tmp.cleanup()

    def run_watch(self, fake: FakeOSV, today: dt.date = TODAY) -> tuple[int, str]:
        out = io.StringIO()
        with contextlib.redirect_stdout(out), contextlib.redirect_stderr(out):
            status = osv_watch.main(["--inventory", str(self.inventory), "--accepted", str(self.accepted)],
                                    fetch=fake, today=today)
        return status, out.getvalue()

    def test_queries_cover_npm_go_runtime_forked_core_and_released_swift_packages(self) -> None:
        queries, uncovered = osv_watch.build_queries(INVENTORY)
        self.assertEqual({(q.ecosystem, q.name, q.version) for q in queries}, {
            ("npm", "mermaid", "11.17.2"),
            ("npm", "@braintree/sanitize-url", "7.1.2"),
            ("Go", "stdlib", "1.24.6"),
            ("crates.io", "tree-sitter", "0.25.10"),
            ("SwiftURL", "github.com/sparkle-project/Sparkle", "2.10.1"),
            ("npm", "lodash", "4.17.15"),
            ("Go", "golang.org/x/net", "0.35.0"),
        })
        self.assertEqual(uncovered, ["d2-native-go-amd64-memmove", "expat", "neon"])

    def test_es_toolkit_decision_expires_and_applies_to_one_reviewed_copy(self) -> None:
        advisory = "GHSA-mc5p-3gj7-h877"
        component = "mermaid-package-es-toolkit-1.45.1"
        self.accepted.write_text(json.dumps({"accepted": [
            {"id": advisory, "component": component, "reason": "reviewed", "review_by": "2027-01-31"}
        ]}))
        inventory = json.loads((REPO / "compliance/inventory.json").read_bytes())
        inventory["components"] = [c for c in inventory["components"] if c["id"] in ("mermaid", component)]
        owner = next(c for c in inventory["components"] if c["id"] == "mermaid")
        resource = next(f for f in owner["runtime_resources"] if f["name"] == "mermaid.min.js")
        target = self.dir / resource["path"]
        target.parent.mkdir(parents=True)
        shipped = (REPO / resource["path"]).read_bytes()
        target.write_bytes(shipped)
        self.inventory = self.dir / "compliance/inventory.json"
        self.inventory.parent.mkdir()
        self.inventory.write_text(json.dumps(inventory))
        service = FakeOSV({"es-toolkit": [advisory]})
        status, report = self.run_watch(service, dt.date(2027, 1, 31))
        self.assertEqual(status, 0, report)
        self.assertIn("Accepted: 1. Verified backports: 0.", report)
        self.assertEqual(self.run_watch(service, dt.date(2027, 2, 1))[0], 1)
        self.assertEqual(self.run_watch(FakeOSV({"es-toolkit": [advisory, "GHSA-other"]}))[0], 1)

        target.write_bytes(shipped + b" ")
        self.assertEqual(self.run_watch(service)[0], 1)
        target.write_bytes(shipped)
        original = resource["sha256"]
        resource["sha256"] = "0" * 64
        self.inventory.write_text(json.dumps(inventory))
        self.assertEqual(self.run_watch(service)[0], 1)
        resource["sha256"] = original
        package = next(c for c in inventory["components"] if c["id"] == component)
        package["npm"] = "es-toolkit@1.45.2"
        self.inventory.write_text(json.dumps(inventory))
        self.assertEqual(self.run_watch(service)[0], 1)
        package["npm"] = "es-toolkit@1.45.1"
        inventory["components"].append({"id": "extra-copy", "npm": "es-toolkit@1.45.1"})
        self.inventory.write_text(json.dumps(inventory))
        self.assertEqual(self.run_watch(service)[0], 1)

    def test_katex_backport_is_bound_to_reviewed_bytes_and_one_advisory(self) -> None:
        inventory = json.loads((REPO / "compliance/inventory.json").read_bytes())
        inventory["components"] = [c for c in inventory["components"]
                                   if c["id"] in ("mermaid", "mermaid-package-katex-0.16.47")]
        owner = next(c for c in inventory["components"] if c["id"] == "mermaid")
        resource = next(f for f in owner["runtime_resources"] if f["name"] == "mermaid.min.js")
        target = self.dir / resource["path"]
        target.parent.mkdir(parents=True)
        shipped = (REPO / resource["path"]).read_bytes()
        target.write_bytes(shipped)
        self.inventory = self.dir / "compliance/inventory.json"
        self.inventory.parent.mkdir()
        self.inventory.write_text(json.dumps(inventory))
        advisory = "GHSA-238p-pmpm-9mq7"
        osv = FakeOSV({"katex": [advisory]})
        status, output = self.run_watch(osv)
        self.assertEqual(status, 0, output)
        self.assertIn("Verified backports: 1", output)
        self.assertIn("Accepted: 0", output)
        self.assertIn(f"| katex 0.16.47 (npm) | {advisory} |", output)
        self.assertEqual(self.run_watch(FakeOSV({"katex": [advisory, "GHSA-other"]}))[0], 1)

        target.unlink()
        self.assertEqual(self.run_watch(osv)[0], 1)
        target.write_bytes(shipped + b" ")
        self.assertEqual(self.run_watch(osv)[0], 1)
        target.write_bytes(shipped)
        original = resource["sha256"]
        resource["sha256"] = "0" * 64
        self.inventory.write_text(json.dumps(inventory))
        self.assertEqual(self.run_watch(osv)[0], 1)
        resource["sha256"] = original
        inventory["components"].append({"id": "second-copy", "npm": "katex@0.16.47"})
        self.inventory.write_text(json.dumps(inventory))
        self.assertEqual(self.run_watch(osv)[0], 1)

    def test_no_advisories_passes_and_lists_what_is_not_covered(self) -> None:
        status, output = self.run_watch(FakeOSV({}))
        self.assertEqual(status, 0, output)
        self.assertIn("Unaccepted advisories: **0**", output)
        self.assertIn("d2-native-go-amd64-memmove, expat, neon", output)

    def test_unaccepted_advisory_fails_and_names_component_and_cve(self) -> None:
        status, output = self.run_watch(FakeOSV({"stdlib": ["GO-2026-1"]}))
        self.assertEqual(status, 1)
        self.assertIn("| stdlib 1.24.6 (Go) | GO-2026-1 | CVE-2026-0001 | Problem \\| in GO-2026-1 |", output)

    def test_report_only_lists_advisories_but_passes_and_still_fails_on_errors(self) -> None:
        args = ["--inventory", str(self.inventory), "--accepted", str(self.accepted), "--report-only"]
        out = io.StringIO()
        with contextlib.redirect_stdout(out), contextlib.redirect_stderr(out):
            self.assertEqual(osv_watch.main(args, fetch=FakeOSV({"stdlib": ["GO-2026-1"]}), today=TODAY), 0)
            self.assertIn("GO-2026-1", out.getvalue())

            def broken(url: str, body: dict | None) -> dict:
                raise osv_watch.urllib.error.URLError("offline")
            self.assertEqual(osv_watch.main(args, fetch=broken, today=TODAY), 2)

    def test_every_page_of_results_is_read(self) -> None:
        status, output = self.run_watch(FakeOSV({"mermaid": ["GHSA-1"]}, paged={"mermaid": ["GHSA-2"]}))
        self.assertEqual(status, 1)
        self.assertIn("GHSA-1", output)
        self.assertIn("GHSA-2", output)

    def test_accepted_advisory_passes_until_its_review_date(self) -> None:
        entry = {"id": "GO-2026-1", "component": "d2-go-runtime", "reason": "not reachable", "review_by": "2027-01-01"}
        self.accepted.write_text(json.dumps({"accepted": [entry]}))
        status, output = self.run_watch(FakeOSV({"stdlib": ["GO-2026-1"]}))
        self.assertEqual(status, 0, output)
        self.assertIn("## Accepted", output)
        entry["review_by"] = "2026-12-10"
        self.accepted.write_text(json.dumps({"accepted": [entry]}))
        status, output = self.run_watch(FakeOSV({"stdlib": ["GO-2026-1"]}))
        self.assertEqual(status, 1)
        self.assertIn("acceptance expired on 2026-12-10", output)

    def test_stale_acceptance_is_reported(self) -> None:
        entry = {"id": "GHSA-old", "component": "mermaid", "reason": "fixed upstream", "review_by": "2027-01-01"}
        self.accepted.write_text(json.dumps({"accepted": [entry]}))
        status, output = self.run_watch(FakeOSV({}))
        self.assertEqual(status, 0)
        self.assertIn("GHSA-old (mermaid): no longer reported", output)

    def test_acceptance_covers_only_the_component_it_names(self) -> None:
        entry = {"id": "GO-2026-1", "component": "mermaid", "reason": "wrong component", "review_by": "2027-01-01"}
        self.accepted.write_text(json.dumps({"accepted": [entry]}))
        status, output = self.run_watch(FakeOSV({"stdlib": ["GO-2026-1"]}))
        self.assertEqual(status, 1)
        self.assertIn("GO-2026-1 (mermaid): no longer reported", output)

    def test_acceptance_must_be_reviewed_within_six_months(self) -> None:
        entry = {"id": "GO-2026-1", "component": "d2-go-runtime", "reason": "r", "review_by": "2099-01-01"}
        self.accepted.write_text(json.dumps({"accepted": [entry]}))
        status, output = self.run_watch(FakeOSV({}))
        self.assertEqual(status, 2)
        self.assertIn("the latest allowed is 2027-06-09", output)

    def test_nothing_to_look_up_is_an_error(self) -> None:
        self.inventory.write_text(json.dumps({"components": [{"id": "font", "kind": "font", "version": "1"}]}))
        status, output = self.run_watch(FakeOSV({}))
        self.assertEqual(status, 2)
        self.assertIn("nothing to look up", output)

    def test_table_cells_cannot_break_the_table_or_inject_html(self) -> None:
        self.assertEqual(osv_watch.one_line("a <b>|c\\\n d"), "a &lt;b&gt;\\|c\\\\ d")

    def test_incomplete_acceptance_or_failed_lookup_is_an_error_not_a_pass(self) -> None:
        self.accepted.write_text(json.dumps({"accepted": [{"id": "GO-2026-1"}]}))
        status, output = self.run_watch(FakeOSV({}))
        self.assertEqual(status, 2)
        self.assertIn("lacks component, reason, review_by", output)
        self.accepted.unlink()

        failures = [osv_watch.urllib.error.URLError("offline"),
                    osv_watch.http.client.IncompleteRead(b""), AttributeError("not a dict")]
        for failure in failures:
            with self.subTest(failure=type(failure).__name__):
                def broken(url: str, body: dict | None, failure: Exception = failure) -> dict:
                    raise failure
                status, output = self.run_watch(broken)
                self.assertEqual(status, 2)
                self.assertIn("could not run", output)

    def test_committed_inventory_and_accepted_list_load(self) -> None:
        inventory = json.loads((REPO / "compliance/inventory.json").read_text())
        queries, _ = osv_watch.build_queries(inventory)
        names = {(q.ecosystem, q.name) for q in queries}
        self.assertIn(("npm", "mermaid"), names)
        self.assertIn(("npm", "katex"), names)
        self.assertIn(("Go", "stdlib"), names)
        osv_watch.load_accepted(REPO / "compliance/osv-accepted.json", TODAY)


if __name__ == "__main__":
    unittest.main()
