"""Compare a trusted MostlyText build, its read-only DMG and an optional installed inventory.

Use an independent commit, DMG hash, team and public-key hash. Never launch an
app, read credentials, contact an Apple account or change a release record.
"""

import argparse
from contextlib import contextmanager
import hashlib
import json
import math
import os
from pathlib import Path
import plistlib
import re
import signal
import stat
import subprocess
import sys
import tempfile
import unicodedata

if __package__:
    from . import sparkle_update as update
else:
    import sparkle_update as update

require = update.require
sha = update.sha
read_file = update.read_file
APP = 'MostlyText.app'
CLI = 'Contents/MacOS/mostlytext-cli'
D2_NAME = 'MostlyTextQuickLookD2'
D2_ID = update.BUNDLE + '.QuickLook.Worker.D2'
D2_BINARY = ('Contents/PlugIns/MostlyTextQuickLook.appex/Contents/XPCServices/'
             f'MostlyTextQuickLookWorker.xpc/Contents/Frameworks/{D2_NAME}.framework/Versions/A/{D2_NAME}')
ARCHES = ('arm64', 'x86_64')
LOCK = 'MacDown2/Packages/MacDownKit/Package.resolved'
LIMIT = 16 * 1024 * 1024


def command(*args, diagnostics=False):
    completed = subprocess.run(args, stdin=subprocess.DEVNULL, stdout=subprocess.PIPE,
                               stderr=subprocess.STDOUT if diagnostics else subprocess.PIPE, timeout=180)
    # Keep absolute paths and any echoed build inputs out of the report.
    require(completed.returncode == 0, f'{Path(args[0]).name} failed at {args[1]} ({completed.returncode})')
    return completed.stdout


def unique(pairs):
    values = {}
    for key, value in pairs:
        require(key not in values, 'duplicate JSON key')
        values[key] = value
    return values


def record(data):
    def finite(token):
        number = float(token)
        require(math.isfinite(number), 'nonfinite JSON value')
        return number

    value = json.loads(data, object_pairs_hook=unique, parse_constant=finite, parse_float=finite)
    require(isinstance(value, dict), 'expected an object')
    return value


def digest(path):
    with os.fdopen(os.open(path, os.O_RDONLY | os.O_NOFOLLOW | os.O_NONBLOCK), 'rb') as stream:
        info = os.fstat(stream.fileno())
        require(stat.S_ISREG(info.st_mode), 'expected a regular file')
        h = hashlib.sha256()
        for chunk in iter(lambda: stream.read(1024 * 1024), b''):
            h.update(chunk)
        require(stream.tell() == info.st_size, 'unexpected file length')
        return {'sha256': h.hexdigest(), 'bytes': info.st_size}


def insert(entries, name, value):
    key = unicodedata.normalize('NFC', name)
    require(key not in entries, 'duplicate normalized path')
    entries[key] = value


def members(root):
    """Match the guest inventory, using an independent walker on the mounted volume."""
    result = {}

    def visit(folder):
        for child in folder.iterdir():
            mode = child.lstat().st_mode
            if stat.S_ISDIR(mode):
                visit(child)
                continue
            if stat.S_ISLNK(mode):
                info = {'target': os.readlink(child)}
            else:
                require(stat.S_ISREG(mode), 'unexpected app member')
                info = digest(child)
            insert(result, child.relative_to(root).as_posix(), info)

    require(stat.S_ISDIR(root.lstat().st_mode), 'expected a real app directory')
    visit(root)
    require(result, 'empty app')
    return result


def compare(expected, installed):
    data = read_file(installed, LIMIT)
    observed = {}
    for name, info in record(data).items():
        insert(observed, name, info)
    require(expected.keys() == observed.keys(), 'different installed file or link names')
    for name, required in expected.items():
        found = observed[name]
        require(isinstance(found, dict) and required == found
                and ('bytes' not in found or type(found['bytes']) is int),
                f'installed member mismatch at {name}')
    return sha(data)


def verify_image(image, expected):
    require(digest(image)['sha256'] == expected, 'unexpected final DMG digest')
    command('/usr/bin/hdiutil', 'verify', image)
    command('/usr/bin/codesign', '--verify', '--strict', image)


