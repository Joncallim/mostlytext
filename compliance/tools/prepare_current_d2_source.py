#!/usr/bin/env python3
"""Project the verified D2 review into a current source-only candidate."""

import argparse
import gzip
import hashlib
import io
import json
from pathlib import Path, PurePosixPath
import re
import tarfile
from tempfile import TemporaryDirectory
from zipfile import ZipFile

import prepare_d2_source_offer as historical
from audit_d2_go_runtime import inspect_wasm
from project_d2_cctld import project as project_cctld, verify_query as verify_cctld_query
from seed_d2_module_proxy import CURRENT_OVERRIDES, MODULE_PROJECTIONS, project_module, projected_module_path

ROOT = Path(__file__).resolve().parents[2]
EVIDENCE = Path('compliance/evidence/d2-script-correspondence')
HISTORICAL_REVIEW_SHA = 'c0d4d4757033f01ff7b8df28c414c5efded6c6b804f84ace85ad545a6bc06ce9'
GO_SOURCE_SHA = 'e1cb5582aab588668bc04c07de18688070f6b8c9b2aaf361f821e19bd47cfdbd'
DAGRE_SHA = '4f4f0d00f3779fead136569073926ab6e2a8e6f4e0db41f6575e36ae2f7e98ad'
DOCUMENT_FONT_RECEIPT_SHA = '2fda9db9842af7c13373c889a76a8f66bcad2bcfef15d5f5d9da32b19d0d1fbf'
GO_POWER_RECEIPT_SHA = 'fe9f8b53636563c74d3c9ec29de722e71f7bb3eb6fc2c644f5317e6c71d87665'
GO_SNAPPY_RECEIPT_SHA = 'ae4ee39413e1e1eedb0206c3487094b243bcab2c1e207f9dab68a8e937f9f8b7'
GO_KECCAK_RECEIPT_SHA = 'de4bb63f78123ace8df92f9159e50b7e8e331cce2f93864d3544c495244a3484'
GO_DECIMAL_RECEIPT_SHA = 'bebdcccff36a964b247a7b0ed0ede0a574727a9e46b4d1ec34d4301f7882fb12'
GO_NUMERIC_RUNTIME_RECEIPT_SHA = '99cfa0b675e0926ef85335a95c7a8364c5b91bab6f3c372ea89acd1be7974c63'
GO_BORINGSSL_RSA_RECEIPT_SHA = '599500c396da944b0e49fb06758c623e2e8f6d979273546e0c5b08e6b1cdbc27'
GO_MODULE_FIXTURE_RECEIPT_SHA = 'cbc084b75f85283ce06c8f0782c99d9aecac835b3b154773321445e80575090b'
GO_INFLATE_RECEIPT_SHA = 'ac5eb8a5daa39baadb0c6fbc10cf4259a7b752a4d460dd313edae4ac4d03fa76'
GO_BIDI_RECEIPT_SHA = '23954a7c14c1b94aa64b7efb94dfa09a04affa2943488e5d44359d4381b97ba8'
GO_PDQSORT_RECEIPT_SHA = '653cec020b765e63ef4474c1917f04b58eb4585300578cf19b9d722393fb13da'
GO_SWISS_MAP_RECEIPT_SHA = 'eac31e0e9e43b537c2ed89e9b71c5da15dc4cb75e33300011e26a409e7fb3f84'
PUBLIC_SUFFIX_RECEIPT_SHA = '508aa2063e385340e557e3f8952c9726fa8fd21703ec19084a2135445fb87444'
REGEXP2_RECEIPT_SHA = '296d5efa4b74265c1d11a7322c50edeefb7859c5b795d843d129122e703add3f'
CHROMA_PYGMENTS_RECEIPT_SHA = '6c389c66b551b7bef636b3f6894310695e383e06a86526499596bfaf76d20d8c'
GO_SIZECLASS_RECEIPT_SHA = '9413fcb8472170d610e6b96610b418f1f6d1a00f7aa6c423a7e2e3e9be669f12'
GO_UNUSED_PLATFORM_BINARY_RECEIPT_SHA = '0dd5d93691b5d008af5326549911f4c2eec7ff31bd3d39aaace99d25bf56e517'
GO_UNUSED_TEST_BINARY_RECEIPT_SHA = '8a3fa880087ff507e1eacd76cb0c8b9615c39833376c81558c40a5278fd24571'
ELK_EMULATION_RECEIPT_SHA = 'a40ff49d98e4cd7fadeb1fd614ecbdb330094a103fc536f041a823282ab6c8d8'
ELKJS_ARCHIVE = 'upstream/elkjs-0.8.2-source.tar.gz'
ELKJS_SHA = 'b711d4b94005ae4a8deeeec5ccb8e3eab1ef9017991e613ce9a93ccd4453af10'
ELKJS_UNUSED_WRAPPER = {
    'elkjs-0.8.2/gradle',
    'elkjs-0.8.2/gradle/wrapper',
    'elkjs-0.8.2/gradle/wrapper/gradle-wrapper.jar',
    'elkjs-0.8.2/gradle/wrapper/gradle-wrapper.properties',
    'elkjs-0.8.2/gradlew',
    'elkjs-0.8.2/gradlew.bat',
}
OMIT = {
    'build-inputs/go1.24.6.darwin-arm64.tar.gz',
    'original-review/publisher/d2-0.1.33.tgz',
    'original-review/upstream/d2-source-581c9109.tar.gz',
    'original-review/manifest.json',
    'native-source/manifest.json',
    'native-source/notices/THIRD_PARTY_NOTICES.md',
    'native-source/notices/sbom.cdx.json',
    'distribution-snapshot/d2-browser.js',
    'distribution-snapshot/d2-browser-pre-split.js',
    'distribution-snapshot/d2.wasm',
    'upstream/google-brotli-v1.1.0-git-snapshot.tar.gz',
    'upstream/google-brotli-v1.1.0-source.tar.gz',
}

CANDIDATE_EVIDENCE = (
    'README.md', 'additional-origins.json', 'color.go', 'dagre-intersect.js',
    'embedded-script-offsets.json', 'fixtures.json', 'latex_common.go', 'latex_embed.go',
    'latex_embed_wasm.go', 'levelhandler.go', 'mathjax-entry.cjs', 'point.go',
    'render-result.json', 'replay.json', 'rough-entry.ts', 'rough-path.patch',
    'runtime-receipt.json', 'source.json', 'verify-browser.cjs',
    'colors.go', 'colorparser.go', 'ipow.go', 'module-overrides.json',
    'ipow-compare.go', 'verify-ipow.py', 'go-stdlib-current.json', 'go-stdlib-current.tsv',
    'go-retained-origins.json',
    'go-runtime-source-replay.json', 'go-runtime-source-comment.txt',
    'go-keccak-source-replay.json', 'go-keccak-attribution.json', 'go-colorful-hsluv.json', 'go-softfloat-warren.json',
    'go-amd64-ieee-crc32.json', 'go-amd64-ieee-crc32.md', 'go-amd64-ieee-crc32-render.json',
    'go-browser-errno-nacl.h', 'go-browser-syscalls-nacl.h', 'go-browser-errno-origin.json',
    'go-unused-race-objects.json', 'go-unused-race-objects.md',
    'go-unused-platform-binaries.json', 'go-unused-platform-binaries.md',
    'go-unused-test-binaries.json', 'go-unused-test-binaries.md',
    'go-native-cryptography-origins.json', 'go-native-cryptography-origins.md',
    'go-native-assembly-origins.json', 'go-native-assembly-origins.md',
    'go-pow-origin.json', 'go-pow-origin.md',
    'go-snappy-encoder-origin.json', 'go-snappy-encoder-origin.md', 'go-inflate-table-origin.json',
    'go-unicode-bidi-origin.json', 'go-decimal-conversion-origin.json', 'go-decimal-conversion-origin.md',
    'go-pdqsort-origin.json', 'go-pdqsort-origin.md',
    'go-numeric-runtime-origins.json', 'go-numeric-runtime-origins.md',
    'go-boringssl-rsa-table.json', 'go-boringssl-rsa-table.md',
    'go-module-fixture-exclusions.json', 'go-module-fixture-exclusions.md',
    'go-swiss-map-origin.json', 'go-swiss-map-origin.md',
    'go-sizeclass-origin.json', 'go-sizeclass-origin.md',
    'registry-data-origins.json', 'cctld-wikidata-snapshot.json', 'cctld-wikidata-response.json.gz',
    'locale-table-replay.json',
    'xerrors-printf-origin.json', 'regexp2-origin.json', 'regexp2-origin.md',
    'chroma-embedded-inputs.json.gz', 'chroma-pygments-origin.json',
)


