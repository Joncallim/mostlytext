import gzip
import io
import importlib.util
import json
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
UNIQUE_MAPPING_PATH = Path(__file__).resolve().parents[1] / 'evidence/graphviz-link-inputs/map_unique_build_rules.py'
UNIQUE_MAPPING_SPEC = importlib.util.spec_from_file_location('graphviz_unique_build_rule_test', UNIQUE_MAPPING_PATH)
unique_mapping = importlib.util.module_from_spec(UNIQUE_MAPPING_SPEC)
UNIQUE_MAPPING_SPEC.loader.exec_module(unique_mapping)
SELECTION_PATH = Path(__file__).resolve().parents[1] / 'evidence/graphviz-link-inputs/select_source_review.py'
SELECTION_SPEC = importlib.util.spec_from_file_location('graphviz_selected_source_test', SELECTION_PATH)
selection = importlib.util.module_from_spec(SELECTION_SPEC)
SELECTION_SPEC.loader.exec_module(selection)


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

    def test_current_emscripten_projection_preserves_required_source_and_rejects_changes(self):
        retained = {'emscripten/system/lib/runtime.c': b'runtime source',
                    'emscripten/test/freetype/LiberationSansBoldLICENSE.txt': b'fixture licence'}
        omitted = {offer.EMSCRIPTEN_DOCUMENTATION_FONTS + f'font-{index}.woff': bytes([index])
                   for index in range(17)}
        reference = offer.encode({**retained, **omitted})
        expected_tar = offer.sha(gzip.decompress(offer.encode(retained)))
        with patch.object(offer, 'EMSCRIPTEN_PROJECTION_TAR_SHA256', expected_tar):
            projected, record = offer.project_emscripten_reference(reference)
            self.path.write_bytes(projected)
            offer.verify_archive(self.path, retained)
            self.assertEqual({row['path']: row['sha256'] for row in record['omitted_files']},
                             {name: offer.sha(body) for name, body in omitted.items()})
            retained['emscripten/system/lib/runtime.c'] = b'changed runtime source'
            with self.assertRaisesRegex(ValueError, 'projection differs'):
                offer.project_emscripten_reference(offer.encode({**retained, **omitted}))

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

    def test_single_basename_graphviz_route_requires_source_list(self):
        files = {'lib/cdt/Makefile.am': b'libcdt_C_la_SOURCES = dtclose.c dtdisc.c\n# unrelated.c\n'}
        rows = unique_mapping.graphviz_rule('lib/cdt/dtdisc.c', 'libcdt.a', files)
        self.assertEqual(rows[0]['path'], 'lib/cdt/Makefile.am')
        with self.assertRaisesRegex(ValueError, 'absent from Automake SOURCES'):
            unique_mapping.graphviz_rule('lib/cdt/unrelated.c', 'libcdt.a', files)

    def test_single_basename_aggregate_requires_parent_library_link(self):
        files = {'lib/pack/Makefile.am': b'libpack_C_la_SOURCES = foo.c\n',
                 'lib/gvc/Makefile.am': b'libgvc_C_la_LIBADD = libcommon_C.la\n'}
        with self.assertRaisesRegex(ValueError, 'lacks source-library link'):
            unique_mapping.graphviz_rule('lib/pack/foo.c', 'libgvc.a', files)
        files['lib/cdt/Makefile.am'] = b'libcdt_C_la_SOURCES = dtclose.c # unrelated.c\n'
        with self.assertRaisesRegex(ValueError, 'absent from Automake SOURCES'):
            unique_mapping.graphviz_rule('lib/cdt/unrelated.c', 'libcdt.a', files)

    def test_vpsc_source_library_follows_configured_plugin_link(self):
        path = 'lib/vpsc/constraint.cpp'
        plugin = 'plugin/neato_layout/Makefile.am'
        files = {
            'lib/vpsc/Makefile.am': b'libvpsc_C_la_SOURCES = constraint.cpp\n',
            plugin: b'libgvplugin_neato_layout_la_LIBADD = $(IPSEPCOLA_LIBS)\n',
            'configure.ac': (
                b"IPSEPCOLA_LIBS='$(top_builddir)/lib/vpsc/libvpsc_C.la'\n"
                b'AC_SUBST([IPSEPCOLA_LIBS])\n'
            ),
        }
        rows = unique_mapping.graphviz_rule(path, 'libgvplugin_neato_layout.a', files)
        self.assertEqual([row['path'] for row in rows], ['lib/vpsc/Makefile.am', plugin, 'configure.ac'])
        self.assertEqual(rows[1]['linked_source_library'], 'lib/vpsc/libvpsc_C.la')

        for changed_path, body in (
            (plugin, b'# libgvplugin_neato_layout_la_LIBADD = $(top_builddir)/lib/vpsc/libvpsc_C.la\n'),
            (plugin, b'libgvplugin_neato_layout_la_LIBADD = libother.la # $(IPSEPCOLA_LIBS)\n'),
            ('configure.ac', b"IPSEPCOLA_LIBS='$(top_builddir)/lib/other/libother_C.la'\n"
                             b'AC_SUBST([IPSEPCOLA_LIBS])\n'),
            ('configure.ac', b"IPSEPCOLA_LIBS='$(top_builddir)/lib/vpsc/libvpsc_C.la'\n"),
        ):
            with self.subTest(path=changed_path, body=body), self.assertRaisesRegex(ValueError, 'lacks source-library link'):
                unique_mapping.graphviz_rule(path, 'libgvplugin_neato_layout.a', {**files, changed_path: body})

    def test_single_basename_mapping_covers_every_remaining_linker_pair(self):
        mapping = json.loads((unique_mapping.HERE / 'unique-build-rule-mapping.json').read_text())
        self.assertEqual(len(mapping['mapped']), 382)
        self.assertEqual(len({(row['archive'], row['member']) for row in mapping['mapped']}), 382)
        counts = {'graphviz': 0, 'expat': 0, 'emscripten': 0}
        for row in mapping['mapped']:
            if row['archive'] == 'libexpat.a':
                counts['expat'] += 1
            elif 'image_layer' in row:
                counts['emscripten'] += 1
            else:
                counts['graphviz'] += 1
        self.assertEqual(counts, {'graphviz': 185, 'expat': 4, 'emscripten': 193})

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

    def test_selected_source_review_covers_every_linker_pair_and_direct_build_input(self):
        recorded = json.loads((selection.HERE / 'selected-source-review.json').read_text())
        with patch.object(selection, 'direct_inputs', return_value=recorded['direct_build_inputs']):
            self.assertEqual(selection.select(Path(self.temp.name) / 'unused'), recorded)
        self.assertEqual(len(recorded['selected_archive_members']), 489)
        self.assertEqual({row['path'] for row in recorded['direct_build_inputs']},
                         {'packages/viz/backend/viz.c', 'packages/viz/backend/pre.js',
                          'packages/viz/backend/Dockerfile'})

    def test_selected_source_review_refuses_missing_route_or_changed_source_header(self):
        recorded = json.loads((selection.HERE / 'selected-source-review.json').read_text())
        original_read = selection.read
        for changed_file, field, error in [
            ('source-candidates.json', 'members', 'Linker candidate census changed'),
            ('file-license-signals.json', 'files', 'Selected source header/digest not bound'),
        ]:
            def changed(name):
                data = original_read(name)
                if name == changed_file:
                    data[field] = data[field][1:]
                return data
            with self.subTest(changed_file=changed_file), \
                    patch.object(selection, 'read', side_effect=changed), \
                    patch.object(selection, 'direct_inputs', return_value=recorded['direct_build_inputs']):
                with self.assertRaisesRegex(ValueError, error):
                    selection.select(Path(self.temp.name) / 'unused')


if __name__ == '__main__':
    unittest.main()
