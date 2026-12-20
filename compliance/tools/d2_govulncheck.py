#!/usr/bin/env python3
"""Run govulncheck on the D2 renderer's Go sources, as MostlyText builds them.

The weekly OSV check (osv_watch.py) matches module and Go versions only, so it
reports every advisory against a version that ships, whether or not the D2
renderer can reach the vulnerable function. govulncheck reads the source and
builds a call graph, so it can say which of those advisories are called.

There are two D2 builds, and each is checked separately:

- browser: d2.wasm, built from ./d2js with GOOS=js GOARCH=wasm, Go 1.27.5 and
  the module versions in compliance/evidence/d2-browser-go-1.27/go-mod.patch.
- native: libd2.a for Quick Look, built from the bridge in
  compliance/evidence/d2-native-go-1.27/bridge with Go 1.27.5, cgo and
  GOOS=darwin, for arm64 and amd64. cgo needs Apple clang, so this
  configuration runs only on macOS.

The D2 source is the preferred source in the published revision 9 source offer
(the archive named in d2-browser-go-1.27/successor.json, checked against its
SHA-256), with the patched Chroma sibling and the module overrides that the
build recipes use. Modules come from proxy.golang.org and are checked against
the committed go.sum files. Go toolchains come from proxy.golang.org's
golang.org/toolchain module, checked against the digests below. Both scans apply the reviewed go.mod change from revision 10. These are
Go call-graph checks using the official SDK, not binary reproduction. The
Go SDK overlays and the embedded Dagre JavaScript are verified separately
by the combined source replay and are not modelled by this scanner.

govulncheck cannot match advisories against a module that a replace directive
points at a local directory (Chroma, Goja, go-colorful, csscolorparser and D2
itself). The report lists any OSV advisory on those components separately.

With --osv the report also looks up the open OSV advisories on the D2 Go rows
of compliance/inventory.json, as osv_watch.py does, and says for each one
whether govulncheck found it called, imported but not called, required but not
imported, or not at all.

The script exits 0 when the scan ran, whatever it found, and 2 when it could
not run. It never edits compliance/osv-accepted.json.

Run: python3 compliance/tools/d2_govulncheck.py --config browser --work /tmp/d2vc --osv
"""

from __future__ import annotations

import argparse
import datetime as dt
import hashlib
import http.client
import io
import json
import os
import platform
import shutil
import subprocess
import sys
import tarfile
import urllib.error
import urllib.request
import zipfile
from pathlib import Path

REPO = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(Path(__file__).resolve().parent))
import osv_watch  # noqa: E402

SUCCESSOR = REPO / "compliance/evidence/d2-browser-go-1.27/successor.json"
GO_MOD_PATCH = REPO / "compliance/evidence/d2-browser-go-1.27/go-mod.patch"
BRIDGE = REPO / "compliance/evidence/d2-native-go-1.27/bridge"
CHROMA_PATCH = REPO / "compliance/evidence/d2-font-replacement/chroma-liberation-mono.patch"
CHROMA_PATCHED_SHA256 = "955ccc3be32e9d7a1b017ad9cb3cb895bad868bf38e9e9ecdacee864e7ab5056"
OFFER_URL = ("https://github.com/Joncallim/mostlytext-site/releases/download/"
             "mostlytext-source-1.0.0-r9/mostlytext-1.0.0-r9-d2-source.tar.gz")
