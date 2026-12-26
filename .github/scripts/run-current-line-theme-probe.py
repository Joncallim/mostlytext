#!/usr/bin/env python3
"""Hosted-only before/after native editor qualification with immutable receipts."""
import argparse
import hashlib
import json
import os
from pathlib import Path
import re
import shutil
import subprocess
import sys

BASELINE = "6667bc9c1cb74534eafc417d921c3a37c55628b0"
COMMON = "MacDown2/Packages/MacDownKit/Tests/HighlightingTests/CurrentLineRoleBitmapTests.swift"


def run(arguments, **kwargs):
    return subprocess.check_output(arguments, text=True, **kwargs).strip()


def inventory(root):
    names = run(["git", "ls-files", "MacDown2", ".github/scripts/run-current-line-theme-probe.py",
                 ".github/workflows/current-line-theme-probe.yml",
                 ".github/scripts/run-owned-app-tests.py",
                 ".github/scripts/test-run-owned-app-tests.py"], cwd=root).splitlines()
    names = sorted(set(names + [COMMON]))
    return {name: hashlib.sha256((root / name).read_bytes()).hexdigest() for name in names}


def prepare_test_package(root, output, baseline, themes_only=False):
    """Keep actual library products and exact tests, without compiling unrelated tests."""
    package = output / "probe"
    package.mkdir()
    actual = root / "MacDown2/Packages/MacDownKit"
    copied = {}
    if baseline:
        groups = {"HighlightingTests": ["Highlighting"]}
    elif themes_only:
        groups = {"ThemesTests": ["Themes"]}
    else:
        groups = {"EditorCoreTests": ["EditorCore", "JSONSupport"],
                  "HighlightingTests": ["Highlighting"], "ThemesTests": ["Themes"]}
    targets = []
    for name, dependencies in groups.items():
        destination = package / "Tests" / name
        destination.mkdir(parents=True)
        tests = [root / COMMON] if baseline else sorted((actual / "Tests" / name).rglob("*.swift"))
        for source in tests:
            relative = source.relative_to(actual)
            target = package / relative
            target.parent.mkdir(parents=True, exist_ok=True)
            raw = source.read_bytes()
            if re.search(rb"Bundle\.module|#filePath|#fileID|#file\b", raw):
                raise SystemExit("A source-relative/resource test needs an explicit packaging decision: " + str(source))
            target.write_bytes(raw)
            copied[str(relative)] = hashlib.sha256(raw).hexdigest()
        products = ", ".join('.product(name: ' + json.dumps(product) + ', package: "MacDownKit")' for product in dependencies)
        targets.append('.testTarget(name: ' + json.dumps(name) + ', dependencies: [' + products + '])')
    manifest = ('// swift-tools-version: 6.2\nimport PackageDescription\n'
                'let package = Package(name: "CurrentLineThemeProbe", platforms: [.macOS(.v26)], '
                'dependencies: [.package(path: ' + json.dumps(str(actual)) + ')], targets: [\n' +
                ',\n'.join(targets) + '\n])\n')
    (package / "Package.swift").write_text(manifest)
    pins = json.loads((actual / "Package.resolved").read_text())["pins"]
    (package / "Package.resolved").write_text(json.dumps({"version": 2, "pins": pins}, indent=2) + "\n")
    return package, copied, hashlib.sha256(manifest.encode()).hexdigest()


