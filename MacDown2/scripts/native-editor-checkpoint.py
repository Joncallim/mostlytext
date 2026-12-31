#!/usr/bin/env python3
"""Prepare or run the pinned editor checkpoint in the separate test account.

The default plan is read-only. Prepare builds and stages without launching the app.
Accept refuses unless the disposable test desktop is the unlocked console.
"""

import argparse
from contextlib import contextmanager
import fcntl
import hashlib
import json
import os
from pathlib import Path
import plistlib
import pwd
import re
import shutil
import signal
import stat
import subprocess
import sys
import tempfile
import time
import uuid


# xcresult counts a parameterized Swift method once. Check each Arguments
# child as well, since the summary count alone cannot detect a missing input.
COMPOSITION_INPUTS = {
    'compositionRechecksCurrentBytesAfterAnExternalChange(commit:)': ('false', 'true'),
    'pendingReloadAfterAccentBackspace(replacingSelection:undoEnabled:)': (
        'false, false', 'false, true', 'true, false', 'true, true',
    ),
    'useDiskCannotReplaceACompositionOrLoseRecovery(startDuringCleanup:)': ('false', 'true'),
    'useDiskAfterAMoveBelongsToThePublishedDraft(editDuringSave:)': ('false', 'true'),
    'reloadClampsThePrimarySelectionAndDropsSecondaries(_:)': (
        '"alpha beta gamma delta!"', '"alpha beta gam"', '"short"',
    ),
}

# Explicit case names keep a missing or renamed method from reducing acceptance.
CASES = {
    'MacDown2Tests/ExternalSourceFidelityTests': (
        'cleanInPlaceWriteReloadsExactBytesAndClampsSelection',
        'cleanReadFailureThenChangedDiskReloadsWithoutAFalseConflict',
        'keepMineThenSavePublishesLocalBytesWithoutAnOwnSaveConflict',
        'sameParentRenameRetainsTheDocumentAndPublishesItsNewSessionURL',
        'crossParentMoveKeepsDirtySourceOnItsUnavailableOriginalPath',
        'deletionKeepsTheLastEditorBytesAndRecoveryCopy',
        'realAtomicWriteStormConvergesOnTheLastDiskRevision',
        'disposeDuringRealDeletionDebounceRejectsTheRetiredObservation',
        *COMPOSITION_INPUTS,
        'compositionStartingDuringMoveCleanupKeepsTheMoveAndTheMarkedText',
        'teardownDuringCompositionCannotAdoptTheDeferredRead',
        'useDiskWhileMarkedDoesNotStartAChoiceToReplayLater',
        'reopenWhileMarkedDoesNotPromptOrDiscard',
        'aReturnedSourceCanMoveAgainAfterTheFirstCleanupFailed',
    ),
    'MacDown2Tests/UseDiskVersionRaceTests': (
        'recoveryVersionReassertionNeverLowersAnAlreadyNewerDraft',
        'anEditDuringTheRecoveryCleanupIsNotOverwrittenByTheReload',
        'aReloadThatIsNotSupersededStillLandsAndIsReportedAsReopened',
        'aNewerExternalRevisionDuringCleanupSupersedesUseDiskVersion',
        'newerRecoveryRecordBlocksAnOlderUseDiskCleanup',
        'aNewRecoveryLifetimeDuringConflictSnapshotRejectsTheOldChoice',
        'switchingTabsDuringConflictCleanupKeepsTheInactiveDraftRecoverable',
        'failedInactiveDraftPersistenceOffersRetryAfterConflictCleanup',
        'aTabSwitchDuringTheRecoveryCleanupLeavesBothDocumentsAlone',
        'aRecoveryLifetimeChangeDuringTheCleanupSupersedesTheReload',
        'disposalDuringTheRecoveryCleanupNeverInstallsTheSnapshot',
    ),
    'MacDown2Tests/ExternalFileWindowOccupancyTests': (
        'aHiddenWindowUpdatesItsTitleFromChangesAndStopsAfterClose',
        'threeRealWindowsHaveBoundedWatchDescriptorsAndAnExternalChangePositive',
    ),
    'MacDown2UITests/EditorTypingUITests': (
        'testTypingRoundTripsThroughDocument',
    ),
    'MacDown2UITests/ExternalFileChangesUITests': (
        'testCleanExternalReplacementReloadsWithoutAConflictSheet',
        'testDirtyExternalReplacementKeepsLocalTextUntilDiskVersionIsChosen',
        'testKeepMyChangesDismissesConflictAndPreservesEditorText',
        'testCancelThenUseDiskRevalidatesAgainstTheLatestDiskVersion',
        'testUseDiskResolutionShowsUnavailableStateWhenBackingFileVanishes',
        'testConflictCloseUseDiskClosesWithoutDiscardingTheExternalVersion',
    ),
    'MacDown2UITests/TabLifecycleUITests': (
        'testOpenFilesDirtyClosePromptAndRestore',
        'testQuickOpenReactivatesAnAlreadyOpenBackgroundTab',
    ),
    'MacDown2UITests/DeadKeyCompositionUITests': (
        'testDeadKeyCompositionCommitsAnAccentedCharacter',
        'testDeadKeyCompositionStillCommitsAfterAnUndo',
        'testAnExternalReloadDuringAnOpenCompositionIsNotReverted',
    ),
}
TESTS = tuple(CASES)
FIXTURES = (
    'MacDown2/Packages/MacDownKit/Tests/FileCoreTests/RecoveryBufferExternalReloadTests.swift',
    'MacDown2/MacDown2Tests/ExternalFileControllerSourceFidelityTests.swift',
    'MacDown2/MacDown2Tests/ExternalFileControllerCompositionTests.swift',
    'MacDown2/MacDown2Tests/UseDiskVersionRaceTests.swift',
    'MacDown2/MacDown2Tests/ExternalFileWindowOccupancyTests.swift',
    'MacDown2/MacDown2Tests/ExternalFileWindowIdleSupport.swift',
    'MacDown2/MacDown2UITests/EditorTypingUITests.swift',
    'MacDown2/MacDown2UITests/ExternalFileChangesUITests.swift',
    'MacDown2/MacDown2UITests/TabLifecycleUITests.swift',
    'MacDown2/MacDown2UITests/DeadKeyCompositionUITests.swift',
)


