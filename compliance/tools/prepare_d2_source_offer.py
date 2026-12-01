#!/usr/bin/env python3
"""Assemble a deterministic, local D2 source-review package; never publish it."""

import argparse
import base64
import gzip
import hashlib
import io
import json
import re
import subprocess
import tarfile
import tempfile
import zipfile
import xml.etree.ElementTree as ET
from pathlib import Path, PurePosixPath
from urllib.parse import urlsplit

import apply_d2_elk_replacement as elk_replacement
import apply_d2_font_remedy as font_remedy
import apply_d2_geometry_and_subsets as geometry_remedy
from convert_lossless_woff import convert

PINNED_BASE_SHA = '07de46d856b3e7bbc1d455651fe7045be73083e1d072530e8a1cca99a7b65c02'
PRE_SPLIT_BROWSER_REVISION = '2f349bd6e28dd50b6921cadd41945912d6466768'
ELK_PREDECESSOR_REVISION = 'c80adbd184b94ef66117ab32fa46684c3a88b1a1'
GEOMETRY_PREDECESSOR_REVISION = 'e93452767e991ea8c680aab02310592c8eecac04'
ELK_EVIDENCE_FILES = (
    'README.md', 'android-libcore-NOTICE.txt', 'android-libcore-OutputStream.java',
    'android-libcore-FilterOutputStream.java', 'android-libcore-notice.json', 'browser-repack.json', 'browser-worker-test.cjs', 'build-gwt.py', 'build-wasm.sh', 'build.gradle',
    'candidate-receipt.json', 'cldr-32.0.1-en.xml.gz', 'cldr-32.0.1-root.xml.gz',
    'compound-crossing.d2', 'dependencies0.xml.gz',
    'elk-worker.js.gz', 'fixtures.json', 'generated-source-index.json.gz',
    'generated-statement-review.json', 'gwt-generated-locale-data.json', 'generated-code-review.md',
    'gwt-cldr-import-source.tar.gz',
    'gwt-EcorePluginProperties_.java.gz', 'gwt-LocaleInfoImpl_.java.gz',
    'gwt-org_00046eclipse_00046elk_00046js_00046ElkJs__EntryMethodHolder.java.gz',
    'gradle-receipt.json', 'gwt-class-owners.json', 'harmony-classlib-NOTICE.txt.gz',
    'harmony-java-emulation-notice.json', 'native-reuse.log', 'prepare-source-roots.py',
    'prepared-inputs.json', 'repack-browser.cjs', 'repeated-quicklook.c', 'runtime-receipt.json', 'settings.gradle',
    'splitPoints0.xml.gz', 'stories0.xml.gz', 'sync-adapter.js', 'test-native-reuse.sh', 'verify-runtime.cjs',
    'verify-generated-statements.cjs',
)
RESOURCE_PATH = 'MacDown2/Packages/MacDownKit/Sources/D2Rendering/Resources/'
NATIVE_HISTORICAL_FILES = {'notices/THIRD_PARTY_NOTICES.md', 'notices/sbom.cdx.json',
                           'build/build-d2-native-quicklook.sh', 'notices/D2-NOTICE.txt'}
