#!/usr/bin/env python3
"""Regression checks for the protected editor checkpoint and test hosts."""

import importlib.util
from itertools import product
import json
import os
from pathlib import Path
import plistlib
import re
import subprocess
import sys
import tempfile
import unittest
from unittest.mock import patch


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
    def test_failed_stage_cleanup_removes_links_without_changing_their_targets(self):
        with tempfile.TemporaryDirectory(prefix='mostlytext-cleanup-') as directory:
            root = Path(directory)
            outside = root / 'outside'
            outside.write_bytes(b'private')
            outside.chmod(0o400)
            external_folder = root / 'external'
            external_folder.mkdir(mode=0o500)
            stage = root / 'partial'
            products = stage / 'Products'
            products.mkdir(parents=True)
            (products / 'rejected').symlink_to(outside)
            (products / 'rejected-directory').symlink_to(external_folder)
            products.chmod(0o555)
            stage.chmod(0o555)
            try:
                CHECKPOINT.remove_partial_stage(stage)
                self.assertFalse(stage.exists())
                self.assertEqual(outside.stat().st_mode & 0o777, 0o400)
                self.assertEqual(outside.read_bytes(), b'private')
                self.assertEqual(external_folder.stat().st_mode & 0o777, 0o500)
            finally:
                for folder in (stage, products):
                    if folder.exists():
                        folder.chmod(0o700)

    def test_unchanged_private_product_link_blocks_staging(self):
        with tempfile.TemporaryDirectory(prefix='mostlytext-seal-') as directory:
            stage = Path(directory) / 'stage'
            products = stage / 'Products'
            products.mkdir(parents=True)
            link = products / 'current'
            (products / 'data').write_bytes(b'data')
            link.symlink_to('data')
            os.chmod(link, 0o700, follow_symlinks=False)
            try:
                with patch('os.chmod'):
                    with self.assertRaisesRegex(RuntimeError, 'unexpected product link permissions'):
                        CHECKPOINT.seal_stage(stage)
            finally:
                stage.chmod(0o700)
                products.chmod(0o700)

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
            # Keep a readable link as a control even under a restrictive umask.
            os.chmod(link, 0o755, follow_symlinks=False)
            private_link = build / 'active-data'
            private_link.symlink_to(library.name)
            evidence_link = evidence / 'private-log'
            evidence_link.symlink_to(log.name)
            for item in (private_link, evidence_link):
                os.chmod(item, 0o700, follow_symlinks=False)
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
                self.assertEqual(private_link.lstat().st_mode & 0o777, 0o555)
                self.assertEqual(evidence_link.lstat().st_mode & 0o777, 0o700)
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