def require(condition, message):
    if not condition:
        raise RuntimeError(message)


def digest(path):
    result = hashlib.sha256()
    with path.open('rb') as stream:
        for part in iter(lambda: stream.read(1024 * 1024), b''):
            result.update(part)
    return result.hexdigest()


def command(args, *, cwd=None, log=None, timeout=1800, pass_fds=()):
    if log is None:
        return subprocess.run(args, cwd=cwd, check=True, timeout=timeout, capture_output=True, text=True).stdout
    with log.open('w') as output:
        process = subprocess.Popen(args, cwd=cwd, stdout=output, stderr=subprocess.STDOUT,
                                   start_new_session=True, pass_fds=pass_fds)
        try:
            code = process.wait(timeout=timeout)
        except subprocess.TimeoutExpired:
            os.killpg(process.pid, signal.SIGTERM)
            try:
                process.wait(timeout=10)
            except subprocess.TimeoutExpired:
                os.killpg(process.pid, signal.SIGKILL)
                process.wait()
            raise RuntimeError('timed out: ' + ' '.join(args))
    require(code == 0, 'failed (' + str(code) + '): ' + ' '.join(args) + '; log: ' + str(log))


def tree_manifest(root):
    entries = {}
    canonical_root = root.resolve(strict=True)
    for path in sorted(root.rglob('*')):
        name = path.relative_to(root).as_posix()
        mode = path.lstat().st_mode
        if stat.S_ISLNK(mode):
            require(path.resolve(strict=True).is_relative_to(canonical_root),
                    'product link escapes: ' + name)
            entries[name] = {'type': 'link', 'target': path.readlink().as_posix()}
        elif stat.S_ISREG(mode):
            entries[name] = {'type': 'file', 'sha256': digest(path), 'executable': bool(mode & 0o111)}
        elif stat.S_ISDIR(mode):
            entries[name] = {'type': 'directory'}
        else:
            raise RuntimeError('unsupported product entry: ' + name)
    return entries


