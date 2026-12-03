"""Negative controls for the D2 corresponding-source archive verifier."""

import hashlib
import io
import json
import sys
import tarfile
import tempfile
import unittest
import zipfile
from pathlib import Path

REPO = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(REPO / "compliance" / "tools"))

import verify_d2_offer  # noqa: E402
import prepare_d2_source_offer as prepare  # noqa: E402
from seed_d2_module_proxy import project_module  # noqa: E402
from prepare_current_d2_source import (  # noqa: E402
    ELKJS_UNUSED_WRAPPER,
    go_test_binary_exclusions,
    project_elkjs_source,
    verify_mathjax_webfonts,
)


class D2OfferVerifierTests(unittest.TestCase):

    def test_go_module_projection_keeps_build_source_and_licence(self):
        module = 'example.org/example'
        version = 'v1.0.0'
        root = f'{module}@{version}/'
        members = {'build.go': b'build source', 'tests/fixture': b'optional test', 'LICENSE': b'module terms'}
        buffer = io.BytesIO()
        with zipfile.ZipFile(buffer, 'w') as archive:
            for name, data in members.items():
                archive.writestr(root + name, data)
        original = buffer.getvalue()

        def identity(name):
            return {'bytes': len(members[name]), 'sha256': hashlib.sha256(members[name]).hexdigest()}

        record = {'module': module, 'version': version, 'zip_sha256': hashlib.sha256(original).hexdigest(),
                  'selected': {'build.go': identity('build.go')},
                  'excluded': {'tests/fixture': identity('tests/fixture')}}
        projected = project_module(original, record)
        self.assertEqual(projected, project_module(original, record))
        with zipfile.ZipFile(io.BytesIO(projected)) as archive:
            self.assertEqual(archive.namelist(), [root + 'LICENSE', root + 'build.go'])
            self.assertEqual(archive.read(root + 'build.go'), members['build.go'])
            self.assertEqual(archive.read(root + 'LICENSE'), members['LICENSE'])
        with self.assertRaisesRegex(ValueError, 'ZIP differs'):
            project_module(original + b'!', record)
        with self.assertRaisesRegex(ValueError, 'overlap'):
            project_module(original, {**record, 'excluded': record['selected']})
        with self.assertRaisesRegex(ValueError, 'member differs'):
            project_module(original, {**record, 'excluded': {'tests/fixture': identity('build.go')}})

    def test_unused_go_object_fixtures_exclude_no_renderer_build_input(self):
        evidence = REPO / 'compliance/evidence/d2-script-correspondence'
        selection = (evidence / 'go-stdlib-current.tsv').read_bytes()
        digest = hashlib.sha256(selection).hexdigest()
        selected = {line.partition('\t')[0] for line in selection.decode().splitlines()[1:]}
        libtiff = 'go/src/debug/elf/testdata/libtiffxx.so_'
        fixtures = go_test_binary_exclusions(evidence, digest, selected)

        self.assertEqual(len(fixtures), 58)
        self.assertEqual(fixtures[libtiff]['size'], 9064)
        self.assertIn('go/src/debug/elf/testdata/hello-world-core.gz', fixtures)
        self.assertNotIn('go/src/debug/elf/symbols_test.go', fixtures)
        self.assertFalse(selected & fixtures.keys())
        with self.assertRaisesRegex(ValueError, 'Go test binary exclusion scope'):
            go_test_binary_exclusions(evidence, digest, selected | {libtiff})
        with self.assertRaisesRegex(ValueError, 'Go test binary exclusion scope'):
            go_test_binary_exclusions(evidence, '0' * 64, selected)
        with tempfile.TemporaryDirectory() as tmp:
            receipt = 'go-unused-test-binaries.json'
            data = (evidence / receipt).read_bytes()
            (Path(tmp) / receipt).write_bytes(data.replace(b'libtiffxx.so_', b'libtiffyy.so_'))
            with self.assertRaisesRegex(ValueError, 'Reviewed source input differs'):
                go_test_binary_exclusions(Path(tmp), digest, selected)

    def test_elkjs_projection_excludes_only_the_pinned_unused_gradle_wrapper(self):
        retained = 'elkjs-0.8.2/src/java/Worker.java'
        contents = b'preferred source'
        wrapper_jar = 'elkjs-0.8.2/gradle/wrapper/gradle-wrapper.jar'

        def build(paths):
            output = io.BytesIO()
            with tarfile.open(fileobj=output, mode='w:gz') as archive:
                for name in sorted(paths):
                    member = tarfile.TarInfo(name)
                    member.mode = 0o755
                    member.size = len(contents)
                    archive.addfile(member, io.BytesIO(contents))
            return output.getvalue()

        original = build(ELKJS_UNUSED_WRAPPER | {retained})
        digest = hashlib.sha256(original).hexdigest()
        projected = project_elkjs_source(original, digest)
        self.assertEqual(projected, project_elkjs_source(original, digest))
        with tarfile.open(fileobj=io.BytesIO(projected), mode='r:gz') as archive:
            self.assertEqual(archive.getnames(), [retained])
            self.assertEqual(archive.getmember(retained).mode, 0o755)
            self.assertEqual(archive.extractfile(retained).read(), contents)

        missing = build((ELKJS_UNUSED_WRAPPER - {wrapper_jar}) | {retained})
        with self.assertRaisesRegex(ValueError, 'Reviewed ELKJS source archive differs'):
            project_elkjs_source(missing, digest)
        with self.assertRaisesRegex(ValueError, 'Gradle wrapper paths differ'):
            project_elkjs_source(missing, hashlib.sha256(missing).hexdigest())

    def test_mathjax_webfont_notice_requires_each_exact_archive_copy(self):
        path = 'upstream/javascript/mathjax-test.tgz'
        body = b'font data'
        record = {'archive_layouts': {path: ['ts/fonts/', 'es5/fonts/']},
                  'webfonts': {'sample.woff': {'size': len(body), 'sha256': hashlib.sha256(body).hexdigest()}}}

        def build(published_copy):
            output = io.BytesIO()
            with tarfile.open(fileobj=output, mode='w:gz') as archive:
                copies = [('package/ts/fonts/sample.woff', body)]
                if published_copy is not None:
                    copies.append(('package/es5/fonts/sample.woff', published_copy))
                for name, data in copies:
                    member = tarfile.TarInfo(name)
                    member.size = len(data)
                    archive.addfile(member, io.BytesIO(data))
            return {path: output.getvalue()}

        verify_mathjax_webfonts(build(body), record)
        with self.assertRaisesRegex(ValueError, 'MathJax webfont differs'):
            verify_mathjax_webfonts(build(b'FONT DATA'), record)
        with self.assertRaisesRegex(ValueError, 'MathJax webfont set differs'):
            verify_mathjax_webfonts(build(None), record)

    def test_native_supplement_manifest_and_member_boundaries(self):
        with tempfile.TemporaryDirectory() as temp:
            path = Path(temp) / 'native.tar.gz'
            body = b'pinned module source'
            manifest = json.dumps({
                'schema': 1, 'source_head': prepare.NATIVE_SOURCE_HEAD,
                'files': [{'path': 'modules/goja/source.zip', 'size': len(body),
                           'sha256': hashlib.sha256(body).hexdigest()}],
            }).encode()

            def write(members):
                with tarfile.open(path, 'w:gz') as archive:
                    for name, payload in members:
                        info = tarfile.TarInfo(name)
                        info.size = len(payload)
                        archive.addfile(info, io.BytesIO(payload))
                return hashlib.sha256(path.read_bytes()).hexdigest()

            expected = write([('manifest.json', manifest), ('modules/goja/source.zip', body)])
            self.assertEqual(prepare.read_manifested_supplement(path, expected), {
                'manifest.json': manifest, 'modules/goja/source.zip': body,
            })
            with self.assertRaisesRegex(ValueError, 'size or hash changed'):
                prepare.read_manifested_supplement(path, '0' * 64)

            mismatched = write([('manifest.json', manifest), ('modules/goja/source.zip', b'changed')])
            with self.assertRaisesRegex(ValueError, 'manifest size/hash mismatch'):
                prepare.read_manifested_supplement(path, mismatched)

            duplicate = write([('manifest.json', manifest), ('modules/goja/source.zip', body),
                               ('modules/goja/source.zip', body)])
            with self.assertRaisesRegex(ValueError, 'unsafe or duplicate'):
                prepare.read_manifested_supplement(path, duplicate)

            traversal = write([('manifest.json', manifest), ('../outside', body)])
            with self.assertRaisesRegex(ValueError, 'unsafe or duplicate'):
                prepare.read_manifested_supplement(path, traversal)

    def test_current_snapshot_verification_rejects_stale_or_duplicate_archive(self):
        with tempfile.TemporaryDirectory() as temp:
            path = Path(temp) / 'review.tar.gz'
            name = 'distribution-snapshot/THIRD_PARTY_NOTICES.md'
            current = {name: b'current notice'}
            with tarfile.open(path, 'w:gz') as archive:
                data = b'stale!! notice'
                member = tarfile.TarInfo(name)
                member.size = len(data)
                archive.addfile(member, io.BytesIO(data))
            with self.assertRaisesRegex(ValueError, 'differs from current selected inputs'):
                prepare.verify_archive(path, current)
            with tarfile.open(path, 'w:gz') as archive:
                for _ in range(2):
                    member = tarfile.TarInfo(name)
                    member.size = len(current[name])
                    archive.addfile(member, io.BytesIO(current[name]))
            with self.assertRaisesRegex(ValueError, 'unsafe or duplicate'):
                prepare.verify_archive(path, current)
            with tarfile.open(path, 'w:gz') as archive:
                member = tarfile.TarInfo('unexpected.bin')
                member.size = 1024 * 1024
                archive.addfile(member, io.BytesIO(b'x' * member.size))
            with self.assertRaisesRegex(ValueError, 'unsafe or duplicate'):
                prepare.verify_archive(path, current)

    def verify_members(self, members, reviewed_manifest=None):
        with tempfile.TemporaryDirectory() as temp:
            root = Path(temp)
            archive_path = root / "offer.tar.gz"
            graph_path = root / "graph.json"
            shipped_path = root / "browser.js"
            manifest_path = root / "manifest.json"
            graph_path.write_text("{}")
            shipped_path.write_bytes(b"")
            manifest_path.write_bytes(reviewed_manifest if reviewed_manifest is not None
                                      else next((payload for name, payload in members
                                                 if name == "manifest.json"), b""))
            with tarfile.open(archive_path, "w:gz") as archive:
                for name, payload in members:
                    info = tarfile.TarInfo(name)
                    info.size = len(payload)
                    archive.addfile(info, io.BytesIO(payload))
            verify_d2_offer.verify(archive_path, graph_path, shipped_path, manifest_path)

    def test_duplicate_member_is_rejected_before_manifest_use(self):
        manifest = json.dumps({"files": []}).encode()
        with self.assertRaisesRegex(ValueError, "duplicate archive member"):
            self.verify_members([("manifest.json", manifest), ("manifest.json", manifest)])

    def test_traversal_member_is_rejected_without_extraction(self):
        with self.assertRaisesRegex(ValueError, "non-file or unsafe archive member"):
            self.verify_members([("../outside", b"untrusted")])

    def test_archive_manifest_must_match_reviewed_manifest(self):
        with self.assertRaisesRegex(ValueError, "archive manifest differs"):
            self.verify_members([("manifest.json", b"{}")], reviewed_manifest=b"changed")

    def test_manifest_hash_mismatch_is_rejected(self):
        manifest = json.dumps({"files": [{"path": "payload", "size": 3, "sha256": "0" * 64}]}).encode()
        with self.assertRaisesRegex(ValueError, "manifest size/hash mismatch"):
            self.verify_members([("manifest.json", manifest), ("payload", b"abc")])

    def test_browser_patch_must_apply_to_the_published_file(self):
        published = b"first\nold export\nlast\n"
        shipped = b"first\nnew export\nlast\n"
        patch = (b"--- a/dist/browser/index.js\n+++ b/dist/browser/index.js\n"
                 b"@@ -1,3 +1,3 @@\n first\n-old export\n+new export\n last\n")
        verify_d2_offer.verify_browser_patch(patch, published, shipped)
        with self.assertRaisesRegex(ValueError, "does not match one published location"):
            verify_d2_offer.verify_browser_patch(patch.replace(b" first\n", b" wrong\n"),
                                                 published, shipped)
        with self.assertRaisesRegex(ValueError, "does not reproduce the shipped file"):
            verify_d2_offer.verify_browser_patch(patch.replace(b"+new export", b"+wrong export"),
                                                 published, shipped)


if __name__ == "__main__":
    unittest.main()