PROXY = "https://proxy.golang.org"
GOVULNCHECK = "golang.org/x/vuln/cmd/govulncheck@v1.11.0"
# govulncheck v1.11.0 needs Go 1.26 or later to build; it then runs with the
# configuration's own Go, whose standard library version is what it checks.
BUILD_GO = "1.27.5"
TOOLCHAINS = {  # golang.org/toolchain module ZIP SHA-256 from proxy.golang.org
    ("1.24.6", "linux-amd64"): "e7f0fd16d1b06c716162a0938744bb7ebf7edbc3248d42432271a1b5c1fde1ce",
    ("1.24.6", "darwin-arm64"): "2e02d2c30d2330f22e459fe004ac726a3730d7b39b54c97d8d094eb963d50fff",
    ("1.27.5", "linux-amd64"): "4759eb3a2fe575e774414e1d470f4ba6306dabcd41721064d788ef09836a1476",
    ("1.27.5", "darwin-arm64"): "1d2284c0d7ad8581c9013f112bbcf7d5d920bb1eaaf81c504acc11f0b9d536a0",
}
NATIVE_REPLACES = """
replace github.com/lucasb-eyer/go-colorful => ../d2-source/module-overrides/go-colorful

replace github.com/mazznoer/csscolorparser => ../d2-source/module-overrides/csscolorparser

replace github.com/dop251/goja => ../d2-source/module-overrides/goja

replace oss.terrastruct.com/d2 => ../d2-source
replace github.com/alecthomas/chroma/v2 => ../chroma-v2.14.0
"""
CONFIGS = {
    "browser": {
        "go": "1.27.5",
        "dir": "d2-source",
        "pattern": "./d2js",
        "targets": [{"GOOS": "js", "GOARCH": "wasm", "CGO_ENABLED": "0"}],
        "inventory": lambda cid: cid.startswith(("d2-browser-", "d2-build-")),
    },
    "native": {
        "go": BUILD_GO,
        "dir": "bridge",
        "pattern": ".",
        "targets": [
            {"GOOS": "darwin", "GOARCH": "arm64", "CGO_ENABLED": "1", "CC": "clang -arch arm64",
             "MACOSX_DEPLOYMENT_TARGET": "26.0"},
            {"GOOS": "darwin", "GOARCH": "amd64", "CGO_ENABLED": "1", "CC": "clang -arch x86_64",
             "MACOSX_DEPLOYMENT_TARGET": "26.0"},
        ],
        "inventory": lambda cid: cid.startswith(("d2-build-", "d2-native-")) or cid == "d2-go-runtime"
        or (cid.startswith("d2-browser-build-") and cid != "d2-browser-build-github.com-andybalholm-brotli"),
    },
}
# Modules that both builds take from a local directory, so govulncheck can't match them.
LOCAL_MODULES = {
    "github.com/alecthomas/chroma/v2", "github.com/dop251/goja", "github.com/lucasb-eyer/go-colorful",
    "github.com/mazznoer/csscolorparser", "oss.terrastruct.com/d2",
}
LEVELS = ("not reported", "required, not imported", "imported, not called", "called")


# --- fetching and preparing ---------------------------------------------------------------

def sha256(path: Path) -> str:
    digest = hashlib.sha256()
    with path.open("rb") as handle:
        for block in iter(lambda: handle.read(1 << 20), b""):
            digest.update(block)
    return digest.hexdigest()


def fetch(url: str, dest: Path, expected: str) -> Path:
    """Download url to dest unless a file with the expected digest is there already."""
    if dest.exists() and sha256(dest) == expected:
        return dest
    dest.parent.mkdir(parents=True, exist_ok=True)
    partial = dest.with_suffix(dest.suffix + ".part")
    request = urllib.request.Request(url, headers={"User-Agent": "mostlytext-d2-govulncheck"})
    with urllib.request.urlopen(request, timeout=600) as response, partial.open("wb") as out:
        shutil.copyfileobj(response, out)
    actual = sha256(partial)
    if actual != expected:
        partial.unlink()
        raise ValueError(f"{url}: SHA-256 {actual}, expected {expected}")
    partial.replace(dest)
    return dest


def host_platform() -> str:
    system, machine = platform.system().lower(), platform.machine().lower()
    arch = {"x86_64": "amd64", "amd64": "amd64", "arm64": "arm64", "aarch64": "arm64"}.get(machine, machine)
    return f"{system}-{arch}"


def safe_extract_zip(archive: Path, dest: Path) -> None:
    with zipfile.ZipFile(archive) as zf:
        for member in zf.infolist():
            target = (dest / member.filename).resolve()
            if not target.is_relative_to(dest.resolve()):
                raise ValueError(f"{archive}: member outside the destination: {member.filename}")
        zf.extractall(dest)