def verify_test_plan(path):
    plan = plistlib.loads(path.read_bytes())
    hosts = {
        'MacDown2Tests': '__TESTROOT__/Release/MacDown2.app',
        'MacDown2UITests': '__TESTROOT__/Release/MacDown2UITests-Runner.app',
    }
    for target, host in hosts.items():
        record = plan.get(target)
        require(isinstance(record, dict), 'missing test target: ' + target)
        require(record.get('TestHostPath') == host, 'unverified test product path: ' + target)
        require(record.get('TestBundlePath') == '__TESTHOST__/Contents/PlugIns/' + target + '.xctest',
                'unverified test bundle path: ' + target)
        if target == 'MacDown2UITests':
            require(record.get('UITargetAppPath') == hosts['MacDown2Tests'],
                    'unverified test product path: UI target app')
    require('/Users/jonathanlim' not in str(plan), 'test plan references owner home')


# Use local development signing only. An ad hoc seal can verify successfully
# while the hardened app still cannot load its own package frameworks.
DEVELOPMENT_TEAM = '968BRM85G5'
SIGNATURE = 'Apple Development Release test build; not a formal V1 candidate'
DEVELOPMENT_REQUIREMENT = (
    'anchor apple generic and certificate leaf[subject.OU] = "' + DEVELOPMENT_TEAM + '"'
    ' and certificate leaf[field.1.2.840.113635.100.6.1.12] exists'
)


def verify_local_test_signatures(products):
    release = products / 'Release'
    app = release / 'MacDown2.app'
    runner = release / 'MacDown2UITests-Runner.app'
    bundles = (app, runner, app / 'Contents/PlugIns/MacDown2Tests.xctest',
               runner / 'Contents/PlugIns/MacDown2UITests.xctest')
    code = list(bundles)
    for bundle in bundles:
        require(bundle.is_dir() and not bundle.is_symlink(), 'local test product missing: ' + bundle.name)
        if bundle in (app, runner):
            result = subprocess.run(['/usr/bin/codesign', '--verify', '--deep', '--strict', str(bundle)],
                                    capture_output=True, text=True)
            require(result.returncode == 0, 'local test signature invalid: ' + bundle.name + ': '
                    + result.stderr.strip())
        frameworks = bundle / 'Contents/Frameworks'
        code.extend(frameworks.glob('*.framework'))
        code.extend(frameworks.glob('*.dylib'))

    # PackageFrameworks contains linker intermediates. dyld needs a loadable
    # copy in the app even when Xcode puts those intermediates first in its path.
    required = {'FileCore.framework'}
    required.update(path.name for path in (release / 'PackageFrameworks').glob('*.framework'))
    for name in sorted(required):
        require(app / 'Contents/Frameworks' / name in code, 'missing embedded library: ' + name)
    signature = subprocess.run(['/usr/bin/codesign', '--verify', '--strict', '--all-architectures',
                                '-R=' + DEVELOPMENT_REQUIREMENT, *map(str, code)],
                               capture_output=True, text=True)
    require(signature.returncode == 0, 'invalid development signature: ' + signature.stderr.strip())
    settings = subprocess.run(['/usr/bin/codesign', '-d', '--verbose=4', '--entitlements', '-', '--xml', str(app)],
                              capture_output=True, text=True)
    runtime = re.search(r'^CodeDirectory .*flags=0x[0-9a-fA-F]+\([^)]*\bruntime\b', settings.stderr, re.M)
    require(settings.returncode == 0 and runtime,
            'test app needs the hardened runtime')
    entitlements = plistlib.loads(settings.stdout.encode()) if settings.stdout else {}
    require(not entitlements.get('com.apple.security.cs.disable-library-validation'),
            'test app must retain library validation')


