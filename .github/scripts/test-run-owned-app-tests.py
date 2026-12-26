#!/usr/bin/env python3
"""Pure ownership checks; never launch, sample or signal a native application."""
import importlib.util
import os
import runpy
from pathlib import Path
import time
import unittest
from unittest.mock import patch

spec = importlib.util.spec_from_file_location("owned_app_probe", Path(__file__).with_name("run-owned-app-tests.py"))
module = importlib.util.module_from_spec(spec)
spec.loader.exec_module(module)


class OwnershipTests(unittest.TestCase):
    def test_only_the_exact_same_user_app_born_during_this_command_is_owned(self):
        executable = Path("/tmp/owned/MacDown2.app/Contents/MacOS/MacDown2")
        started = time.time() - 10
        now = time.strftime("%a %b %d %H:%M:%S %Y")
        old = time.strftime("%a %b %d %H:%M:%S %Y", time.localtime(started - 100))
        rows = (f"101 {os.getuid()} {executable}\n102 {os.getuid() + 1} {executable}\n"
                f"103 {os.getuid()} /tmp/other/MacDown2\n104 {os.getuid()} {executable}\n")
        with patch.object(module.subprocess, "check_output", side_effect=[rows, now, old]):
            self.assertEqual([record["pid"] for record in module.owned_apps(executable, started)], [101])

    def test_a_process_that_exits_during_identity_read_is_not_owned(self):
        executable = Path("/tmp/owned/MacDown2")
        rows = f"101 {os.getuid()} {executable}\n"
        failure = module.subprocess.CalledProcessError(1, ["ps"])
        with patch.object(module.subprocess, "check_output", side_effect=[rows, failure]):
            self.assertEqual(module.owned_apps(executable, time.time() - 10), [])

    def test_a_changed_identity_at_the_sampling_edge_is_not_sampled(self):
        executable = Path("/tmp/owned/MacDown2")
        record = {"pid": 101, "birth": "old", "executable": str(executable)}
        with patch.object(module, "owned_apps", side_effect=[[record], []]), \
                patch.object(module.subprocess, "run") as sample:
            self.assertEqual(module.sample_apps(executable, time.time(), Path("/tmp/not-created"), 1), [])
            sample.assert_not_called()


class SelectedAppTests(unittest.TestCase):
    def test_complete_selection_keeps_the_new_composition_cases(self):
        verify = runpy.run_path(str(Path(__file__).with_name("verify-shared-app-probe.py")))["verify_execution"]
        suites = ("SharedMathActivationTests", "MathPreviewLiveSourceTests", "MathPreviewNavigationTests",
                  "MathPreviewRecoveryTests", "MathMountedExponentDiagnosticsTests", "HeadingPreviewSessionTests",
                  "HeadingPreviewNavigationTests", "HeadingPreviewAppTests", "HeadingExportActivationTests",
                  "EditorStatusBarThemeTests")
        records = [f"Suite {name} passed" for name in suites] + [
            "Test aParseWhileMarkedRecoversBothPreviewActionsAfterCancellation() passed",
            "Test undoAfterCancellingMarkedTextTargetsThePriorAuthoredEdit() passed",
            "Test changingThePreviewLocaleDuringMarkedInputRestoresThePreparedLinks() passed",
            "Test markedInputKeepsUndoAndRedoForTheAuthoredEdit(path:) with 6 test cases passed",
            "Test equationReconversionRetainsMarkedSelection(_:) with 3 test cases passed",
            "Test headingReconversionOwnsTheSelectionAndCancelsDeferredReveal(deferred:) with 2 test cases passed",
            "Test run with 37 tests in 10 suites passed",
            "TOC-PHASE configuration=Debug",
        ]
        log = "\n".join(records)
        verify(log, "Debug")
        for record in records:
            with self.subTest(missing=record), self.assertRaises(SystemExit):
                verify(log.replace(record, ""), "Debug")
        for old, changed in [("6 test cases", "5 test cases"), ("37 tests", "33 tests"), ("Debug", "Release")]:
            with self.subTest(replacement=changed), self.assertRaises(SystemExit):
                verify(log.replace(old, changed), "Debug")


if __name__ == "__main__":
    unittest.main()