def safe_extract_tar(archive: Path | io.BytesIO, dest: Path, strip: int = 0) -> None:
    opener = tarfile.open(fileobj=archive) if isinstance(archive, io.BytesIO) else tarfile.open(archive)
    with opener as tf:
        members = []
        for member in tf.getmembers():
            parts = Path(member.name).parts[strip:]
            if not parts:
                continue
            if member.issym() or member.islnk() or member.isdev():
                raise ValueError(f"unexpected link or device in source archive: {member.name}")
            member.name = str(Path(*parts))
            members.append(member)
        tf.extractall(dest, members=members, filter="data")


def toolchain(version: str, cache: Path, work: Path) -> Path:
    """Return GOROOT for an official Go toolchain from proxy.golang.org."""
    plat = host_platform()
    expected = TOOLCHAINS.get((version, plat))
    if not expected:
        raise ValueError(f"no pinned Go {version} toolchain for {plat}")
    name = f"v0.0.1-go{version}.{plat}"
    archive = fetch(f"{PROXY}/golang.org/toolchain/@v/{name}.zip", cache / f"go{version}.{plat}.zip", expected)
    root = work / f"go{version}"
    goroot = root / f"golang.org/toolchain@{name}"
    if not (goroot / "bin/go").exists():
        shutil.rmtree(root, ignore_errors=True)
        safe_extract_zip(archive, root)
        for sub in ("bin", "pkg/tool"):  # ZIP members carry no mode bits
            for path in (goroot / sub).rglob("*"):
                if path.is_file():
                    path.chmod(0o755)
    return goroot


def go_env(goroot: Path, work: Path, extra: dict[str, str] | None = None) -> dict[str, str]:
    env = {
        "PATH": f"{goroot / 'bin'}{os.pathsep}/usr/bin{os.pathsep}/bin",
        "HOME": str(work / "home"),
        "GOROOT": str(goroot),
        "GOPATH": str(work / "gopath"),
        "GOMODCACHE": str(work / "modcache"),
        "GOCACHE": str(work / "gocache"),
        "GOTOOLCHAIN": "local",
        "GOFLAGS": "-mod=readonly",
        "GOWORK": "off",
        "GOENV": "off",
        "GOTELEMETRY": "off",
    }
    for key in ("HTTPS_PROXY", "https_proxy", "SSL_CERT_FILE", "TMPDIR"):
        if key in os.environ:
            env[key] = os.environ[key]
    (work / "home").mkdir(parents=True, exist_ok=True)
    env.update(extra or {})
    return env


def prepare_source(config: str, cache: Path, work: Path) -> Path:
    """Unpack the preferred D2 source and the build's overlays; return the package directory."""
    successor = json.loads(SUCCESSOR.read_text(encoding="utf-8"))
    offer = fetch(OFFER_URL, cache / successor["source"]["offer"], successor["source"]["offer_sha256"])
    chroma = next(m for m in successor["wasm_modules"] if m["module"] == "github.com/alecthomas/chroma/v2")
    chroma_zip = fetch(f"{PROXY}/github.com/alecthomas/chroma/v2/@v/{chroma['version']}.zip",
                       cache / "chroma-v2.14.0.zip", chroma["zip_sha256"])
    tree = work / config
    shutil.rmtree(tree, ignore_errors=True)
    tree.mkdir(parents=True)
    with tarfile.open(offer) as outer:
        inner = outer.extractfile("preferred-source/mostlytext-d2-source.tar.gz")
        if inner is None:
            raise ValueError("source offer has no preferred-source/mostlytext-d2-source.tar.gz")
        safe_extract_tar(io.BytesIO(inner.read()), tree / "d2-source", strip=1)
    staging = tree / "chroma-zip"
    safe_extract_zip(chroma_zip, staging)
    (staging / f"github.com/alecthomas/chroma/v2@{chroma['version']}").rename(tree / "chroma-v2.14.0")
    shutil.rmtree(staging)
    for path in (tree / "chroma-v2.14.0").rglob("*"):
        path.chmod(0o755 if path.is_dir() else 0o644)
    subprocess.run(["patch", "-s", "-p1", "-i", str(CHROMA_PATCH)], cwd=tree / "chroma-v2.14.0", check=True)
    if sha256(tree / "chroma-v2.14.0/formatters/svg/font_liberation_mono.go") != CHROMA_PATCHED_SHA256:
        raise ValueError("patched Chroma font source differs from the reviewed result")
    subprocess.run(["patch", "-s", "-p1", "-i", str(GO_MOD_PATCH)], cwd=tree / "d2-source", check=True)
    if config == "browser":
        return tree / "d2-source"
    bridge = tree / "bridge"
    bridge.mkdir()
    receipt = json.loads((BRIDGE.parent / "native-replay.json").read_bytes())
    for name in ("main.go", "go.mod", "go.sum"):
        if sha256(BRIDGE / name) != receipt["native_bridge"][name]:
            raise ValueError(f"native bridge differs from the shipped input: {name}")
        shutil.copyfile(BRIDGE / name, bridge / name)
    with (bridge / "go.mod").open("a", encoding="utf-8") as handle:
        handle.write(NATIVE_REPLACES)
    return bridge