def passed_suites(test_tree, requested):
    prefix = 'test://com.apple.xcode/MacDown2/'
    remaining = {}
    for suite in requested:
        for method in CASES[suite]:
            suffix = '()' if suite.startswith('MacDown2Tests/') and '(' not in method else ''
            url = prefix + suite + '/' + method + suffix
            remaining[url] = COMPOSITION_INPUTS.get(method, ())

    def visit(node, parent=None):
        require(isinstance(node, dict), 'malformed native node')
        if node.get('nodeType') == 'Arguments':
            require(parent == 'Test Case', 'native input outside a test case')
        children = node.get('children', [])
        require(isinstance(children, list) and all(isinstance(child, dict) for child in children),
                'malformed native children')
        if node.get('nodeType') == 'Test Case':
            require(node.get('result') == 'Passed', 'native test case did not pass')
            url = node.get('nodeIdentifierURL')
            require(isinstance(url, str), 'malformed native case identifier')
            require(url in remaining, 'unexpected or repeated native case: ' + url)
            expected = remaining.pop(url)
            rows = [child for child in children if child.get('nodeType') == 'Arguments']
            require(all(row.get('result') == 'Passed' for row in rows), 'native input did not pass: ' + url)
            names = [row.get('name') for row in rows]
            require(len(names) == len(expected) and all(names.count(name) == 1 for name in expected),
                    'missing, repeated or unexpected native input: ' + url)
        for child in children:
            visit(child, node.get('nodeType'))

    require(isinstance(test_tree, dict) and isinstance(test_tree.get('testNodes'), list),
            'malformed native test tree')
    for node in test_tree['testNodes']:
        visit(node)
    require(not remaining, 'selected native cases did not execute: ' + str(sorted(remaining)))
    return {suite: len(CASES[suite]) for suite in requested}


def source_identity(repo, expected):
    require(repo.is_dir(), 'source checkout missing')
    actual = command(['/usr/bin/git', '-C', str(repo), 'rev-parse', 'HEAD']).strip()
    require(actual == expected and len(actual) == 40, 'source commit differs from pinned SHA')
    require(not command(['/usr/bin/git', '-C', str(repo), 'status', '--porcelain']), 'source checkout is dirty')
    return {name: digest(repo / name) for name in FIXTURES}


def stage_path(sha):
    require(len(sha) == 40 and all(character in '0123456789abcdef' for character in sha), 'invalid SHA')
    return Path('/Applications') / ('MostlyTextEditorCheckpoint-' + sha[:12])


def console_is_test_account():
    require(os.getuid() == os.geteuid() == 502, 'acceptance requires disposable UID 502')
    require(os.stat('/dev/console').st_uid == 502, 'test desktop is not active console')
    command(['/bin/launchctl', 'print', 'gui/502'])
    data = plistlib.loads(subprocess.check_output(['/usr/sbin/ioreg', '-a', '-n', 'Root', '-d', '1']))
    roots = data if isinstance(data, list) else [data]
    require(any(root.get('IOConsoleLocked') is False and any(
        user.get('kCGSSessionUserIDKey') == 502 and user.get('kCGSSessionOnConsoleKey') is True
        and user.get('kCGSessionLoginDoneKey') is True for user in root.get('IOConsoleUsers', []))
        for root in roots), 'test desktop is locked or not on console')
    require(not os.access('/Users/jonathanlim', os.R_OK)
            and not os.access('/Users/jonathanlim', os.X_OK),
            'test account can list or traverse owner home')


def verify_stage(stage, expected):
    require(stage.is_dir() and not stage.is_symlink(), 'protected stage missing or linked')
    require(stage.stat().st_uid == 501, 'stage is not owned by source owner')
    require(not os.access(stage, os.W_OK), 'stage is writable by test account')
    binding = json.loads((stage / 'binding.json').read_text())
    require(binding.get('signature') == SIGNATURE, 'unexpected local test signing mode')
    require(binding['sourceSHA'] == expected, 'stage source differs from pinned SHA')
    require(digest(stage / 'checkpoint.py') == binding['checkpointSHA256'], 'checkpoint entry point changed')
    require(tree_manifest(stage / 'Products') == binding['products'], 'staged test products changed')
    verify_local_test_signatures(stage / 'Products')
    require(digest(stage / 'source-fixtures.json') == binding['fixturesSHA256'], 'fixture manifest changed')
    return binding