NATIVE_SUPPLEMENT_SHA = '964f19394e03ee66eaa5e6199728e516dca2ad558410897b1441c178081fe855'
NATIVE_SOURCE_HEAD = 'bac81072439915ea1889b710c4ecb39486467d59'
NATIVE_ARCHIVE_PATH = 'MacDown2/Packages/MacDownKit/Binaries/D2NativeQuickLook.xcframework/macos-arm64_x86_64/libd2.a'
NATIVE_REPO_FILES = {
    'bridge/go.mod': 'compliance/evidence/d2-native-quicklook/bridge/go.mod',
    'bridge/go.sum': 'compliance/evidence/d2-native-quicklook/bridge/go.sum',
    'bridge/main.go': 'compliance/evidence/d2-native-quicklook/bridge/main.go',
    'build/build-d2-native-quicklook.sh': 'MacDown2/scripts/build-d2-native-quicklook.sh',
    'evidence/native-module-closure.json': 'compliance/evidence/d2-native-quicklook/native-module-closure.json',
    'notices/D2-NOTICE.txt': RESOURCE_PATH + 'NOTICE.txt',
    'notices/THIRD_PARTY_NOTICES.md': 'compliance/generated/THIRD_PARTY_NOTICES.md',
    'notices/sbom.cdx.json': 'compliance/generated/sbom.cdx.json',
    'notices/goja-LICENSE.txt': 'compliance/licenses/d2-native-goja--LICENSE.txt',
    'notices/goja-LICENSE_LUCENE.txt': 'compliance/licenses/d2-native-goja--LICENSE_LUCENE.txt',
    'notices/goja-LICENSE_V8.txt': 'compliance/licenses/d2-native-goja--LICENSE_V8.txt',
    'notices/pprof-LICENSE.txt': 'compliance/licenses/d2-native-pprof--LICENSE.txt',
    'notices/sourcemap-LICENSE.txt': 'compliance/licenses/d2-native-sourcemap--LICENSE.txt',
}
NATIVE_MODULES = {
    'modules/goja/source.zip': 'github.com/dop251/goja',
    'modules/pprof/source.zip': 'github.com/google/pprof',
    'modules/sourcemap/source.zip': 'github.com/go-sourcemap/sourcemap',
}
EXTRA_INPUTS = {
    'elkjs-0.8.2-source.tar.gz': ('upstream/elkjs-0.8.2-source.tar.gz', 'b711d4b94005ae4a8deeeec5ccb8e3eab1ef9017991e613ce9a93ccd4453af10'),
    'elk-java-v0.8.1-source.tar.gz': ('upstream/elk-java-v0.8.1-source.tar.gz', '248af2867977e08eb9d91ebb90fbb7b0a1b71f4e8ec020bfc04fe81e44f5dcdd'),
    'google-brotli-v1.1.0-source.tar.gz': ('upstream/google-brotli-v1.1.0-source.tar.gz', 'e720a6ca29428b803f4ad165371771f5398faba397edf6778837a18599ea13ff'),
    'google-brotli-v1.1.0-git-snapshot.tar.gz': ('upstream/google-brotli-v1.1.0-git-snapshot.tar.gz', 'fa3b92d2df91db94a94edd885cba1d1833e642854fe45f0e6490306a5c00bc7a'),
    'google-brotli-3efb-git-snapshot.tar.gz': ('upstream/google-brotli-3efb-git-snapshot.tar.gz', '833366021ae552ceb40a14f1c71619d2af7a5c7765472882434b5094ff811536'),
    'liberation-fonts-ttf-2.00.5.tar.gz': ('upstream/liberation-fonts-ttf-2.00.5.tar.gz', 'f14ff0a0be87b5aeb672e669363b5a699db76feb1144b06798261c0fdcd2b24d'),
    'go1.24.6.darwin-arm64.tar.gz': ('build-inputs/go1.24.6.darwin-arm64.tar.gz', '4e29202c49573b953be7cc3500e1f8d9e66ddd12faa8cf0939a4951411e09a2a'),
    'terrastruct-ci-2594100a-source.tar.gz': ('build-inputs/terrastruct-ci-2594100a-source.tar.gz', 'a2129160358307bc8c08049c78dd47767c0528f9370fb8b0704d607eeeb94d3b'),
    'LiberationMono-Regular-2.00.5.woff': ('derived/LiberationMono-Regular-2.00.5.woff', '5b995acac71be5c793f11417f57f1af41bd7ff312248eb13ea04b6cf15311a71'),
    'LiberationMono-Regular-2.00.5.ttf': ('source/LiberationMono-Regular-2.00.5.ttf', '816a2a46416a2d3550b401ff8d0c084ba7e8138782f7057b1e537446012f769a'),
}
REPO_FILES = {
    'compliance/tools/apply_d2_geometry_and_subsets.py': 'build/apply_d2_geometry_and_subsets.py',
    'compliance/evidence/d2-geometry-and-subsets/README.md': 'evidence/d2-geometry-and-subsets/README.md',
    'compliance/evidence/d2-geometry-and-subsets/bezier.go': 'evidence/d2-geometry-and-subsets/bezier.go',
    'compliance/evidence/d2-geometry-and-subsets/path.go': 'evidence/d2-geometry-and-subsets/path.go',
    'compliance/evidence/d2-geometry-and-subsets/geometry_test.go': 'evidence/d2-geometry-and-subsets/geometry_test.go',
    'compliance/evidence/d2-geometry-and-subsets/path_test.go': 'evidence/d2-geometry-and-subsets/path_test.go',
    'compliance/evidence/d2-geometry-and-subsets/fonts.zip': 'evidence/d2-geometry-and-subsets/fonts.zip',
    'compliance/evidence/d2-geometry-and-subsets/patch.json': 'evidence/d2-geometry-and-subsets/patch.json',
    'compliance/evidence/d2-geometry-and-subsets/fixtures.json': 'evidence/d2-geometry-and-subsets/fixtures.json',
    'compliance/evidence/d2-geometry-and-subsets/runtime-receipt.json': 'evidence/d2-geometry-and-subsets/runtime-receipt.json',
    'compliance/evidence/d2-geometry-and-subsets/verify.py': 'evidence/d2-geometry-and-subsets/verify.py',
    'compliance/evidence/d2-geometry-and-subsets/code-bodies.json': 'evidence/d2-geometry-and-subsets/code-bodies.json',
    'compliance/evidence/d2-geometry-and-subsets/render-result.json': 'evidence/d2-geometry-and-subsets/render-result.json',
    'compliance/evidence/d2-runtime-origins/README.md': 'evidence/d2-runtime-origins/README.md',
    'compliance/evidence/d2-runtime-origins/verify.py': 'evidence/d2-runtime-origins/verify.py',
    'compliance/evidence/d2-runtime-origins/result.json': 'evidence/d2-runtime-origins/result.json',
    'compliance/licenses/d2--GOFPDF-FONT-SUBSETTING-NOTICE.txt': 'licences/d2--GOFPDF-FONT-SUBSETTING-NOTICE.txt',
    'compliance/licenses/d2--FONTELLO-TTF2WOFF-LICENSE.txt': 'licences/d2--FONTELLO-TTF2WOFF-LICENSE.txt',
    'compliance/licenses/d2--FAIFACE-PIXEL-LICENSE.txt': 'licences/d2--FAIFACE-PIXEL-LICENSE.txt',
    'compliance/licenses/d2--UNICODE-15-DATA-NOTICE.txt': 'licences/d2--UNICODE-15-DATA-NOTICE.txt',
    'compliance/evidence/d2-font-name-remedy/README.md': 'evidence/d2-font-name-remedy/README.md',
    'compliance/evidence/d2-font-name-remedy/manifest.json': 'evidence/d2-font-name-remedy/manifest.json',
    'compliance/evidence/d2-font-name-remedy/font-files.zip': 'evidence/d2-font-name-remedy/font-files.zip',
    'compliance/evidence/d2-font-name-remedy/rename.py': 'evidence/d2-font-name-remedy/rename.py',
    'compliance/tools/apply_d2_font_remedy.py': 'build/apply_d2_font_remedy.py',
    'compliance/tools/apply_d2_elk_replacement.py': 'build/apply_d2_elk_replacement.py',
    'compliance/tools/audit_d2_go_runtime.py': 'build/audit_d2_go_runtime.py',
    'MacDown2/scripts/build-d2-native-quicklook.sh': 'build/build-d2-native-quicklook.sh',
    RESOURCE_PATH + 'NOTICE.txt': 'distribution-snapshot/D2-NOTICE.txt',
    'compliance/evidence/d2-default-fonts/README.md': 'evidence/d2-default-fonts/README.md',
    'compliance/evidence/d2-default-fonts/fonts.json': 'evidence/d2-default-fonts/fonts.json',
    'compliance/evidence/d2-default-fonts/verify_fonts.py': 'evidence/d2-default-fonts/verify_fonts.py',
    'compliance/licenses/d2-font--source-sans-OFL.txt': 'licences/d2-font--source-sans-OFL.txt',
    'compliance/licenses/d2-font--source-code-OFL.txt': 'licences/d2-font--source-code-OFL.txt',
    'compliance/licenses/d2-font--fuzzy-bubbles-OFL.txt': 'licences/d2-font--fuzzy-bubbles-OFL.txt',
    'compliance/evidence/d2-font-replacement/README.md': 'evidence/d2-font-replacement.txt',
    'compliance/evidence/d2-font-replacement/chroma-liberation-mono.patch': 'patches/chroma-liberation-mono.patch',
    'compliance/evidence/d2-font-replacement/font-conversion.json': 'evidence/font-conversion.json',
    'compliance/evidence/d2-font-replacement/browser-payload-replacement.json': 'evidence/browser-payload-replacement.json',
    'compliance/evidence/d2-font-replacement/build-replay.json': 'evidence/build-replay.json',
    'compliance/evidence/d2-browser-nested-inputs/reproduction.json': 'evidence/d2-browser-nested-inputs.json',
    'compliance/evidence/d2-browser-nested-inputs/README.md': 'evidence/d2-browser-nested-inputs.txt',
    'compliance/evidence/d2-go-js-runtime-review/README.md': 'evidence/d2-go-js-runtime-review/README.md',
    'compliance/evidence/d2-go-js-runtime-review/extract_inputs.py': 'evidence/d2-go-js-runtime-review/extract_inputs.py',
    'compliance/evidence/d2-go-js-runtime-review/compare-go-runtime.js': 'evidence/d2-go-js-runtime-review/compare-go-runtime.js',
    'compliance/evidence/d2-go-js-runtime-review/go-runtime-ast-report.json': 'evidence/d2-go-js-runtime-review/go-runtime-ast-report.json',
    'compliance/evidence/d2-go-js-runtime-review/verify-embedded-runtime.cjs': 'evidence/d2-go-js-runtime-review/verify-embedded-runtime.cjs',
    'compliance/evidence/d2-go-js-runtime-review/embedded-runtime.json': 'evidence/d2-go-js-runtime-review/embedded-runtime.json',
    'compliance/evidence/d2-go-js-runtime-review/js-tokenizer/package.json': 'evidence/d2-go-js-runtime-review/js-tokenizer/package.json',
    'compliance/evidence/d2-go-js-runtime-review/js-tokenizer/package-lock.json': 'evidence/d2-go-js-runtime-review/js-tokenizer/package-lock.json',
    'compliance/evidence/d2-js-brotli-source/README.md': 'evidence/d2-js-brotli-source/README.md',
    'compliance/evidence/d2-js-brotli-source/extract_inputs.py': 'evidence/d2-js-brotli-source/extract_inputs.py',
    'compliance/evidence/d2-js-brotli-source/compare-brotli-source.js': 'evidence/d2-js-brotli-source/compare-brotli-source.js',
    'compliance/evidence/d2-js-brotli-source/brotli-ast-report.json': 'evidence/d2-js-brotli-source/brotli-ast-report.json',
    'compliance/evidence/d2-js-brotli-source/verify-emitted-decoder.cjs': 'evidence/d2-js-brotli-source/verify-emitted-decoder.cjs',
    'compliance/evidence/d2-js-brotli-source/emitted-decoder.json': 'evidence/d2-js-brotli-source/emitted-decoder.json',
    'compliance/evidence/d2-elk-history/README.md': 'evidence/d2-elk-history/README.md',
    'compliance/evidence/d2-elk-compiler/test-worker-layouts.cjs': 'evidence/d2-elk-compiler/test-worker-layouts.cjs',
    'compliance/evidence/d2-elk-compiler/README.md': 'evidence/d2-elk-compiler/README.md',
    'compliance/evidence/d2-elk-compiler/build-gwt-sourcepath.sh': 'evidence/d2-elk-compiler/build-gwt-sourcepath.sh',
    'compliance/evidence/d2-elk-compiler/class-source-links.json': 'evidence/d2-elk-compiler/class-source-links.json',
    'compliance/evidence/d2-elk-compiler/compile-classpath.txt': 'evidence/d2-elk-compiler/compile-classpath.txt',
    'compliance/evidence/d2-elk-compiler/compile-report-stories.xml.gz': 'evidence/d2-elk-compiler/compile-report-stories.xml.gz',
    'compliance/evidence/d2-elk-compiler/emitted-notice-evidence.json': 'evidence/d2-elk-compiler/emitted-notice-evidence.json',
    'compliance/evidence/d2-elk-compiler/jdk.expected': 'evidence/d2-elk-compiler/jdk.expected',
    'compliance/evidence/d2-elk-compiler/jdk.url': 'evidence/d2-elk-compiler/jdk.url',
    'compliance/evidence/d2-elk-compiler/maven-cache-manifest.json': 'evidence/d2-elk-compiler/maven-cache-manifest.json',
    'compliance/evidence/d2-elk-compiler/maven.expected': 'evidence/d2-elk-compiler/maven.expected',
    'compliance/evidence/d2-elk-compiler/prepare.py': 'evidence/d2-elk-compiler/prepare.py',
    'compliance/evidence/d2-elk-compiler/receipt.json': 'evidence/d2-elk-compiler/receipt.json',
    'compliance/evidence/d2-elk-compiler/minified-class-identities.json': 'evidence/d2-elk-compiler/minified-class-identities.json',
    'compliance/evidence/d2-elk-compiler/minified-class-identities.cjs': 'evidence/d2-elk-compiler/minified-class-identities.cjs',
    'compliance/evidence/d2-elk-compiler/verify-embedded-elk.cjs': 'evidence/d2-elk-compiler/verify-embedded-elk.cjs',
    'compliance/evidence/d2-elk-compiler/current-embedded-elk.json': 'evidence/d2-elk-compiler/current-embedded-elk.json',
    'compliance/evidence/d2-elk-compiler/stage-melk-output.py': 'evidence/d2-elk-compiler/stage-melk-output.py',
    'compliance/evidence/d2-elk-compiler/run-maven.sh': 'evidence/d2-elk-compiler/run-maven.sh',
    'compliance/evidence/d2-elk-compiler/runtime-classpath.txt': 'evidence/d2-elk-compiler/runtime-classpath.txt',
    'compliance/evidence/d2-elk-compiler/setup-pom.py': 'evidence/d2-elk-compiler/setup-pom.py',
    'compliance/evidence/d2-elk-compiler/strict-settings.xml': 'evidence/d2-elk-compiler/strict-settings.xml',
    'compliance/evidence/d2-elk-compiler/zulu-meta-detail.json': 'evidence/d2-elk-compiler/zulu-meta-detail.json',
    'compliance/licenses/d2-elk--UPSTREAM-NOTICE.txt': 'licences/elk-upstream-NOTICE.txt',
    'compliance/licenses/d2-native-go--AMD64-MEMMOVE-NOTICE.txt': 'licences/go-native-amd64-memmove-NOTICE.txt',
    'compliance/licenses/d2-elk-guava--APACHE-2.0.txt': 'licences/d2-elk-guava--APACHE-2.0.txt',
    'compliance/licenses/d2-elk-emf-xbase--EPL-1.0.txt': 'licences/d2-elk-emf-xbase--EPL-1.0.txt',
    'compliance/licenses/d2-elk-emf--DataValue-HEADER.txt': 'licences/d2-elk-emf--DataValue-HEADER.txt',
    'compliance/licenses/d2-elk-emf--RegEx-HEADER.txt': 'licences/d2-elk-emf--RegEx-HEADER.txt',
    'compliance/evidence/d2-elk-history/compare-declarations.cjs': 'evidence/d2-elk-history/compare-declarations.cjs',
    'compliance/evidence/d2-elk-history/declaration-comparison.json': 'evidence/d2-elk-history/declaration-comparison.json',
    'compliance/licenses/d2-elk-gwt-stacktrace--APACHE-2.0.txt': 'licences/gwt-core-COPYING.txt',
    'compliance/licenses/d2-elk-gwt--ANDROID-HARMONY-NOTICE.txt': 'licences/gwt-ANDROID-HARMONY-NOTICE.txt',
    'compliance/licenses/d2-elk-gwt--JAVA-EMULATION-HEADER.txt': 'licences/gwt-JAVA-EMULATION-HEADER.txt',
    'compliance/licenses/d2-elk-gwt-locale--UNICODE.txt': 'licences/gwt-locale-UNICODE.txt',
    'compliance/licenses/d2-elk-gwt-locale--ICU-NOTICE.txt': 'licences/gwt-locale-ICU-NOTICE.txt',
    'compliance/licenses/d2-elk-gwt--HARMONY-CLASSLIB-NOTICE.txt': 'licences/gwt-HARMONY-CLASSLIB-NOTICE.txt',
    'compliance/evidence/d2-elk-history/declared-source-inputs.json': 'evidence/d2-elk-history/declared-source-inputs.json',
    'compliance/licenses/d2--LIBERATION-MONO-2.00.5-OFL.txt': 'licences/Liberation-Mono-2.00.5-OFL.txt',
    'compliance/evidence/d2-elk-history/history.json': 'evidence/d2-elk-history/history.json',
    'compliance/evidence/d2-elk-history/verify.py': 'evidence/d2-elk-history/verify.py',
    'compliance/tools/convert_lossless_woff.py': 'build/convert_lossless_woff.py',
    'compliance/tools/seed_d2_module_proxy.py': 'build/seed_d2_module_proxy.py',
    'compliance/tools/replace_d2_wasm_payload.py': 'build/replace_d2_wasm_payload.py',
    'compliance/tools/prepare_google_brotli_snapshot.py': 'build/prepare_google_brotli_snapshot.py',
    'compliance/tools/prepare_google_brotli_3efb_snapshot.py': 'build/prepare_google_brotli_3efb_snapshot.py',
    'compliance/generated/THIRD_PARTY_NOTICES.md': 'distribution-snapshot/THIRD_PARTY_NOTICES.md',
    'compliance/generated/sbom.cdx.json': 'distribution-snapshot/sbom.cdx.json',
    'MacDown2/Packages/MacDownKit/Sources/D2Rendering/Resources/NOTICE.txt': 'notices/NOTICE.txt',
    'compliance/evidence/d2-runtime-resource/README.md': 'evidence/d2-runtime-resource.txt',
    'compliance/evidence/d2-runtime-resource/repack_d2_browser.mjs': 'build/repack_d2_browser.mjs',
}