def qualify_hundred_caret(root, output, binary, helper, environment):
    """Require three fresh-process passes of the mounted 100-caret budget."""
    if os.environ.get("CI") != "true":
        raise SystemExit("Performance qualification requires the owned hosted job")
    destination = output / "hundred-caret-qualification"
    destination.mkdir()
    inputs = {str(path): hashlib.sha256(path.read_bytes()).hexdigest() for path in [binary, helper]}
    metadata = []
    for command in [["sw_vers"], ["xcodebuild", "-version"],
                    ["sysctl", "hw.model", "hw.ncpu", "hw.memsize", "machdep.cpu.brand_string"]]:
        result = subprocess.run(command, capture_output=True, text=True, timeout=10)
        metadata.append({"command": command, "returncode": result.returncode,
                         "stdout": result.stdout, "stderr": result.stderr})
    (destination / "environment.json").write_text(json.dumps(metadata, indent=2) + "\n")
    results = []
    for index in range(1, 4):
        label = f"hundred-caret-{index}"
        selection = "EditorHundredCaretPerformanceTests"
        diagnostics = destination / (label + "-diagnostics")
        with (destination / (label + ".log")).open("w") as log:
            result = subprocess.run([
                sys.executable, str(root / ".github/scripts/run-owned-app-tests.py"),
                str(diagnostics), str(helper), "--", str(helper),
                "--test-bundle-path", str(binary), "--testing-library", "swift-testing",
                "--no-parallel", "--filter", selection,
            ], cwd=root, env=environment, stdout=log, stderr=subprocess.STDOUT, timeout=660)
        status = json.loads((diagnostics / "status.json").read_text())
        results.append({"label": label, "selection": selection,
                        "supervisor_returncode": result.returncode, "owned_status": status})
        (destination / "results.json").write_text(json.dumps(results, indent=2) + "\n")
        log_text = re.sub(r"\x1b\[[0-9;]*m", "", (destination / (label + ".log")).read_text())
        if (result.returncode != 0 or status["returncode"] != 0
                or status["timed_out"] or status["cancelled"]
                or status["app_cleanup_requested"] != []
                or not re.search(r"Test run with 5 tests in 1 suite passed", log_text)
                or "100-caret 1-MB mounted insert:" not in log_text):
            raise SystemExit("The isolated mounted 100-caret Release budget failed: " + label)
    if any(hashlib.sha256(Path(name).read_bytes()).hexdigest() != digest for name, digest in inputs.items()):
        raise SystemExit("A 100-caret execution product changed")
    (destination / "execution-sha256.json").write_text(json.dumps(inputs, indent=2) + "\n")
    print("Three isolated mounted 100-caret Release budget passes verified")


# Each of these suites compares a real 1 MiB edit with a fresh full parse.
# Together they took 258 s before the 600 s Debug process watchdog fired.
# Keep the exact complement in the second serial process using the same binary.
DEBUG_ORACLES = {
    "MarkdownPreEditWindowProbeTests": "preEditPlainParagraphWindowRefusesStructuralEdits",
    "MarkdownSectionCacheSequentialProbeTests": "consecutiveEditsAndViewportMoveKeepExactVisibleCaptures",
    "MarkdownViewportWindowProbeTests": "oracleRootWindowsAndInlineCapturesAfterEdits",
}


def run_debug_groups(selection, root, environment, output):
    if selection[-2:] != ["--filter", "EditorCoreTests|HighlightingTests|ThemesTests"]:
        raise SystemExit("Unexpected Debug target selection")
    oracles = "|".join(DEBUG_ORACLES)
    commands = [selection[:-1] + [oracles], selection + ["--skip", oracles]]
    groups = []
    with (output / "probe.log").open("w+") as log:
        for index, command in enumerate(commands):
            log.write("Debug selection " + " ".join(command[command.index("--filter"):]) + "\n")
            log.flush()
            start = log.tell()
            status = {"arguments": command, "returncode": None}
            groups.append(status)
            try:
                result = subprocess.run(command, cwd=root, env=environment, stdout=log,
                                        stderr=subprocess.STDOUT, timeout=600)
                status["returncode"] = result.returncode
            finally:
                (output / "status.json").write_text(json.dumps({"groups": groups, "returncode": None}) + "\n")
            log.seek(start)
            part = re.sub(r"\x1b\[[0-9;]*m", "", log.read())
            counts = re.findall(r"Test run with (\d+) tests in (\d+) suites passed", part)
            if result.returncode or len(counts) != 1:
                raise SystemExit("A Debug group failed or did not produce exactly one pass summary")
            tests, suites = map(int, counts[0])
            if not tests or not suites or (index == 0 and suites != len(DEBUG_ORACLES)):
                raise SystemExit("Empty or incomplete Debug selection")
            witnesses = [*DEBUG_ORACLES.values(), "inWordInsertionKeepsOneMegabyteVisibleCapturesExact",
                         "realSectionCapturesPaintThroughPublicStylerAcrossEditsAndViewportMoves"]
            if index == 0 and tests < len(witnesses):
                raise SystemExit("Too few full-parse comparisons")
            for witness in witnesses:
                if part.count("Test " + witness + "() passed") != (1 if index == 0 else 0):
                    raise SystemExit("Missing or duplicated full-parse comparison: " + witness)
            status.update(tests=tests, suites=suites)
    (output / "status.json").write_text(json.dumps({"returncode": 0, "groups": groups}) + "\n")
    return sum(g["tests"] for g in groups), sum(g["suites"] for g in groups)


