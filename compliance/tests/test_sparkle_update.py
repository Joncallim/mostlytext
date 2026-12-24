"""First MostlyText update. No Keychain, published assets or production signing identities."""

import base64
import hashlib
import importlib.util
import json
import os
from pathlib import Path
import plistlib
import secrets
import subprocess
import sys
import tempfile
import unittest
from unittest.mock import patch
import xml.etree.ElementTree as ET

SCRIPT = Path(__file__).resolve().parents[2] / 'release/macos/sparkle_update.py'
SPEC = importlib.util.spec_from_file_location('sparkle_update', SCRIPT)
update = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(update)

URL = 'https://mostlytext.app/rehearsal/MostlyText-1.0.0-7.dmg'
KEY = base64.b64encode(bytes(range(32))).decode()
SIGNATURE = base64.b64encode(bytes(range(64))).decode()


class SparkleUpdateTests(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.directory = Path(tmp.name)
        self.previous = self.directory / 'previous'
        self.current = self.directory / 'current'
        self.feed = self.directory / 'appcast.xml'
        self.build(self.previous, 6)
        self.dmg = self.build(self.current, 7)

    def build(self, directory, build, key=KEY, version='1.0.0', **overrides):
        plist = directory / 'MostlyText.app/Contents/Info.plist'
        plist.parent.mkdir(parents=True, exist_ok=True)
        info = dict(CFBundleIdentifier='app.mostlytext.MostlyText', CFBundleVersion=str(build),
                    CFBundleShortVersionString=version, LSMinimumSystemVersion='26.0',
                    MostlyTextDistributionChannel='production', SUFeedURL='https://mostlytext.app/appcast.xml',
                    SUDefaultsDomain='app.mostlytext.MostlyText.Updates',
                    SUPublicEDKey=key, SUVerifyUpdateBeforeExtraction=True, SURequireSignedFeed=True)
        plist.write_bytes(plistlib.dumps({**info, **overrides}))
        evidence = directory / 'evidence'
        evidence.mkdir(exist_ok=True)
        (evidence / 'summary.txt').write_text(
            'mode: release-candidate\ndistribution channel: production\nteam: TEAMID1234\n'
            'dirty: 0 changed paths\nlicence gate: passed\nbundle id: app.mostlytext.MostlyText\n'
            f'commit: {"a"*40}\ntree: {"b"*40}\nversion: {version} ({build})\n'
            f'Sparkle public key sha256: {hashlib.sha256(key.encode()).hexdigest()}\n'
            'notarisation app: 27cb6ad4-3fdc-4353-9971-fc197af117d1 Accepted\n'
            'notarisation dmg: e4a72912-f0dc-4d2f-9427-46ddd102790a Accepted\n'
            'notarisation log app: captured\nnotarisation log dmg: captured\n')
        dmg = directory / f'MostlyText-{version}-{build}.dmg'
        dmg.write_bytes(b'synthetic update bytes ' + str(build).encode())
        def entry(path):
            return f'{hashlib.sha256(path.read_bytes()).hexdigest()}  {path}\n'

        (evidence / 'SHA256SUMS').write_text(
            entry(dmg) + '# not distributed\n' + entry(plist) + entry(evidence / 'summary.txt'))
        return dmg

    def run_tool(self, verify=False, signature=SIGNATURE, url=URL):
        args = [str(self.previous), str(self.current), '--url', url]
        args += ['--verify', str(self.feed)] if verify else [
            '--prepare', str(self.feed), '--archive-signature', signature]
        return update.run(args)

    def test_release_identity_and_key_are_bound_to_both_receipts(self):
        for prop, value in [('CFBundleIdentifier', 'app.example.Other'), ('SURequireSignedFeed', 1),
                            ('SUVerifyUpdateBeforeExtraction', False), ('LSMinimumSystemVersion', '25.0'),
                            ('MostlyTextDistributionChannel', 'closed-beta'), ('SUFeedURL', URL),
                            ('CFBundleVersion', '6'), ('CFBundleShortVersionString', '0.1.0'),
                            ('key', base64.b64encode(b'Y' * 32).decode()), ('key', 'invalid')]:
            with self.subTest(prop=prop), self.assertRaises(ValueError):
                self.build(self.current, 7, **{prop: value})
                self.run_tool()
        self.assertFalse(self.feed.exists())

    def test_rejects_shared_or_empty_preferences_before_signature_checks_on_either_build(self):
        for directory, number in [(self.previous, 6), (self.current, 7)]:
            for domain in ['app.mostlytext.MostlyText', '']:
                with self.subTest(build=number, domain=domain):
                    self.build(directory, number, SUDefaultsDomain=domain)
                    with self.assertRaisesRegex(ValueError, 'unexpected app or update settings'):
                        self.run_tool()
                    self.assertFalse(self.feed.exists())
                    self.build(directory, number)

    def test_requires_consecutive_builds_and_no_marketing_version_rollback(self):
        for build, version in [(5, '1.0.0'), (7, '1.0.0'), (8, '1.0.0'), (6, '1.1.0')]:
            self.build(self.previous, build, version=version)
            with self.subTest(build=build, version=version), self.assertRaises(ValueError):
                self.run_tool()

    def test_requires_matching_release_records(self):
        for old, new in [('release-candidate', 'dry-run'), ('Accepted', 'Invalid'),
                         ('licence gate: passed', 'licence gate: failed'),
                         ('TEAMID1234', 'ANOTHER123'), ('captured', 'NOT captured'),
                         ('Sparkle public key sha256: ', 'Sparkle public key sha256: f'),
                         ('mode:', 'mode: dry-run\nmode:')]:
            self.build(self.previous, 6)
            summary = self.previous / 'evidence/summary.txt'
            summary.write_text(summary.read_text().replace(old, new))
            with self.subTest(old=old), self.assertRaises(ValueError):
                self.run_tool()

    @patch.object(update, 'verify_signature')
    def test_refuses_mixed_or_ambiguous_release_evidence(self, check):
        evidence = self.current / 'evidence'
        summary = evidence / 'summary.txt'
        plist = self.current / 'MostlyText.app/Contents/Info.plist'
        manifest = evidence / 'SHA256SUMS'
        for mismatch in ('summary', 'plist', 'duplicate', 'second-image', 'missing'):
            self.build(self.current, 7)
            sums = manifest.read_text()
            if mismatch == 'summary':
                summary.write_text(summary.read_text().replace('a' * 40, 'c' * 40))
            elif mismatch == 'plist':
                plist.write_bytes(plistlib.dumps({**plistlib.loads(plist.read_bytes()), 'Other': 'changed'}))
            elif mismatch == 'duplicate':
                manifest.write_text(sums + sums.splitlines()[0] + '\n')
            elif mismatch == 'second-image':
                manifest.write_text(sums + sums.splitlines()[0].replace('-7.dmg', '-8.dmg') + '\n')
            else:
                manifest.write_text(sums.splitlines()[0] + '\n')
            with self.subTest(mismatch=mismatch), self.assertRaises(ValueError):
                self.run_tool()
            self.assertFalse(self.feed.exists())
        check.assert_not_called()

    def test_refuses_changed_image_and_unexpected_recipient(self):
        for url in [URL.replace('https', 'http'), URL.replace('.app', '.app.evil'), URL + '?token=x',
                    URL.replace('/rehearsal/', '/../'), URL.replace('-7.', '-8.'),
                    URL.replace('/rehearsal/', '/%2e%2e/'), URL.replace('.app/', '.app@evil.org/')]:
            with self.subTest(url=url), self.assertRaises(ValueError):
                self.run_tool(url=url)
        for path in [self.dmg, self.previous / 'MostlyText-1.0.0-6.dmg']:
            original = path.read_bytes()
            path.write_bytes(original + b'!')
            with self.assertRaises(ValueError):
                self.run_tool()
            path.write_bytes(original)
        self.assertFalse(self.feed.exists())

    @patch.object(update, 'verify_signature')
    def test_canonical_first_item_and_signed_metadata(self, check):
        url = 'https://github.com/Joncallim/mostlytext/releases/download/v1.0.0/' + self.dmg.name
        draft = self.run_tool(url=url)
        xml = self.feed.read_bytes()
        self.assertEqual(draft['status'], 'unsigned-feed')
        self.assertEqual(check.call_count, 1)
        item, = ET.fromstring(xml).findall('channel/item')
        ns = '{http://www.andymatuschak.org/xml-namespaces/sparkle}'
        self.assertEqual(item.findtext(ns + 'version'), '7')
        self.assertEqual(item.findtext(ns + 'shortVersionString'), '1.0.0')
        self.assertEqual(item.findtext(ns + 'minimumSystemVersion'), '26.0')
        enclosure = item.find('enclosure')
        self.assertEqual(enclosure.get(ns + 'edSignature'), SIGNATURE)
        self.assertEqual(enclosure.get('url'), url)
        self.assertEqual(enclosure.get('length'), str(self.dmg.stat().st_size))
        with self.assertRaises(FileExistsError):
            self.run_tool(url=url)
        block = f'<!-- sparkle-signatures:\nedSignature: {SIGNATURE}\nlength: {len(xml)}\n-->\n'.encode()
        for bad in [xml, xml + block + b'!', xml + block * 2, xml.replace(b'26.0', b'27.0') + block,
                    xml + block.replace(str(len(xml)).encode(), b'0')]:
            self.feed.write_bytes(bad)
            with self.assertRaises(ValueError):
                self.run_tool(verify=True, url=url)
        self.feed.write_bytes(xml + block)
        check.reset_mock()
        receipt = self.run_tool(verify=True, url=url)
        self.assertEqual(check.call_count, 2)
        self.assertEqual(receipt['status'], 'verified-offline')
        self.assertEqual(receipt['feed_sha256'], hashlib.sha256(self.feed.read_bytes()).hexdigest())
        self.assertEqual(receipt['to']['dmg_sha256'], hashlib.sha256(self.dmg.read_bytes()).hexdigest())

    @unittest.skipUnless(sys.platform == 'darwin' and os.environ.get('SPARKLE_SIGN_UPDATE'),
                         'opt in with the locked Sparkle sign_update on the release Mac')
    def test_locked_signer_round_trip_without_keychain(self):
        # Generate a disposable seed in memory. The pinned tool reads it only through stdin.
        seed = secrets.token_bytes(32)
        public_key = subprocess.check_output(['/usr/bin/swift', '-e', '''
import Foundation
import CryptoKit
let secret = FileHandle.standardInput.readDataToEndOfFile()
let key = try Curve25519.Signing.PrivateKey(rawRepresentation: secret)
print(key.publicKey.rawRepresentation.base64EncodedString())
'''], input=seed).decode().strip()
        self.build(self.previous, 6, key=public_key)
        self.build(self.current, 7, key=public_key)

        def sparkle(*args, private=seed):
            return subprocess.check_output([os.environ['SPARKLE_SIGN_UPDATE'], '--ed-key-file', '-', *args],
                                           input=base64.b64encode(private) + b'\n').decode().strip()

        def invoke(*args):
            return json.loads(subprocess.check_output([sys.executable, SCRIPT, self.previous, self.current,
                                                       '--url', URL, *args]))

        with self.assertRaises(ValueError):
            self.run_tool(signature=sparkle('-p', self.dmg, private=secrets.token_bytes(32)))
        self.assertFalse(self.feed.exists())
        signature = sparkle('-p', self.dmg)
        sparkle('--verify', self.dmg, signature)
        invoke('--prepare', self.feed, '--archive-signature', signature)
        draft = self.feed.read_bytes()
        sparkle('-p', self.feed, private=secrets.token_bytes(32))
        with self.assertRaises(ValueError):
            self.run_tool(verify=True)
        self.feed.write_bytes(draft)
        sparkle('-p', self.feed)
        sparkle('--verify', self.feed)
        self.assertEqual(invoke('--verify', self.feed)['status'], 'verified-offline')
        self.feed.write_bytes(draft.replace(b'26.0', b'27.0'))
        sparkle('-p', self.feed)
        sparkle('--verify', self.feed)
        with self.assertRaises(ValueError):
            self.run_tool(verify=True)