def sha(data):
    return hashlib.sha256(data).hexdigest()


def historical_file(root, revision, path):
    return subprocess.run(['git', 'show', f'{revision}:{path}'],
                          cwd=root, check=True, stdout=subprocess.PIPE).stdout


def read_members(base):
    result = {}
    with tarfile.open(base, 'r:gz') as archive:
        for member in archive:
            path = PurePosixPath(member.name)
            if (not member.isfile() or member.name.startswith('/') or '..' in path.parts
                    or member.name in result):
                raise ValueError('unsafe base archive member')
            destination = 'original-review/' + member.name
            if destination in result:
                raise ValueError('prefixed base archive member collision')
            result[destination] = archive.extractfile(member).read()
    return result


def read_manifested_supplement(path, expected_sha):
    if path.stat().st_size > 16 * 1024 * 1024 or sha(path.read_bytes()) != expected_sha:
        raise ValueError('native supplement size or hash changed')
    members = {}
    with tarfile.open(path, 'r:gz') as archive:
        for member in archive:
            name = PurePosixPath(member.name)
            if (not member.isfile() or member.name.startswith('/') or '..' in name.parts
                    or member.name in members or member.size > 16 * 1024 * 1024):
                raise ValueError('unsafe or duplicate native supplement member')
            members[member.name] = archive.extractfile(member).read()
    if 'manifest.json' not in members:
        raise ValueError('native supplement manifest missing')
    manifest_bytes = members.pop('manifest.json')
    manifest = json.loads(manifest_bytes)
    if manifest.get('schema') != 1 or manifest.get('source_head') != NATIVE_SOURCE_HEAD:
        raise ValueError('native supplement manifest identity changed')
    listed = manifest.get('files')
    if not isinstance(listed, list) or len(listed) != len(members):
        raise ValueError('native supplement manifest count changed')
    expected = {row['path']: (row['size'], row['sha256']) for row in listed}
    if len(expected) != len(listed) or set(expected) != set(members):
        raise ValueError('native supplement manifest paths changed')
    if any((len(body), sha(body)) != expected[name] for name, body in members.items()):
        raise ValueError('native supplement manifest size/hash mismatch')
    members['manifest.json'] = manifest_bytes
    return members