def sha(data):
    return hashlib.sha256(data).hexdigest()


def checked(path, expected):
    data = path.read_bytes()
    if sha(data) != expected:
        raise ValueError(f'Reviewed source input differs: {path.name}')
    return data


def manifest_files(files):
    return {key: {'path': key, 'size': len(body), 'sha256': sha(body)}
            for key, body in sorted(files.items())}


def verify_mathjax_webfonts(files, record):
    expected = record['webfonts']
    for name, layouts in record['archive_layouts'].items():
        seen = {layout: set() for layout in layouts}
        with tarfile.open(fileobj=io.BytesIO(files[name]), mode='r:gz') as archive:
            for entry in archive:
                relative = entry.name.partition('/')[2]
                for layout in layouts:
                    if not relative.startswith(layout) or not relative.endswith('.woff'):
                        continue
                    font = relative.removeprefix(layout)
                    identity = expected.get(font)
                    if (not entry.isfile() or identity is None or font in seen[layout]
                            or entry.size != identity['size']
                            or sha(archive.extractfile(entry).read()) != identity['sha256']):
                        raise ValueError(f'MathJax webfont differs: {name}/{relative}')
                    seen[layout].add(font)
        if any(fonts != expected.keys() for fonts in seen.values()):
            raise ValueError(f'MathJax webfont set differs: {name}')


def document_font_evidence(root, preferred_members):
    evidence = Path('evidence/d2-document-font-subsets')
    names = ('README.md', 'browser.cjs', 'fixtures.json', 'native.c', 'receipt.json', 'replay.sh', 'verify.py')
    files = {}
    for name in names:
        source = root / 'compliance' / evidence / name
        if source.is_symlink() or not source.is_file():
            raise ValueError(f'D2 document font evidence is missing or linked: {name}')
        files[str(evidence / name)] = source.read_bytes()
    fixtures = json.loads(files[str(evidence / 'fixtures.json')])
    reviewed_receipt = files[str(evidence / 'receipt.json')]
    if sha(reviewed_receipt) != DOCUMENT_FONT_RECEIPT_SHA:
        raise ValueError('D2 document font evidence differs from the independently replayed receipt')
    receipt = json.loads(reviewed_receipt)['fixtures']
    if set(fixtures) != set(receipt):
        raise ValueError('D2 document font receipt has different fixtures')
    for name, witness in receipt.items():
        if sha(fixtures[name].encode('utf-8')) != witness['fixture_sha256']:
            raise ValueError(f'D2 document font fixture differs: {name}')
        for subset in witness['embedded_subsets'].values():
            member = 'd2renderers/d2fonts/ttf/' + subset['source_ttf']
            if preferred_members.get(member) != subset['source_sha256']:
                raise ValueError(f'D2 document subset source font differs: {member}')
    return files


def encode(path, contents):
    with path.open('xb') as raw, gzip.GzipFile(fileobj=raw, mode='wb', mtime=0, filename='') as gz:
        with tarfile.open(fileobj=gz, mode='w', format=tarfile.PAX_FORMAT) as out:
            for name, body in sorted(contents.items()):
                item = tarfile.TarInfo(name)
                item.size, item.mode = len(body), 0o644
                out.addfile(item, io.BytesIO(body))


def read_review(path):
    checked(path, HISTORICAL_REVIEW_SHA)
    payload = {}
    with tarfile.open(path, 'r:gz') as archive:
        for entry in archive:
            name = PurePosixPath(entry.name)
            if (name.is_absolute() or str(name) != entry.name or '..' in name.parts
                    or entry.name in payload or not entry.isfile()):
                raise ValueError(f'Unsafe review archive entry: {entry.name}')
            payload[entry.name] = archive.extractfile(entry).read()
    declared = json.loads(payload.pop('manifest.json'))['files']
    if sorted(declared, key=lambda row: row['path']) != list(manifest_files(payload).values()):
        raise ValueError('Historical review manifest differs')
    return payload


def read_preferred(path, receipt):
    archive_body = checked(path, receipt['archive_sha256'])
    hashes = receipt['verified_member_paths']
    with tarfile.open(fileobj=io.BytesIO(archive_body)) as archive:
        if archive.getnames() != sorted('d2-source/' + name for name in hashes):
            raise ValueError('Unexpected current preferred source member set')
        for item in archive:
            if not item.isfile() or sha(archive.extractfile(item).read()) != hashes[item.name[10:]]:
                raise ValueError(f'Current preferred source member differs: {item.name}')
    return archive_body


def project_elkjs_source(original, expected_sha):
    if sha(original) != expected_sha:
        raise ValueError('Reviewed ELKJS source archive differs')

    output = io.BytesIO()
    removed = set()
    with (tarfile.open(fileobj=io.BytesIO(original), mode='r:gz') as source,
          gzip.GzipFile(fileobj=output, mode='wb', mtime=0, filename='') as compressed,
          tarfile.open(fileobj=compressed, mode='w', format=tarfile.PAX_FORMAT) as projected):
        for entry in source:
            if entry.name in ELKJS_UNUSED_WRAPPER:
                removed.add(entry.name)
            elif entry.isdir():
                projected.addfile(entry)
            elif entry.isfile():
                with source.extractfile(entry) as data:
                    projected.addfile(entry, data)
            else:
                raise ValueError(f'Unexpected ELKJS source entry: {entry.name}')
    if removed != ELKJS_UNUSED_WRAPPER:
        raise ValueError('Reviewed ELKJS Gradle wrapper paths differ')
    return output.getvalue()


def verify_go_sources(source, generated, evidence, softfloat):
    receipt = json.loads((evidence / 'go-stdlib-current.json').read_bytes())
    ledger = checked(evidence / 'go-stdlib-current.tsv', receipt['file_ledger_sha256'])
    lines = ledger.decode().splitlines()
    expected = {}
    for line in lines[1:]:
        path, size, digest, targets = line.split('\t')
        if path in expected or not path.startswith('go/src/') or not targets:
            raise ValueError('Unexpected standard-library source ledger path')
        expected[path] = (int(size), digest)
    source_row = expected.get(softfloat['member'])
    if source_row is None or source_row[1] != softfloat['sha256']:
        raise ValueError('Warren notice evidence differs from the selected Go runtime source')
    marker = 'go/src/internal/runtime/sys/zversion.go'
    if (len(expected) != receipt['files'] or receipt['sdk_generated'] != [marker]
            or sha(source) != receipt['go_release_source_sha256']
            or expected.pop(marker) != (len(generated), sha(generated))):
        raise ValueError('Current Go source identity differs')
    with tarfile.open(fileobj=io.BytesIO(source)) as archive:
        for member in archive:
            expected_file = expected.pop(member.name, None)
            if expected_file and (not member.isfile() or member.size != expected_file[0]
                                  or sha(archive.extractfile(member).read()) != expected_file[1]):
                raise ValueError(f'Go source file differs: {member.name}')
    if expected:
        raise ValueError('Official Go source omits selected standard-library inputs')


def verify_browser_errno_function(wasm, expected):
    if (sha(wasm) != expected['sha256']
            or inspect_wasm(wasm, symbols=('syscall.Errno.Error',),
                            go_version=expected.get('go_version', 'go1.24.6'))['runtime_functions'] != expected['functions']):
        raise ValueError('Native Client error-table evidence differs from the WebAssembly module')