def build_govulncheck(cache: Path, work: Path) -> Path:
    goroot = toolchain(BUILD_GO, cache, work)
    gobin = work / "bin"
    env = go_env(goroot, work, {"GOBIN": str(gobin), "GOFLAGS": ""})
    subprocess.run([str(goroot / "bin/go"), "install", GOVULNCHECK], env=env, check=True)
    return gobin / "govulncheck"


def run_govulncheck(binary: Path, goroot: Path, package_dir: Path, pattern: str,
                    target: dict[str, str], work: Path, db: str | None = None) -> list[dict]:
    env = go_env(goroot, work, target)
    command = [str(binary), "-format", "json", *(["-db", db] if db else []), pattern]
    result = subprocess.run(command, cwd=package_dir, env=env, capture_output=True, text=True)
    if result.returncode != 0:
        raise ValueError(f"govulncheck failed for {target['GOOS']}/{target['GOARCH']} "
                         f"(exit {result.returncode}):\n{result.stderr.strip()}")
    return parse_stream(result.stdout)


# --- reading govulncheck output -----------------------------------------------------------

def parse_stream(text: str) -> list[dict]:
    """Split govulncheck's JSON output, a stream of concatenated objects, into messages."""
    decoder, messages, index = json.JSONDecoder(), [], 0
    while True:
        while index < len(text) and text[index].isspace():
            index += 1
        if index >= len(text):
            return messages
        message, index = decoder.raw_decode(text, index)
        messages.append(message)


def finding_level(finding: dict) -> int:
    trace = finding.get("trace") or [{}]
    frame = trace[0]
    if frame.get("function"):
        return 3
    if frame.get("package"):
        return 2
    return 1


def frame_name(frame: dict) -> str:
    name = frame.get("function", "")
    if frame.get("receiver"):
        name = f"{frame['receiver'].lstrip('*')}.{name}"
    return f"{frame.get('package', frame.get('module', ''))}.{name}".rstrip(".")


def summarise(messages: list[dict]) -> dict:
    """Reduce one govulncheck run to {config, results: {osv id: {level, module, example, aliases}}}."""
    osvs = {m["osv"]["id"]: m["osv"] for m in messages if "osv" in m}
    config = next((m["config"] for m in messages if "config" in m), {})
    results: dict[str, dict] = {}
    for message in messages:
        finding = message.get("finding")
        if not finding:
            continue
        vid, level = finding["osv"], finding_level(finding)
        entry = results.setdefault(vid, {"level": 0, "aliases": sorted(osvs.get(vid, {}).get("aliases", [])),
                                         "summary": osvs.get(vid, {}).get("summary", "")})
        trace = finding.get("trace") or [{}]
        entry.setdefault("module", trace[0].get("module", ""))
        entry.setdefault("version", trace[0].get("version", ""))
        if level > entry["level"]:
            entry["level"] = level
            entry["fixed_version"] = finding.get("fixed_version", "")
            if level == 3:
                entry["example"] = " → ".join(frame_name(f) for f in reversed(trace))
    return {"scanner": config.get("scanner_version", ""), "db": config.get("db", ""),
            "go_version": config.get("go_version", ""), "results": results}