def add_native_source(root, supplement, result, predecessor_sha):
    native = read_manifested_supplement(supplement, NATIVE_SUPPLEMENT_SHA)
    required = {'README.txt', 'manifest.json', *NATIVE_REPO_FILES, *NATIVE_MODULES}
    if set(native) != required:
        raise ValueError('native supplement file set changed')
    for member, source in NATIVE_REPO_FILES.items():
        if member in NATIVE_HISTORICAL_FILES:
            # Preserve the files from the original pinned native build.
            expected = subprocess.run(
                ['git', 'show', f'{NATIVE_SOURCE_HEAD}:{source}'],
                cwd=root, check=True, stdout=subprocess.PIPE,
            ).stdout
        else:
            expected = (root / source).read_bytes()
        if native[member] != expected:
            raise ValueError(f'native source or notice differs from its repository revision: {member}')
    closure = json.loads(native['evidence/native-module-closure.json'])
    native_archive = (root / NATIVE_ARCHIVE_PATH).read_bytes()
    if (closure.get('schema') != 1 or len(closure.get('modules', [])) != 18
            or closure['bridge_go_mod_sha256'] != sha(native['bridge/go.mod'])
            or closure['archive_sha256'] != predecessor_sha):
        raise ValueError('native bridge or distributed archive correspondence changed')
    if native_archive.count(base64.b64encode(result['derived/LiberationMono-Regular-2.00.5.woff'])) != 2:
        raise ValueError('expected the exact attributed WOFF in both native architectures')
    native_by_path = {row['path']: row for row in closure['modules']}
    if len(native_by_path) != 18:
        raise ValueError('native module closure has duplicate paths')
    native_only = set(NATIVE_MODULES.values())
    for module, row in native_by_path.items():
        source = row['source']
        if module in native_only:
            member = next(name for name, path in NATIVE_MODULES.items() if path == module)
            if (source['status'] != 'native-only module; add to complete version-matched source package'
                    or sha(native[member]) != source['zip_sha256']):
                raise ValueError(f'native-only module source differs: {module}')
        else:
            member = 'original-review/' + source['directory'] + '/source.zip'
            if source['status'] != 'retained historical browser source package input' or (
                    member not in result or sha(result[member]) != source['zip_sha256']):
                raise ValueError(f'shared native/browser module source differs: {module}')
    for name, body in native.items():
        result['native-source/' + name] = body



def verify_elk_compiler_sources(result, elkjs, selected_sources):
    prefix = 'evidence/d2-elk-compiler/'
    receipt = json.loads(result[prefix + 'receipt.json'])
    for mode, member in (('minified', 'elk-worker.min.js'), ('pretty', 'elk-worker.js'),
                         ('bundled', 'elk.bundled.js')):
        stock = elkjs.extractfile('elkjs-0.8.2/lib/' + member).read()
        if {'sha256': sha(stock), 'bytes': len(stock)} != receipt['publisher'][mode]:
            raise ValueError('ELK compiler receipt publisher worker differs: ' + mode)

    links = json.loads(result[prefix + 'class-source-links.json'])
    source_prefix = 'upstream/elk-java-replay-candidates/'
    required = {row['archive'] for classes in links.values()
                for rows in classes.values() for row in rows}
    jars = {name: zipfile.ZipFile(io.BytesIO(selected_sources[source_prefix + name]))
            for name in required}
    try:
        for classes in links.values():
            for rows in classes.values():
                for row in rows:
                    original = jars[row['archive']].read(row['path'])
                    if sha(original) != row['sha256']:
                        raise ValueError('ELK compiler receipt source differs: ' + row['path'])
    finally:
        for jar in jars.values():
            jar.close()


def verify_elk_generated_sources(result, gwt_sources, selected_sources):
    prefix = 'evidence/d2-elk-replacement/'
    locale = json.loads(result[prefix + 'gwt-generated-locale-data.json'])
    statements = json.loads(result[prefix + 'generated-statement-review.json'])
    source_index = json.loads(gzip.decompress(result[prefix + 'generated-source-index.json.gz']))
    prepared = json.loads(result[prefix + 'prepared-inputs.json'])
    locale_source = gwt_sources.read(locale['gwt_source'])
    generator = result[prefix + 'gwt-cldr-import-source.tar.gz']
    archive_prefix = 'upstream/elk-java-replay-candidates/'
    if (sha(selected_sources[archive_prefix + 'gwt-user-2.9.0-sources.jar']) != locale['gwt_user_sources_sha256']
            or sha(locale_source) != locale['gwt_source_sha256']
            or sha(result['licences/gwt-locale-UNICODE.txt']) != locale['cldr_licence_sha256']
            or sha(result['licences/gwt-locale-ICU-NOTICE.txt']) != locale['icu_notice_sha256']
            or sha(generator) != locale['cldr_import_subset_sha256']
            or source_index['source_map_sha256'] != statements['compiler_map_sha256']
            or len(source_index['source_candidates']) + len(source_index['generated']) != statements['allSourcePaths']
            or locale['gwt_source'] not in source_index['source_candidates']):
        raise ValueError('GWT generated locale source or licence evidence differs')
    with tarfile.open(fileobj=io.BytesIO(generator), mode='r:gz') as archive:
        if len(archive.getmembers()) != locale['cldr_import_subset_files']:
            raise ValueError('GWT CLDR generator source changed')
    cldr = {}
    for name, row in locale['data_inputs'].items():
        data = gzip.decompress(result[prefix + 'cldr-32.0.1-' + name + '.gz'])
        if len(data) != row['size'] or sha(data) != row['sha256']:
            raise ValueError('CLDR reference changed: ' + name)
        cldr[name] = ET.fromstring(data)
    java = locale_source.decode()
    for row in locale['emitted_arrays']:
        declaration = r'public String\[\] ' + re.escape(row['java_method']) + r'\(\)\s*\{\s*return new String\[\] \{(.*?)\}'
        method = re.search(declaration, java, re.S)
        names = [entry.text for entry in cldr[row['cldr_file']].findall(row['xpath'])
                 if 'alt' not in entry.attrib]
        if not method or re.findall(r'"([^"]+)"', method[1]) != names or row['values'] != names:
            raise ValueError('GWT locale array changed: ' + row['java_method'])
    jars = {Path(name).name: zipfile.ZipFile(io.BytesIO(body)) for name, body in selected_sources.items()}
    try:
        for candidates in source_index['source_candidates'].values():
            for row in candidates:
                source = row['archive_or_root']
                member = row['member']
                digest = prepared[member] if source == 'prepared ELK tree' else sha(jars[source].read(member))
                if digest != row['sha256']:
                    raise ValueError('GWT mapped source changed: ' + member)
        for row in source_index['generated']:
            generated = gzip.decompress(result[prefix + 'gwt-' + Path(row['source']).name + '.gz'])
            if sha(generated) != row['generated_sha256']:
                raise ValueError('GWT generated source changed: ' + row['source'])
            for dependency in row['generator_inputs']:
                if sha(jars[dependency['source']].read(dependency['member'])) != dependency['sha256']:
                    raise ValueError('GWT generator input changed: ' + dependency['member'])
    finally:
        for jar in jars.values():
            jar.close()


