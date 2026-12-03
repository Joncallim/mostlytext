#!/usr/bin/env python3
"""Gate a normal external app launch on an actual benign hosted input control."""
import importlib.util
import json
import os
from pathlib import Path
import subprocess
import sys
import time
import re

LICENSE_NOTICES_QUALIFIED_MAIN = "aff49a5eb4b7bb111ce949daef66b0b41ddfb274"
STATUS_LAYOUT_QUALIFIED_MAIN = "6b49777d0f36c3d7a23cd0089e0823da1986660a"
FRENCH_ONBOARDING_PRODUCT = "30eb58337782c9cac626428ae8c32ff73427d036"
from native_cli_endpoint_probe import probe_endpoint


def main():
    if sys.flags.optimize:
        raise RuntimeError("Optimized Python is refused before public-UI preparation")
    if len(sys.argv) not in [2, 3] or (len(sys.argv) == 3 and sys.argv[2] not in ["--license-notices-probe", "--status-layout-probe", "--french-onboarding-probe"]):
        raise RuntimeError("Select the private root and, optionally, a fixed public licence, status or French Settings journey")
    license_probe = len(sys.argv) == 3 and sys.argv[2] == "--license-notices-probe"
    layout_probe = len(sys.argv) == 3 and sys.argv[2] == "--status-layout-probe"
    french_probe = len(sys.argv) == 3 and sys.argv[2] == "--french-onboarding-probe"
    if layout_probe and not re.fullmatch(r"[0-9a-f]{40}", STATUS_LAYOUT_QUALIFIED_MAIN):
        raise RuntimeError("Status-layout execution is held until verified PR122 qualification and actual main intake")
    if license_probe and not re.fullmatch(r"[0-9a-f]{40}", LICENSE_NOTICES_QUALIFIED_MAIN):
        raise RuntimeError("Licence execution is held until verified startup/status integration and current main intake")
    root = Path(sys.argv[1]).resolve()
    spec = importlib.util.spec_from_file_location("focus_preparation", Path(__file__).with_name("prepare-hosted-public-focus.py"))
    preparation = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(preparation)
    preparation.check_host(root)
    if french_probe:
        actual = subprocess.check_output(["git", "diff", "--name-only", FRENCH_ONBOARDING_PRODUCT, "HEAD", "--", "MacDown2"],
                                         text=True, timeout=15)
        assert not actual, "French onboarding requires the exact PR product sources"
        assert os.environ["GITHUB_EVENT_NAME"] == "workflow_dispatch"
    if license_probe:
        subprocess.run(["git", "merge-base", "--is-ancestor", LICENSE_NOTICES_QUALIFIED_MAIN, "HEAD"], check=True, timeout=15)
    if layout_probe:
        subprocess.run(["git", "merge-base", "--is-ancestor", STATUS_LAYOUT_QUALIFIED_MAIN, "HEAD"], check=True, timeout=15)
    path = root / "receipt.json"
    receipt = json.loads(path.read_text())
    current = None
    override_installed = False

    def persist():
        path.write_text(json.dumps(receipt, indent=2) + "\n")

    def command(label, arguments, timeout=30):
        result = subprocess.run([str(a) for a in arguments], capture_output=True, text=True, timeout=timeout)
        row = {"label": label, "command": [str(a) for a in arguments], "returncode": result.returncode,
               "stdout": result.stdout[:131072], "stderr": result.stderr[:131072]}
        receipt["commands"].append(row)
        persist()
        return row

    def app_action(operation, identity=None):
        args = [root / "normal-app-host", operation, receipt["built"]["app"]]
        if identity is not None:
            args += [str(identity["pid"]), str(identity["birth"])]
        result = command("app-" + operation, args)
        assert result["returncode"] == 0, result
        value = json.loads(result["stdout"])
        receipt.setdefault("applications", []).append(value)
        persist()
        return value

    def ui_phase(label, method):
        control = root / "control/Build/Products/Release/HostedFocusControl.app/Contents/MacOS/HostedFocusControl"
        identifier = "HostedFocusDriverTests/PublicFocusTests/" + method
        args = ["python3", ".github/scripts/run-owned-app-tests.py", str(root / (label + "-owned")), str(control), "--",
                "xcodebuild", "-project", str(root / "fixture/HostedPublicFocus.xcodeproj"), "-scheme", "HostedPublicFocus",
                "-configuration", "Release", "-destination", "platform=macOS", "-derivedDataPath", str(root / "control"),
                "-resultBundlePath", str(root / (label + ".xcresult")), "-parallel-testing-enabled", "NO",
                "-test-timeouts-enabled", "YES", "-default-test-execution-time-allowance", "120",
                "-maximum-test-execution-time-allowance", "120", "-only-testing:" + identifier, "test-without-building"]
        with (root / (label + ".log")).open("w") as log:
            result = subprocess.run(args, stdout=log, stderr=subprocess.STDOUT)
        receipt["commands"].append({"label": label, "command": args, "returncode": result.returncode})
        summary_result = command(label + "-summary", ["xcrun", "xcresulttool", "get", "test-results", "summary", "--path", root / (label + ".xcresult")])
        assert summary_result["returncode"] == 0
        summary = json.loads(summary_result["stdout"])
        (root / (label + "-summary.json")).write_text(json.dumps(summary, indent=2) + "\n")
        owned = json.loads((root / (label + "-owned/status.json")).read_text())
        receipt.setdefault("ui_results", {})[label] = {"summary": summary, "owned": owned, "selected": identifier}
        persist()
        expected = {"totalTestCount": 1, "passedTests": 1, "failedTests": 0, "skippedTests": 0, "expectedFailures": 0}
        assert result.returncode == 0 and owned["returncode"] == 0 and not owned["timed_out"] and not owned["cancelled"]
        assert all(type(summary.get(k)) is int and summary[k] == v for k, v in expected.items()), summary
        pattern = r"Test Case '-\[HostedFocusDriverTests\.PublicFocusTests " + re.escape(method) + r"\]' passed"
        if not re.search(pattern, (root / (label + ".log")).read_text()):
            raise RuntimeError("Actual passing case differs from the selected public journey")
        return True

    try:
        command("source-and-build-verification-before", ["python3", ".github/scripts/prepare-hosted-public-focus.py", root, "--verify"])
        assert receipt["commands"][-1]["returncode"] == 0
        receipt["criteria"]["benign_control"] = ui_phase("positive", "testBenignInputControl")
        facts = command("actual-gui-metadata", [root / "host-facts"])
        assert facts["returncode"] == 0
        receipt["actual_gui"] = json.loads(facts["stdout"])
        persist()
        if french_probe:
            result = command("select-only-French-for-this-hosted-app", [
                "defaults", "write", "app.mostlytext.MostlyText", "AppleLanguages", "-array", "fr"])
            assert result["returncode"] == 0, result
            override_installed = True
            value = command("read-French-app-override", [
                "defaults", "read", "app.mostlytext.MostlyText", "AppleLanguages"])
            assert value["returncode"] == 0 and re.fullmatch(r"\(\s*fr\s*\)", value["stdout"].strip()), value
            receipt["test_language"] = "fr"
            receipt["exact_product_source"] = FRENCH_ONBOARDING_PRODUCT
            persist()
        # The normal app is never launched before the actual positive control succeeds.
        current = app_action("launch")
        (root / "current-application.json").write_text(json.dumps(current, indent=2) + "\n")
        location = Path(subprocess.check_output(["getconf", "DARWIN_USER_TEMP_DIR"], text=True).strip()).resolve()
        import hashlib
        endpoint = location / ("mt-" + hashlib.sha256(b"app.mostlytext.MostlyText").hexdigest()[:24]) / "s"
        deadline = time.monotonic() + 10
        attempts = []
        ready = False
        while time.monotonic() < deadline:
            remaining = deadline - time.monotonic()
            if remaining <= 0:
                break
            observed = probe_endpoint(endpoint, current["pid"], min(0.05, remaining))
            attempts.append(observed)
            if observed["ready"]:
                ready = True
                break
            time.sleep(min(0.05, max(0, deadline - time.monotonic())))
        receipt["live_endpoint"] = {"pid": current["pid"], "attempts": attempts, "ready": ready, "application_frames_sent": 0}
        persist()
        assert ready, "Normal app did not produce its actual live peer within the original10s"
        if french_probe:
            fresh = command("assert-first-run-is-fresh-before-onboarding", [
                "defaults", "read", "app.mostlytext.MostlyText", "com.joncallim.macdown2.hasCompletedFirstRun"])
            receipt["criteria"]["fresh_onboarding_before_ui"] = fresh["returncode"] != 0 and "does not exist" in fresh["stderr"]
            assert receipt["criteria"]["fresh_onboarding_before_ui"], "The disposable first-run preference is already present"
        else:
            opened = command("public-file-open", [receipt["public_cli"], receipt["source_file"]])
            receipt["criteria"]["file_open_acknowledged"] = opened["returncode"] == 0
            assert opened["returncode"] == 0
        method = ("testFreshFrenchWelcomeOpensLocalizedSample" if french_probe else
                  "testNormalBundledLicensesAreReadableAndSearchable" if license_probe else
                  "testNormalStatusBarRemainsReadableAtNarrowAndWideWidths" if layout_probe else
                  "testNormalPublicFocusBoldAndUndo")
        receipt["selected_public_method"] = method
        persist()
        criterion = "localized_fresh_onboarding" if french_probe else "public_focus_bold_undo"
        receipt["criteria"][criterion] = ui_phase("focus", method)
        if french_probe:
            completed = command("read-completed-first-run-preference", [
                "defaults", "read", "app.mostlytext.MostlyText", "com.joncallim.macdown2.hasCompletedFirstRun"])
            assert (completed["returncode"], completed["stdout"].strip()) == (0, "1")
        inspection = app_action("inspect", current)
        assert inspection["pid"] == current["pid"] and inspection["executable"] == current["executable"]
        checked = command("source-and-build-verification-after", ["python3", ".github/scripts/prepare-hosted-public-focus.py", root, "--verify"])
        receipt["criteria"]["unchanged_product_and_source"] = checked["returncode"] == 0
        assert checked["returncode"] == 0
        ending = app_action("terminate", current)
        receipt["criteria"]["normal_identity_bound_quit"] = ending["terminated"]
        assert ending["terminated"]
        current = None
        if license_probe:
            final = command("source-and-build-verification-after-normal-quit", [
                "python3", ".github/scripts/prepare-hosted-public-focus.py", root, "--verify"])
            receipt["license_resources_verified_after_normal_quit"] = final["returncode"] == 0
            assert final["returncode"] == 0
    except Exception as error:
        receipt["errors"].append({"type": type(error).__name__, "message": str(error)[:4096]})
    finally:
        if current is not None:
            try:
                app_action("inspect", current)
                app_action("cleanup", current)
            except Exception as error:
                receipt.setdefault("cleanup_errors", []).append(str(error)[:4096])
        if override_installed:
            removed = command("remove-hosted-French-app-override", [
                "defaults", "delete", "app.mostlytext.MostlyText", "AppleLanguages"])
            readback = command("verify-hosted-French-app-override-is-absent", [
                "defaults", "read", "app.mostlytext.MostlyText", "AppleLanguages"])
            receipt["french_override_removed"] = (removed["returncode"] == 0
                                                   and readback["returncode"] != 0
                                                   and "does not exist" in readback["stderr"])
            if not receipt["french_override_removed"]:
                receipt["errors"].append({"type": "Cleanup", "message": "Scoped AppleLanguages key still present"})
        receipt["passed"] = (not receipt["errors"] and len(receipt["criteria"]) == 5 and all(receipt["criteria"].values()))
        persist()
    assert receipt["passed"], receipt["errors"]


if __name__ == "__main__":
    main()