class DevelopmentSignatureTests(unittest.TestCase):
    def setUp(self):
        temporary = tempfile.TemporaryDirectory(prefix='mostlytext-development-')
        self.addCleanup(temporary.cleanup)
        self.products = Path(temporary.name)
        release = self.products / 'Release'
        self.app = release / 'MacDown2.app'
        self.runner = release / 'MacDown2UITests-Runner.app'
        self.components = self.app / 'Contents/PlugIns/MacDown2Tests.xctest'
        self.ui = self.runner / 'Contents/PlugIns/MacDown2UITests.xctest'
        self.library = self.app / 'Contents/Frameworks/FileCore.framework'
        self.nested = self.components / 'Contents/Frameworks/Other.framework'
        self.inject = self.runner / 'Contents/Frameworks/libXCTestBundleInject.dylib'
        self.intermediate = release / 'PackageFrameworks/FileCore.framework'
        for folder in (self.ui, self.library, self.nested, self.inject.parent, self.intermediate):
            folder.mkdir(parents=True)
        self.inject.touch()
        self.rejected = None
        self.hardened = True
        self.entitlements = {}
        self.verified = set()
        self.deep = set()
        process = patch.object(CHECKPOINT.subprocess, 'run', side_effect=self.check_signature)
        process.start()
        self.addCleanup(process.stop)

    def check_signature(self, args, **kwargs):
        self.assertEqual(args[0], '/usr/bin/codesign')
        if '--verify' in args:
            self.assertIn('--strict', args)
            paths = {Path(arg) for arg in args[1:] if arg.startswith('/')}
            if '--deep' in args:
                self.deep.update(paths)
            requirements = [arg for arg in args if arg.startswith('-R=')]
            if requirements:
                self.assertIn('--all-architectures', args)
                self.assertIn('anchor apple generic', requirements[0])
                self.assertIn('certificate leaf[subject.OU] = "968BRM85G5"', requirements[0])
                self.assertIn('certificate leaf[field.1.2.840.113635.100.6.1.12] exists', requirements[0])
                self.verified.update(paths)
                if self.rejected in paths:
                    return subprocess.CompletedProcess(args, 3, '', 'requirement failed')
            return subprocess.CompletedProcess(args, 0, '', '')
        self.assertIn('-d', args)
        self.assertIn('--entitlements', args)
        self.assertIn('--xml', args)
        self.assertEqual(Path(args[-1]), self.app)
        flags = '0x10000(runtime)' if self.hardened else '0x0(none)'
        return subprocess.CompletedProcess(args, 0, plistlib.dumps(self.entitlements).decode(),
                                           'CodeDirectory v=20500 flags=' + flags + ' hashes=10+1\n')

    def test_hosts_bundles_and_embedded_libraries_use_the_development_team(self):
        CHECKPOINT.verify_local_test_signatures(self.products)
        self.assertEqual(self.deep, {self.app, self.runner})
        self.assertEqual(self.verified, {self.app, self.runner, self.components, self.ui,
                                         self.library, self.nested, self.inject})

    def test_an_invalid_development_signature_blocks_staging_even_if_deep_verification_passes(self):
        for product in (self.app, self.runner, self.components, self.ui, self.library, self.nested, self.inject):
            with self.subTest(product=product):
                self.rejected = product
                with self.assertRaisesRegex(RuntimeError, 'development signature'):
                    CHECKPOINT.verify_local_test_signatures(self.products)

    def test_linker_output_does_not_replace_missing_signed_framework(self):
        self.library.rmdir()
        with self.assertRaisesRegex(RuntimeError, 'missing.*FileCore'):
            CHECKPOINT.verify_local_test_signatures(self.products)

    def test_library_embedded_only_in_a_test_bundle_cannot_supply_the_app(self):
        (self.intermediate.parent / self.nested.name).mkdir()
        with self.assertRaisesRegex(RuntimeError, 'missing.*Other.framework'):
            CHECKPOINT.verify_local_test_signatures(self.products)
        embedded = self.library.parent / self.nested.name
        embedded.mkdir()
        CHECKPOINT.verify_local_test_signatures(self.products)
        self.assertIn(embedded, self.verified)

    def test_missing_hardened_runtime_is_rejected(self):
        self.hardened = False
        with self.assertRaisesRegex(RuntimeError, 'hardened runtime'):
            CHECKPOINT.verify_local_test_signatures(self.products)

    def test_disabled_library_validation_is_rejected(self):
        self.entitlements['com.apple.security.cs.disable-library-validation'] = True
        with self.assertRaisesRegex(RuntimeError, 'library validation'):
            CHECKPOINT.verify_local_test_signatures(self.products)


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