def merge_targets(runs: dict[str, dict]) -> dict[str, dict]:
    """Combine per-target results: the highest level wins, and per-target levels are kept."""
    merged: dict[str, dict] = {}
    for target, run in runs.items():
        for vid, entry in run["results"].items():
            into = merged.setdefault(vid, {**entry, "targets": {}})
            into["targets"][target] = entry["level"]
            if entry["level"] > into["level"]:
                into.update({k: v for k, v in entry.items() if k != "targets"})
    return merged


# --- matching OSV findings --------------------------------------------------------------------

def open_go_advisories(inventory: dict, belongs, fetch_json=osv_watch.http_fetch) -> dict[str, dict]:
    """Open OSV advisories on this configuration's Go rows: {id: {components, aliases}}."""
    queries = [q for q in osv_watch.build_queries(inventory)[0]
               if q.ecosystem == "Go" and any(belongs(c) for c in q.components)]
    found = osv_watch.advisory_ids(queries, fetch_json)
    advisories: dict[str, dict] = {}
    for query, ids in found.items():
        for vid in ids:
            entry = advisories.setdefault(vid, {"packages": set(), "aliases": set()})
            entry["packages"].add(f"{query.name} {query.version}")
    for vid, entry in advisories.items():
        details = fetch_json(f"{osv_watch.API}/vulns/{vid}", None)
        entry["aliases"] = set(details.get("aliases", [])) | set(details.get("related", []))
        entry["summary"] = osv_watch.one_line(details.get("summary") or details.get("details", ""))
    return advisories


def classify(advisories: dict[str, dict], merged: dict[str, dict],
             accepted: dict[str, list[dict]] | None = None) -> list[dict]:
    """Match each open OSV advisory to a govulncheck result through ids and aliases."""
    index: dict[str, str] = {}
    for vid, entry in merged.items():
        for name in (vid, *entry.get("aliases", [])):
            index.setdefault(name, vid)
    rows = []
    for vid in sorted(advisories):
        info = advisories[vid]
        match = index.get(vid) or next((index[a] for a in sorted(info["aliases"]) if a in index), None)
        packages = sorted(info["packages"])
        local = any(p.split(" ")[0] in LOCAL_MODULES for p in packages)
        level = merged[match]["level"] if match else 0
        rows.append({"id": vid, "go_id": match or "", "packages": packages, "level": LEVELS[level],
                     "accepted": vid in (accepted or {}),
                     "local_module": local, "example": merged[match].get("example", "") if match else "",
                     "targets": merged[match].get("targets", {}) if match else {}})
    return rows


# --- report -------------------------------------------------------------------------------------

