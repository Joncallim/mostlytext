#!/usr/bin/env python3
"""Check the components MostlyText ships against the OSV advisory database.

Dependabot only sees the versioned Swift packages in Package.resolved. Most of
what MostlyText bundles is invisible to it: Mermaid and its npm tree, KaTeX,
D2 (and the Go runtime inside its WebAssembly), Viz.js and others. They are
recorded in compliance/inventory.json with exact versions, so this script
reads the inventory, asks https://api.osv.dev about each one, and fails when
an advisory applies that hasn't been accepted in compliance/osv-accepted.json.

It runs weekly on a Linux runner (.github/workflows/dependency-advisories.yml).
It is deliberately not part of compliance.yml, which needs no network access.

Components it can't map to an OSV package (forks pinned by revision, C
libraries such as Expat and libyaml) are listed as "not covered" so they stay
visible; check those by hand when their upstream publishes a fix.

Exit status: 0 nothing unaccepted, 1 unaccepted advisories, 2 lookup failed.

Run: python3 compliance/tools/osv_watch.py
"""

from __future__ import annotations

import argparse
import datetime as dt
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

# Inventory components whose version isn't an npm spec or a plain SwiftPM
# release, mapped to the OSV package that tracks the same code.
MAPPED = {
    "d2-go-runtime": ("Go", "stdlib"),          # runtime compiled into d2.wasm
    "tree-sitter": ("crates.io", "tree-sitter"),  # fork of the C core; crate shares it
}
SEMVER = re.compile(r"^v?(\d+\.\d+\.\d+)$")
ANY_SEMVER = re.compile(r"(\d+\.\d+\.\d+)")


@dataclass(frozen=True)
class Query:
    component: str
    ecosystem: str
    name: str
    version: str

    def label(self) -> str:
        return f"{self.name} {self.version} ({self.ecosystem})"

    def body(self) -> dict:
        return {"package": {"ecosystem": self.ecosystem, "name": self.name}, "version": self.version}


def github_name(url: str | None) -> str | None:
    match = re.fullmatch(r"https://(github\.com/[^/]+/[^/]+?)(?:\.git)?/?", url or "")
    return match.group(1) if match else None


def build_queries(inventory: dict) -> tuple[list[Query], list[str]]:
    """Return the OSV queries and the ids of components that can't be checked."""
    queries: dict[tuple[str, str, str], Query] = {}
    uncovered: list[str] = []
    for component in inventory["components"]:
        cid, version = component["id"], str(component.get("version", ""))
        query = None
        if component.get("npm"):
            name, _, npm_version = component["npm"].rpartition("@")
            if name and npm_version:
                query = Query(cid, "npm", name, npm_version)
        elif cid in MAPPED:
            match = ANY_SEMVER.search(version)
            if match:
                query = Query(cid, *MAPPED[cid], match.group(1))
        elif component.get("kind") == "swiftpm":
            match, name = SEMVER.match(version), github_name(component.get("upstream"))
            if match and name:
                query = Query(cid, "SwiftURL", name, match.group(1))
        if query:
            queries.setdefault((query.ecosystem, query.name, query.version), query)
        elif component.get("kind") in {"swiftpm", "embedded", "vendored-source", "vendored-bundle"}:
            uncovered.append(cid)
    return list(queries.values()), sorted(uncovered)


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


def load_accepted(path: Path, today: dt.date) -> tuple[dict[str, dict], list[str]]:
    """Accepted advisories still within their review date, and notes on the rest."""
    if not path.exists():
        return {}, []
    entries = json.loads(path.read_text(encoding="utf-8")).get("accepted", [])
    current, notes = {}, []
    for entry in entries:
        missing = [key for key in ("id", "component", "reason", "review_by") if not entry.get(key)]
        if missing:
            raise ValueError(f"accepted entry {entry.get('id', '?')} lacks {', '.join(missing)}")
        if dt.date.fromisoformat(entry["review_by"]) < today:
            notes.append(f"{entry['id']}: acceptance expired on {entry['review_by']}; review it again")
        else:
            current[entry["id"]] = entry
    return current, notes


def one_line(text: str) -> str:
    return " ".join(str(text).split()).replace("|", "/")[:160]


def report(found: dict[Query, set[str]], details: dict[str, dict], accepted: dict[str, dict],
           notes: list[str], uncovered: list[str], checked: int) -> tuple[str, int]:
    open_rows, accepted_rows = [], []
    for query in sorted(found, key=Query.label):
        for vid in sorted(found[query]):
            info = details.get(vid, {})
            aliases = ", ".join(a for a in info.get("aliases", []) if a.startswith("CVE-")) or "-"
            row = f"| {query.label()} | {vid} | {aliases} | {one_line(info.get('summary') or info.get('details', ''))} |"
            (accepted_rows if vid in accepted else open_rows).append(row)
    seen = {vid for ids in found.values() for vid in ids}
    stale = sorted(set(accepted) - seen)
    lines = [f"# OSV advisory check", "",
             f"Checked {checked} components. Unaccepted advisories: **{len(open_rows)}**. "
             f"Accepted: {len(accepted_rows)}.", ""]
    header = ["| Component | Advisory | CVE | Summary |", "| --- | --- | --- | --- |"]
    if open_rows:
        lines += ["## Needs a decision", "", *header, *open_rows, ""]
    if accepted_rows:
        lines += ["## Accepted", "", *header, *accepted_rows, ""]
    if notes or stale:
        lines += ["## Accepted list", ""]
        lines += [f"- {note}" for note in notes]
        lines += [f"- {vid}: no longer reported; remove it from osv-accepted.json" for vid in stale]
        lines.append("")
    lines += ["## Not covered by OSV (check by hand)", "", ", ".join(uncovered) or "none", ""]
    return "\n".join(lines), (1 if open_rows else 0)


def main(argv: list[str] | None = None, fetch: Fetch = http_fetch, today: dt.date | None = None) -> int:
    parser = argparse.ArgumentParser(description=__doc__.split("\n\n")[0])
    parser.add_argument("--inventory", type=Path, default=REPO / "compliance/inventory.json")
    parser.add_argument("--accepted", type=Path, default=REPO / "compliance/osv-accepted.json")
    args = parser.parse_args(argv)
    today = today or dt.datetime.now(dt.timezone.utc).date()
    try:
        inventory = json.loads(args.inventory.read_text(encoding="utf-8"))
        accepted, notes = load_accepted(args.accepted, today)
        queries, uncovered = build_queries(inventory)
        found = advisory_ids(queries, fetch)
        details = {vid: fetch(f"{API}/vulns/{vid}", None) for ids in found.values() for vid in sorted(ids)}
    except (OSError, ValueError, KeyError, urllib.error.URLError) as error:
        print(f"OSV check could not run: {error}", file=sys.stderr)
        return 2
    text, status = report(found, details, accepted, notes, uncovered, len(queries))
    print(text)
    summary = os.environ.get("GITHUB_STEP_SUMMARY")
    if summary:
        with open(summary, "a", encoding="utf-8") as handle:
            handle.write(text + "\n")
    return status


if __name__ == "__main__":
    sys.exit(main())