class NativeResultsTests(unittest.TestCase):
    """Exercise the sealed command boundary without launching either Xcode host."""

    @classmethod
    def setUpClass(cls):
        # Swift discovers methods on extensions in other files too. Index those
        # files once and require each contributing source in the stage manifest.
        cls.root = SCRIPT.parents[2]
        cls.sources = {suite: [] for suite in CHECKPOINT.TESTS}
        for target in ('MacDown2Tests', 'MacDown2UITests'):
            for path in (cls.root / 'MacDown2' / target).rglob('*.swift'):
                source = re.sub(r'//[^\n]*', '', path.read_text())
                for name in set(re.findall(r'^\s*(?:struct|final class|extension)\s+(\w+)', source, re.M)):
                    suite = target + '/' + name
                    if suite in cls.sources:
                        cls.sources[suite].append((path, source))

    def setUp(self):
        self.expected = {}
        self.inputs = {}
        for suite, files in self.sources.items():
            methods = self.expected[suite] = []
            for path, source in files:
                self.assertIn(str(path.relative_to(self.root)), CHECKPOINT.FIXTURES)
                if suite.startswith('MacDown2UITests/'):
                    methods.extend(re.findall(r'\bfunc (test\w+)\(\)', source))
                    continue
                # Only these simple literal arrays are used by the selected
                # Swift tests. Require review when a declaration changes shape.
                tests = re.findall(r'@Test(?:\(arguments: (.+)\))?\s+func (\w+)\(([^)]*)\)', source)
                self.assertEqual(len(tests), len(re.findall(r'^\s*@Test\b', source, re.M)))
                for arguments, name, params in tests:
                    if arguments:
                        labels = [param.strip().split(':')[0].split()[0] for param in params.split(',')]
                        name += '(' + ''.join(label + ':' for label in labels) + ')'
                        arrays = json.loads('[' + arguments + ']')
                        self.assertEqual(len(arrays), len(labels))
                        self.inputs[name] = [', '.join(map(json.dumps, row)) for row in product(*arrays)]
                    else:
                        self.assertEqual(params, '')
                    methods.append(name)

    def tree(self, suites):
        cases = []
        for suite in suites:
            for method in self.expected[suite]:
                suffix = '()' if suite.startswith('MacDown2Tests/') and '(' not in method else ''
                cases.append({'nodeType': 'Test Case', 'result': 'Passed',
                              'nodeIdentifierURL': 'test://com.apple.xcode/MacDown2/' + suite + '/' + method + suffix,
                              'children': [{'nodeType': 'Arguments', 'name': value, 'result': 'Passed'}
                                           for value in self.inputs.get(method, ())]})
        return {'testNodes': [{'nodeType': 'Test Plan', 'children': cases}]}

    def test_every_parameter_value_must_pass_once_regardless_of_order(self):
        suites = list(self.expected)
        self.assertEqual(sorted(map(len, self.inputs.values())), [2, 2, 2, 3, 4])
        for failure in ('reordered', 'missing', 'duplicate', 'unexpected', 'detached', 'skipped', 'failed'):
            with self.subTest(failure=failure):
                tree = self.tree(suites)
                rows, = [case['children'] for case in tree['testNodes'][0]['children'] if len(case['children']) == 4]
                if failure == 'reordered':
                    rows.reverse()
                    CHECKPOINT.passed_suites(tree, suites)
                    continue
                if failure == 'missing':
                    rows.pop()
                elif failure == 'duplicate':
                    rows[-1] = rows[0]
                elif failure == 'unexpected':
                    rows[0]['name'] = 'wrong'
                elif failure == 'detached':
                    tree['testNodes'].append(rows[0])
                else:
                    rows[0]['result'] = failure.title()
                with self.assertRaises(RuntimeError):
                    CHECKPOINT.passed_suites(tree, suites)

    def test_malformed_test_results_report_a_checkpoint_error(self):
        suites = list(self.expected)
        for change in ({'children': [None]}, {'children': None}, {'nodeIdentifierURL': None}):
            with self.subTest(change=change), self.assertRaisesRegex(RuntimeError, 'malformed native'):
                tree = self.tree(suites)
                tree['testNodes'][0]['children'][0].update(change)
                CHECKPOINT.passed_suites(tree, suites)

    def test_every_selected_method_is_required_exactly_once(self):
        suites = list(self.expected)
        self.assertEqual(list(map(len, self.expected.values())), [18, 11, 2, 1, 6, 2, 3])
        counts = CHECKPOINT.passed_suites(self.tree(suites), suites)
        self.assertEqual(counts, {suite: len(names) for suite, names in self.expected.items()})
        for failure in ('missing', 'duplicate', 'unexpected', 'skipped'):
            with self.subTest(failure=failure), self.assertRaises(RuntimeError):
                tree = self.tree(suites)
                cases = tree['testNodes'][0]['children']
                if failure == 'missing':
                    cases.pop()
                elif failure == 'duplicate':
                    cases[-1] = cases[-2]
                elif failure == 'unexpected':
                    cases[-1]['nodeIdentifierURL'] += 'Extra'
                else:
                    cases[-1]['result'] = 'Skipped'
                CHECKPOINT.passed_suites(tree, suites)

    def simulate(self, folder, failure=None):
        binding = {'tests': list(CHECKPOINT.TESTS), 'fixtureHashes': {}, 'xctestrun': 'plan',
                   'developerDirectory': '/dev', 'xcodeVersion': '26.6'}
        self.launches = []

        def command(args, **kwargs):
            if args[1] in ('-p', '-version'):
                return '/dev' if args[1] == '-p' else '26.6'
            if args[1] == 'test-without-building':
                suites = [item.split(':', 1)[1] for item in args if item.startswith('-only-testing:')]
                path = Path(args[args.index('-resultBundlePath') + 1])
                path.mkdir()
                self.assertLessEqual(kwargs['timeout'], 3600)
                self.assertEqual(args[args.index('-parallel-testing-enabled') + 1], 'NO')
                self.launches.append((suites, path, kwargs['pass_fds']))
                kwargs['log'].write_text('test log')
                if failure == 'first' or (failure == 'second' and len(self.launches) == 2):
                    raise RuntimeError('launch failed')
                return ''
            suites, path, _ = self.launches[-1]
            self.assertEqual(Path(args[-1]), path)
            if failure == 'second' and len(self.launches) == 2 and args[4] == 'tests':
                raise RuntimeError('incomplete result bundle')
            if args[4] == 'tests':
                return json.dumps(self.tree(suites))
            count = sum(len(self.expected[suite]) for suite in suites)
            if failure == 'inconsistent':
                count -= 1
            return json.dumps({'passedTests': count, 'totalTestCount': count,
                               'failedTests': 0, 'expectedFailures': 0, 'skippedTests': 0})

        with patch('builtins.print'), patch.object(CHECKPOINT, 'verify_stage', return_value=binding), \
                patch.object(CHECKPOINT, 'verify_test_plan'), \
                patch.object(CHECKPOINT, 'console_is_test_account') as console, \
                patch.object(CHECKPOINT, 'command', side_effect=command):
            if failure:
                error = 'launch failed'
                if failure == 'locked':
                    console.side_effect = [None, RuntimeError('test desktop locked')]
                    error = 'test desktop locked'
                elif failure == 'inconsistent':
                    error = 'count mismatch'
                with self.assertRaisesRegex(RuntimeError, error):
                    CHECKPOINT.run_acceptance(folder, 'abcd', folder, 42)
            else:
                CHECKPOINT.run_acceptance(folder, 'abcd', folder, 42)
            self.assertEqual(console.call_count, len(self.launches) + (failure == 'locked'))
        return next((folder / 'abcd').iterdir())

    def test_split_launches_use_the_same_lock_and_both_results(self):
        with tempfile.TemporaryDirectory() as directory:
            evidence = self.simulate(Path(directory))
            self.assertEqual(len(self.launches), 2)
            for (suites, path, lock), target in zip(self.launches, ('MacDown2Tests', 'MacDown2UITests')):
                self.assertEqual(suites, [s for s in self.expected if s.startswith(target + '/')])
                self.assertTrue((path.parent / 'tests.json').is_file())
                self.assertEqual(lock, (42,))
            self.assertNotEqual(self.launches[0][1].parent, self.launches[1][1].parent)
            receipt = json.loads((evidence / 'receipt.json').read_text())
            self.assertEqual(receipt['status'], 'AUTOMATED_NATIVE_PASSED_MANUAL_PENDING')
            self.assertEqual(receipt['counts']['passedTests'], 43)
            self.assertEqual(receipt['passedSuites'], {k: len(v) for k, v in self.expected.items()})

    def test_block_ui_after_inconsistent_counts_or_changed_console(self):
        for failure in ('inconsistent', 'locked'):
            with self.subTest(failure=failure), tempfile.TemporaryDirectory() as directory:
                evidence = self.simulate(Path(directory), failure)
                self.assertEqual(len(self.launches), 1)
                receipt = json.loads((evidence / 'receipt.json').read_text())
                self.assertEqual(receipt['status'], 'FAIL')

    def test_nonzero_exit_keeps_first_failure_and_available_results_without_retry(self):
        for point, launches in [('first', 1), ('second', 2)]:
            with self.subTest(point=point), tempfile.TemporaryDirectory() as directory:
                evidence = self.simulate(Path(directory), point)
                self.assertEqual(len(self.launches), launches)
                receipt = json.loads((evidence / 'receipt.json').read_text())
                self.assertEqual(receipt['status'], 'FAIL')
                self.assertEqual(receipt['error'], 'launch failed')
                for _, path, _ in self.launches:
                    self.assertTrue((path.parent / 'summary.json').is_file())
                if point == 'second':
                    self.assertTrue((self.launches[0][1].parent / 'tests.json').is_file())
                    self.assertIn('incomplete result bundle', str(receipt))


