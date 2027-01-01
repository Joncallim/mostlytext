"""Offline handoff controls. No disk images, signing identities or app launches."""

import json
import plistlib
from pathlib import Path
import shutil
import subprocess
import tempfile
from types import SimpleNamespace
import unittest
from unittest.mock import patch

from release.macos import verify_installation as verify


class InstallationTests(unittest.TestCase):
    def setUp(self):
        directory = tempfile.TemporaryDirectory()
        self.addCleanup(directory.cleanup)
        self.root = Path(directory.name)
        self.app = self.root / 'MostlyText.app'
        (self.app / 'Contents/MacOS').mkdir(parents=True)
        self.binary = self.app / 'Contents/MacOS/mostlytext-cli'
        self.binary.write_bytes(b'helper 7')
        (self.app / 'Contents/Café').write_bytes(b'')
        (self.app / 'helper').symlink_to('Contents/MacOS/mostlytext-cli')
        self.installed = self.root / 'observed.json'

    def test_changed_helper_or_link_and_missing_or_unexpected_member(self):
        expected = verify.members(self.app)
        def compare(observed):
            self.installed.write_text(json.dumps(observed))
            return verify.compare(expected, self.installed)

        self.assertEqual(compare(expected), verify.sha(self.installed.read_bytes()))
        self.binary.write_bytes(b'helper 6')
        for other in (verify.members(self.app), {**expected, 'helper': {'target': 'elsewhere'}},
                      {**expected, 'extra': expected['helper']}, {**expected, 'Contents/Café': {'bytes': False,
                       'sha256': verify.sha(b'')}}, {k: v for k, v in expected.items() if k != 'helper'}):
            with self.subTest(other=other), self.assertRaises(ValueError):
                compare(other)

    def test_guest_never_supplies_paths_to_open(self):
        expected = verify.members(self.app)
        for payload in (b'{"x":0,"x":1}', b'{"a":NaN}', b'[]', b'{"a":{"target":1}}',
                        b'{"a":null}', b'{"../probe":{"target":"x"}}'):
            self.installed.write_bytes(payload)
            with self.subTest(payload=payload), self.assertRaises(ValueError):
                verify.compare(expected, self.installed)
        self.installed.unlink()
        self.installed.symlink_to(self.binary)
        with self.assertRaises(OSError):
            verify.compare(expected, self.installed)

    def test_name_normalization_is_unambiguous_and_order_independent(self):
        expected = verify.members(self.app)
        reverse = dict(reversed(list(expected.items())))
        reverse['Contents/Cafe\u0301'] = reverse.pop('Contents/Café')
        self.installed.write_text(json.dumps(reverse))
        verify.compare(expected, self.installed)
        reverse['Contents/Café'] = expected['Contents/Café']
        self.installed.write_text(json.dumps(reverse))
        with self.assertRaises(ValueError):
            verify.compare(expected, self.installed)

    @unittest.skipUnless(shutil.which('perl'), 'stock macOS or Linux Perl')
    def test_capture_the_guest_format_without_following_links(self):
        command = ['perl', str(Path(verify.__file__).with_name('installed_files.pl')), str(self.app)]
        (self.app / 'Contents/broken').symlink_to('not-there')
        (self.app / 'directory').symlink_to('Contents')
        self.installed.write_bytes(subprocess.check_output(command))
        expected = verify.members(self.app)
        self.assertEqual(len(expected), 5)
        verify.compare(expected, self.installed)
        result = subprocess.run([*command[:-1], str(self.app / 'directory')], capture_output=True)
        self.assertNotEqual(result.returncode, 0)
        self.assertEqual(result.stdout, b'')

    def test_ticket_pairs_are_exact_even_for_duplicate_cli_records(self):
        member = 'MostlyText.app/Contents/MacOS/mostlytext-cli'
        item = dict(path='app.zip/' + member, arch='arm64', cdhash='a' * 40, digestAlgorithm='SHA-256')
        ticket = dict(archiveFilename='app.zip', ticketContents=[item, dict(item)])
        verify.check_ticket(ticket, member, 'arm64', 'a' * 40)
        for field, value in [('cdhash', 'c' * 40), ('digestAlgorithm', 'unknown')]:
            with self.subTest(field=field), self.assertRaises(ValueError):
                verify.check_ticket(dict(ticket, ticketContents=[item, {**item, field: value}]),
                                    member, 'arm64', 'a' * 40)
        for path, arch in [(member, 'x86_64'), ('copy/' + member, 'arm64')]:
            with self.subTest(path=path, arch=arch), self.assertRaises(ValueError):
                verify.check_ticket(ticket, path, arch, 'a' * 40)

    def test_preflight_does_not_mount_a_different_disk_image(self):
        image = self.root / 'MostlyText-1.0.0-7.dmg'
        image.write_bytes(b'preserved')
        with patch.object(verify, 'command') as run, self.assertRaisesRegex(ValueError, 'digest'):
            verify.verify_image(image, '1' * 64)
        run.assert_not_called()

    def test_framework_identity_and_both_tickets_follow_the_pinned_inventory(self):
        release = SimpleNamespace(build=10, version='1.0.0', team='TEAMID1234')
        files = {verify.CLI: 'first-party', 'Contents/MacOS/MacDown2': 'first-party'}
        inventory = {'artifact': {'macho_files': files}}
        binary = self.app / verify.D2_BINARY
        framework = binary.parents[2]
        info = binary.parent / 'Resources/Info.plist'
        metadata = dict(CFBundleIdentifier=verify.D2_ID, CFBundleVersion='10', CFBundleShortVersionString='1.0.0',
                        CFBundleExecutable=verify.D2_NAME, CFBundlePackageType='FMWK')
        grants = {}
        identity = verify.D2_ID

        def command(tool, *args, **_kwargs):
            if tool.endswith('lipo'):
                return b'arm64 x86_64'
            if args[0] == '--verify':
                return b''
            if '--entitlements' in args:
                return plistlib.dumps(grants) if args[-1] == binary else b''
            return (f'Authority=Developer ID Application: Test Owner ({release.team})\n'
                    f'TeamIdentifier={release.team}\nIdentifier={identity}\nTimestamp=now\n'
                    f'flags=0x10000(runtime)\nCDHash={"a" * 40}\n').encode()

        def ticket(name):
            return dict(archiveFilename=name, ticketContents=[
                dict(path=f'{name}/{verify.APP}/{relative}', arch=arch, digestAlgorithm='SHA-256', cdhash='a' * 40)
                for relative in files for arch in verify.ARCHES])

        with patch.object(verify, 'command', side_effect=command):
            old = verify.binaries(self.app, inventory, release, [ticket('old.zip'), ticket('old.dmg')])
            self.assertNotIn(verify.D2_BINARY, old)
            files[verify.D2_BINARY] = 'd2'
            info.parent.mkdir(parents=True)
            binary.write_bytes(b'framework')
            (framework / 'Versions/Current').symlink_to('A')
            (framework / verify.D2_NAME).symlink_to('Versions/Current/' + verify.D2_NAME)
            info.write_bytes(plistlib.dumps(metadata))
            logs = [ticket('app.zip'), ticket('app.dmg')]
            hashes = verify.binaries(self.app, inventory, release, logs)
            self.assertEqual(set(hashes[verify.D2_BINARY]), set(verify.ARCHES))
            for log in logs:
                entry = log['ticketContents'].pop()
                with self.assertRaisesRegex(ValueError, 'ticket'):
                    verify.binaries(self.app, inventory, release, logs)
                log['ticketContents'].append(entry)
            for key in metadata:
                info.write_bytes(plistlib.dumps({**metadata, key: 'wrong'}))
                with self.subTest(field=key), self.assertRaisesRegex(ValueError, 'Quick Look D2 metadata'):
                    verify.binaries(self.app, inventory, release, logs)
            info.write_bytes(plistlib.dumps(metadata))
            for identity, grants in [('wrong', {}), (verify.D2_ID, {'com.apple.security.network.client': True})]:
                with self.subTest(identity=identity), self.assertRaisesRegex(ValueError, 'Quick Look D2 signature'):
                    verify.binaries(self.app, inventory, release, logs)