def members(root, inputs, base, publisher_browser, native_supplement):
    if sha(base.read_bytes()) != PINNED_BASE_SHA:
        raise ValueError('D2 base review archive changed')
    subprocess.run(['python3', str(root / 'compliance/tools/verify_d2_offer.py'), str(base),
                    '--shipped', str(publisher_browser)],
                   check=True, stdout=subprocess.DEVNULL)
    result = read_members(base)
    for name, (destination, expected) in EXTRA_INPUTS.items():
        data = (inputs / name).read_bytes()
        if sha(data) != expected:
            raise ValueError(f'{name}: input hash changed')
        if name == 'google-brotli-v1.1.0-git-snapshot.tar.gz':
            with tarfile.open(fileobj=io.BytesIO(data), mode='r:gz') as source:
                present = {member.name for member in source if member.isfile()}
            required = {'brotli-v1.1.0-git/LICENSE', 'brotli-v1.1.0-git/js/decode.ts',
                        'brotli-v1.1.0-git/js/decode.js', 'brotli-v1.1.0-git/js/decode.min.js'}
            if not required <= present:
                raise ValueError('Brotli Git snapshot does not include the JavaScript preferred source')
        if name == 'google-brotli-3efb-git-snapshot.tar.gz':
            with tarfile.open(fileobj=io.BytesIO(data), mode='r:gz') as source:
                present = {member.name for member in source}
            required = {'brotli-3efb30f-git/LICENSE', 'brotli-3efb30f-git/js/decode.ts',
                        'brotli-3efb30f-git/js/decode.js', 'brotli-3efb30f-git/js/decode.min.js'}
            if len(present) != 377 or not required <= present:
                raise ValueError('June 2025 Brotli Git snapshot is incomplete')
        result[destination] = data
    for source, destination in REPO_FILES.items():
        result[destination] = (root / source).read_bytes()
    elk_evidence = root / elk_replacement.EVIDENCE
    for name in ELK_EVIDENCE_FILES:
        result['evidence/d2-elk-replacement/' + name] = (elk_evidence / name).read_bytes()
    with tarfile.open(fileobj=io.BytesIO(result['upstream/elk-java-v0.8.1-source.tar.gz']), mode='r:gz') as elk:
        if elk.extractfile('elk-0.8.1/NOTICE.md').read() != result['licences/elk-upstream-NOTICE.txt']:
            raise ValueError('ELK upstream notice differs from pinned Java source')
    with tarfile.open(fileobj=io.BytesIO(result['build-inputs/go1.24.6.darwin-arm64.tar.gz']), mode='r:gz') as go:
        memmove = go.extractfile('go/src/runtime/memmove_amd64.s').read()
        notice = memmove.partition(b'\n\n//go:build')[0] + b'\n'
        if notice != result['licences/go-native-amd64-memmove-NOTICE.txt']:
            raise ValueError('Go x86_64 runtime notice differs from pinned source')
    font_release = result['upstream/liberation-fonts-ttf-2.00.5.tar.gz']
    with tarfile.open(fileobj=io.BytesIO(font_release), mode='r:gz') as release:
        official = 'liberation-fonts-ttf-2.00.5/'
        ttf = release.extractfile(official + 'LiberationMono-Regular.ttf').read()
        ofl = release.extractfile(official + 'LICENSE').read()
    woff, tables = convert(ttf)
    if (ttf != result['source/LiberationMono-Regular-2.00.5.ttf']
            or woff != result['derived/LiberationMono-Regular-2.00.5.woff']
            or tables != json.loads(result['evidence/font-conversion.json'])['tables']
            or ofl != result['licences/Liberation-Mono-2.00.5-OFL.txt']):
        raise ValueError('official Liberation Mono font, unchanged WOFF tables or release licence differs')

    elk_inputs = json.loads(result['evidence/d2-elk-history/declared-source-inputs.json'])['files']
    selected_sources = {}
    for item in elk_inputs:
        name = Path(urlsplit(item['url']).path).name
        data = (inputs / name).read_bytes()
        if not name.endswith('-sources.jar') or len(data) != item['bytes'] or sha(data) != item['sha256']:
            raise ValueError(f'Declared ELK source input differs: {name}')
        selected_sources['upstream/elk-java-replay-candidates/' + name] = data
    if len(selected_sources) != 8:
        raise ValueError('ELK source-replay candidate count changed')
    result.update(selected_sources)
    declaration_review = json.loads(result['evidence/d2-elk-history/declaration-comparison.json'])
    gwt = declaration_review['gwtSource']
    gwt_archive = selected_sources['upstream/elk-java-replay-candidates/gwt-user-2.9.0-sources.jar']
    with zipfile.ZipFile(io.BytesIO(gwt_archive)) as source_jar:
        stack_source = source_jar.read(gwt['member'])
        prefix = 'evidence/d2-elk-replacement/'
        android = json.loads(result[prefix + 'android-libcore-notice.json'])
        original_notice = result[prefix + 'android-libcore-NOTICE.txt']
        notice = result['licences/gwt-ANDROID-HARMONY-NOTICE.txt']
        owners = json.loads(result[prefix + 'gwt-class-owners.json'])['gwt']
        if (sha(gwt_archive) != android['gwt_user_source_jar_sha256']
                or sha(original_notice) != android['aosp_notice_sha256']
                or notice != original_notice[:android['notice_bytes']]
                or sha(notice) != android['notice_sha256']
                or {row['owner'] for row in android['classes']} != {
                    'java.io.OutputStream', 'java.io.FilterOutputStream'}):
            raise ValueError('GWT Android/Apache Harmony notice evidence differs')
        for row in android['classes']:
            retained = source_jar.read(row['source'])
            comparison = result[prefix + row['comparison']]
            header = comparison.split(b'package java.io;', 1)[0].strip()
            if (row['owner'] not in owners or sha(retained) != row['sha256']
                    or sha(comparison) != row['comparison_sha256']
                    or sha(header) != row['shared_header_sha256'] or retained.count(header) != 1):
                raise ValueError('GWT Android emulation source or licence differs: ' + row['owner'])
        harmony = json.loads(result[prefix + 'harmony-java-emulation-notice.json'])
        harmony_notice = gzip.decompress(result[prefix + 'harmony-classlib-NOTICE.txt.gz'])
        emulation_notice = result['licences/gwt-HARMONY-CLASSLIB-NOTICE.txt']
        emulation_header = result['licences/gwt-JAVA-EMULATION-HEADER.txt']
        harmony_owners = {owner for owner in owners
                          if owner.startswith('java.math.') or owner == 'java.util.Random'}
        if (sha(gwt_archive) != harmony['gwt_user_source_jar_sha256']
                or sha(harmony_notice) != harmony['harmony_notice_sha256']
                or emulation_notice != harmony_notice[:harmony['notice_bytes']]
                or sha(emulation_notice) != harmony['notice_sha256']
                or sha(emulation_header) != harmony['header_sha256']
                or len(harmony['classes']) != len(harmony_owners)
                or {row['owner'] for row in harmony['classes']} != harmony_owners):
            raise ValueError('GWT Java emulation Apache Harmony notice evidence differs')
        for row in harmony['classes']:
            retained = source_jar.read(row['source'])
            package = 'package ' + row['owner'].rsplit('.', 1)[0] + ';'
            header, marker, _ = retained.partition(package.encode())
            if not marker or sha(retained) != row['sha256'] or header.split() != emulation_header.split():
                raise ValueError('GWT Java emulation source or licence differs: ' + row['owner'])
        verify_elk_generated_sources(result, source_jar, selected_sources)
    if (sha(stack_source) != gwt['sha256'] or gwt['copyright'].encode() not in stack_source
            or b'Licensed under the Apache License, Version 2.0' not in stack_source):
        raise ValueError('GWT stack-trace source or licence header differs')
    with tarfile.open(fileobj=io.BytesIO(result['upstream/elkjs-0.8.2-source.tar.gz']), mode='r:gz') as elkjs:
        reference = elkjs.extractfile('elkjs-0.8.2/lib/elk.bundled.js').read()
        verify_elk_compiler_sources(result, elkjs, selected_sources)
    if sha(reference) != declaration_review['elkjsSha256']:
        raise ValueError('ELK JavaScript declaration reference differs')

    runtime_path = 'evidence/d2-go-js-runtime-review/'
    runtime_report = json.loads(result[runtime_path + 'go-runtime-ast-report.json'])
    runtime_lock = json.loads(result[runtime_path + 'js-tokenizer/package-lock.json'])
    parser = runtime_lock['packages']['node_modules/acorn']
    if (parser['version'] != runtime_report['parserVersion']
            or parser['integrity'] != runtime_report['parserNpmIntegrity']
            or not runtime_report['normalizedPropertyKeyAstEqual']):
        raise ValueError('Go runtime parser/report binding changed')
    for archive_name, member_name, key in (
        ('original-review/upstream/d2-source-581c9109.tar.gz',
         'd2-581c91096b62d644fb5168313142c836b7e68e74/d2js/js/wasm/wasm_exec.js', 'd2'),
        ('build-inputs/go1.24.6.darwin-arm64.tar.gz', 'go/lib/wasm/wasm_exec.js', 'go'),
    ):
        with tarfile.open(fileobj=io.BytesIO(result[archive_name]), mode='r:gz') as archive:
            member = archive.getmember(member_name)
            if not member.isfile() or member.size > 32768:
                raise ValueError('Go runtime input is not a bounded regular file')
            body = archive.extractfile(member).read()
        if len(body) != runtime_report[key]['bytes'] or sha(body) != runtime_report[key]['sha256']:
            raise ValueError('Go runtime source does not match technical comparison')
    decoder_report = json.loads(result['evidence/d2-js-brotli-source/brotli-ast-report.json'])
    if (decoder_report['parserVersion'] != parser['version']
            or decoder_report['parserNpmIntegrity'] != parser['integrity']
            or not decoder_report['astEqual']):
        raise ValueError('Brotli decoder parser/report binding changed')
    for archive_name, member_name, key in (
        ('original-review/upstream/d2-source-581c9109.tar.gz',
         'd2-581c91096b62d644fb5168313142c836b7e68e74/d2js/js/vendor/decode.min.js', 'd2'),
        ('upstream/google-brotli-3efb-git-snapshot.tar.gz',
         'brotli-3efb30f-git/js/decode.min.js', 'google'),
    ):
        with tarfile.open(fileobj=io.BytesIO(result[archive_name]), mode='r:gz') as archive:
            member = archive.getmember(member_name)
            if not member.isfile() or member.size > 262144:
                raise ValueError('Brotli decoder is not a bounded regular file')
            body = archive.extractfile(member).read()
        if len(body) != decoder_report[key]['bytes'] or sha(body) != decoder_report[key]['sha256']:
            raise ValueError('Brotli decoder source does not match technical comparison')
    elk_receipt = json.loads(result['evidence/d2-elk-history/history.json'])
    with tarfile.open(fileobj=io.BytesIO(result['original-review/upstream/d2-source-581c9109.tar.gz']),
                      mode='r:gz') as archive:
        member = archive.getmember(elk_receipt['member_path'])
        if not member.isfile() or member.size > 4_000_000:
            raise ValueError('D2 ELK source is not a bounded regular file')
        elk_body = archive.extractfile(member).read()
    elk_blob = b'blob ' + str(len(elk_body)).encode() + b'\0' + elk_body
    if (len(elk_body) != elk_receipt['member_bytes']
            or sha(elk_body) != elk_receipt['member_sha256']
            or hashlib.sha1(elk_blob).hexdigest() != elk_receipt['member_git_blob_sha1']
            or elk_receipt['history'][-1]['file_blob_sha1'] != elk_receipt['member_git_blob_sha1']):
        raise ValueError('D2 ELK source does not match modification-history receipt')
    report = json.loads(result['evidence/browser-payload-replacement.json'])
    reviewed = subprocess.run(
        ['git', 'show', f'{PRE_SPLIT_BROWSER_REVISION}:{RESOURCE_PATH}d2-browser.js'],
        cwd=root, check=True, stdout=subprocess.PIPE
    ).stdout
    if sha(reviewed) != report['output_browser_sha256']:
        raise ValueError('reviewed pre-split D2 browser does not match source-review build report')
    current_browser = (root / (RESOURCE_PATH + 'd2-browser.js')).read_bytes()
    predecessor_browser = historical_file(root, ELK_PREDECESSOR_REVISION, RESOURCE_PATH + 'd2-browser.js')
    embedded_runtime = json.loads(result[runtime_path + 'embedded-runtime.json'])
    if (embedded_runtime['schema'] != 1 or embedded_runtime['parser'] != parser['version']
            or sha(predecessor_browser) != embedded_runtime['browser_sha256']
            or embedded_runtime['go_runtime']['sha256'] != runtime_report['d2']['sha256']
            or embedded_runtime['go_runtime']['bytes'] != runtime_report['d2']['bytes']):
        raise ValueError('embedded Go runtime does not match the browser resource and pinned source')
    emitted_decoder = json.loads(result['evidence/d2-js-brotli-source/emitted-decoder.json'])
    if (emitted_decoder['schema'] != 1 or emitted_decoder['parser'] != parser['version']
            or emitted_decoder['scope_analyzer'] != runtime_lock['packages']['node_modules/eslint-scope']['version']
            or emitted_decoder['browser_sha256'] != sha(predecessor_browser)
            or emitted_decoder['pre_split_browser_sha256'] != sha(reviewed)
            or emitted_decoder['worker_decoder_sha256'] != decoder_report['d2']['sha256']):
        raise ValueError('emitted Brotli decoder receipt does not match the browser and pinned source')
    wasm_path = root / (RESOURCE_PATH + 'd2.wasm')
    native_path = root / NATIVE_ARCHIVE_PATH
    current_wasm = wasm_path.read_bytes()
    current_native = native_path.read_bytes()
    remedy, font_files = font_remedy.read_patch(root / font_remedy.EVIDENCE)
    if remedy['previous_wasm_sha256'] != report['replacement_wasm_sha256']:
        raise ValueError('D2 font name remedy and historical split predecessor disagree')
    d2_prefix = 'd2-' + remedy['d2_revision'] + '/'
    previous_native = historical_file(root, ELK_PREDECESSOR_REVISION, NATIVE_ARCHIVE_PATH)
    previous_wasm = historical_file(root, ELK_PREDECESSOR_REVISION, RESOURCE_PATH + 'd2.wasm')
    with tarfile.open(fileobj=io.BytesIO(result['original-review/upstream/d2-source-581c9109.tar.gz']), mode='r:gz') as d2_source:
        def original_file(relative):
            member = d2_source.getmember(d2_prefix + relative)
            if not member.isfile() or not 0 < member.size <= 4_000_000:
                raise ValueError('Invalid D2 source member: ' + relative)
            return d2_source.extractfile(member).read()

        origins = json.loads(result['evidence/d2-runtime-origins/result.json'])
        for path, record in origins['source'].items():
            body = original_file(path)
            if len(body) != record['bytes'] or sha(body) != record['sha256']:
                raise ValueError('D2 runtime origin source differs: ' + path)
        subset = original_file('lib/font/subsetFont.go')
        subset_header = subset.partition(b' */\n')[0].splitlines(keepends=True)
        credit = b''.join(subset_header[:1] + subset_header[3:]) + b' */\n'
        if (credit != result['licences/d2--GOFPDF-FONT-SUBSETTING-NOTICE.txt']
                or sha(historical_file(root, GEOMETRY_PREDECESSOR_REVISION, RESOURCE_PATH + 'd2.wasm'))
                != origins['wasm_sha256']
                or sha(historical_file(root, GEOMETRY_PREDECESSOR_REVISION, NATIVE_ARCHIVE_PATH))
                != origins['native_sha256']):
            raise ValueError('D2 scoped notice or runtime identity differs')
        font_remedy.verify_originals(remedy, original_file)
        font_remedy.verify_builds(remedy, font_files, previous_wasm, previous_native, original_file)
        font_remedy.verify_retained_fonts(font_files, current_wasm, current_native, original_file)
        elk_files = elk_replacement.replacements(elk_evidence, original_file)
        updated = geometry_remedy.replacements(root / geometry_remedy.EVIDENCE, original_file)
        geometry_remedy.verify_fonts(updated, current_wasm, current_native, original_file)
    if current_wasm.count(base64.b64encode(woff)) != 1:
        raise ValueError('split D2 WASM does not contain the exact attributed WOFF')
    with tempfile.TemporaryDirectory() as temporary:
        work = Path(temporary)
        original = work / 'reviewed.js'
        browser = work / 'd2-browser.js'
        wasm = work / 'd2.wasm'
        original.write_bytes(reviewed)
        subprocess.run(['node', str(root / 'compliance/evidence/d2-runtime-resource/repack_d2_browser.mjs'),
                        str(original), str(browser), str(wasm)],
                       check=True, stdout=subprocess.DEVNULL)
        if browser.read_bytes() != predecessor_browser or sha(wasm.read_bytes()) != remedy['previous_wasm_sha256']:
            raise ValueError('historical split D2 replay differs from its recorded predecessor')
        pinned_elk = work / 'historical-elk.js'
        pinned_elk.write_bytes(elk_body)
        historical_native = work / 'historical-libd2.a'
        historical_native.write_bytes(previous_native)
        result_elk = subprocess.run(
            ['node', str(root / 'compliance/evidence/d2-elk-compiler/verify-embedded-elk.cjs'),
             str(browser), str(historical_native), str(pinned_elk)],
            stdout=subprocess.PIPE, check=True,
        ).stdout
        if json.loads(result_elk) != json.loads(result['evidence/d2-elk-compiler/current-embedded-elk.json']):
            raise ValueError('Predecessor browser and native D2 ELK correspondence differs')
        worker = work / 'elk.js'
        worker.write_bytes(elk_files[elk_replacement.WORKER])
        setup = work / 'setup.js'
        setup.write_bytes(elk_files[elk_replacement.SETUP])
        rebuilt = work / 'replacement-browser.js'
        repack = subprocess.run(['node', str(elk_evidence / 'repack-browser.cjs'), str(browser),
                                 str(worker), str(setup), str(rebuilt)],
                                check=True, stdout=subprocess.PIPE).stdout
        recorded_repack = json.loads(result['evidence/d2-elk-replacement/browser-repack.json'])
        observed_repack = json.loads(repack)
        # Node version records the original build. Exact output and Brotli digests
        # are required on every replay, including when compatible Node is used.
        observed_repack.pop('node')
        recorded_repack.pop('node')
        if observed_repack != recorded_repack or rebuilt.read_bytes() != current_browser:
            raise ValueError('Controlled ELK browser assembly differs')
        runtime_receipt = root / geometry_remedy.EVIDENCE / 'runtime-receipt.json'
        runtime = subprocess.run(['node', str(elk_evidence / 'verify-runtime.cjs'),
                                  str(rebuilt), str(wasm_path), str(native_path), str(worker),
                                  str(runtime_receipt)], check=True, stdout=subprocess.PIPE).stdout
        if json.loads(runtime) != json.loads(runtime_receipt.read_bytes()):
            raise ValueError('Geometry and font-subset renderer correspondence differs')
    result['distribution-snapshot/d2-browser-pre-split.js'] = reviewed
    result['distribution-snapshot/d2-browser.js'] = current_browser
    result['distribution-snapshot/d2.wasm'] = current_wasm
    add_native_source(root, native_supplement, result, remedy['previous_native_sha256'])
    result['README.txt'] = (
        'MostlyText D2 local source-review package.\n'
        'This package contains the pinned D2 source, npm input, 16 Go module ZIPs,\n'
        'D2 export patch, build helper, Go toolchain/source, official font source,\n'
        'lossless WOFF conversion and Chroma patch, ELK/elkjs and Google Brotli\n'
        'reference source, including full v1.1.0 and June 2025 Git trees, notices,\n'
        'a reproducible Go JavaScript runtime AST comparison,\n'
        'a reproducible Brotli decoder AST comparison,\n'
        'pinned D2 ELK JavaScript modification history and exact resource/build\n'
        'digests. The native-source directory adds\n'
        'the Quick Look bridge, three native-only module ZIPs, pinned build\n'
        'recipe, nested notices and a bound module-closure manifest. The\n'
        'current linked archive hash is in the outer manifest.\n'
        'The GitHub export tar is preserved separately: its export rules omit\n'
        'js/ and it is not sufficient alone.\n'
        'The distribution snapshot includes the reviewed pre-split browser,\n'
        'the exact split browser and WASM, and build/repack_d2_browser.mjs.\n'
        'The split reproduces the historical loader and WASM predecessor.\n'
        'The controlled ELK overlay replaces its two layout payloads and one loader guard.\n'
        'The rest of the browser bytes, including the Go runtime and decoder, do not change.\n'
        'The distribution WASM and native archive use the default-font name patch.\n'
        'The global notices in native-source/ record the native build revision.\n'
        'Use distribution-snapshot/ for the current global notices and SBOM.\n'
        'Run node build/repack_d2_browser.mjs on the pre-split browser into\n'
        'fresh output files, compare the loader and verify the historical WASM hash.\n'
        'Apply build/apply_d2_font_remedy.py to the extracted D2 source with\n'
        '--evidence evidence/d2-font-name-remedy before rebuilding D2.\n'
        'Apply build/apply_d2_elk_replacement.py with --evidence evidence/d2-elk-replacement\n'
        'after the font patch. That directory records exact ELK Java/GWT assembly and\n'
        'verification. Apply build/apply_d2_geometry_and_subsets.py with --evidence\n'
        'evidence/d2-geometry-and-subsets after these overlays. Corresponding-source\n'
        'review and signed acceptance remain open.\n'
        'Native per-file/runtime rights and final signed-worker correspondence\n'
        'remain open. This is not an approved complete corresponding-source\n'
        'offer. Public upload is not authorized. No MostlyText app binary is included.\n'
        'Rebuild: unpack upstream D2 source and original-review module ZIPs;\n'
        'apply patches/chroma-liberation-mono.patch to Chroma v2.14.0; place it\n'
        'beside the D2 source as chroma-v2.14.0 and use relative go.mod replace\n'
        'github.com/alecthomas/chroma/v2 => ../chroma-v2.14.0.\n'
        'Run build/seed_d2_module_proxy.py\n'
        'on this archive into an empty directory, then compile ./d2js with Go 1.24.6,\n'
        'GOOS=js GOARCH=wasm, CGO_ENABLED=0, GOPROXY=file://<absolute proxy URI>,\n'
        'GOMODCACHE=<empty directory>, GOSUMDB=off, GOENV=off, GOTOOLCHAIN=local,\n'
        'GOWORK=off, -mod=readonly, -trimpath and linker flags\n'
        '-s -w -X oss.terrastruct.com/d2/d2js/d2wasm.jsVersion=0.1.33\n'
        '-X oss.terrastruct.com/d2/lib/version.Version='
        'v0.6.10-0.20250817190149-581c91096b62+dirty. This version string\n'
        'matches the pinned publisher metadata; it is an explicit controlled\n'
        'linker input and does not reproduce the publisher Git checkout.\n'
        'The current executable hashes are in evidence/d2-geometry-and-subsets/runtime-receipt.json.\n'
        'The font-only builds remain pinned in evidence/d2-font-name-remedy/manifest.json.\n'
        'The predecessor and its historical Node Brotli build are recorded in\n'
        'evidence/browser-payload-replacement.json. The publisher optimizer\n'
        'was not reproduced. For the native replay seed the file proxy with\n'
        '--include-native, run go mod download for each module@version in\n'
        'the proxy receipt into a fresh GOMODCACHE, then run the included\n'
        'build/build-d2-native-quicklook.sh using that cache and the pinned\n'
        'D2 source archive in original-review/upstream/. See the font remedy README.\n'
    ).encode()
    for name, body in result.items():
        if name.endswith(('.txt', '.md', '.json', '.py', '.patch')) and not name.startswith('original-review/'):
            if b'/Users/' in body or b'/Volumes/' in body:
                raise ValueError(f'private machine path in source-review text: {name}')
    return result