def browser_errno_notice(root, source, wasm):
    folder = root / EVIDENCE
    review = json.loads((folder / 'go-browser-errno-origin.json').read_bytes())
    recipient = review['recipient']
    donor = review['donor']
    header = checked(folder / donor['file'], donor['sha256'])
    with tarfile.open(fileobj=io.BytesIO(source)) as archive:
        go = archive.extractfile(recipient['path']).read()
    ledger_row = '\t'.join((recipient['path'], str(recipient['bytes']), recipient['sha256'], 'wasm'))
    if (sha(go) != recipient['sha256']
            or ledger_row not in (folder / 'go-stdlib-current.tsv').read_text().splitlines()):
        raise ValueError('Native Client evidence differs from the selected Go browser source')
    go_rows = re.findall(rb'^\s*(E\w+)\s+Errno =\s*(\d+)\s*/\*\s*(.*?)\s*\*/', go, re.M)
    header_rows = re.findall(rb'^#define NACL_ABI_(E\w+)\s+(\d+)\s*/\*\s*(.*?)\s*\*/', header, re.M)
    go_messages = dict(re.findall(rb'^\s*(E\w+):\s+"([^"]+)"', go, re.M))
    if go_rows != [row for row in header_rows if row[0] in go_messages]:
        raise ValueError('Go error table differs from the recorded Native Client definitions')
    differences = [name.decode() for name, _, message in go_rows if go_messages[name].lower() != message.lower()]
    comparison = review['comparison']
    if (len(go_rows) != comparison['exact_ordered_definition_matches']
            or len(go_messages) != comparison['go_error_messages']
            or len(go_rows) - len(differences) != comparison['case_insensitive_header_matches']
            or differences != [comparison['message_override']]):
        raise ValueError('Go diagnostic text differs from the reviewed Native Client comparison')
    syscalls = review['syscall_donor']
    syscall_header = checked(folder / syscalls['file'], syscalls['sha256'])
    go_calls = re.findall(rb'^\s*(sys_\w+)\s+=\s+(\d+)\s*$', go, re.M)
    nacl_calls = re.findall(rb'^#define NACL_(sys_\w+)\s+(\d+)\s*$', syscall_header, re.M)
    go_call_names = {name for name, _ in go_calls}
    if len(go_calls) != comparison['exact_ordered_syscall_matches'] or go_calls != [
            row for row in nacl_calls if row[0] in go_call_names]:
        raise ValueError('Go syscall definitions differ from the recorded Native Client definitions')
    verify_browser_errno_function(wasm, review['wasm'])
    if not re.search(rb'^\s*ENOSYS:\s+"not implemented on " \+ runtime\.GOOS,$', go, re.M):
        raise ValueError('Go ENOSYS platform diagnostic differs')
    go_messages[b'ENOSYS'] += b'js'
    if (go_messages[b'ENOSYS'].decode() != comparison['wasm_enosys']
            or sum(message in wasm for message in go_messages.values()) != comparison['wasm_strings_present']):
        raise ValueError('Native Client diagnostic strings differ from the WebAssembly module')
    licence = review['licence']
    return licence['file'], checked(root / 'compliance/licenses' / licence['file'], licence['sha256'])


def amd64_ieee_source(name, body, portable, receipt):
    record = receipt['source_files'][name]
    if sha(body) != record['upstream_sha256']:
        raise ValueError(f'Go IEEE CRC32 source differs: {name}')
    if name.endswith('.go'):
        start = body.index(b'// ieeeCLMUL is defined')
        end = body.index(b'const castagnoliK1', start)
        portable_start = portable.index(b'func archAvailableIEEE()')
        portable_end = portable.index(b'func archAvailableCastagnoli()')
        result = (body[:start] + body[end:body.index(b'func archAvailableIEEE()')]
                  + portable[portable_start:portable_end].rstrip() + b'\n')
    else:
        result = body[:body.index(b'// CRC32 polynomial data\n')].rstrip() + b'\n'
    if b'ieeeCLMUL' in result or sha(result) != record['replacement_sha256']:
        raise ValueError(f'Go IEEE CRC32 fallback differs: {name}')
    return result


def go_test_binary_exclusions(evidence, selection_sha, selected_paths):
    report = json.loads(checked(evidence / 'go-unused-test-binaries.json', GO_UNUSED_TEST_BINARY_RECEIPT_SHA))
    omitted = report['omitted_files']
    if (report['go_archive_sha256'] != GO_SOURCE_SHA
            or report['source_selection_sha256'] != selection_sha
            or len(omitted) != 58
            or any(not path.startswith('go/src/') or 'testdata' not in PurePosixPath(path).parts for path in omitted)
            or selected_paths.intersection(omitted)):
        raise ValueError('Unexpected Go test binary exclusion scope')
    return omitted


def reviewed_go_source(source, evidence, crc, allocator):
    replay = json.loads((evidence / 'go-runtime-source-replay.json').read_bytes())
    replacement = (evidence / 'go-runtime-source-comment.txt').read_bytes()
    location = replay['replaced_comment']
    start = location['byte_offset']
    end = start + location['old_bytes']
    projected = io.BytesIO()
    replaced = False
    allocator_comment = allocator['preferred_source_comment']
    allocator_replaced = False
    race = json.loads((evidence / 'go-unused-race-objects.json').read_bytes())
    platform = json.loads(checked(evidence / 'go-unused-platform-binaries.json', GO_UNUSED_PLATFORM_BINARY_RECEIPT_SHA))
    omitted_files = race['omitted_files'] | platform['omitted_files']
    selection = checked(evidence / 'go-stdlib-current.tsv', race['source_selection_sha256'])
    selected_paths = {line.partition('\t')[0] for line in selection.decode().splitlines()[1:]}
    fixtures = go_test_binary_exclusions(evidence, race['source_selection_sha256'], selected_paths)
    if (race['go_archive_sha256'] != GO_SOURCE_SHA or len(race['omitted_files']) != 11
            or platform['go_archive_sha256'] != GO_SOURCE_SHA
            or platform['source_selection_sha256'] != race['source_selection_sha256']
            or len(omitted_files) != 14
            or selected_paths.intersection(omitted_files)):
        raise ValueError('Unexpected Go binary exclusion scope')
    if omitted_files.keys() & fixtures.keys():
        raise ValueError('Duplicate Go binary exclusions')
    omitted_files.update(fixtures)
    omission_paths = set(omitted_files)
    crc_members = {'go/src/hash/crc32/crc32_amd64.go', 'go/src/hash/crc32/crc32_amd64.s'}
    if set(crc['source_files']) != crc_members:
        raise ValueError('Unexpected Go IEEE CRC32 source scope')
    with (tarfile.open(fileobj=io.BytesIO(source), mode='r:gz') as original,
          gzip.GzipFile(fileobj=projected, mode='wb', mtime=0, filename='') as compressed,
          tarfile.open(fileobj=compressed, mode='w', format=tarfile.PAX_FORMAT) as output):
        portable = original.extractfile('go/src/hash/crc32/crc32_otherarch.go').read()
        if sha(portable) != crc['portable_dispatch_source_sha256']:
            raise ValueError('Go portable CRC32 dispatch source differs')
        if sha(original.extractfile(race['go_provenance_path']).read()) != race['go_provenance_sha256']:
            raise ValueError('Go race object provenance differs')
        for member in original:
            body = original.extractfile(member) if member.isfile() else None
            race_object = member.name.startswith('go/src/runtime/race/') and member.name.endswith('.syso')
            if race_object or member.name in omission_paths:
                record = omitted_files.pop(member.name, None)
                if (not record or body is None or member.size != record['size']
                        or sha(body.read()) != record['sha256']):
                    raise ValueError(f'Unreviewed excluded Go binary: {member.name}')
                continue
            if member.name == replay['upstream_member']:
                if replaced or body is None:
                    raise ValueError('Unexpected Go runtime source member')
                candidate = body.read()
                if (sha(candidate) != replay['upstream_file_sha256']
                        or sha(candidate[start:end]) != location['old_sha256']
                        or sha(replacement) != location['new_sha256']
                        or candidate[start:end].count(b'\n') != location['new_lines']
                        or replacement.count(b'\n') != location['new_lines']):
                    raise ValueError('Go runtime comment replacement input differs')
                candidate = candidate[:start] + replacement + candidate[end:]
                if sha(candidate) != replay['replacement_sha256']:
                    raise ValueError('Go runtime comment replacement result differs')
                member.size = len(candidate)
                body = io.BytesIO(candidate)
                replaced = True
            elif member.name == allocator_comment['path']:
                if allocator_replaced or body is None:
                    raise ValueError('Unexpected Go size-class generator member')
                candidate = body.read()
                first, last = allocator_comment['start'], allocator_comment['end']
                original_comment = candidate[first:last]
                paraphrase = allocator_comment['replacement'].encode()
                if (sha(original_comment) != allocator_comment['original_sha256']
                        or original_comment.count(b'\n') != paraphrase.count(b'\n')):
                    raise ValueError('Go size-class proof comment differs from the reviewed source')
                candidate = candidate[:first] + paraphrase + candidate[last:]
                if sha(candidate) != allocator_comment['projected_sha256']:
                    raise ValueError('Go size-class proof comment projection differs')
                member.size = len(candidate)
                body = io.BytesIO(candidate)
                allocator_replaced = True
            elif member.name in crc_members:
                candidate = amd64_ieee_source(member.name, body.read(), portable, crc)
                member.size = len(candidate)
                body = io.BytesIO(candidate)
                crc_members.remove(member.name)
            output.addfile(member, body)
    if not replaced or not allocator_replaced or crc_members:
        raise ValueError('Missing Go runtime source member')
    if omitted_files:
        raise ValueError('Missing reviewed Go binary exclusions')
    return projected.getvalue()