def check_ticket(log, member, arch, cdhash):
    path = log['archiveFilename'] + ('/' + member if member else '')
    # Apple can list the same CLI twice. All entries for that slice must agree.
    entries = {(item['digestAlgorithm'], item['cdhash']) for item in log['ticketContents']
               if item['path'] == path and item.get('arch') == arch}
    require(entries == {('SHA-256', cdhash)}, f'wrong or missing {arch or "image"} ticket for {member}')


def ticket(evidence, target, archive, summary):
    for action in ('submit', 'log'):
        result = read_file(evidence / f'notary-{target}-{action}.exitcode')
        require(result.strip() == b'0', f'failed notary {action} for {target}')
    submitted = record(read_file(evidence / f'notary-{target}-submit.json'))
    data = read_file(evidence / f'notary-{target}-log.json', LIMIT)
    log = record(data)
    job = submitted['id']
    require(isinstance(job, str) and isinstance(log['jobId'], str)
            and submitted['status'] == log['status'] == 'Accepted'
            and log['jobId'].lower() == job.lower() and log['archiveFilename'] == archive.name
            and type(log['statusCode']) is int and log['statusCode'] == 0
            and re.fullmatch('[0-9a-f]{64}', log['sha256'])
            and f'notarisation {target}: {job} Accepted'.lower() in (line.lower() for line in summary)
            and f'notarisation submit {target}: exit 0' in summary,
            f'unmatched Apple log for {target}')
    # The ZIP stays intact. Stapling modifies the DMG after Apple's acceptance.
    if target == 'app':
        require(digest(archive)['sha256'] == log['sha256'], 'changed notarisation archive')
    return log, sha(data)


def signature(path, team, arch=None, *, d2=False):
    options = ('--arch', arch) if arch else ()
    details = command('/usr/bin/codesign', '-dvvv', *options, path, diagnostics=True).decode()
    attrs = dict(row.split('=', 1) for row in details.splitlines() if '=' in row)
    require(re.search(r'^Authority=Developer ID Application: .+ \(' + re.escape(team) + r'\)$', details, re.M)
            and attrs.get('Timestamp') and re.fullmatch('[0-9a-f]{40}', attrs.get('CDHash', '')),
            'unexpected signing identity')
    if arch:
        require(attrs.get('TeamIdentifier') == team and re.search(r'flags=.*[(,]runtime[,)]', details),
                'unexpected binary signing settings')
        raw = command('/usr/bin/codesign', '-d', *options, '--xml', '--entitlements', '-', path)
        grants = plistlib.loads(raw) if raw else {}
        require(not grants.get('com.apple.security.get-task-allow'), 'unexpected debug entitlement')
        if d2:
            require(attrs.get('Identifier') == D2_ID and grants == {}, 'unexpected Quick Look D2 signature')
    return attrs['CDHash']


def check_d2_framework(file, release):
    framework = file.parents[2]
    alias = framework / D2_NAME
    require(stat.S_ISREG(file.lstat().st_mode) and alias.is_symlink() and alias.samefile(file),
            'unexpected Quick Look D2 layout')
    info = plistlib.loads(read_file(file.parent / 'Resources/Info.plist'))
    require(info.get('CFBundleIdentifier') == D2_ID and info.get('CFBundleExecutable') == D2_NAME
            and info.get('CFBundlePackageType') == 'FMWK' and info.get('CFBundleVersion') == str(release.build)
            and info.get('CFBundleShortVersionString') == release.version, 'mismatched Quick Look D2 metadata')
    command('/usr/bin/codesign', '--verify', '--strict', '--all-architectures', framework)


def binaries(app, inventory, release, tickets):
    hashes = {}
    for relative in sorted(inventory['artifact']['macho_files']):
        file = app / relative
        # The pinned source inventory also supports earlier, statically linked releases.
        if relative == D2_BINARY:
            check_d2_framework(file, release)
        require(set(command('/usr/bin/lipo', '-archs', file).decode().split()) == set(ARCHES),
                f'incomplete architectures for {relative}')
        command('/usr/bin/codesign', '--verify', '--strict', '--all-architectures', file)
        hashes[relative] = {}
        for arch in ARCHES:
            cdhash = signature(file, release.team, arch, d2=relative == D2_BINARY)
            for log in tickets:
                check_ticket(log, APP + '/' + relative, arch, cdhash)
            hashes[relative][arch] = cdhash
    require(CLI in hashes and 'Contents/MacOS/MacDown2' in hashes, 'incomplete signing inventory')
    return hashes