def seal_stage(stage):
    # Xcode outputs and the copied entry point can inherit owner-only modes.
    # The test account must read the whole Products tree during verification.
    private_evidence = stage / 'evidence'
    # Keep the partial root private until every child is sealed.
    for path in [*stage.rglob('*'), stage]:
        info = path.lstat()
        mode = info.st_mode
        if stat.S_ISLNK(mode):
            # macOS checks the link itself when another user reads a framework.
            # Adjust only private product links, never the file they point to.
            if path.is_relative_to(stage / 'Products') and (mode & 0o555) != 0o555:
                require(info.st_nlink == 1, 'shared product link: ' + str(path))
                os.chmod(path, 0o555, follow_symlinks=False)
                after = path.lstat()
                require(os.path.samestat(info, after) and after.st_nlink == 1
                        and stat.S_IMODE(after.st_mode) == 0o555, 'unexpected product link permissions: ' + str(path))
            continue
        if path.is_relative_to(private_evidence):
            path.chmod(stat.S_IMODE(mode) & ~0o222)
        else:
            needs_execute = stat.S_ISDIR(mode) or bool(mode & 0o111)
            path.chmod(0o555 if needs_execute else 0o444)


def remove_partial_stage(partial):
    # Unlink needs a writable parent. Never chmod a rejected link or its target.
    for _, _, _, directory in os.fwalk(partial, follow_symlinks=False):
        os.fchmod(directory, 0o700)
    shutil.rmtree(partial)


def prepare(repo, sha):
    require(os.getuid() == os.geteuid() == 501, 'preparation requires owner UID 501')
    fixtures = source_identity(repo, sha)
    stage = stage_path(sha)
    require(not stage.exists(), 'stage already exists; refuse replacement')
    work = Path(tempfile.mkdtemp(prefix='MostlyTextEditorBuild-'))
    partial = stage.with_name(stage.name + '.partial-' + uuid.uuid4().hex)
    staged = False
    created = False

    try:
        developer_directory = command(['/usr/bin/xcode-select', '-p']).strip()
        xcode_version = command(['/usr/bin/xcodebuild', '-version']).strip()
        command(['python3', 'compliance/tools/compliance.py', 'check'], cwd=repo, log=work / 'compliance.log')
        command(['swiftformat', '--lint', 'MacDown2'], cwd=repo, log=work / 'format.log')
        command(['swiftlint', 'lint', '--strict', '--quiet', 'MacDown2'], cwd=repo, log=work / 'lint.log')
        command(['xcodegen', 'generate'], cwd=repo / 'MacDown2', log=work / 'xcodegen.log')
        command([str(repo / 'MacDown2/scripts/pin-xcode-package-versions.sh')], cwd=repo, log=work / 'pin.log')
        derived = work / 'derived'
        command([
            'xcodebuild', '-project', 'MacDown2/MacDown2.xcodeproj', '-scheme', 'MacDown2',
            '-configuration', 'Release', '-destination', 'platform=macOS', '-derivedDataPath', str(derived),
            '-onlyUsePackageVersionsFromResolvedFile', '-enableCodeCoverage', 'NO',
            'ENABLE_TESTABILITY=YES', 'CODE_SIGNING_ALLOWED=YES', 'REGISTER_APP=NO',
            'CODE_SIGN_STYLE=Manual', 'CODE_SIGN_IDENTITY=Apple Development', 'DEVELOPMENT_TEAM=' + DEVELOPMENT_TEAM,
            'SWIFT_ACTIVE_COMPILATION_CONDITIONS=$(inherited) RELEASE_PREVIEW_PROBE NATIVE_EDITOR_CHECKPOINT',
            'build-for-testing',
        ], cwd=repo, log=work / 'build.log', timeout=5400)
        command([str(repo / 'MacDown2/scripts/pin-xcode-package-versions.sh'), '--check'], cwd=repo,
                log=work / 'pin-check.log')
        require(source_identity(repo, sha) == fixtures, 'source or fixtures changed during build')
        products = derived / 'Build/Products'
        plans = list(products.glob('*.xctestrun'))
        require(len(plans) == 1, 'expected one pinned Xcode test plan')
        verify_test_plan(plans[0])
        verify_local_test_signatures(products)
        product_entries = tree_manifest(products)
        require(shutil.disk_usage('/Applications').free > sum(
            path.stat().st_size for path in products.rglob('*') if path.is_file() and not path.is_symlink()
        ) * 2, 'insufficient space for protected stage')
        partial.mkdir(mode=0o700)
        created = True
        shutil.copytree(products, partial / 'Products', symlinks=True)
        shutil.copy2(Path(__file__), partial / 'checkpoint.py')
        (partial / 'source-fixtures.json').write_text(json.dumps(fixtures, indent=2, sort_keys=True) + '\n')
        shutil.copytree(work, partial / 'evidence', ignore=shutil.ignore_patterns('derived'))
        binding = {'sourceSHA': sha, 'xctestrun': plans[0].name, 'tests': TESTS,
                   'developerDirectory': developer_directory, 'xcodeVersion': xcode_version,
                   'products': product_entries, 'fixtureHashes': fixtures,
                   'fixturesSHA256': digest(partial / 'source-fixtures.json'),
                   'checkpointSHA256': digest(partial / 'checkpoint.py'),
                   'signature': SIGNATURE}
        (partial / 'binding.json').write_text(json.dumps(binding, indent=2, sort_keys=True) + '\n')
        seal_stage(partial)
        require(tree_manifest(partial / 'Products') == product_entries, 'sealed products differ')
        verify_local_test_signatures(partial / 'Products')
        partial.rename(stage)
        staged = True
        print(json.dumps({'status': 'STAGED_NO_LAUNCH', 'sourceSHA': sha, 'stage': str(stage),
                          'fixtureManifestSHA256': binding['fixturesSHA256']}))
    finally:
        try:
            if not staged:
                failure = Path('/Users/Shared') / ('MostlyTextEditorCheckpointFailure-' + sha[:12] + '-' + uuid.uuid4().hex)
                failure.mkdir(mode=0o700)
                for log in work.glob('*.log'):
                    shutil.copy2(log, failure / log.name)
                print('PREPARATION_FAILURE_LOGS: ' + str(failure), file=sys.stderr)
        finally:
            try:
                if created and not staged:
                    remove_partial_stage(partial)
            finally:
                shutil.rmtree(work)


