#!/usr/bin/env python3
"""Regression checks for protected checkpoint product manifests."""

import importlib.util
from pathlib import Path
import plistlib
import subprocess
import sys
import tempfile
import unittest


SCRIPT = Path(__file__).with_name('native-editor-checkpoint.py')
SPEC = importlib.util.spec_from_file_location('native_editor_checkpoint', SCRIPT)
CHECKPOINT = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(CHECKPOINT)


class ProductManifestTests(unittest.TestCase):
    def test_internal_link_under_macos_tmp_alias_is_accepted(self):
        with tempfile.TemporaryDirectory(prefix='mostlytext-manifest-', dir='/tmp') as directory:
            root = Path(directory)
            self.assertNotEqual(root, root.resolve(strict=True))
            (root / 'internal.txt').write_text('fixture')
            (root / 'internal-link').symlink_to(root / 'internal.txt')

            manifest = CHECKPOINT.tree_manifest(root)

            self.assertEqual(manifest['internal-link'],
                             {'type': 'link', 'target': str(root / 'internal.txt')})

    def test_external_link_is_rejected(self):
        with tempfile.TemporaryDirectory(prefix='mostlytext-manifest-', dir='/tmp') as directory:
            root = Path(directory)
            with tempfile.TemporaryDirectory(prefix='mostlytext-external-', dir='/tmp') as outside:
                (Path(outside) / 'outside.txt').write_text('outside')
                (root / 'external-link').symlink_to(Path(outside) / 'outside.txt')

                with self.assertRaisesRegex(RuntimeError, 'product link escapes: external-link'):
                    CHECKPOINT.tree_manifest(root)


class StagePermissionsTests(unittest.TestCase):
    def test_private_source_modes_do_not_block_the_test_account(self):
        with tempfile.TemporaryDirectory(prefix='mostlytext-seal-') as directory:
            root = Path(directory)
            stage = root / 'stage'
            build = stage / 'Products' / 'Release'
            evidence = stage / 'evidence'
            build.mkdir(parents=True)
            evidence.mkdir()
            for folder in (stage, build.parent, build, evidence):
                folder.chmod(0o700)
            entry_point = stage / 'checkpoint.py'
            binding = stage / 'binding.json'
            fixtures = stage / 'source-fixtures.json'
            library = build / 'libd2.a'
            executable = build / 'test-host'
            log = evidence / 'build.log'
            for path in (entry_point, binding, fixtures, library, executable, log):
                path.write_text(path.name)
                path.chmod(0o600)
            executable.chmod(0o700)
            link = build / 'active-test-host'
            link.symlink_to(executable.name)
            products_before = CHECKPOINT.tree_manifest(build.parent)
            link_mode = link.lstat().st_mode

            try:
                CHECKPOINT.seal_stage(stage)

                for path in (entry_point, binding, fixtures, library):
                    self.assertEqual(path.stat().st_mode & 0o777, 0o444, path.name)
                for folder in (stage, build.parent, build):
                    self.assertEqual(folder.stat().st_mode & 0o777, 0o555, folder.name)
                self.assertEqual(executable.stat().st_mode & 0o777, 0o555)
                self.assertEqual(evidence.stat().st_mode & 0o777, 0o500)
                self.assertEqual(log.stat().st_mode & 0o777, 0o400)
                self.assertEqual(link.lstat().st_mode, link_mode)
                self.assertEqual(CHECKPOINT.tree_manifest(build.parent), products_before)
            finally:
                for folder in (stage, build.parent, build, evidence):
                    folder.chmod(0o700)


class AcceptanceLockTests(unittest.TestCase):
    def test_second_executor_refuses_and_lock_is_reusable_after_exit(self):
        with tempfile.TemporaryDirectory(prefix='mostlytext-accept-lock-') as directory:
            evidence = Path(directory)
            with CHECKPOINT.acceptance_lock(evidence):
                with self.assertRaisesRegex(RuntimeError, 'another protected editor checkpoint'):
                    with CHECKPOINT.acceptance_lock(evidence):
                        self.fail('a competing invocation acquired the lock')
            with CHECKPOINT.acceptance_lock(evidence):
                self.assertTrue((evidence / '.accept.lock').is_file())

    def test_child_holds_lock_after_parent_closes_its_descriptor(self):
        with tempfile.TemporaryDirectory(prefix='mostlytext-child-lock-') as directory:
            evidence = Path(directory)
            with CHECKPOINT.acceptance_lock(evidence) as descriptor:
                child = subprocess.Popen(
                    [sys.executable, '-c', 'import sys; sys.stdin.read()'],
                    stdin=subprocess.PIPE, pass_fds=(descriptor,),
                )
            try:
                with self.assertRaisesRegex(RuntimeError, 'another protected editor checkpoint'):
                    with CHECKPOINT.acceptance_lock(evidence):
                        self.fail('the lock was released while the native command was still active')
            finally:
                child.communicate(timeout=5)


class TestPlanTests(unittest.TestCase):
    def test_selected_hosts_must_be_the_verified_products(self):
        plan = {
            'MacDown2Tests': {
                'TestHostPath': '__TESTROOT__/Release/MacDown2.app',
                'TestBundlePath': '__TESTHOST__/Contents/PlugIns/MacDown2Tests.xctest',
            },
            'MacDown2UITests': {
                'TestHostPath': '__TESTROOT__/Release/MacDown2UITests-Runner.app',
                'TestBundlePath': '__TESTHOST__/Contents/PlugIns/MacDown2UITests.xctest',
                'UITargetAppPath': '__TESTROOT__/Release/MacDown2.app',
            },
        }
        with tempfile.TemporaryDirectory(prefix='mostlytext-plan-', dir='/tmp') as directory:
            path = Path(directory) / 'plan.xctestrun'
            path.write_bytes(plistlib.dumps(plan))
            CHECKPOINT.verify_test_plan(path)

            for target, key in (('MacDown2Tests', 'TestHostPath'),
                                ('MacDown2UITests', 'TestHostPath'),
                                ('MacDown2UITests', 'UITargetAppPath')):
                with self.subTest(target=target, key=key):
                    original = plan[target][key]
                    plan[target][key] = '__TESTROOT__/Release/Unverified.app'
                    path.write_bytes(plistlib.dumps(plan))
                    with self.assertRaisesRegex(RuntimeError, 'unverified test product path'):
                        CHECKPOINT.verify_test_plan(path)
                    plan[target][key] = original


if __name__ == '__main__':
    unittest.main()