def package_contents(bodies):
    entries = [{'path': name, 'sha256': sha(data), 'size': len(data)} for name, data in sorted(bodies.items())]
    report = json.loads(bodies['evidence/browser-payload-replacement.json'])
    native_closure = json.loads(bodies['native-source/evidence/native-module-closure.json'])
    remedy = json.loads(bodies['evidence/d2-font-name-remedy/manifest.json'])
    runtime = json.loads(bodies['evidence/d2-geometry-and-subsets/runtime-receipt.json'])
    manifest = json.dumps({'schema': 1, 'status': 'local-review-only; source and rights approval pending',
                           'distribution_resource_sha256': sha(bodies['distribution-snapshot/d2-browser.js']),
                           'distribution_pre_split_browser_sha256': report['output_browser_sha256'],
                           'distribution_wasm_sha256': sha(bodies['distribution-snapshot/d2.wasm']),
                           'font_only_wasm_sha256': remedy['wasm_sha256'],
                           'previous_wasm_sha256': report['replacement_wasm_sha256'],
                           'official_ttf_sha256': '816a2a46416a2d3550b401ff8d0c084ba7e8138782f7057b1e537446012f769a',
                           'native_archive_sha256': runtime['universal_archive_sha256'],
                           'font_only_native_archive_sha256': remedy['native_sha256'],
                           'previous_native_archive_sha256': native_closure['archive_sha256'],
                           'native_supplement_sha256': NATIVE_SUPPLEMENT_SHA,
                           'files': entries}, indent=2).encode() + b'\n'
    return dict(bodies, **{'manifest.json': manifest})