def qualify(root, output, configuration, baseline, themes_only=False):
    output.mkdir()
    sources = inventory(root)
    lock = root / "MacDown2/Packages/MacDownKit/Package.resolved"
    original_lock = lock.read_bytes()
    package, copied, manifest_digest = prepare_test_package(root, output, baseline, themes_only)
    receipt = {"copied_test_sha256": copied, "probe_manifest_sha256": manifest_digest, "checkout": run(["git", "rev-parse", "HEAD"], cwd=root),
               "configuration": configuration, "baseline": baseline,
               "scope": "themes-only" if themes_only else ("bitmap-baseline" if baseline else "editor-and-theme"),
               "source_sha256": sources, "pins": json.loads(original_lock)["pins"]}
    (output / "receipt.json").write_text(json.dumps(receipt, indent=2) + "\n")
    scratch = output / "build"
    command = ["swift", "build", "--package-path", str(package), "--scratch-path", str(scratch),
               "-c", configuration, "--force-resolved-versions", "-Xswiftc", "-enable-testing"]
    with (output / "compile.log").open("w") as log:
        subprocess.run(command + ["--build-tests"], stdout=log, stderr=subprocess.STDOUT,
                       check=True, timeout=900)
    binary = Path(run(command + ["--show-bin-path"])) / "CurrentLineThemeProbePackageTests.xctest/Contents/MacOS/CurrentLineThemeProbePackageTests"
    developer = Path(run(["xcode-select", "-p"]))
    helper = developer / "Toolchains/XcodeDefault.xctoolchain/usr/libexec/swift/pm/swiftpm-testing-helper"
    owned = output / "owned-swiftpm-testing-helper"
    shutil.copyfile(helper, owned)
    owned.chmod(0o700)
    if owned.read_bytes() != helper.read_bytes():
        raise SystemExit("Owned native helper copy changed")
    subprocess.run(["codesign", "--force", "--sign", "-", str(owned)], check=True)
    subprocess.run(["codesign", "--verify", "--strict", str(owned)], check=True)
    hashes = {str(path): hashlib.sha256(path.read_bytes()).hexdigest() for path in [helper, owned, binary]}
    environment = dict(os.environ, DYLD_FRAMEWORK_PATH=str(developer / "Platforms/MacOSX.platform/Developer/Library/Frameworks"))
    if baseline:
        pattern = "CurrentLineRoleBitmapTests"
    elif themes_only:
        pattern = "ThemesTests"
    else:
        pattern = "EditorCoreTests|HighlightingTests|ThemesTests"
    selection = [str(owned), "--test-bundle-path", str(binary), "--testing-library", "swift-testing",
                 "--no-parallel", "--filter", pattern]
    if configuration == "release" and not baseline and not themes_only:
        # Mounted-caret and parser clocks have failed inside the 1,200-case
        # selection while fresh-process controls passed. Keep all
        # functional cases here; require both unchanged Release budget suites
        # independently below, without waiving a test or raising a ceiling.
        selection += ["--skip", "HighlightPerformanceTests|EditorHundredCaretPerformanceTests"]
    debug_counts = None
    if configuration == "debug" and not baseline and not themes_only:
        debug_counts = run_debug_groups(selection, root, environment, output)
    else:
        with (output / "probe.log").open("w") as log:
            result = subprocess.run(selection, cwd=root, env=environment,
                                    stdout=log, stderr=subprocess.STDOUT, timeout=600)
        (output / "status.json").write_text(json.dumps({"returncode": result.returncode}) + "\n")
    if inventory(root) != sources or lock.read_bytes() != original_lock:
        raise SystemExit("Native probe source or immutable lock changed")
    if any(hashlib.sha256((package / name).read_bytes()).hexdigest() != digest for name, digest in copied.items()):
        raise SystemExit("Copied native test bytes changed")
    if hashlib.sha256((package / "Package.swift").read_bytes()).hexdigest() != manifest_digest:
        raise SystemExit("Focused actual-product manifest changed")
    observed_pins = json.loads((package / "Package.resolved").read_text())["pins"]
    owners = lambda rows: {p["identity"]: (p["location"], p["state"]["revision"]) for p in rows}
    if owners(observed_pins) != owners(receipt["pins"]):
        raise SystemExit("Focused native probe dependency owners/revisions changed")
    if any(hashlib.sha256(Path(name).read_bytes()).hexdigest() != digest for name, digest in hashes.items()):
        raise SystemExit("Native execution products changed")
    receipt["execution_sha256"] = hashes
    (output / "receipt.json").write_text(json.dumps(receipt, indent=2) + "\n")
    log = re.sub(r"\x1b\[[0-9;]*m", "", (output / "probe.log").read_text())
    if baseline:
        if result.returncode != 1 or not re.search(r"Test run with 2 tests in 1 suite failed .* with 2 issues", log):
            raise SystemExit("Baseline must execute both common bitmap controls and fail only the two missing features")
        for message in ["production theme application and draw path must paint the current row",
                        "current row needs a shape cue beyond font weight"]:
            if message not in log:
                raise SystemExit("Baseline failed for a different reason: " + message)
    elif themes_only:
        completed = re.search(r"Test run with (\d+) tests in (\d+) suites passed", log)
        if (result.returncode != 0 or completed is None
                or int(completed.group(1)) < 149 or int(completed.group(2)) < 17):
            raise SystemExit("The actual theme package selection must execute and pass")
        for name in ["ThemeCatalogStoreTests", "ThemeControllerCatalogTests", "ThemeControllerTests"]:
            if not re.search(r"Suite " + name + r" passed", log):
                raise SystemExit("Required theme suite did not pass: " + name)
    else:
        completed = re.search(r"Test run with (\d+) tests in (\d+) suites passed", log)
        # Added passing controls grow this selected suite; retain the established
        # minimum and the named controls below without pinning a stale total.
        if debug_counts is None:
            if result.returncode != 0 or completed is None:
                raise SystemExit("All selected real editor/highlighter/theme tests must execute and pass")
            counts = tuple(map(int, completed.groups()))
        else:
            counts = debug_counts
        if counts[0] < 1106 or counts[1] < 151:
            raise SystemExit("All selected real editor/highlighter/theme tests must execute and pass")
        for name in ["preEditPlainParagraphWindowRefusesStructuralEdits",
                     "oracleRootWindowsAndInlineCapturesAfterEdits",
                     "anAppliedThemePaintsAndRemovesTheCurrentLineInTheRealScrolledEditor",
                     "aShapeIdentifiesThePrimaryLineEvenWhenTheEditorFontIsAlreadyBold",
                     "currentLineDrawingKeepsTenMiBViewportWorkBounded",
                     "liveChromeUsesTheSingleResolvedPaletteWithoutEditingSource",
                     "captureNamesRetainNamedAndGlobalDirectiveSemantics",
                     "oneQueryKeepsCurrentTreeRangesWhenSourceOffsetsChange",
                     "independentCursorsShareAnImmutableQueryConcurrently",
                     "denseInlineEditsKeepFreshCapturesAndPreviouslyRetainedSnapshots"]:
            if not re.search(r"Test " + name + r"\(\) passed", log):
                raise SystemExit("Required native control did not pass: " + name)
        if 'Test "closing emphasis after a word at line end does not insert an extra delimiter" passed' not in log:
            raise SystemExit("Required line-end delimiter control did not pass")
        if not re.search(
            r"Test performanceCorpusReachesItsRequestedUTF8Size\(_:\) with 2 test cases passed", log
        ):
            raise SystemExit("Both full-size performance fixture controls must pass")
        for name in ["handled assist through the adapter within a known anchor stays within the keystroke budget",
                     "unresolved assist beyond the fence scan cap stays bounded"]:
            if not re.search(r'Test "' + re.escape(name) + r'" passed', log):
                raise SystemExit("Required bounded assist control did not pass: " + name)
        if "CURRENT-LINE-PHASE" not in log:
            raise SystemExit("Real viewport draw measurement did not execute")
        if configuration == "release":
            if ("Suite HighlightPerformanceTests started" in log
                    or 'Suite "Editor 100-caret Release budget" started' in log):
                raise SystemExit("The functional selection did not isolate the strict performance suites")
            qualify_hundred_caret(root, output, binary, owned, environment)
            with (output / "performance-qualification.log").open("w") as performance_log:
                performance = subprocess.run([
                    str(owned), "--test-bundle-path", str(binary), "--testing-library", "swift-testing",
                    "--no-parallel", "--filter", "HighlightPerformanceTests",
                ], cwd=root, env=environment, stdout=performance_log,
                    stderr=subprocess.STDOUT, timeout=120)
            (output / "performance-qualification-status.json").write_text(
                json.dumps({"returncode": performance.returncode}) + "\n"
            )
            performance_output = re.sub(r"\x1b\[[0-9;]*m", "", (output / "performance-qualification.log").read_text())
            if (performance.returncode != 0
                    or not re.search(r"Test run with 4 tests in 1 suite passed", performance_output)
                    or "HIGHLIGHT_PHASE sourceUTF8=1000008 setup=" not in performance_output):
                raise SystemExit("All four unchanged Release performance ceilings must pass in a fresh process")
        elif "HIGHLIGHT_PHASE sourceUTF8=1000008 setup=" not in log:
            raise SystemExit("Actual unchanged full-highlight phase observation did not execute")
        if inventory(root) != sources or lock.read_bytes() != original_lock:
            raise SystemExit("Native probe source or immutable lock changed after performance qualification")
        if any(hashlib.sha256(Path(name).read_bytes()).hexdigest() != digest for name, digest in hashes.items()):
            raise SystemExit("Native execution products changed after performance qualification")
    print(("Baseline" if baseline else "Candidate") + " exact native result/source/pins verified: " + configuration)