@contextmanager
def mount(image):
    # Never detach an existing volume, detach by label, or recursively delete a mount.
    point = Path(tempfile.mkdtemp(prefix='mostlytext-image-')).resolve()
    signals = {signal.SIGINT, signal.SIGHUP, signal.SIGTERM}
    try:
        prior = signal.pthread_sigmask(signal.SIG_BLOCK, signals)
        try:
            result = command('/usr/bin/hdiutil', 'attach', image, '-readonly', '-nobrowse', '-noautoopen',
                             '-mount', 'required', '-mountpoint', point, '-plist')
        finally:
            signal.pthread_sigmask(signal.SIG_SETMASK, prior)
        paths = [Path(item['mount-point']).resolve() for item in plistlib.loads(result)['system-entities']
                 if 'mount-point' in item]
        require(paths == [point] and os.path.ismount(point) and os.statvfs(point).f_flag & os.ST_RDONLY,
                'unexpected mount layout')
        yield point
    finally:
        prior = signal.pthread_sigmask(signal.SIG_BLOCK, signals)
        try:
            if os.path.ismount(point):
                command('/usr/bin/hdiutil', 'detach', point)
            require(not os.path.ismount(point), 'image is still mounted')
            point.rmdir()
        finally:
            signal.pthread_sigmask(signal.SIG_SETMASK, prior)


def source_tree(source, commit):
    require(re.fullmatch('[0-9a-f]{40}', commit), 'expected full commit ID')
    git = ('/usr/bin/git', '-C', source)
    require(command(*git, 'rev-parse', 'HEAD').decode().strip() == commit
            and Path(command(*git, 'rev-parse', '--show-toplevel').decode().rstrip('\n')).resolve() == source
            and not command(*git, 'status', '--porcelain', '--untracked-files=all'),
            'expected a clean checkout of the selected commit')
    return command(*git, 'rev-parse', 'HEAD^{tree}').decode().strip()


def product(volume, evidence, source, image, pins, tree):
    app = volume / APP
    require({p.name for p in volume.iterdir() if not p.name.startswith('.')} ==
            {APP, 'Applications', 'LICENSE.txt'} and os.readlink(volume / 'Applications') == '/Applications',
            'unexpected disk image contents')
    require(stat.S_ISDIR(app.lstat().st_mode), 'missing app')
    require(digest(volume / 'LICENSE.txt') == digest(source / 'LICENSE'), 'wrong disk image licence')
    command('/usr/bin/codesign', '--verify', '--deep', '--strict', '--all-architectures', app)
    raw = read_file(app / 'Contents/Info.plist')
    release = update.release_record(evidence, raw)
    require((release.commit, release.tree, release.digest, release.name, release.team, sha(release.key.encode()))
            == (pins.commit, tree, pins.dmg_sha256, image.name, pins.team, pins.key_sha256),
            'build record differs from expected source, image or signing configuration')
    info = plistlib.loads(raw)
    require(info['CFBundleName'] == info['CFBundleDisplayName'] == 'MostlyText'
            and info.get('SUDefaultsDomain') == update.BUNDLE + '.Updates'
            and not {'SUEnableAutomaticChecks', 'SUAutomaticallyUpdate', 'SUPromptUserOnFirstLaunch'} & info.keys(),
            'unexpected product name or update preferences')
    extension = app / 'Contents/PlugIns/MostlyTextQuickLook.appex'
    worker = extension / 'Contents/XPCServices/MostlyTextQuickLookWorker.xpc'
    for path, suffix in [(extension, '.QuickLook'), (worker, '.QuickLook.Worker')]:
        metadata = plistlib.loads(read_file(path / 'Contents/Info.plist'))
        require(metadata['CFBundleIdentifier'] == update.BUNDLE + suffix
                and metadata['CFBundleVersion'] == str(release.build)
                and metadata['CFBundleShortVersionString'] == release.version, 'mismatched Quick Look metadata')
    checker = Path(__file__).resolve().parents[2] / 'compliance/tools/compliance.py'
    report = command(sys.executable, '-B', checker, '--root', source, 'check', '--release', '--artifact', app)
    require(b'compliance check (release): passed, 0 unverified item(s)' in report.splitlines(),
            'expected strict artifact compliance')
    return release