class TestHostWindowTests(unittest.TestCase):
    def test_regression_hosts_disable_animations_before_presentation_and_close(self):
        # These mounted fixtures exercised the same order-front transition
        # that stranded dispatch workers on a headless test host.
        source = SCRIPT.parents[1]
        for path in ('MacDown2Tests/HTMLResponseEncodingFixture.swift',
                     'MacDown2Tests/SecuredPreviewNetworkTests.swift',
                     'Packages/MacDownKit/Tests/EditorCoreTests/EditorLargeScrollGeometryTests.swift',
                     'Packages/MacDownKit/Tests/HighlightingTests/MarkdownViewportPainterTests.swift',
                     'Packages/MacDownKit/Tests/HighlightingTests/ViewportCacheRetirementBudgetTests.swift',
                     'Packages/MacDownKit/Tests/HighlightingTests/MarkdownSectionCacheSequentialProbeTests.swift'):
            with self.subTest(path=path):
                text = (source / path).read_text()
                start = text.index('window = NSWindow(')
                shown = re.search(r'window\.(?:makeKeyAndOrderFront|orderFront)\(', text[start:])
                self.assertIsNotNone(shown)
                setup = text[start:start + shown.start()]
                self.assertIn('window.animationBehavior = .none', setup)
                self.assertIn('window.isReleasedWhenClosed = false', setup)
                self.assertIn('window.close()', text[start + shown.end():])


if __name__ == '__main__':
    unittest.main()