@contextmanager
def acceptance_lock(evidence_root):
    # Separate terminals and chats can invoke the same protected executor.
    # Keep one lock per test account, including across different stage SHAs.
    evidence_root.mkdir(mode=0o700, parents=True, exist_ok=True)
    descriptor = os.open(evidence_root / '.accept.lock',
                         os.O_CREAT | os.O_RDWR | os.O_NOFOLLOW | os.O_NONBLOCK, 0o600)
    try:
        owner = os.fstat(descriptor)
        require(stat.S_ISREG(owner.st_mode) and owner.st_uid == os.geteuid(),
                'protected checkpoint lock must be a regular file owned by the test account')
        try:
            fcntl.flock(descriptor, fcntl.LOCK_EX | fcntl.LOCK_NB)
        except BlockingIOError:
            raise RuntimeError('another protected editor checkpoint is running in this test account') from None
        yield descriptor
    finally:
        os.close(descriptor)


def run_host(plan, directory, suites, lock_descriptor, deadline, host):
    directory.mkdir()
    bundle = directory / 'native.xcresult'
    args = ['/usr/bin/xcodebuild', 'test-without-building', '-xctestrun', str(plan),
            '-destination', 'platform=macOS', '-parallel-testing-enabled', 'NO',
            '-test-timeouts-enabled', 'YES', '-default-test-execution-time-allowance', '120',
            '-maximum-test-execution-time-allowance', '240', '-resultBundlePath', str(bundle)]
    args.extend('-only-testing:' + item for item in suites)
    host.update({'tests': suites, 'command': args, 'started': time.time(), 'status': 'FAIL'})
    try:
        console_is_test_account()
        remaining = deadline - time.monotonic()
        require(remaining > 0, 'native checkpoint time budget exhausted')
        try:
            # A child outliving the executor must still hold the account lock.
            command(args, log=directory / 'xcodebuild.log', timeout=remaining, pass_fds=(lock_descriptor,))
        finally:
            # XCTest can return useful partial results after a nonzero exit.
            # Record both reads independently without hiding the launch error.
            if bundle.is_dir():
                for part in ('summary', 'tests'):
                    try:
                        raw = command(['/usr/bin/xcrun', 'xcresulttool', 'get', 'test-results', part,
                                       '--path', str(bundle)], timeout=60)
                        (directory / (part + '.json')).write_text(raw)
                    except (OSError, RuntimeError, subprocess.SubprocessError) as error:
                        host.setdefault('resultErrors', {})[part] = str(error)
        require(bundle.is_dir() and not host.get('resultErrors'), 'native result bundle missing or unreadable')
        counts = json.loads((directory / 'summary.json').read_text())
        host['counts'] = counts
        total = sum(len(CASES[suite]) for suite in suites)
        expected = {'passedTests': total, 'totalTestCount': total, 'failedTests': 0,
                    'skippedTests': 0, 'expectedFailures': 0}
        require(all(type(counts.get(k)) is int and counts[k] == v for k, v in expected.items()),
                'native test count mismatch in ' + directory.name)
        host['passedSuites'] = passed_suites(json.loads((directory / 'tests.json').read_text()), suites)
        host['status'] = 'PASS'
    finally:
        host['finished'] = time.time()