class ReleaseHandoffTests(unittest.TestCase):
    def setUp(self):
        directory = tempfile.TemporaryDirectory()
        self.addCleanup(directory.cleanup)
        self.evidence = Path(directory.name)
        self.archive = self.evidence / 'MostlyText-app.zip'
        self.archive.write_bytes(b'original')
        self.lines = ['notarisation app: abcd1234-3fdc-4353-9971-fc197af117d1 Accepted', 'notarisation submit app: exit 0']
        self.job = dict(id='abcd1234-3fdc-4353-9971-fc197af117d1', status='Accepted')
        self.log = dict(jobId=self.job['id'], status='Accepted', archiveFilename=self.archive.name,
                        sha256=verify.sha(b'original'), statusCode=0)
        for action in ('submit', 'log'):
            (self.evidence / f'notary-app-{action}.exitcode').write_text('0\n')

    def check(self, log):
        (self.evidence / 'notary-app-submit.json').write_text(json.dumps(self.job))
        (self.evidence / 'notary-app-log.json').write_text(json.dumps(log))
        return verify.ticket(self.evidence, 'app', self.archive, self.lines)

    def test_job_identifiers_can_vary_in_letter_case(self):
        log = {**self.log, 'jobId': self.job['id'].upper()}
        self.assertEqual(self.check(log)[0], log)

    def test_nonsensical_numbers_are_never_json_evidence(self):
        for value in ('NaN', 'Infinity', '-Infinity', '1e9999'):
            with self.subTest(value=value), self.assertRaises(ValueError):
                verify.record('{"field": ' + value + '}')

    def test_wrong_job_or_archive_or_exit_code(self):
        self.assertEqual(self.check(self.log)[0], self.log)
        for field, wrong in [('sha256', '5' * 64), ('jobId', 'def'), ('status', 'Invalid'),
                             ('archiveFilename', 'previous.zip'), ('statusCode', False), ('statusCode', 1)]:
            with self.subTest(field=field, wrong=wrong), self.assertRaises(ValueError):
                self.check({**self.log, field: wrong})
        self.job['id'] = 'other-job'
        with self.assertRaises(ValueError):
            self.check({**self.log, 'jobId': self.job['id']})
        self.job['id'] = self.log['jobId']
        for action in ('submit', 'log'):
            path = self.evidence / f'notary-app-{action}.exitcode'
            path.write_text('1\n')
            with self.subTest(action=action), self.assertRaises(ValueError):
                self.check(self.log)
            path.write_text('0\n')
        self.archive.write_bytes(b'changed')
        with self.assertRaises(ValueError):
            self.check(self.log)

    def test_installer_rejects_wrong_source_even_when_the_version_matches(self):
        # Stub the system policy, release parser and signature calls, not the
        # comparison of mounted app, companion bundles and selected identity.
        source = self.evidence / 'checkout'
        source.mkdir()
        (source / 'LICENSE').write_text('terms')
        volume = self.evidence / 'image'
        app = volume / verify.APP
        quicklook = app / 'Contents/PlugIns/MostlyTextQuickLook.appex'
        worker = quicklook / 'Contents/XPCServices/MostlyTextQuickLookWorker.xpc'
        for bundle, suffix in [(app, ''), (quicklook, '.QuickLook'), (worker, '.QuickLook.Worker')]:
            (bundle / 'Contents').mkdir(parents=True)
            (bundle / 'Contents/Info.plist').write_bytes(plistlib.dumps(dict(
                CFBundleIdentifier=verify.update.BUNDLE + suffix, CFBundleVersion='7',
                CFBundleShortVersionString='1.0.0', CFBundleName='MostlyText',
                CFBundleDisplayName='MostlyText', SUDefaultsDomain=verify.update.BUNDLE + '.Updates')))
        (volume / 'Applications').symlink_to('/Applications')
        (volume / 'LICENSE.txt').write_text('terms')
        image = self.evidence / 'MostlyText-1.0.0-7.dmg'
        identity = verify.update.Release('1.0.0', 7, 'TEAMID1234', 'public key', image.name,
                                         'e' * 64, '1' * 40, '2' * 40)
        pins = SimpleNamespace(commit=identity.commit, team=identity.team, dmg_sha256=identity.digest,
                               key_sha256=verify.sha(identity.key.encode()))

        def read():
            return verify.product(volume, self.evidence, source, image, pins, identity.tree)

        with patch.object(verify.update, 'release_record', return_value=identity), \
                patch.object(verify, 'command', return_value=b'compliance check (release): passed, 0 unverified item(s)'):
            self.assertEqual(read(), identity)
            for key in vars(pins):
                with self.subTest(key=key), patch.object(pins, key, 'wrong'), self.assertRaises(ValueError):
                    read()
            with patch.object(verify, 'command', return_value=b'passed with missing resources'), \
                    self.assertRaisesRegex(ValueError, 'strict artifact'):
                read()
            (worker / 'Contents/Info.plist').write_bytes((app / 'Contents/Info.plist').read_bytes())
            with self.assertRaisesRegex(ValueError, 'Quick Look'):
                read()

    def test_cleanup_only_targets_the_fresh_mount_even_after_an_error(self):
        requested = []
        detached = []

        def command(_tool, action, *args):
            if action == 'attach':
                self.assertIn('-nobrowse', args)
                self.assertIn('-readonly', args)
                self.assertIn('-noautoopen', args)
                requested.append(args[args.index('-mountpoint') + 1])
                return plistlib.dumps({'system-entities': [{'mount-point': str(requested[-1])}]})
            self.assertEqual(action, 'detach')
            detached.append(args)
            return b''

        with patch.object(verify, 'command', side_effect=command), \
                patch.object(verify.os.path, 'ismount', side_effect=lambda p: p in requested and not detached), \
                patch.object(verify.os, 'statvfs') as flags:
            flags.return_value.f_flag = verify.os.ST_RDONLY
            with self.assertRaisesRegex(ValueError, 'deliberate'):
                with verify.mount(self.archive):
                    raise ValueError('deliberate')
            self.assertEqual(detached, [(requested[0],)])
            self.assertFalse(requested[0].exists())

    def test_empty_or_misdirected_mount_is_never_used(self):
        raw = plistlib.dumps({'system-entities': [{'mount-point': '/Volumes/other'}]})
        with patch.object(verify, 'command', return_value=raw) as command:
            with self.assertRaisesRegex(ValueError, 'mount layout'):
                with verify.mount(self.archive):
                    self.fail('did not reject mount')
            self.assertEqual(command.call_count, 1)
