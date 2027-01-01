#!/usr/bin/env python3
"""Check the components MostlyText ships against the OSV advisory database.

Dependabot only sees the versioned Swift packages in Package.resolved. Most of
what MostlyText bundles is invisible to it: Mermaid and its npm tree, KaTeX,
D2 (and the Go runtime inside its WebAssembly), Viz.js and others. They are
recorded in compliance/inventory.json with exact versions, so this script
reads the inventory, asks https://api.osv.dev about each one, and fails when
an applicable advisory has neither a byte-verified backport nor an unexpired
owner acceptance in compliance/osv-accepted.json. Both remain in the report.

It runs weekly on a Linux runner (.github/workflows/dependency-advisories.yml).
It is deliberately not part of compliance.yml, which needs no network access.

Every other component that carries code (forks pinned by revision, C libraries
such as Expat and libyaml, single source files) is listed as "not covered" so
it stays visible; check those by hand when their upstream publishes a fix.

Exit status: 0 nothing unaccepted, 1 unaccepted advisories, 2 lookup failed.
--report-only (used on pull requests) lists advisories but exits 0 for them.

Run: python3 compliance/tools/osv_watch.py
"""

from __future__ import annotations

import argparse
import datetime as dt
import hashlib
import http.client
import json
import os
import re
import sys
import urllib.error
import urllib.request
from dataclasses import dataclass
from pathlib import Path
from typing import Callable

REPO = Path(__file__).resolve().parents[2]
API = "https://api.osv.dev/v1"
BATCH_LIMIT = 1000
MAX_ACCEPTANCE = dt.timedelta(days=180)  # an acceptance must be looked at again within this

# Inventory components whose version isn't an npm spec or a plain SwiftPM
# release, mapped to the OSV package that tracks the same code.
MAPPED = {
    "d2-go-runtime": ("Go", "stdlib"),          # Go runtime in the native Quick Look archive
    "d2-browser-go-runtime": ("Go", "stdlib"),  # Go runtime compiled into d2.wasm
    "tree-sitter": ("crates.io", "tree-sitter"),  # fork of the C core; crate shares it
}
SEMVER = re.compile(r"^v?(\d+\.\d+\.\d+)$")
ANY_SEMVER = re.compile(r"(\d+\.\d+\.\d+)")
# An npm tarball URL: https://registry.npmjs.org/<name>/-/<file>-<version>.tgz
NPM_TARBALL = re.compile(r"https://registry\.npmjs\.org/((?:@[^/]+/)?[^/]+)/-/[^/]+-(\d+\.\d+\.\d+[^/]*)\.tgz")
# A Go module version inside free text, such as "publisher source-build input v0.35.0".
GO_VERSION = re.compile(r"(?:^|\s)v(\d+\.\d+\.\d+(?:-[0-9A-Za-z.-]+)?)(?:\+incompatible)?(?:\s|$)")
# Go module paths start with a host name; a /blob/ URL is a single source file, not a module.
GO_MODULE = re.compile(r"https://((?:github\.com|golang\.org|oss\.terrastruct\.com|gopkg\.in)/[^#?]+?)/?")
# Inventory ids of Go modules compiled into the D2 renderer.
GO_MODULE_IDS = ("d2-build-", "d2-browser-build-", "d2-native-")
# Kinds that carry no code (fonts, data files) aren't expected to have advisories.
NO_CODE_KINDS = {"font", "data"}


@dataclass(frozen=True)
class Query:
    ecosystem: str
    name: str
    version: str
    components: tuple[str, ...] = ()

    def label(self) -> str:
        return f"{self.name} {self.version} ({self.ecosystem})"

    def body(self) -> dict:
        return {"package": {"ecosystem": self.ecosystem, "name": self.name}, "version": self.version}


def github_name(url: str | None) -> str | None:
    match = re.fullmatch(r"https://(github\.com/[^/]+/[^/]+?)(?:\.git)?/?", url or "")
    return match.group(1) if match else None


def package_for(component: dict) -> tuple[str, str, str] | None:
    """The OSV (ecosystem, name, version) that tracks this component, if any."""
    cid, version = component["id"], str(component.get("version", ""))
    upstream = str(component.get("upstream") or "")
    if component.get("npm"):
        name, _, npm_version = component["npm"].rpartition("@")
        return ("npm", name, npm_version) if name and npm_version else None
    if cid in MAPPED:
        match = ANY_SEMVER.search(version)
        return (*MAPPED[cid], match.group(1)) if match else None
    if match := NPM_TARBALL.fullmatch(upstream):
        return ("npm", match.group(1), match.group(2))
    if component.get("kind") == "swiftpm":
        match, name = SEMVER.match(version), github_name(upstream)
        return ("SwiftURL", name, match.group(1)) if match and name else None
    module, go_version = GO_MODULE.fullmatch(upstream), GO_VERSION.search(version)
    if cid.startswith(GO_MODULE_IDS) and module and go_version and "/blob/" not in upstream:
        return ("Go", module.group(1), go_version.group(1))
    return None