def verify_archive(path, contents):
    with tarfile.open(path, 'r:gz') as archive:
        found = {}
        for member in archive:
            name = PurePosixPath(member.name)
            if (not member.isfile() or member.name.startswith('/') or '..' in name.parts
                    or member.name in found or member.name not in contents
                    or member.size != len(contents[member.name])):
                raise ValueError('unsafe or duplicate source-review archive member')
            found[member.name] = archive.extractfile(member).read()
    if found != contents:
        raise ValueError('source-review archive differs from current selected inputs')


def encode(path, bodies):
    contents = package_contents(bodies)
    with path.open('wb') as raw, gzip.GzipFile(fileobj=raw, mode='wb', mtime=0, filename='') as gz:
        with tarfile.open(fileobj=gz, mode='w', format=tarfile.USTAR_FORMAT) as out:
            for name, data in sorted(contents.items()):
                info = tarfile.TarInfo(name)
                info.size, info.mode, info.mtime, info.uid, info.gid = len(data), 0o644, 0, 0, 0
                out.addfile(info, io.BytesIO(data))
    verify_archive(path, contents)
    return {'archive_sha256': sha(path.read_bytes()), 'archive_bytes': path.stat().st_size,
            'files': len(contents) - 1, 'manifest_sha256': sha(contents['manifest.json'])}


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--root', type=Path, default=Path(__file__).resolve().parents[2])
    parser.add_argument('--inputs', type=Path, required=True)
    parser.add_argument('--base', type=Path, required=True)
    parser.add_argument('--publisher-browser', type=Path, required=True,
                        help='Original publisher browser resource bound by the base archive graph')
    parser.add_argument('--native-supplement', type=Path, required=True,
                        help='Pinned local source supplement for the linked native D2 archive')
    parser.add_argument('--output', type=Path, required=True)
    parser.add_argument('--verify-only', action='store_true',
                        help='compare an existing archive with current selected inputs without rewriting it')
    args = parser.parse_args()
    if args.verify_only:
        if not args.output.is_file():
            raise ValueError('source-review archive is missing')
        bodies = members(args.root, args.inputs, args.base, args.publisher_browser,
                         args.native_supplement)
        contents = package_contents(bodies)
        verify_archive(args.output, contents)
        print(json.dumps({'archive_sha256': sha(args.output.read_bytes()),
                          'archive_bytes': args.output.stat().st_size,
                          'files': len(contents) - 1,
                          'manifest_sha256': sha(contents['manifest.json'])}, indent=2))
        return
    if args.output.exists():
        raise ValueError('refusing to overwrite an existing source package')
    print(json.dumps(encode(args.output, members(args.root, args.inputs, args.base,
                                                 args.publisher_browser, args.native_supplement)), indent=2))


if __name__ == '__main__':
    main()
