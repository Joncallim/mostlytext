import io
import importlib.util
from pathlib import Path
import sys
import tarfile
import tempfile
import unittest
from unittest.mock import patch

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / 'tools'))
import prepare_graphviz_offer as offer

MAPPING_PATH = Path(__file__).resolve().parents[1] / 'evidence/graphviz-link-inputs/map_graphviz_build_rules.py'
MAPPING_SPEC = importlib.util.spec_from_file_location('graphviz_build_rule_mapping_test', MAPPING_PATH)
mapping = importlib.util.module_from_spec(MAPPING_SPEC)
MAPPING_SPEC.loader.exec_module(mapping)
SYSROOT_MAPPING_PATH = Path(__file__).resolve().parents[1] / 'evidence/graphviz-link-inputs/map_emscripten_build_rules.py'
SYSROOT_MAPPING_SPEC = importlib.util.spec_from_file_location('emscripten_build_rule_mapping_test', SYSROOT_MAPPING_PATH)
sysroot_mapping = importlib.util.module_from_spec(SYSROOT_MAPPING_SPEC)
SYSROOT_MAPPING_SPEC.loader.exec_module(sysroot_mapping)


class GraphvizOfferTests(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory()
        self.addCleanup(self.temp.cleanup)
        self.path = Path(self.temp.name) / 'review.tar.gz'
        self.bodies = {'README.txt': offer.LIMITS.encode(), 'upstream/source.tar.gz': b'captured archive'}

    def test_deterministic_review_archive_and_limits(self):
        first, second = offer.encode(self.bodies), offer.encode(dict(reversed(list(self.bodies.items()))))
        self.assertEqual(first, second)
        self.path.write_bytes(first)
        offer.verify_archive(self.path, self.bodies)
        self.assertIn(b'Not approved as the complete', self.bodies['README.txt'])

    def test_changed_or_missing_required_source_rejected(self):
        for contents in [dict(self.bodies, **{'upstream/source.tar.gz': b'wrong source'}), {'README.txt': b'no source'}]:
            self.path.write_bytes(offer.encode(contents))
            with self.assertRaises(ValueError):
                offer.verify_archive(self.path, self.bodies)

    def test_extra_and_traversal_names_rejected(self):
        for name in ['unexpected.txt', '../outside', '/absolute']:
            self.path.write_bytes(offer.encode(dict(self.bodies, **{name: b'extra'})))
            with self.assertRaisesRegex(ValueError, 'member set'):
                offer.verify_archive(self.path, self.bodies)

    def test_duplicate_member_rejected(self):
        with tarfile.open(self.path, 'w:gz') as archive:
            for name, body in list(self.bodies.items()) + [next(iter(self.bodies.items()))]:
                entry = tarfile.TarInfo(name)
                entry.size = len(body)
                archive.addfile(entry, io.BytesIO(body))
        with self.assertRaisesRegex(ValueError, 'duplicated'):
            offer.verify_archive(self.path, self.bodies)

    def test_symlink_substitution_rejected(self):
        with tarfile.open(self.path, 'w:gz') as archive:
            for name, body in self.bodies.items():
                entry = tarfile.TarInfo(name)
                entry.type = tarfile.SYMTYPE
                entry.linkname = '/etc/passwd'
                archive.addfile(entry)
        with self.assertRaisesRegex(ValueError, 'type or contents'):
            offer.verify_archive(self.path, self.bodies)

    def test_same_basename_cannot_silently_replace_a_notice(self):
        bodies = {}
        offer.add_body(bodies, 'notices/LICENSE.txt', b'first complete licence')
        with self.assertRaisesRegex(ValueError, 'destination collision'):
            offer.add_body(bodies, 'notices/LICENSE.txt', b'different complete licence')
        self.assertEqual(bodies['notices/LICENSE.txt'], b'first complete licence')

    def test_stale_link_evidence_stops_preparation_before_file_reads(self):
        with patch.object(offer.verify_libcxx_notices, 'verify', side_effect=ValueError('stale link receipt')):
            with self.assertRaisesRegex(ValueError, 'stale link receipt'):
                offer.reproduction_evidence(Path(self.temp.name) / 'nonexistent')

    def test_review_copy_omits_only_known_private_build_location(self):
        for folder, build in offer.PRIVATE_BUILD_LOCATIONS.items():
            with self.subTest(folder=folder):
                original = (f'Retained at `/Volumes/Fast SSD/CORTANA-Builds/{build}`. '
                            'Digest and source facts stay here.').encode()
                reviewed = offer.review_copy(folder, 'README.md', original)
                self.assertEqual(reviewed, b'Retained at `private build evidence retained by '
                                 b'the project`. Digest and source facts stay here.')
                self.assertNotIn(b'/Volumes/Fast SSD/', reviewed)
                with self.assertRaisesRegex(ValueError, 'location changed'):
                    offer.review_copy(folder, 'README.md', original + original)

    def test_unexpected_private_path_refuses_source_review_package(self):
        for path in (b'/Users/private-user/secret', b'/Volumes/Another Disk/another-build'):
            with self.subTest(path=path):
                with self.assertRaisesRegex(ValueError, 'Private build path remains'):
                    offer.require_no_private_paths({'evidence/new.json': path})

    def test_graphviz_build_rule_mapping_refuses_unpinned_archive(self):
        archive = Path(self.temp.name) / 'graphviz.tar.gz'
        archive.write_bytes(b'not the pinned Graphviz archive')
        with self.assertRaisesRegex(ValueError, 'differs from the pinned input'):
            mapping.map_routes(archive)

    def test_graphviz_build_rule_mapping_refuses_changed_link_map(self):
        here = Path(self.temp.name)
        (here / 'backend.map').write_text('substituted linker map')
        with patch.object(mapping, 'HERE', here), patch.object(mapping, 'read_source', return_value={}):
            with self.assertRaisesRegex(ValueError, 'linker map differs'):
                mapping.map_routes(here / 'unused.tar.gz')

    def test_emscripten_build_rule_mapping_refuses_unpinned_archive(self):
        archive = Path(self.temp.name) / 'emscripten.tar.gz'
        archive.write_bytes(b'not the pinned Emscripten archive')
        with self.assertRaisesRegex(ValueError, 'source archive changed'):
            sysroot_mapping.map_routes(archive)

    def test_emscripten_build_rule_mapping_excludes_same_named_nonselected_source(self):
        ignored = [set(['time', 'signal', 'thread']), set(['pthread_sigmask.c'])]
        direct = {'system/lib/libc/mktime.c', 'system/lib/libc/raise.c',
                  'system/lib/libc/pthread_sigmask.c'}
        for member, selected, excluded in [
            ('mktime.o', 'system/lib/libc/mktime.c', 'system/lib/libc/musl/src/time/mktime.c'),
            ('raise.o', 'system/lib/libc/raise.c', 'system/lib/libc/musl/src/signal/raise.c'),
            ('pthread_sigmask.o', 'system/lib/libc/pthread_sigmask.c',
             'system/lib/libc/musl/src/thread/pthread_sigmask.c'),
        ]:
            with self.subTest(member=member):
                self.assertIsNotNone(sysroot_mapping.route('libc.a', member, {'path': selected}, ignored, direct))
                self.assertIsNone(sysroot_mapping.route('libc.a', member, {'path': excluded}, ignored, direct))


if __name__ == '__main__':
    unittest.main()