def preferred_dagre(archive_path, intersection, destination):
    original = checked(archive_path, DAGRE_SHA)
    files = {}
    with tarfile.open(fileobj=io.BytesIO(original)) as archive:
        for item in archive:
            name = item.name.partition('/')[2]
            if item.isfile() and name and not name.startswith('dist/'):
                files['dagre-source/' + name] = archive.extractfile(item).read()
    path = 'dagre-source/lib/util.js'
    util = files[path]
    begin = util.index(b'/*\n * Finds where a line')
    end = util.index(b'\n}', util.index(b'function intersectRect(', begin)) + 2
    if b'math.stackexchange.com/questions/108113' not in util[begin:end]:
        raise ValueError('Dagre preferred source range differs')
    files[path] = util[:begin] + intersection.rstrip() + util[end:]
    encode(destination, files)
    historical.verify_archive(destination, files)
    return destination.read_bytes()


README = b"""MostlyText 1.0.0 D2 current corresponding-source review

This source-only archive is still under review. Its manifest records all
files and the exact browser and native renderer hashes. The selected
files include controlled script, geometry and font changes and the three
modified module source projections. The old
D2 publisher bundle, old browser shims, Go SDK binaries and Mac app binaries
are outside the package. Evidence marked historical is retained for traceability.

The preferred Go source archive includes a BoringSSL-derived RSA
key-generation threshold table. Both original source-file licence texts
and their acknowledgements appear in
licences/d2-go-boringssl-rsa-table--SOURCE-NOTICE.txt. The corresponding
readback is in evidence/d2-script-correspondence/go-boringssl-rsa-table.md.

The preferred Go source replaces prose in src/runtime/mgcscavenge.go and
selects Go's existing fallback for IEEE CRC32 on amd64. The upstream
selection ledger records the official Go files. The three files to copy
into the disposable build SDK are recorded with their hashes in
evidence/d2-script-correspondence/go-runtime-source-replay.json and
evidence/d2-script-correspondence/go-amd64-ieee-crc32.json. The preferred
source also paraphrases a quoted paper excerpt in the size-class generator.
Both generator versions emit the same sizeclasses.go. The source and
generated table hashes are in evidence/d2-script-correspondence/go-sizeclass-origin.json.
The Go archive omits the pinned, unused race objects, Linux BoringCrypto
objects and Linux kernel test excerpt. It also omits 58 exact executable
or object fixtures under Go's testdata directories. The original Go
release contains these files for its own platform builds and test suite.
The omission
records are in evidence/d2-script-correspondence/.
Use go1.24.6.darwin-arm64.tar.gz from https://go.dev/dl/ with SHA-256
4e29202c49573b953be7cc3500e1f8d9e66ddd12faa8cf0939a4951411e09a2a.
In a disposable SDK copy, replace those files with the matching members
from preferred-source/go1.24.6-mostlytext.tar.gz. Verify each file against
its replacement_sha256 receipt. The commands below use GO_ROOT for the
modified SDK's root directly above bin/go.

The source archive retains every source member of three Go modules except
the optional test or viewer fixtures listed in the source review. Copies
of the original module ZIPs are needed to preserve Go's exact module
checksums. Fetch these original ZIPs into MODULE_INPUTS before going
offline:

  https://proxy.golang.org/github.com/dlclark/regexp2/@v/v1.11.4.zip
      Save as regexp2.zip
  https://proxy.golang.org/github.com/golang/freetype/@v/v0.0.0-20170609003504-e2365dfdc4a0.zip
      Save as freetype.zip
  https://proxy.golang.org/github.com/google/pprof/@v/v0.0.0-20240927180334-d43a67379298.zip
      Save as pprof.zip

The module-proxy seeder checks their hashes and proves that each included
projection matches the original ZIP after omitting only the named files.
The report lists 16 exact unmodified module/version pairs. The other three
build from the patched source directories in the preferred D2 archive.
Populate an empty cache from that local proxy using only the reported pairs.

  python3 build/seed_d2_module_proxy.py --archive ARCHIVE --include-native --upstream-module-dir MODULE_INPUTS --output PROXY > modules.json
  python3 -c 'import json; print("\\n".join(m["module"]+"@"+m["version"] for m in json.load(open("modules.json"))["modules"]))' > modules.txt
  GOPROXY=file:///ABSOLUTE/PROXY GOMODCACHE=/ABSOLUTE/MODULE_CACHE GOSUMDB=off \\
    GOTOOLCHAIN=local GOWORK=off GOENV=off xargs GO_ROOT/bin/go mod download < modules.txt

For the browser build, unpack preferred-source/mostlytext-d2-source.tar.gz
with its leading directory removed into a new d2-source directory. Extract
github.com/alecthomas/chroma/v2@v2.14.0 from the seeded Go module ZIP into a
sibling named chroma-v2.14.0. Apply patches/chroma-liberation-mono.patch to
that sibling with patch -p1. The native recipe prepares its own copy.

Use the included CC0 Wikidata snapshot to generate the x/text locale table.
The projection verifies a byte-for-byte match with the complete original table.
Generate the table into a new path, then install it at the listed path in
the disposable module cache before starting either build:

  python3 build/project_d2_cctld.py original-review/modules/14/source.zip \\
    evidence/d2-script-correspondence/cctld-wikidata-snapshot.json \\
    --output /ABSOLUTE/PROJECTED-TABLE.go
  chmod u+w /ABSOLUTE/MODULE_CACHE/golang.org/x/text@v0.22.0/internal/language/tables.go
  cp /ABSOLUTE/PROJECTED-TABLE.go /ABSOLUTE/MODULE_CACHE/golang.org/x/text@v0.22.0/internal/language/tables.go
  chmod a-w /ABSOLUTE/MODULE_CACHE/golang.org/x/text@v0.22.0/internal/language/tables.go

For a full regeneration of both Go language files, rather than just the
country-code projection above, expand original-review/modules/14/source.zip to
a writable, disposable directory. In the resulting golang.org/x/text@v0.22.0
directory, install the included upstream/locale/cldr32-core.zip as
DATA/cldr/32/core.zip and upstream/locale/iana-language-2023-05-11.txt as
DATA/iana/assignments/language-subtag-registry. Create the parent directories
before copying. Pass --generator-fixture /ABSOLUTE/MODULE/DATA/iana/domains/root/db
to the same projector to create its synthetic country-code source. No copy of
the historical Root Zone page is required. Before running the generator, retain
the two original files for comparison. From the copied module's internal/language:

  CLDR_VERSION=32 GOPROXY=off GOSUMDB=off GOTOOLCHAIN=local GOWORK=off GOENV=off \\
    /ABSOLUTE/GO_ROOT/bin/go run gen.go gen_common.go \\
    -url=http://127.0.0.1:1 -iana=http://127.0.0.1:1

Compare both files with the unchanged module members and the full hashes in
evidence/d2-script-correspondence/locale-table-replay.json.

Use this SDK and the same populated package cache for both offline builds:

  sh evidence/d2-elk-replacement/build-wasm.sh GO_ROOT MODULE_CACHE /ABSOLUTE/d2-source \\
    OUTPUT.wasm preferred-source/replay.json

  bash build/build-d2-native-quicklook.sh --preferred-source GO_ROOT \\
    preferred-source/mostlytext-d2-source.tar.gz MODULE_CACHE OUTPUT.xcframework

The native recipe checks the complete preferred archive and resulting
universal library. The frozen JavaScript build inputs, entry sources and
recipe are under upstream/javascript and evidence/d2-script-correspondence.
The unchanged CommonHTML webfonts in those MathJax source references have a
separate scoped notice in licences/mathjax-webfonts--OFL-1.1.txt. The
webfont ledger distinguishes the two original MathJax Vector fonts from
the 21 fonts that carry SIL Open Font License metadata.
For optional independent overlay replay, obtain the pinned D2 source from
https://codeload.github.com/d2lang/d2/tar.gz/581c91096b62d644fb5168313142c836b7e68e74 .
The exact publisher archive hash is documented in the prior source audit.
Obtain Node v26.11.1 (Brotli 1.2.0) from https://nodejs.org/dist/v26.11.1/ and
esbuild 0.25.12 for Darwin arm64 from the npm registry package @esbuild/darwin-arm64.
Check the archive and executable digests in evidence/d2-script-correspondence/source.json.
Run build/apply_d2_script_replacements.py with --evidence evidence/d2-script-correspondence,
--inputs upstream/javascript and --esbuild PINNED_EXECUTABLE.
The preferred source already includes the updates and needs no JavaScript build tool.
For optional replay of the three Go overlays, obtain the official module ZIPs
listed in module-overrides.json and pass --module-zips. The source-only
package includes the patched preferred files in place of those original ZIPs.
The MathJax package contains TypeScript source, as does the separate
publisher source archive. The Rough.js Git archive contains its source,
licence and build configuration. Dagre preferred source incorporates the
ray/slab replacement and omits the predecessor generated distributions.

The loader was unchanged by the current overlay. Its predecessor extraction
and repack evidence is historical and requires the publisher npm input and
reviewed predecessor JavaScript, both outside this source-only archive.
The ELK Java and GWT inputs, replay instructions and notices are preserved.
The packaged ELKJS source omits the unused upstream Gradle bootstrap files.
The verified worker recipe compiles directly using the pinned Java inputs.
The Go source projection omits the eleven prebuilt ThreadSanitizer objects.
The WASM and both native builds use the ordinary Go runtime without -race.
The Native Client browser error table is attributed separately. Both compared
upstream headers, their shared licence and the exact compiled Go evidence are included.
The Go power routine's FreeBSD attribution and Sun notice accompany the
standard-library source. The Rust sorter notice accompanies the generated
Go sort and slices sources. The CockroachDB and Abseil notices accompany
the Go map's inherited control-byte routines. The Wuffs and fast_double_parser
notices accompany the Go decimal parser. The wyhash, PCG-DXSM and BoringSSL
notices cover the separate hash, random-number and binary GCD routes.
The document font evidence
identifies the SVG fixtures and the exact preferred fonts used to generate
their subsets.
This review does not establish anonymous retrieval or signed-app acceptance.
"""