def build_queries(inventory: dict) -> tuple[list[Query], list[str]]:
    """Return the OSV queries and the ids of components that can't be checked."""
    owners: dict[tuple[str, str, str], list[str]] = {}
    uncovered: list[str] = []
    for component in inventory["components"]:
        package = package_for(component)
        if package:
            owners.setdefault(package, []).append(component["id"])
        elif component.get("kind") not in NO_CODE_KINDS:
            uncovered.append(component["id"])
    queries = [Query(*package, tuple(ids)) for package, ids in owners.items()]
    return queries, sorted(uncovered)


Fetch = Callable[[str, dict | None], dict]


def http_fetch(url: str, body: dict | None) -> dict:
    data = json.dumps(body).encode() if body is not None else None
    request = urllib.request.Request(url, data=data, method="POST" if data else "GET",
                                     headers={"Content-Type": "application/json",
                                              "User-Agent": "mostlytext-osv-watch"})
    with urllib.request.urlopen(request, timeout=60) as response:
        return json.load(response)


def advisory_ids(queries: list[Query], fetch: Fetch) -> dict[Query, set[str]]:
    found: dict[Query, set[str]] = {}
    for start in range(0, len(queries), BATCH_LIMIT):
        chunk = queries[start:start + BATCH_LIMIT]
        results = fetch(f"{API}/querybatch", {"queries": [q.body() for q in chunk]}).get("results", [])
        if len(results) != len(chunk):
            raise ValueError("OSV returned a different number of results than queries")
        for query, result in zip(chunk, results):
            ids = {v["id"] for v in result.get("vulns", [])}
            token = result.get("next_page_token")
            while token:
                page = fetch(f"{API}/query", {**query.body(), "page_token": token})
                ids |= {v["id"] for v in page.get("vulns", [])}
                token = page.get("next_page_token")
            if ids:
                found[query] = ids
    return found


def load_accepted(path: Path, today: dt.date) -> tuple[dict[str, list[dict]], list[str]]:
    """Accepted advisories still within their review date, and notes on the rest."""
    if not path.exists():
        return {}, []
    entries = json.loads(path.read_text(encoding="utf-8")).get("accepted", [])
    current, notes = {}, []
    for entry in entries:
        missing = [key for key in ("id", "component", "reason", "review_by") if not entry.get(key)]
        if missing:
            raise ValueError(f"accepted entry {entry.get('id', '?')} lacks {', '.join(missing)}")
        review_by = dt.date.fromisoformat(entry["review_by"])
        if review_by > today + MAX_ACCEPTANCE:
            raise ValueError(f"accepted entry {entry['id']} is reviewed after {review_by}; "
                             f"the latest allowed is {today + MAX_ACCEPTANCE}")
        if review_by < today:
            notes.append(f"{entry['id']}: acceptance expired on {entry['review_by']}; review it again")
        else:
            current.setdefault(entry["id"], []).append(entry)
    return current, notes


def one_line(text: str) -> str:
    """One Markdown table cell: no line breaks, and nothing that ends the cell or reads as HTML."""
    text = " ".join(str(text).split())[:160]
    for char, escaped in (("\\", "\\\\"), ("|", "\\|"), ("<", "&lt;"), (">", "&gt;")):
        text = text.replace(char, escaped)
    return text


def is_accepted(query: Query, vid: str, accepted: dict[str, list[dict]], inventory: dict, root: Path) -> bool:
    """A current decision must name the component and satisfy any limits on the approved artifact."""
    if not any(entry["component"] in query.components for entry in accepted.get(vid, [])):
        return False
    if vid == "GHSA-mc5p-3gj7-h877":
        # The source-map review covers one copy in one bundle. Keep this pin
        # independent of the KaTeX backport when updating either review.
        reviewed = "a0ac2c6e4db4a1a3e4ef6b37a4ba99b0e50ac0381320fbad962fa26d219d30b6"
        return (query == Query("npm", "es-toolkit", "1.45.1", ("mermaid-package-es-toolkit-1.45.1",)) and
                matches_mermaid_bundle(inventory, root, reviewed))
    return True


def verified_katex_backport(query: Query, vid: str, inventory: dict, root: Path) -> bool:
    """Match only the reviewed Mermaid artifact and the one upstream KaTeX fix.

    Keep querying 0.16.47. Any additional copy, changed bytes, or new advisory
    needs review. The splices are documented in mermaid-remedies/katex.md.
    """
    if (vid != "GHSA-238p-pmpm-9mq7" or
            query != Query("npm", "katex", "0.16.47", ("mermaid-package-katex-0.16.47",))):
        return False
    fixed = "a0ac2c6e4db4a1a3e4ef6b37a4ba99b0e50ac0381320fbad962fa26d219d30b6"
    return matches_mermaid_bundle(inventory, root, fixed)