def markdown(config: str, runs: dict[str, dict], merged: dict[str, dict], rows: list[dict] | None) -> str:
    first = next(iter(runs.values()))
    targets = ", ".join(runs)
    called = sorted(v for v, e in merged.items() if e["level"] == 3)
    lines = [f"# govulncheck: D2 {config} build", "",
             f"{first['scanner']} with {first['go_version']}, targets {targets}, database {first['db']}.", "",
             f"Called: **{len(called)}**. Imported but not called: "
             f"{sum(1 for e in merged.values() if e['level'] == 2)}. Required but not imported: "
             f"{sum(1 for e in merged.values() if e['level'] == 1)}.", ""]
    if called:
        lines += ["## Called", "", "| Advisory | Module | Found in | Fixed in | Example trace |",
                  "| --- | --- | --- | --- | --- |"]
        for vid in called:
            e = merged[vid]
            per = "" if len(set(e["targets"].values())) == 1 else " (" + ", ".join(
                f"{t}: {LEVELS[l]}" for t, l in sorted(e["targets"].items())) + ")"
            frames = e.get("example", "").split(" → ")
            short = " → ".join(frames if len(frames) <= 4 else ["…", *frames[-3:]])
            lines.append(f"| {vid}{per} | {e['module']} | {e['version']} | {e.get('fixed_version', '')} | "
                         f"{short} |")
        lines += ["", "A called finding means govulncheck found a path from the entry point to the vulnerable "
                  "function. Paths through interface methods or function values can be wider than what runs; "
                  "the full traces are in the JSON report.", ""]
    if rows == []:
        lines += ["## Open OSV advisories on this build's Go rows", "", "None.", ""]
    elif rows is not None:
        lines += ["## Open OSV advisories on this build's Go rows", "",
                  "| OSV advisory | Go advisory | Inventory package | govulncheck |", "| --- | --- | --- | --- |"]
        rows = sorted(rows, key=lambda r: (-LEVELS.index(r["level"]), r["id"]))
        for row in rows:
            level = row["level"]
            if row["level"] == LEVELS[0] and row["local_module"]:
                level = "not checked: local replacement module"
            if row.get("accepted"):
                level += " (accepted in osv-accepted.json)"
            lines.append(f"| {row['id']} | {row['go_id'] or '-'} | {', '.join(row['packages'])} | {level} |")
        counts = {level: sum(1 for r in rows if r["level"] == level) for level in LEVELS}
        lines += ["", "Totals: " + ", ".join(f"{level} {n}" for level, n in counts.items() if n) + ".", ""]
    return "\n".join(lines)


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description=__doc__.split("\n\n")[0])
    parser.add_argument("--config", choices=sorted(CONFIGS), required=True)
    parser.add_argument("--work", type=Path, required=True, help="scratch directory for sources and tools")
    parser.add_argument("--cache", type=Path, help="download cache (default: WORK/downloads)")
    parser.add_argument("--report", type=Path, help="write the JSON report here")
    parser.add_argument("--osv", action="store_true", help="match against open OSV advisories (network)")
    parser.add_argument("--db", help="vulnerability database URL for govulncheck (default: vuln.go.dev)")
    args = parser.parse_args(argv)
    spec = CONFIGS[args.config]
    work = args.work.resolve()
    cache = (args.cache or work / "downloads").resolve()
    try:
        if args.config == "native" and platform.system() != "Darwin":
            raise ValueError("the native configuration uses cgo with Apple clang; run it on macOS")
        package_dir = prepare_source(args.config, cache, work)
        binary = build_govulncheck(cache, work)
        goroot = toolchain(spec["go"], cache, work)
        runs = {f"{t['GOOS']}/{t['GOARCH']}": summarise(run_govulncheck(binary, goroot, package_dir,
                                                                        spec["pattern"], t, work, args.db))
                for t in spec["targets"]}
        merged = merge_targets(runs)
        rows = None
        if args.osv:
            inventory = json.loads((REPO / "compliance/inventory.json").read_text(encoding="utf-8"))
            accepted, _ = osv_watch.load_accepted(REPO / "compliance/osv-accepted.json", dt.date.today())
            rows = classify(open_go_advisories(inventory, spec["inventory"]), merged, accepted)
    except (OSError, ValueError, KeyError, StopIteration, subprocess.CalledProcessError,
            http.client.HTTPException, urllib.error.URLError) as error:
        print(f"govulncheck scan could not run: {error}", file=sys.stderr)
        return 2
    text = markdown(args.config, runs, merged, rows)
    print(text)
    if summary := os.environ.get("GITHUB_STEP_SUMMARY"):
        with open(summary, "a", encoding="utf-8") as handle:
            handle.write(text + "\n")
    if args.report:
        args.report.write_text(json.dumps({"config": args.config, "runs": runs, "merged": merged,
                                           "osv": rows}, indent=1, sort_keys=True) + "\n", encoding="utf-8")
    return 0


if __name__ == "__main__":
    sys.exit(main())