def verify(pins):
    image = pins.dmg.absolute()
    source = pins.source.resolve(strict=True)
    tree = source_tree(source, pins.commit)
    evidence = image.parent / 'evidence'
    require(evidence.resolve(strict=True) == evidence and re.fullmatch('[A-Z0-9]{10}', pins.team),
            'unexpected evidence directory or team')
    verify_image(image, pins.dmg_sha256)
    checksum = read_file(evidence / 'SHA256SUMS')
    entries = update.checksum_entries(checksum)
    require(entries, 'empty signing manifest')
    parent = next(iter(entries)).parent
    summary = read_file(evidence / 'summary.txt').decode().splitlines()
    require('source Package.resolved sha256: ' + digest(source / LOCK)['sha256'] in summary
            and 'debug symbols: kept, UUIDs match (not distributed)' in summary,
            'missing dependency or debug symbol evidence')
    archive = image.parent / 'MostlyText-app.zip'
    app_log, app_hash = ticket(evidence, 'app', archive, summary)
    dmg_log, dmg_hash = ticket(evidence, 'dmg', image, summary)
    require(app_log['jobId'].lower() != dmg_log['jobId'].lower() and entries[parent / archive.name] == app_log['sha256'],
            'unexpected app archive receipt')
    check_ticket(dmg_log, '', None, signature(image, pins.team))
    inventory = record(read_file(source / 'compliance/inventory.json', LIMIT))
    with mount(image) as volume:
        release = product(volume, evidence, source, image, pins, tree)
        app = volume / APP
        hashes = binaries(app, inventory, release, [app_log, dmg_log])
        expected = members(app)
        require(entries[parent / APP / CLI] == expected[CLI]['sha256'], 'wrong embedded helper receipt')
        require(expected['Contents/Resources/LICENSE'] == digest(source / 'LICENSE'), 'wrong app licence')
        staged = image.parent / APP
        has_staged_app = os.path.lexists(staged)
        if has_staged_app:
            require(members(staged) == expected, 'original stapled app differs from disk image')
    require(digest(image)['sha256'] == pins.dmg_sha256 and checksum == read_file(evidence / 'SHA256SUMS')
            and source_tree(source, pins.commit) == tree, 'inputs changed during verification')
    installed = compare(expected, pins.installed) if pins.installed else None
    return {
        'schema': 1, **release.receipt(), 'team': release.team, 'key_sha256': pins.key_sha256,
        'signing_manifest_sha256': sha(checksum), 'app_log_sha256': app_hash, 'dmg_log_sha256': dmg_hash,
        'submitted_image_sha256_from_log': dmg_log['sha256'], 'binary_cdhashes': hashes,
        'lock_sha256': digest(source / LOCK)['sha256'],
        'inventory_source_sha256': digest(source / 'compliance/inventory.json')['sha256'],
        'notices_sha256': expected['Contents/Resources/THIRD_PARTY_NOTICES.md']['sha256'],
        'sbom_sha256': digest(source / 'compliance/generated/sbom.cdx.json')['sha256'],
        'verifier_sha256': digest(Path(__file__))['sha256'],
        'files_and_links': len(expected),
        'inventory_sha256': sha(json.dumps(expected, sort_keys=True, separators=(',', ':')).encode()),
        'staged_app_compared': has_staged_app,
        'installed_record_sha256': installed, 'installation': 'MATCH' if installed else 'NOT_RUN',
        'scope': 'Image and file identity only. No app launch, user journey or release approval.',
    }


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--dmg', type=Path, required=True)
    parser.add_argument('--dmg-sha256', required=True)
    parser.add_argument('--source', type=Path, required=True)
    parser.add_argument('--commit', required=True)
    parser.add_argument('--team', required=True)
    parser.add_argument('--key-sha256', required=True, help='SHA-256 of Base64 public key text without a newline')
    parser.add_argument('--installed', type=Path, help='guest file and link inventory in JSON')
    pins = parser.parse_args()

    def interrupt(signum, _frame):
        raise InterruptedError(f'signal {signum}')

    for sig in (signal.SIGINT, signal.SIGHUP, signal.SIGTERM):
        signal.signal(sig, interrupt)
    try:
        require(sys.platform == 'darwin' and os.getuid() != 0, 'expected a non-root Mac account')
        print(json.dumps(verify(pins), sort_keys=True, indent=2))
    except (ValueError, OSError, KeyError, TypeError, StopIteration, subprocess.SubprocessError,
            plistlib.InvalidFileException) as exc:
        reason = str(exc) if isinstance(exc, ValueError) else type(exc).__name__
        sys.exit(f'Installation verification failed: {reason}')


if __name__ == '__main__':
    main()
