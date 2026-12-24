"""Prepare or verify MostlyText's single-item Sparkle rehearsal feed offline.

Inputs are the two intact, trusted sign-notarize-dmg.sh release directories.
This tool never signs, mounts, uploads or launches anything. Its receipt checks
the update path separately from Apple trust, installation and user-state tests.
"""

from __future__ import annotations

import argparse
import base64
import hashlib
import json
import os
from pathlib import Path
import plistlib
import re
import stat
import subprocess
import sys
from typing import NamedTuple
from xml.parsers.expat import ExpatError


FEED = 'https://mostlytext.app/appcast.xml'
BUNDLE = 'app.mostlytext.MostlyText'
SIGNATURE = rb'[A-Za-z0-9+/]{86}=='
FOOTER = b'<!-- sparkle-signatures:\n'


def require(ok, message):
    if not ok:
        raise ValueError(message)


def canonical(value, size):
    require(isinstance(value, str), 'missing Base64 value')
    data = base64.b64decode(value, validate=True)
    require(len(data) == size and base64.b64encode(data).decode() == value,
            'incorrect key or signature length or encoding')


def sha(data):
    return hashlib.sha256(data).hexdigest()


def read_file(path, limit=1024 * 1024):
    """Only use one snapshot for both the digest and the signature."""
    with os.fdopen(os.open(path, os.O_RDONLY | os.O_NOFOLLOW | os.O_NONBLOCK), 'rb') as stream:
        info = os.fstat(stream.fileno())
        require(stat.S_ISREG(info.st_mode) and 0 < info.st_size <= limit, f'invalid file or size: {path}')
        data = stream.read(info.st_size + 1)
        require(len(data) == info.st_size, f'file size changed: {path}')
        return data


class Release(NamedTuple):
    version: str
    build: int
    team: str
    key: str
    name: str
    digest: str
    commit: str
    tree: str

    def receipt(self):
        return dict(version=self.version, build=self.build, dmg=self.name,
                    dmg_sha256=self.digest, commit=self.commit, tree=self.tree)


def checksum_entries(manifest):
    # The sole public archive and both identity files must share one record.
    # Use its original paths for comparison only, so the output folder can move.
    entries = {}
    for line in manifest.decode().splitlines():
        if line.startswith('#'):
            continue
        digest, sep, filename = line.partition('  ')
        file = Path(filename)
        require(sep and re.fullmatch('[0-9a-f]{64}', digest) and file.name
                and '..' not in file.parts and file not in entries, 'invalid or duplicate checksum entry')
        entries[file] = digest
    return entries


def recorded_image(manifest, name, plist_bytes, summary_bytes):
    entries = checksum_entries(manifest)
    image = next(iter(entries), None)
    require(image and image.name == name and sum(p.suffix.lower() == '.dmg' for p in entries) == 1,
            'expected exactly one release DMG')
    parent = image.parent
    require(entries.get(parent / 'evidence/summary.txt') == sha(summary_bytes)
            and entries.get(parent / 'MostlyText.app/Contents/Info.plist') == sha(plist_bytes),
            'release metadata changed or missing from DMG manifest')
    return entries[image]


def release(path):
    plist_bytes = read_file(path / 'MostlyText.app/Contents/Info.plist')
    return release_record(path / 'evidence', plist_bytes)


def release_record(evidence, plist_bytes):
    """Check either the original app metadata or the bytes read from its disk image."""
    info = plistlib.loads(plist_bytes)
    require(isinstance(info, dict) and info.get('CFBundleIdentifier') == BUNDLE
            and info.get('MostlyTextDistributionChannel') == 'production'
            and info.get('SUDefaultsDomain') == BUNDLE + '.Updates'
            and info.get('SUFeedURL') == FEED and info.get('LSMinimumSystemVersion') == '26.0'
            and info.get('SUVerifyUpdateBeforeExtraction') is True
            and info.get('SURequireSignedFeed') is True, 'unexpected app or update settings')
    key = info.get('SUPublicEDKey')
    canonical(key, 32)
    version, build = info.get('CFBundleShortVersionString'), info.get('CFBundleVersion')
    require(isinstance(version, str) and re.fullmatch(r'[0-9]{1,18}(?:\.[0-9]{1,18}){2}', version)
            and isinstance(build, str) and re.fullmatch(r'[1-9][0-9]{0,17}', build), 'invalid app version')
    summary = {}
    summary_bytes = read_file(evidence / 'summary.txt')
    for line in summary_bytes.decode().splitlines():
        field, sep, value = line.partition(': ')
        require(sep and field not in summary and not field.startswith('UNVERIFIED'),
                'ambiguous or unverified release record')
        summary[field] = value
    expected = {
        'mode': 'release-candidate', 'distribution channel': 'production', 'dirty': '0 changed paths',
        'licence gate': 'passed', 'bundle id': BUNDLE, 'version': f'{version} ({build})',
        'Sparkle public key sha256': sha(key.encode()),
    }
    for field, value in expected.items():
        require(summary.get(field) == value, f'release record mismatch: {field}')
    for product in ('app', 'dmg'):
        require(re.fullmatch(r'[0-9a-fA-F]{8}(?:-[0-9a-fA-F]{4}){3}-[0-9a-fA-F]{12} Accepted',
                             summary.get('notarisation ' + product, ''))
                and summary.get('notarisation log ' + product) == 'captured',
                f'missing notarisation receipt for {product}')
    require(re.fullmatch('[A-Z0-9]{10}', summary.get('team', ''))
            and all(re.fullmatch('[0-9a-f]{40}', summary.get(k, '')) for k in ('commit', 'tree')),
            'invalid team or source identity')
    name = f'MostlyText-{version}-{build}.dmg'
    digest = recorded_image(read_file(evidence / 'SHA256SUMS'), name, plist_bytes, summary_bytes)
    return Release(version, int(build), summary['team'], key, name, digest, summary['commit'], summary['tree'])


