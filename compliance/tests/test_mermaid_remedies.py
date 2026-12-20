"""Negative controls for scoped Mermaid bundle replacement integrity."""

import hashlib
import importlib.util
import json
import re
import shutil
import sys
import tempfile
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT / 'compliance/tools'))

import patch_mermaid_remedies as patch  # noqa: E402


class MermaidRemedyTests(unittest.TestCase):
    def test_production_resource_matches_the_first_party_recipes(self):
        patch.verify(ROOT, (ROOT / patch.RESOURCE).read_bytes())

    def test_unused_cytoscape_paths_and_dependent_mixin_are_absent(self):
        shipped = (ROOT / patch.RESOURCE).read_bytes()
        for name in (b'aStar', b'floydWarshall', b'bellmanFord',
                     b'closenessCentralityNormalized', b'closenessCentralityNormalised'):
            with self.subTest(name=name):
                self.assertIsNone(re.search(rb'(?<![\w$])' + name + rb'(?![\w$])', shipped))
        self.assertIn(b'closenessCentrality:s(', shipped)

    def test_generated_runtime_evidence_requires_exact_replay_and_inventory(self):
        script = ROOT / 'compliance/evidence/mermaid-generated-runtime/verify.py'
        spec = importlib.util.spec_from_file_location('mermaid_generated_runtime_evidence', script)
        evidence = importlib.util.module_from_spec(spec)
        spec.loader.exec_module(evidence)
        notices = ROOT / 'compliance/licenses'
        evidence.verify(ROOT, notices)

        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            recipe = root / patch.EVIDENCE
            recipe.parent.mkdir(parents=True)
            shutil.copytree(ROOT / patch.EVIDENCE, recipe)
            runtime = root / patch.RESOURCE
            runtime.parent.mkdir(parents=True)
            shipped = (ROOT / patch.RESOURCE).read_bytes()
            runtime.write_bytes(shipped)
            inventory = json.loads((ROOT / 'compliance/inventory.json').read_bytes())
            component = next(row for row in inventory['components'] if row['id'] == 'mermaid')
            binding = next(row for row in component['runtime_resources'] if row['path'] == patch.RESOURCE.as_posix())
            binding['sha256'] = '0' * 64
            inventory_path = root / 'compliance/inventory.json'
            inventory_path.write_text(json.dumps(inventory))
            with self.assertRaisesRegex(ValueError, 'differs from its inventory binding'):
                evidence.verify(root, notices)

            changed = b'!' + shipped[1:]
            runtime.write_bytes(changed)
            binding['sha256'] = hashlib.sha256(changed).hexdigest()
            inventory_path.write_text(json.dumps(inventory))
            with self.assertRaisesRegex(ValueError, 'Mermaid unchanged bytes differ'):
                evidence.verify(root, notices)

            previous_recipe = patch.recipe(root, 'natural-spline')
            source = recipe / 'natural-spline.js'
            source.write_bytes(source.read_bytes().rstrip() + b'\n/* unreviewed recipe change */\n')
            current_recipe = patch.recipe(root, 'natural-spline')
            self.assertEqual(shipped.count(previous_recipe), 1)
            changed = shipped.replace(previous_recipe, current_recipe)
            runtime.write_bytes(changed)
            binding['sha256'] = hashlib.sha256(changed).hexdigest()
            inventory_path.write_text(json.dumps(inventory))
            patch.verify(root, changed)
            with self.assertRaisesRegex(ValueError, 'successor hash is not reviewed'):
                evidence.verify(root, notices)

    def test_katex_backport_preserves_every_tex_source_offer_range(self):
        # The published source records use the original npm offsets. Account
        # for the new recipe lengths without editing the historical receipts.
        asset = (ROOT / patch.RESOURCE).read_bytes()
        spans = [(row['start'], row['end'], len(patch.recipe(ROOT, row['recipe'])))
                 for row in patch.read_manifest(ROOT)['splices']]
        for folder, groups, parts, offsets, digest in (
            ('katex-amsmath', 'conservatively_carried_ranges', 'segments', 'range_in_original', 'range_sha256'),
            ('katex-latex-mathtools', 'outer_map_source_ranges', 'exact_byte_spans', 'published_bytes', 'sha256'),
        ):
            with self.subTest(folder=folder):
                scope = json.loads((ROOT / 'compliance/evidence' / folder / 'scope.json').read_bytes())
                pieces = [piece for group in scope[groups].values() for piece in group[parts]]
                self.assertEqual(len(pieces), 10)
                for piece in pieces:
                    start, end = piece[offsets]
                    self.assertTrue(all(b <= start or a >= end for a, b, _ in spans))
                    delta = sum(length - (b - a) for a, b, length in spans if b <= start)
                    self.assertEqual(patch.sha(asset[start + delta:end + delta]), piece[digest])

    def test_katex_distribution_notice_cannot_be_omitted_or_rewritten(self):
        shipped = (ROOT / patch.RESOURCE).read_bytes()
        body = patch.mermaid_body(ROOT, shipped)
        with self.assertRaisesRegex(ValueError, 'notice is missing or changed'):
            patch.verify(ROOT, body)
        altered = shipped.replace(b'mermaid-ams-r7/', b'mermaid-ams-r6/')
        with self.assertRaisesRegex(ValueError, 'notice is missing or changed'):
            patch.verify(ROOT, altered)

    def test_related_source_offer_cannot_omit_a_pinned_original(self):
        import prepare_mermaid_ams_offer as offer

        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            path = root / offer.RELATED / 'package-inputs.json'
            path.parent.mkdir(parents=True)
            plan = json.loads((ROOT / offer.RELATED / path.name).read_text())
            del plan['external']['original/mathtools-1.21/mathtools.source.tar.xz']
            path.write_text(json.dumps(plan))
            with self.assertRaisesRegex(ValueError, 'Reviewed input differs: package-inputs.json'):
                offer.related_contents(root, root, b'', {}, b'')

    def test_stale_katex_font_metrics_links_are_rejected(self):
        import prepare_mermaid_ams_offer as offer

        replay_path = 'font-metrics/source-replay-inputs.json'
        receipt_path = 'font-metrics/distributed-metrics-receipt.json'
        related = {name: (ROOT / offer.RELATED / name).read_bytes() for name in (replay_path, receipt_path)}
        for field in ('actual_mermaid_numeric_readback_sha256', 'exact_generated_js_sha256'):
            with self.subTest(field=field):
                replay = json.loads(related[replay_path])
                replay[field] = '0' * 64
                stale = {**related, replay_path: json.dumps(replay).encode()}
                with self.assertRaisesRegex(ValueError, 'KaTeX metric source and distributed readback do not match'):
                    offer.verify_font_metrics_inputs(None, '', stale)

    def test_digest_pinned_notice_cannot_offer_another_source_revision(self):
        import prepare_mermaid_ams_offer as offer

        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            path = Path('notice.txt')
            location = 'https://mostlytext.app/opensource/1.0.0/mermaid-ams-r7/'
            notice = f'Current source:\n{location}\n'.encode()
            (root / path).write_bytes(notice)
            self.assertEqual(offer.checked_offer_notice(root, path, offer.sha(notice), location), notice)
            stale = notice.replace(b'-r7/', b'-r6/')
            (root / path).write_bytes(stale)
            with self.assertRaisesRegex(ValueError, 'KaTeX source offer URL differs in notice.txt'):
                offer.checked_offer_notice(root, path, offer.sha(stale), location)

    def test_affinity_implementation_is_excluded_and_registry_slot_is_pinned(self):
        shipped = (ROOT / patch.RESOURCE).read_bytes()
        self.assertNotIn(b'affinityPropagation', shipped)
        empty_mixin = b'zht={},'
        self.assertEqual(shipped.count(empty_mixin), 1)
        changed = shipped.replace(empty_mixin, b'zht={ap:undefined},')
        with self.assertRaisesRegex(ValueError, 'replacement differs: affinity_initializer'):
            patch.verify(ROOT, changed)

    def test_webgl_replacement_is_bound_to_the_reviewed_shader_source(self):
        shipped = (ROOT / patch.RESOURCE).read_bytes()
        self.assertNotIn(b'1.570796327', shipped)
        geometric_midpoint = b'sqrt(lower) * sqrt(upper)'
        self.assertEqual(shipped.count(geometric_midpoint), 1)
        changed = shipped.replace(geometric_midpoint, b'lower + (upper - lower) * 0.5')
        with self.assertRaisesRegex(ValueError, 'replacement differs: webgl_shape_distances'):
            patch.verify(ROOT, changed)

    def test_unrelated_byte_and_replacement_byte_are_rejected(self):
        shipped = (ROOT / patch.RESOURCE).read_bytes()
        with self.assertRaisesRegex(ValueError, 'unchanged bytes differ'):
            patch.verify(ROOT, b'!' + shipped[1:])
        position = shipped.index(b'const chordX')
        changed = shipped[:position] + b'v' + shipped[position + 1:]
        with self.assertRaisesRegex(ValueError, 'replacement differs'):
            patch.verify(ROOT, changed)

    def test_cannot_bless_an_unrelated_change_by_rewriting_the_manifest(self):
        shipped = (ROOT / patch.RESOURCE).read_bytes()
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            shutil.copytree(ROOT / patch.EVIDENCE, root / patch.EVIDENCE)
            plan_path = root / patch.EVIDENCE / 'spans.json'
            plan = json.loads(plan_path.read_text())
            changed = b'!' + shipped[1:]
            leading = changed[:plan['splices'][0]['start']]
            plan['splices'][0]['leading_sha256'] = hashlib.sha256(leading).hexdigest()
            plan_path.write_text(json.dumps(plan))
            with self.assertRaisesRegex(ValueError, 'reviewed splice manifest changed'):
                patch.verify(root, changed)

    def test_release_guard_refuses_rebased_inventory_for_changed_resource(self):
        import compliance

        shipped = (ROOT / patch.RESOURCE).read_bytes()
        changed = b'!' + shipped[1:]
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            shutil.copytree(ROOT / patch.EVIDENCE, root / patch.EVIDENCE)
            runtime = root / patch.RESOURCE
            runtime.parent.mkdir(parents=True)
            runtime.write_bytes(changed)
            inventory_path = root / compliance.INVENTORY
            inventory = json.loads((ROOT / compliance.INVENTORY).read_text())
            mermaid = next(row for row in inventory['components'] if row['id'] == 'mermaid')
            digest = hashlib.sha256(changed).hexdigest()
            mermaid['runtime_resources'][0]['sha256'] = digest
            mermaid['files'][0]['sha256'] = digest
            inventory_path.write_text(json.dumps(inventory))
            report = compliance.check(root, release=True)
            self.assertIn(
                'mermaid: scoped replacement verification failed: Mermaid unchanged bytes differ: khroma_color_channels',
                report.errors,
            )