def is_theme_only_paths(changed):
    """Choose the small theme suite only for a reviewed, theme-scoped PR diff."""
    theme_source = "MacDown2/Packages/MacDownKit/Sources/Themes/"
    theme_app = "MacDown2/MacDown2/ThemeCatalogModel"
    theme_test = "MacDown2/MacDown2Tests/ThemeCatalogModelTests.swift"
    owned_ci = {".github/scripts/run-current-line-theme-probe.py",
                ".github/workflows/current-line-theme-probe.yml",
                ".github/scripts/select-ci-tests.py",
                ".github/scripts/test_select_ci_tests.py"}
    return (any(path.startswith(theme_source) or path.startswith(theme_app) for path in changed)
            and all(path.startswith(theme_source) or path.startswith(theme_app)
                    or path == theme_test or path.startswith("planning/downstream/")
                    or path in owned_ci for path in changed))


def is_theme_only_change(root, base_sha):
    changed = run(["git", "diff", "--name-only", base_sha + "...HEAD"], cwd=root).splitlines()
    return is_theme_only_paths(changed)


def orientation_mutation(repo, output, configuration):
    """Prove the unchanged orientation threshold still rejects inverted glyphs."""
    path = repo / "MacDown2/Packages/MacDownKit/Sources/EditorCore/EditorGutterView.swift"
    original = path.read_bytes()
    needle = b"cgContext.textMatrix = Self.coreTextMatrix(forFlippedView: isFlipped)"
    if original.count(needle) != 1:
        raise SystemExit("The exact production orientation assignment changed")
    candidate = output / "candidate"
    command = ["swift", "build", "--package-path", str(candidate / "probe"),
               "--scratch-path", str(candidate / "build"), "-c", configuration,
               "--force-resolved-versions", "-Xswiftc", "-enable-testing"]
    binary = Path(run(command + ["--show-bin-path"])) / "CurrentLineThemeProbePackageTests.xctest/Contents/MacOS/CurrentLineThemeProbePackageTests"
    owned = candidate / "owned-swiftpm-testing-helper"
    developer = Path(run(["xcode-select", "-p"]))
    environment = dict(os.environ, DYLD_FRAMEWORK_PATH=str(developer / "Platforms/MacOSX.platform/Developer/Library/Frameworks"))
    records = []
    for mutation in [True, False]:
        name = "orientation-mutant" if mutation else "orientation-restored"
        try:
            path.write_bytes(original.replace(needle, b"cgContext.textMatrix = .identity") if mutation else original)
            with (output / (name + "-compile.log")).open("w") as log:
                subprocess.run(command + ["--build-tests"], stdout=log, stderr=subprocess.STDOUT, check=True, timeout=900)
            with (output / (name + ".log")).open("w") as log:
                result = subprocess.run([str(owned), "--test-bundle-path", str(binary), "--testing-library", "swift-testing",
                                         "--no-parallel", "--filter", "EditorGutterViewDrawPathTests"],
                                        cwd=repo, env=environment, stdout=log, stderr=subprocess.STDOUT, timeout=120)
            records.append({"phase": name, "returncode": result.returncode,
                            "source_sha256": hashlib.sha256(path.read_bytes()).hexdigest(),
                            "host_sha256": hashlib.sha256(binary.read_bytes()).hexdigest()})
            (output / "orientation-results.json").write_text(json.dumps(records, indent=2) + "\n")
            log = re.sub(r"\x1b\[[0-9;]*m", "", (output / (name + ".log")).read_text())
            if mutation:
                if result.returncode != 1 or not re.search(r"Test run with 1 test in 1 suite failed .* with 1 issue", log):
                    raise SystemExit("The real inverted-glyph mutant must fail exactly the orientation assertion")
                if "the production-drawn '2' must be upright" not in log:
                    raise SystemExit("Orientation mutant failed for an unrelated reason")
            elif result.returncode != 0 or "Test run with 1 test in 1 suite passed" not in log:
                raise SystemExit("The restored real orientation control must execute and pass")
        finally:
            path.write_bytes(original)
    if inventory(repo) != json.loads((candidate / "receipt.json").read_text())["source_sha256"]:
        raise SystemExit("Source changed after the orientation mutation/restore")
    print("Actual inverted-glyph mutant fails; restored production glyph passes: " + configuration)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("output", type=Path)
    parser.add_argument("configuration", choices=["debug", "release"])
    parser.add_argument("--base-sha", default="")
    args = parser.parse_args()
    if os.environ.get("CI") != "true" or run(["sw_vers", "-productVersion"]).split(".")[0] != "26":
        raise SystemExit("This native execution requires the hosted macOS 26 job")
    repo = Path(__file__).resolve().parents[2]
    args.output.mkdir(parents=True, exist_ok=False)
    if args.base_sha and is_theme_only_change(repo, args.base_sha):
        qualify(repo, args.output / "candidate", args.configuration, False, themes_only=True)
        return
    baseline = args.output / "baseline-checkout"
    subprocess.run(["git", "worktree", "add", "--detach", str(baseline), BASELINE], cwd=repo, check=True)
    common = (repo / COMMON).read_bytes()
    (baseline / COMMON).write_bytes(common)
    qualify(baseline, args.output / "baseline", args.configuration, True)
    if (baseline / COMMON).read_bytes() != common or (repo / COMMON).read_bytes() != common:
        raise SystemExit("Before/after bitmap fixture bytes differ")
    qualify(repo, args.output / "candidate", args.configuration, False)
    orientation_mutation(repo, args.output, args.configuration)


if __name__ == "__main__":
    main()