def verify_signature(key, signature, data):
    """Apple CryptoKit verifies with the public key. sign_update --verify needs a private key."""
    canonical(signature, 64)
    result = subprocess.run(['/usr/bin/swift', '-e', '''
import Foundation
import CryptoKit
guard let rawKey = Data(base64Encoded: CommandLine.arguments[1]),
      let signature = Data(base64Encoded: CommandLine.arguments[2]),
      let key = try? Curve25519.Signing.PublicKey(rawRepresentation: rawKey) else { exit(1) }
let bytes = FileHandle.standardInput.readDataToEndOfFile()
exit(key.isValidSignature(signature, for: bytes) ? 0 : 1)
''', key, signature], input=data, timeout=90)
    require(result.returncode == 0, 'Sparkle signature verification failed')


def item(target, url, length, signature):
    # Only validated ASCII fields enter this fixed first-update format. No
    # external release notes, delta URLs, channel overrides or extra items.
    return f'''<?xml version="1.0" encoding="utf-8"?>
<!-- sparkle-sign-warning: Sign this file again after any change. -->
<rss version="2.0" xmlns:sparkle="http://www.andymatuschak.org/xml-namespaces/sparkle">
  <channel>
    <title>MostlyText</title>
    <item>
      <title>MostlyText {target.version}</title>
      <sparkle:version>{target.build}</sparkle:version>
      <sparkle:shortVersionString>{target.version}</sparkle:shortVersionString>
      <sparkle:minimumSystemVersion>26.0</sparkle:minimumSystemVersion>
      <enclosure url="{url}" sparkle:edSignature="{signature}" length="{length}" type="application/octet-stream" />
    </item>
  </channel>
</rss>
'''.encode()


def run(argv):
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('previous', type=Path, help='previous release output directory')
    parser.add_argument('target', type=Path, help='next release output directory')
    parser.add_argument('--url', required=True, help='full expected download URL including DMG name')
    parser.add_argument('--archive-signature', help='public output of sign_update -p on the final DMG')
    action = parser.add_mutually_exclusive_group(required=True)
    action.add_argument('--prepare', type=Path, help='create an unsigned appcast.xml without overwriting')
    action.add_argument('--verify', type=Path, help='check signed appcast.xml and the final DMG')
    args = parser.parse_args(argv)
    require(bool(args.prepare) == bool(args.archive_signature), 'provide archive signature only for preparation')
    feed = args.prepare or args.verify
    require(feed.name == 'appcast.xml', 'expected appcast.xml')
    current, target = release(args.previous), release(args.target)
    require(current.team == target.team and current.key == target.key, 'update identity changed')
    require(current.build + 1 == target.build and
            tuple(map(int, current.version.split('.'))) <= tuple(map(int, target.version.split('.'))),
            'expected consecutive builds and no version rollback')
    require(re.fullmatch(r'https://(?:github\.com/Joncallim/mostlytext/releases/download/[A-Za-z0-9][A-Za-z0-9._-]*'
                         r'|mostlytext\.app/rehearsal)/' + re.escape(target.name), args.url),
            'unexpected update URL or file name')

    require(sha(read_file(args.previous / current.name, 1024**3)) == current.digest, 'previous DMG changed')
    dmg = read_file(args.target / target.name, 1024**3)
    require(sha(dmg) == target.digest, 'target DMG changed')
    if args.verify:
        xml = read_file(feed)
        body, _, footer = xml.partition(FOOTER)
        match = re.fullmatch(rb'edSignature: (' + SIGNATURE + rb')\nlength: ([0-9]{1,7})\n-->\n', footer)
        require(match and match[2] == str(len(body)).encode(), 'missing or malformed Sparkle signing block')
        verify_signature(current.key, match[1].decode(), body)
        enclosure = re.search(rb'sparkle:edSignature="(' + SIGNATURE + rb')" ', body)
        require(enclosure, 'missing archive signature')
        signature = enclosure[1].decode()
        require(body == item(target, args.url, len(dmg), signature), 'unexpected feed contents')
    else:
        signature = args.archive_signature
    verify_signature(current.key, signature, dmg)
    if args.prepare:
        xml = item(target, args.url, len(dmg), signature)
        with feed.open('xb') as stream:
            stream.write(xml)
    return {'status': 'unsigned-feed' if args.prepare else 'verified-offline',
            'from': current.receipt(), 'to': target.receipt(), 'team': current.team,
            'public_key_sha256': sha(current.key.encode()), 'feed_url': FEED,
            'feed_sha256': sha(xml), 'archive_url': args.url, 'archive_length': len(dmg)}


if __name__ == '__main__':
    try:
        print(json.dumps(run(sys.argv[1:]), indent=2))
    except (OSError, ValueError, ExpatError, plistlib.InvalidFileException, subprocess.TimeoutExpired) as error:
        sys.exit(f'Update preflight stopped: {error}')