def matches_mermaid_bundle(inventory: dict, root: Path, expected_sha256: str) -> bool:
    """Verify both inventory records and the file on disk against the reviewed digest."""
    owners = [c for c in inventory["components"] if c["id"] == "mermaid"]
    if len(owners) != 1 or owners[0].get("npm") != "mermaid@11.17.2":
        return False
    path = "MacDown2/Packages/MacDownKit/Sources/DiagramRendering/Resources/mermaid.min.js"
    for key in ("files", "runtime_resources"):
        records = [f for f in owners[0].get(key, []) if f.get("path") == path]
        if len(records) != 1 or records[0].get("sha256") != expected_sha256:
            return False
    resource = root / path
    return (resource.is_file() and not resource.is_symlink() and
            hashlib.sha256(resource.read_bytes()).hexdigest() == expected_sha256)


def report(found: dict[Query, set[str]], details: dict[str, dict], accepted: dict[str, list[dict]],
           notes: list[str], uncovered: list[str], checked: int, inventory: dict, root: Path) -> tuple[str, int]:
    open_rows, accepted_rows, fixed_rows = [], [], []
    for query in sorted(found, key=Query.label):
        for vid in sorted(found[query]):
            info = details.get(vid, {})
            aliases = ", ".join(a for a in info.get("aliases", []) if a.startswith("CVE-")) or "-"
            row = f"| {query.label()} | {vid} | {aliases} | {one_line(info.get('summary') or info.get('details', ''))} |"
            if verified_katex_backport(query, vid, inventory, root):
                fixed_rows.append(row)
            elif is_accepted(query, vid, accepted, inventory, root):
                accepted_rows.append(row)
            else:
                open_rows.append(row)
    used = {(entry["id"], entry["component"]) for query, ids in found.items() for vid in ids
            for entry in accepted.get(vid, []) if entry["component"] in query.components}
    stale = sorted(f"{entry['id']} ({entry['component']})" for entries in accepted.values()
                   for entry in entries if (entry["id"], entry["component"]) not in used)
    lines = [f"# OSV advisory check", "",
             f"Checked {checked} packages. Unaccepted advisories: **{len(open_rows)}**. "
             f"Accepted: {len(accepted_rows)}. Verified backports: {len(fixed_rows)}.", ""]
    header = ["| Component | Advisory | CVE | Summary |", "| --- | --- | --- | --- |"]
    if open_rows:
        lines += ["## Needs a decision", "", *header, *open_rows, ""]
    if fixed_rows:
        lines += ["## Verified backports", "", *header, *fixed_rows, "",
                  "See compliance/evidence/mermaid-remedies/katex.md for the exact shipped patch.", ""]
    if accepted_rows:
        lines += ["## Accepted", "", *header, *accepted_rows, ""]
    if notes or stale:
        lines += ["## Accepted list", ""]
        lines += [f"- {note}" for note in notes]
        lines += [f"- {vid}: no longer reported; remove it from osv-accepted.json" for vid in stale]
        lines.append("")
    lines += [f"## Not covered by OSV ({len(uncovered)}, check by hand)", "",
              "<details><summary>Components OSV can't look up</summary>", "",
              ", ".join(uncovered) or "none", "", "</details>", ""]
    return "\n".join(lines), (1 if open_rows else 0)


def main(argv: list[str] | None = None, fetch: Fetch = http_fetch, today: dt.date | None = None) -> int:
    parser = argparse.ArgumentParser(description=__doc__.split("\n\n")[0])
    parser.add_argument("--inventory", type=Path, default=REPO / "compliance/inventory.json")
    parser.add_argument("--accepted", type=Path, default=REPO / "compliance/osv-accepted.json")
    parser.add_argument("--report-only", action="store_true",
                        help="list unaccepted advisories but exit 0; a failed lookup still exits 2")
    args = parser.parse_args(argv)
    today = today or dt.datetime.now(dt.timezone.utc).date()
    try:
        inventory = json.loads(args.inventory.read_text(encoding="utf-8"))
        accepted, notes = load_accepted(args.accepted, today)
        queries, uncovered = build_queries(inventory)
        if not queries:
            raise ValueError("the inventory gave nothing to look up")
        found = advisory_ids(queries, fetch)
        details = {vid: fetch(f"{API}/vulns/{vid}", None) for ids in found.values() for vid in sorted(ids)}
        text, status = report(found, details, accepted, notes, uncovered, len(queries),
                              inventory, args.inventory.resolve().parent.parent)
    except (OSError, ValueError, KeyError, TypeError, AttributeError,
            http.client.HTTPException, urllib.error.URLError) as error:
        print(f"OSV check could not run: {error}", file=sys.stderr)
        return 2
    print(text)
    summary = os.environ.get("GITHUB_STEP_SUMMARY")
    if summary:
        with open(summary, "a", encoding="utf-8") as handle:
            handle.write(text + "\n")
    return 0 if args.report_only else status


if __name__ == "__main__":
    sys.exit(main())