def project(args):
    folder = args.root / EVIDENCE
    replay = json.loads((folder / 'replay.json').read_bytes())
    runtime = json.loads((folder / 'runtime-receipt.json').read_bytes())
    crc = json.loads((folder / 'go-amd64-ieee-crc32.json').read_bytes())
    audit = json.loads((folder / 'source.json').read_bytes())
    resources = {'browser_sha256': historical.RESOURCE_PATH + 'd2-browser.js',
                 'wasm_sha256': historical.RESOURCE_PATH + 'd2.wasm',
                 'universal_archive_sha256': historical.NATIVE_ARCHIVE_PATH}
    for key, path in resources.items():
        if key != 'universal_archive_sha256' and runtime[key] != replay[key]:
            raise ValueError('Current source and renderer receipts disagree')
        checked(args.root / path, runtime[key])
    previous_runtime = {**runtime, 'universal_archive_sha256': replay['universal_archive_sha256']}
    if (crc['previous_archive_sha256'] != previous_runtime['universal_archive_sha256']
            or crc['universal_archive_sha256'] != runtime['universal_archive_sha256']
            or crc['wasm_sha256'] != runtime['wasm_sha256']
            or crc['native_slices'] != runtime['native_slices']):
        raise ValueError('Current native CRC32 source and renderer receipts disagree')
    files = read_review(args.review)
    suffix_folder = folder / 'public-suffix-list'
    suffix_bytes = checked(suffix_folder / 'receipt.json', PUBLIC_SUFFIX_RECEIPT_SHA)
    suffix = json.loads(suffix_bytes)
    suffix_module = suffix['module']
    suffix_zip = files[suffix_module['archive']]
    if sha(suffix_zip) != suffix_module['sha256']:
        raise ValueError('Public Suffix List source ZIP differs from the reviewed x/net input')
    with ZipFile(io.BytesIO(suffix_zip)) as module:
        for member, expected in suffix_module['generated_members'].items():
            if sha(module.read(member)) != expected:
                raise ValueError(f'Public Suffix List generated member differs: {member}')
        generator = suffix['generator']
        if sha(module.read(generator['source_member'])) != generator['sha256']:
            raise ValueError('Public Suffix List generator differs from the reviewed x/net input')
    if any(suffix['renderers'][resources[key]]['sha256'] != runtime[key]
           for key in ('wasm_sha256', 'universal_archive_sha256')):
        raise ValueError('Public Suffix List evidence differs from the D2 renderers')
    suffix_input = suffix['source']
    suffix_body = gzip.decompress(checked(suffix_folder / suffix_input['path'], suffix_input['gzip_sha256']))
    if len(suffix_body) != suffix_input['size'] or sha(suffix_body) != suffix_input['sha256']:
        raise ValueError('Exact Public Suffix List preferred data differs')
    files['upstream/public-suffix-list/public_suffix_list.dat'] = suffix_body
    files['upstream/public-suffix-list/LICENSE'] = checked(
        suffix_folder / suffix['licence']['path'], suffix['licence']['sha256'])
    files['evidence/public-suffix-list/receipt.json'] = suffix_bytes
    files['evidence/public-suffix-list/README.md'] = (suffix_folder / 'README.md').read_bytes()
    sdk_bytes = files['build-inputs/go1.24.6.darwin-arm64.tar.gz']
    go_source = checked(args.go_source, GO_SOURCE_SHA)
    zversion = 'go/src/internal/runtime/sys/zversion.go'
    with tarfile.open(fileobj=io.BytesIO(sdk_bytes)) as sdk:
        version = sdk.extractfile(zversion).read()
    if b'Code generated by go tool dist' not in version:
        raise ValueError('Missing generated Go toolchain source')
    warren = json.loads((folder / 'go-softfloat-warren.json').read_bytes())
    if any(previous_runtime[key] != value for key, value in warren['runtime_identities'].items()):
        raise ValueError('Warren notice evidence differs from the reviewed D2 runtime')
    verify_go_sources(go_source, version, folder, warren['go'])
    native_origins = json.loads((folder / 'go-native-cryptography-origins.json').read_bytes())
    assembly_origins = json.loads((folder / 'go-native-assembly-origins.json').read_bytes())
    if (native_origins['universal_archive']['sha256'] != runtime['universal_archive_sha256']
            or native_origins['addchain_replays']['browser_wasm_sha256'] != runtime['wasm_sha256']
            or assembly_origins['universal_archive_sha256'] != runtime['universal_archive_sha256']
            or assembly_origins['source_sha256'] != GO_SOURCE_SHA):
        raise ValueError('Go math attribution evidence differs from the D2 renderers')
    native_sources = {**native_origins['go_release_sources'], **assembly_origins['go_release_sources']}
    sha512 = native_origins['go_arm64_sha512']
    native_sources[sha512['packaged_go_source']] = sha512['source_ledger']
    power = json.loads(checked(folder / 'go-pow-origin.json', GO_POWER_RECEIPT_SHA))
    browser_wasm = (args.root / resources['wasm_sha256']).read_bytes()
    if (power['go_file']['path'] != 'src/math/pow.go'
            or power['native']['archive_sha256'] != runtime['universal_archive_sha256']
            or power['browser']['wasm_sha256'] != runtime['wasm_sha256']
            or inspect_wasm(browser_wasm, symbols=('math.pow',))['runtime_functions'] != power['browser']['functions']):
        raise ValueError('Go power attribution evidence differs from the D2 renderers')
    native_sources['go/src/math/pow.go'] = power['go_file']
    snappy = json.loads(checked(folder / 'go-snappy-encoder-origin.json', GO_SNAPPY_RECEIPT_SHA))
    snappy_path = 'go/src/compress/flate/deflatefast.go'
    snappy_symbol = 'compress/flate.(*deflateFast).encode'
    slices = {record['architecture']: record['slice_sha256'] for record in runtime['native_slices']}
    credited_slices = {arch: record['slice_sha256'] for arch, record in snappy['native']['slices'].items()}
    if (snappy['go_file']['path'] != snappy_path
            or snappy['browser']['wasm_sha256'] != runtime['wasm_sha256']
            or snappy['native']['archive_sha256'] != runtime['universal_archive_sha256']
            or credited_slices != slices
            or inspect_wasm(browser_wasm, symbols=(snappy_symbol,))['runtime_functions']
            != snappy['browser']['functions']):
        raise ValueError('Go Snappy attribution evidence differs from the D2 renderers')
    native_sources[snappy_path] = snappy['go_file']
    snappy_name = snappy['notice']['path']
    files['licences/' + snappy_name] = checked(
        args.root / 'compliance/licenses' / snappy_name, snappy['notice']['sha256'])
    keccak = json.loads(checked(folder / 'go-keccak-attribution.json', GO_KECCAK_RECEIPT_SHA))
    checked(folder / 'go-keccak-source-replay.json', keccak['assembly_replay_sha256'])
    keccak_functions = keccak['browser']['functions']
    if (keccak['browser']['wasm_sha256'] != runtime['wasm_sha256']
            or keccak['native']['archive_sha256'] != runtime['universal_archive_sha256']
            or {arch: record['slice_sha256'] for arch, record in keccak['native']['slices'].items()} != slices
            or inspect_wasm(browser_wasm, symbols=tuple(keccak_functions))['runtime_functions'] != keccak_functions):
        raise ValueError('Keccak attribution evidence differs from the D2 renderers')
    native_sources.update(keccak['go_files'])
    inflate = json.loads(checked(folder / 'go-inflate-table-origin.json', GO_INFLATE_RECEIPT_SHA))
    inflate_functions = inflate['wasm']['functions']
    if (inflate['wasm']['sha256'] != runtime['wasm_sha256']
            or inflate['native']['sha256'] != runtime['universal_archive_sha256']
            or {arch: record['sha256'] for arch, record in inflate['native']['slices'].items()} != slices
            or inspect_wasm(browser_wasm, symbols=tuple(inflate_functions))['runtime_functions']
            != inflate_functions):
        raise ValueError('Inflate table design evidence differs from the D2 renderers')
    native_sources['go/src/compress/flate/inflate.go'] = inflate['sources']['go_current']
    decimal = json.loads(checked(folder / 'go-decimal-conversion-origin.json', GO_DECIMAL_RECEIPT_SHA))
    decimal_functions = decimal['wasm']['functions']
    if (decimal['wasm']['sha256'] != runtime['wasm_sha256']
            or decimal['universal_native']['sha256'] != runtime['universal_archive_sha256']
            or {arch: record['sha256'] for arch, record in decimal['universal_native']['slices'].items()} != slices
            or inspect_wasm(browser_wasm, symbols=tuple(decimal_functions))['runtime_functions'] != decimal_functions):
        raise ValueError('Decimal-conversion attribution differs from the D2 builds')
    native_sources.update(decimal['go_sources'])
    numeric = json.loads(checked(folder / 'go-numeric-runtime-origins.json', GO_NUMERIC_RUNTIME_RECEIPT_SHA))
    numeric_browser = numeric['browser']
    numeric_functions = numeric_browser['required']
    if (numeric_browser['sha256'] != runtime['wasm_sha256']
            or numeric['native']['archive_sha256'] != runtime['universal_archive_sha256']
            or {arch: record['sha256'] for arch, record in numeric['native']['slices'].items()} != slices
            or inspect_wasm(browser_wasm, symbols=tuple(numeric_functions),
                            forbidden=numeric_browser['unmatched_symbols'])['runtime_functions'] != numeric_functions):
        raise ValueError('Numeric-runtime attribution differs from the D2 builds')
    native_sources.update(numeric['go_sources'])
    rsa_table = json.loads(checked(folder / 'go-boringssl-rsa-table.json', GO_BORINGSSL_RSA_RECEIPT_SHA))
    if (rsa_table['wasm_sha256'] != runtime['wasm_sha256']
            or rsa_table['native_archive_sha256'] != runtime['universal_archive_sha256']
            or rsa_table['native_slices'] != slices):
        raise ValueError('RSA source notice evidence differs from the D2 builds')
    rsa_source = rsa_table['go_source']
    native_sources[rsa_source['path']] = rsa_source
    rsa_notice = rsa_table['notice']
    rsa_notice_name = rsa_notice['filename']
    files['licences/' + rsa_notice_name] = checked(
        args.root / 'compliance/licenses' / rsa_notice_name, rsa_notice['sha256'])
    bidi = json.loads(checked(folder / 'go-unicode-bidi-origin.json', GO_BIDI_RECEIPT_SHA))
    bidi_lookup = bidi['browser']['lookup_functions']
    if (bidi['go_release']['sha256'] != GO_SOURCE_SHA
            or bidi['browser']['sha256'] != runtime['wasm_sha256']
            or bidi['native']['archive_sha256'] != runtime['universal_archive_sha256']
            or {arch: record['sha256'] for arch, record in bidi['native']['slices'].items()} != slices
            or inspect_wasm(browser_wasm, symbols=tuple(bidi_lookup))['runtime_functions'] != bidi_lookup):
        raise ValueError('Unicode bidi source evidence differs from the D2 builds')
    native_sources.update(bidi['source_files'])
    pdqsort = json.loads(checked(folder / 'go-pdqsort-origin.json', GO_PDQSORT_RECEIPT_SHA))
    sort_functions = pdqsort['wasm']['functions']
    if (pdqsort['wasm']['sha256'] != runtime['wasm_sha256']
            or pdqsort['native']['archive_sha256'] != runtime['universal_archive_sha256']
            or {arch: record['sha256'] for arch, record in pdqsort['native']['slices'].items()} != slices
            or inspect_wasm(browser_wasm, symbols=tuple(sort_functions))['runtime_functions'] != sort_functions):
        raise ValueError('Pattern-defeating quicksort attribution differs from the D2 builds')
    native_sources.update(pdqsort['go']['generated'])
    sort_generator = pdqsort['go']['generator']
    native_sources[sort_generator['path']] = sort_generator
    swiss_map = json.loads(checked(folder / 'go-swiss-map-origin.json', GO_SWISS_MAP_RECEIPT_SHA))
    map_callers = swiss_map['wasm']['callers']
    if (swiss_map['wasm']['sha256'] != runtime['wasm_sha256']
            or swiss_map['native']['archive_sha256'] != runtime['universal_archive_sha256']
            or {arch: record['sha256'] for arch, record in swiss_map['native']['slices'].items()} != slices
            or inspect_wasm(browser_wasm, symbols=tuple(map_callers))['runtime_functions'] != map_callers):
        raise ValueError('Swiss map attribution differs from the D2 builds')
    swiss_go_source = swiss_map['go_current']
    native_sources[swiss_go_source['path']] = swiss_go_source
    regexp2 = json.loads(checked(folder / 'regexp2-origin.json', REGEXP2_RECEIPT_SHA))
    regexp2_functions = regexp2['wasm']['functions']
    if (regexp2['wasm']['sha256'] != runtime['wasm_sha256']
            or regexp2['native']['archive_sha256'] != runtime['universal_archive_sha256']
            or {arch: entry['slice_sha256'] for arch, entry in regexp2['native']['slices'].items()} != slices
            or inspect_wasm(browser_wasm, symbols=tuple(regexp2_functions))['runtime_functions'] != regexp2_functions):
        raise ValueError('Regexp2 attribution evidence differs from the D2 renderers')
    regexp2_module = regexp2['module']
    module_zip = files[regexp2_module['archive']]
    if sha(module_zip) != regexp2_module['archive_sha256']:
        raise ValueError('Regexp2 source archive differs from the reviewed module')
    regexp2_notice = regexp2['notice']
    notice_bytes = checked(args.root / regexp2_notice['path'], regexp2_notice['sha256'])
    with ZipFile(io.BytesIO(module_zip)) as module:
        for member, expected in regexp2_module['members'].items():
            if sha(module.read(member)) != expected:
                raise ValueError(f'Regexp2 source member differs: {member}')
        if module.read(regexp2_notice['member']) != notice_bytes:
            raise ValueError('Regexp2 ATTRIB notice differs from the reviewed source archive')
    pygments = json.loads(checked(folder / 'chroma-pygments-origin.json', CHROMA_PYGMENTS_RECEIPT_SHA))
    chroma = pygments['chroma']
    chroma_inputs = gzip.decompress((folder / 'chroma-embedded-inputs.json.gz').read_bytes())
    if (pygments['wasm_sha256'] != runtime['wasm_sha256']
            or pygments['universal_archive_sha256'] != runtime['universal_archive_sha256']
            or sha(files[chroma['module_archive']]) != chroma['module_archive_sha256']
            or sha(chroma_inputs) != chroma['embedded_input_receipt_sha256']):
        raise ValueError('Chroma Pygments attribution differs from the D2 builds or source archive')
    allocator = json.loads(checked(folder / 'go-sizeclass-origin.json', GO_SIZECLASS_RECEIPT_SHA))
    if (allocator['wasm_sha256'] != runtime['wasm_sha256']
            or allocator['native_archive_sha256'] != runtime['universal_archive_sha256']
            or allocator['native_slice_sha256'] != slices):
        raise ValueError('Size-class attribution differs from the D2 builds')
    for table in allocator['tables'].values():
        offset = table['offsets']['wasm']
        length = table['entries'] * table['bytes_per_entry']
        if sha(browser_wasm[offset:offset + length]) != table['sha256']:
            raise ValueError('Go size-class table differs from the reviewed D2 module')
    native_sources.update(allocator['go_source_files'])
    sun_notice = 'd2--GO-STDLIB-SUPPLEMENTAL.txt'
    files['licences/' + sun_notice] = checked(
        args.root / 'compliance/licenses' / sun_notice, power['notice']['file_sha256'])
    with tarfile.open(fileobj=io.BytesIO(go_source), mode='r:gz') as published_go:
        for name, identity in native_sources.items():
            data = published_go.extractfile(name).read()
            if len(data) != int(identity['bytes']) or sha(data) != identity['sha256']:
                raise ValueError(f'Go attribution source differs: {name}')
    errno_name, errno_licence = browser_errno_notice(args.root, go_source, browser_wasm)
    files['licences/' + errno_name] = errno_licence
    x_image = warren['x_image']
    with ZipFile(io.BytesIO(files[x_image['archive']])) as source_module:
        if sha(source_module.read(x_image['member'])) != x_image['sha256']:
            raise ValueError('Warren notice evidence differs from the retained x/image source')
    warren_notice = warren['scope_notice']
    name = warren_notice['filename']
    files['licences/' + name] = checked(args.root / 'compliance/licenses' / name, warren_notice['sha256'])
    for name in OMIT | set(CURRENT_OVERRIDES):
        del files[name]
    files['preferred-source/mostlytext-d2-source.tar.gz'] = read_preferred(args.preferred, replay)
    files.update(document_font_evidence(args.root, replay['verified_member_paths']))
    files['preferred-source/replay.json'] = (folder / 'replay.json').read_bytes()
    hsluv = json.loads((folder / 'go-colorful-hsluv.json').read_bytes())
    if replay['verified_member_paths'].get('module-overrides/go-colorful/hsluv.go') != hsluv['go_colorful_hsluv_sha256']:
        raise ValueError('HSLuv notice evidence differs from the retained Go-Colorful source')
    hsluv_notice = 'd2-go-colorful-hsluv--MIT.txt'
    files['licences/' + hsluv_notice] = checked(
        args.root / 'compliance/licenses' / hsluv_notice, hsluv['license_sha256'])
    xerrors = json.loads((folder / 'xerrors-printf-origin.json').read_bytes())
    recipient = xerrors['recipient']
    with ZipFile(io.BytesIO(files['original-review/modules/15/source.zip'])) as source_module:
        prefix = f"golang.org/x/{recipient['version']}/"
        body = source_module.read(prefix + 'fmt.go')
        if sha(body) != recipient['sha256'] or sha(source_module.read(prefix + 'LICENSE')) != recipient['license_sha256']:
            raise ValueError('xerrors formatter or upstream notice differs')
        start, end = recipient['range']
        if sha(body[start:end]) != recipient['range_sha256']:
            raise ValueError('xerrors source fragment differs')
    grant = xerrors['donor_reference']
    for filename, digest in (
        ('d2-xerrors-x-tools--LICENSE.txt', grant['license_sha256']),
        ('d2-xerrors-x-tools--PATENTS.txt', grant['patents_sha256']),
    ):
        files['licences/' + filename] = checked(args.root / 'compliance/licenses' / filename, digest)
    registries = json.loads((folder / 'registry-data-origins.json').read_bytes())
    if any(previous_runtime[key] != value for key, value in registries['runtime_identities'].items()):
        raise ValueError('Registry data evidence differs from the reviewed D2 runtime')
    for module in registries['modules']:
        with ZipFile(io.BytesIO(files[module['archive']])) as source_module:
            for member, digest in module['members'].items():
                if sha(source_module.read(member)) != digest:
                    raise ValueError('Registry data evidence differs from ' + member)
    projection = registries['separate_root_zone_input']['independent_projection']
    snapshot = json.loads(checked(folder / projection['snapshot'], projection['snapshot_sha256']))
    verify_cctld_query(snapshot, (folder / snapshot['query_response_file']).read_bytes())
    original_table, projected_table = project_cctld(
        files[projection['input_module_archive']], snapshot)
    if projected_table != original_table or sha(projected_table) != projection['projected_table_go_sha256']:
        raise ValueError('Independent country-code source projection differs from the verified Go table')
    locale = json.loads((folder / 'locale-table-replay.json').read_bytes())
    locale_path = 'golang.org/x/text@v0.22.0/internal/language/'
    if set(locale['generated_files']) != {locale_path + name for name in ('common.go', 'tables.go')}:
        raise ValueError('Locale replay must identify both generated module files')
    if set(locale['input_files']) != {'cldr32-core.zip', 'iana-language-2023-05-11.txt'}:
        raise ValueError('Locale replay must identify the pinned CLDR and IANA inputs')
    with ZipFile(io.BytesIO(files[projection['input_module_archive']])) as module:
        for member, digest in locale['generated_files'].items():
            if sha(module.read(member)) != digest:
                raise ValueError(f'Generated locale evidence differs from the pinned module: {member}')
    for name, digest in locale['input_files'].items():
        files['upstream/locale/' + name] = checked(args.locale_inputs / name, digest)
    cldr_notice = 'd2-elk-gwt-locale--UNICODE.txt'
    notice_text = checked(args.root / 'compliance/licenses' / cldr_notice, locale['cldr_licence_sha256'])
    with ZipFile(io.BytesIO(files['upstream/locale/cldr32-core.zip'])) as cldr:
        if cldr.read('unicode-license.txt') != notice_text:
            raise ValueError('CLDR 32 source licence differs from the distributed text')
    files['licences/' + cldr_notice] = notice_text
    files['build/project_d2_cctld.py'] = (args.root / 'compliance/tools/project_d2_cctld.py').read_bytes()
    for licence in registries['licences']:
        name = licence['filename']
        files['licences/' + name] = checked(args.root / 'compliance/licenses' / name, licence['sha256'])
    files['preferred-source/go1.24.6-mostlytext.tar.gz'] = reviewed_go_source(go_source, folder, crc, allocator)
    files['upstream/go1.24.6-generated/internal/runtime/sys/zversion.go'] = version
    files['build/seed_d2_module_proxy.py'] = (args.root / 'compliance/tools/seed_d2_module_proxy.py').read_bytes()
    files['build/build-d2-native-quicklook.sh'] = (args.root / 'MacDown2/scripts/build-d2-native-quicklook.sh').read_bytes()
    files['build/apply_d2_script_replacements.py'] = (args.root / 'compliance/tools/apply_d2_script_replacements.py').read_bytes()
    for name in CANDIDATE_EVIDENCE:
        path = folder / name
        if path.is_symlink() or not path.is_file():
            raise ValueError(f'Current D2 evidence is missing or linked: {name}')
        files['evidence/d2-script-correspondence/' + name] = path.read_bytes()
    for name, expected in audit['archives'].items():
        files['upstream/javascript/' + name] = checked(args.js_inputs / name, expected['sha256'])
    previous = json.loads((args.root / 'compliance/evidence/d2-embedded-javascript/result.json').read_bytes())
    for name, component in previous['packages'].items():
        if name in ('graphlib', 'lodash', 'browser-pack'):
            archive = f"{name}-{component['version']}.tgz"
            files['upstream/javascript/' + archive] = checked(args.js_inputs / archive, component['archive']['sha256'])
    mathjax = 'MathJax-src-ad8f5c21cb810236551da8c6512ba733e67357ee.tar.gz'
    files['upstream/javascript/' + mathjax] = checked(args.js_inputs / mathjax, previous['mathjax_source']['sha256'])
    font_origins = (folder / 'mathjax-webfont-origins.json').read_bytes()
    font_record = json.loads(font_origins)
    verify_mathjax_webfonts(files, font_record)
    files['evidence/d2-script-correspondence/mathjax-webfont-origins.json'] = font_origins
    font_notice = 'mathjax-webfonts--OFL-1.1.txt'
    files['licences/' + font_notice] = checked(folder / font_notice, font_record['notice_sha256'])
    with TemporaryDirectory() as directory:
        files['upstream/javascript/dagre-preferred-0.8.5.tar.gz'] = preferred_dagre(
            args.dagre, (folder / 'dagre-intersect.js').read_bytes(), Path(directory) / 'dagre.tar.gz')
    source_inventory = json.loads((args.root / 'compliance/inventory.json').read_bytes())['components']
    p256_notice = native_origins['openssl_reference']
    reviewed_go_licences = {
        'd2-native-go-p256-intel': {
            'compliance/licenses/d2-native-go-p256-intel--NOTICE.txt': p256_notice['notice_sha256'],
            'compliance/licenses/d2-native-go-p256-intel--APACHE-2.0.txt': p256_notice['apache_2_0_sha256'],
        },
        'd2-native-go-p256-scalar-brian-smith': {
            'compliance/licenses/d2-native-go-p256-scalar-brian-smith--ISC.txt': (
                native_origins['p256_scalar_inversion']['notice_sha256']),
        },
        'd2-go-nistec-addchain': {
            'compliance/licenses/d2-go-nistec-addchain--BSD-3-Clause.txt': (
                native_origins['p256_field_inversion']['generator_licence_sha256']),
        },
        'd2-native-go-sleef-exp': {
            'compliance/licenses/d2-native-go-sleef-exp--PUBLIC-DOMAIN.txt': (
                native_origins['sleef_exp_amd64']['notice_sha256']),
        },
        'd2-native-go-md5-bevand': {
            'compliance/licenses/d2-native-go-md5-bevand--PUBLIC-DOMAIN.txt': (
                assembly_origins['md5']['donor_notice']['sha256']),
        },
        'd2-native-go-sha1-avx2-intel': {
            'compliance/licenses/d2-native-go-sha1-avx2-intel--BSD.txt': (
                assembly_origins['sha1_avx2']['notice']['sha256']),
        },
        'd2-native-go-sha512-avx2-intel': {
            'compliance/licenses/d2-native-go-sha512-avx2-intel--OpenIB-BSD.txt': (
                assembly_origins['sha512_avx2']['notice']['sha256']),
        },
        'd2-native-go-chapoly-cloudflare': {
            'compliance/licenses/d2-native-go-chapoly-cloudflare--NOTICE.txt': (
                assembly_origins['chacha20_poly1305']['notice']['sha256']),
            'compliance/licenses/d2-native-go-p256-intel--APACHE-2.0.txt': p256_notice['apache_2_0_sha256'],
        },
        'd2-go-keccak-sources': {
            'compliance/licenses/' + name: notice['sha256'] for name, notice in keccak['notices'].items()
        },
        'd2-go-unicode-bidi-java': {
            'compliance/licenses/' + name: notice['sha256'] for name, notice in bidi['notices'].items()
        },
        'd2-go-pdqsort-rust': {
            'compliance/licenses/' + pdqsort['rust']['selected_notice']['path']:
                pdqsort['rust']['selected_notice']['sha256'],
        },
        'd2-regexp2-source-attribution': {regexp2_notice['path']: regexp2_notice['sha256']},
        'd2-chroma-pygments': pygments['notices'],
        'd2-go-tcmalloc-size-classes': {
            allocator['licence']['path']: allocator['licence']['sha256'],
        },
    }
    reviewed_go_licences.update({
        component_id: {'compliance/licenses/' + name: digest for name, digest in source['notices'].items()}
        for component_id, source in swiss_map['sources'].items()
    })
    reviewed_go_licences.update(decimal['licences'])
    reviewed_go_licences.update(numeric['licences'])
    for component_id, reviewed_licences in reviewed_go_licences.items():
        component = next((item for item in source_inventory if item['id'] == component_id), None)
        if component is None or {
            item['path']: item['sha256'] for item in component['licence_texts']
        } != reviewed_licences:
            raise ValueError(f'Go attribution does not match the reviewed notices: {component_id}')
        for path, digest in reviewed_licences.items():
            files['licences/' + Path(path).name] = checked(args.root / path, digest)
    for item in source_inventory:
        if item['id'].startswith(('d2-js-', 'd2-go-slog-', 'd2-go-playground-', 'd2-go-snappy-',
                                  'd2-go-ecgfp5-', 'd2-go-curve25519-dalek-')):
            for licence in item['licence_texts']:
                path = Path(licence['path'])
                files['licences/' + path.name] = checked(args.root / path, licence['sha256'])
    elk = args.root / 'compliance/evidence/d2-elk-replacement'
    files[ELKJS_ARCHIVE] = project_elkjs_source(files[ELKJS_ARCHIVE], ELKJS_SHA)
    hashing = json.loads((elk / 'guava-hash-origin.json').read_bytes())
    worker = gzip.decompress((elk / 'elk-worker.js.gz').read_bytes())
    if sha(worker) != hashing['worker_sha256']:
        raise ValueError('Guava hash origin is for a different ELK worker')
    guava_jar = 'upstream/elk-java-replay-candidates/guava-gwt-27.1-jre-sources.jar'
    with ZipFile(io.BytesIO(files[guava_jar])) as archive:
        if sha(archive.read('com/google/common/collect/Hashing.java')) != hashing['guava_hashing_source_sha256']:
            raise ValueError('Guava hash origin differs from the preferred Java source')
    emulation_receipt = checked(elk / 'java-emulation-origins.json', ELK_EMULATION_RECEIPT_SHA)
    emulation = json.loads(emulation_receipt)
    emulation_body = emulation['warren']['compiled']
    compiler_report = gzip.decompress(files['evidence/d2-elk-replacement/stories0.xml.gz'])
    if (sha(worker) != emulation['worker_sha256']
            or sha(worker[emulation_body['start']:emulation_body['end_exclusive']]) != emulation_body['sha256']
            or sha(compiler_report) != emulation['compiler_sizes_sha256']):
        raise ValueError('Java emulation attribution differs from the compiled ELK worker')
    gwt = emulation['gwt']
    gwt_sources = files[gwt['source_jar']]
    if sha(gwt_sources) != gwt['source_jar_sha256']:
        raise ValueError('Java emulation attribution differs from the GWT source JAR')
    with ZipFile(io.BytesIO(gwt_sources)) as archive:
        for member, expected in gwt['members'].items():
            if sha(archive.read(member)) != expected:
                raise ValueError(f'Java emulation source member differs: {member}')
    emulation_notices = {
        row['path']: row['sha256']
        for item in source_inventory if item['id'] in {'d2-elk-gwt-walker', 'd2-elk-gwt-warren'}
        for row in item['licence_texts']
    }
    if emulation_notices != emulation['notice_sha256']:
        raise ValueError('Java emulation attribution differs from the distribution inventory')
    for path, expected in emulation_notices.items():
        files['licences/' + Path(path).name] = checked(args.root / path, expected)
    files['evidence/d2-elk-replacement/java-emulation-origins.json'] = emulation_receipt
    guava = next(item for item in source_inventory if item['id'] == 'd2-elk-guava')
    for licence in guava['licence_texts']:
        path = Path(licence['path'])
        files['licences/' + path.name] = checked(args.root / path, licence['sha256'])
    for name in ('guava-hash-origin.json', 'verify-guava-hash-origin.cjs', 'generated-code-review.md',
                 'gradle-wrapper-source-package.md'):
        files['evidence/d2-elk-replacement/' + name] = (elk / name).read_bytes()
    for name in ('THIRD_PARTY_NOTICES.md', 'sbom.cdx.json'):
        files['distribution-snapshot/' + name] = (args.root / 'compliance/generated' / name).read_bytes()
    installed_notice = (args.root / historical.RESOURCE_PATH / 'NOTICE.txt').read_bytes()
    files['notices/NOTICE.txt'] = installed_notice
    files['native-source/notices/D2-NOTICE.txt'] = installed_notice
    files['native-source/README.txt'] = (b'Native supplement source and notices. This projection uses the top-level manifest. '
                                          b'Current build instructions are in the archive root README.txt.\n')
    fixtures = json.loads(checked(folder / 'go-module-fixture-exclusions.json', GO_MODULE_FIXTURE_RECEIPT_SHA))
    projections = fixtures['projections']
    if (projections.keys() != MODULE_PROJECTIONS.keys()
            or fixtures['wasm_sha256'] != runtime['wasm_sha256']
            or fixtures['native_archive_sha256'] != runtime['universal_archive_sha256']):
        raise ValueError('Optional fixture review differs from the D2 builds')
    for entry, record in projections.items():
        files[projected_module_path(entry)] = project_module(files.pop(entry), record)
    files['README.txt'] = README
    files['original-review/README.txt'] = (b'Historical review inputs retained selectively. The original manifest lives '
                                            b'in the historical archive; this candidate has its own manifest.\n')
    for name, body in files.items():
        if any(marker in body for marker in (b'/Volumes/Fast SSD/', b'/Users/jonathanlim/', b'/private/tmp/mostlytext-')):
            raise ValueError(f'Local private path in source scope: {name}')
    manifest = {'schema': 1, 'status': 'local source-only review', 'runtime': runtime,
                'module_overrides': CURRENT_OVERRIDES,
                'module_projections': projections,
                'files': list(manifest_files(files).values())}
    files['manifest.json'] = (json.dumps(manifest, indent=2) + '\n').encode()
    return files, manifest


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--root', type=Path, default=ROOT)
    for name in ('review', 'preferred', 'go-source', 'js-inputs', 'dagre', 'locale-inputs', 'output'):
        parser.add_argument('--' + name, type=Path, required=True)
    parser.add_argument('--verify-only', action='store_true')
    args = parser.parse_args()
    files, manifest = project(args)
    if not args.verify_only:
        encode(args.output, files)
    historical.verify_archive(args.output, files)
    print(json.dumps({'archive_sha256': sha(args.output.read_bytes()), 'archive_bytes': args.output.stat().st_size,
                      'files': len(manifest['files']), 'manifest_sha256': sha(files['manifest.json'])}, indent=2))


if __name__ == '__main__':
    main()