def run_acceptance(stage, sha, evidence_root, lock_descriptor):
    binding = verify_stage(stage, sha)
    require(binding['tests'] == list(TESTS), 'staged test selection differs from the checkpoint')
    plan = stage / 'Products' / binding['xctestrun']
    verify_test_plan(plan)
    evidence = evidence_root / sha / uuid.uuid4().hex
    evidence.mkdir(parents=True, exist_ok=False)
    result = {'sourceSHA': sha, 'stage': str(stage), 'tests': binding['tests'],
              'fixtureHashes': binding['fixtureHashes'], 'started': time.time(), 'status': 'FAIL', 'hosts': {}}
    try:
        result['developerDirectory'] = command(['/usr/bin/xcode-select', '-p']).strip()
        result['xcodeVersion'] = command(['/usr/bin/xcodebuild', '-version']).strip()
        require(result['developerDirectory'] == binding['developerDirectory']
                and result['xcodeVersion'] == binding['xcodeVersion'], 'Xcode differs from the pinned build')
        # A mixed session stalled before XCTest opened the UI suite. Use two
        # serial sessions from the same sealed plan under one shared timeout.
        deadline = time.monotonic() + 3600
        for name, target in [('components', 'MacDown2Tests'), ('ui', 'MacDown2UITests')]:
            suites = [suite for suite in TESTS if suite.startswith(target + '/')]
            host = result['hosts'][name] = {}
            run_host(plan, evidence / name, suites, lock_descriptor, deadline, host)
        hosts = result['hosts'].values()
        result['passedSuites'] = {s: n for host in hosts for s, n in host['passedSuites'].items()}
        require(set(result['passedSuites']) == set(TESTS), 'incomplete native test selection')
        result['counts'] = {k: sum(host['counts'][k] for host in hosts)
                            for k in ('totalTestCount', 'passedTests', 'failedTests', 'skippedTests', 'expectedFailures')}
        result['status'] = 'AUTOMATED_NATIVE_PASSED_MANUAL_PENDING'
    except (OSError, ValueError, KeyError, RuntimeError, subprocess.SubprocessError) as error:
        result['error'] = str(error)
        raise
    finally:
        result['finished'] = time.time()
        (evidence / 'receipt.json').write_text(json.dumps(result, indent=2, sort_keys=True) + '\n')
        print(json.dumps({'status': result['status'], 'evidence': str(evidence)}))


def accept(stage, sha):
    console_is_test_account()
    logs = Path('Library/Logs/MostlyTextEditorCheckpoint')
    account_home = Path(pwd.getpwuid(os.geteuid()).pw_dir)
    with acceptance_lock(account_home / logs) as descriptor:
        run_acceptance(stage, sha, Path.home() / logs, descriptor)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('action', choices=('plan', 'prepare', 'accept'))
    parser.add_argument('--sha', required=True, help='exact 40-character source commit')
    parser.add_argument('--source', default=str(Path(__file__).resolve().parents[2]))
    options = parser.parse_args()
    stage = stage_path(options.sha)
    if options.action == 'plan':
        fixtures = source_identity(Path(options.source), options.sha)
        print(json.dumps({'status': 'PLANNED_NO_LAUNCH', 'sourceSHA': options.sha,
                          'stage': str(stage), 'tests': TESTS, 'fixtureHashes': fixtures}, indent=2))
    elif options.action == 'prepare':
        prepare(Path(options.source), options.sha)
    else:
        accept(stage, options.sha)


if __name__ == '__main__':
    try:
        main()
    except (OSError, ValueError, KeyError, RuntimeError, subprocess.SubprocessError) as error:
        print('REFUSED: ' + str(error), file=sys.stderr)
        sys.exit(1)
