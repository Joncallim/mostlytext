#!/usr/bin/env python3
"""Apply or verify the exact, local Mermaid remediation splices."""

import argparse
import hashlib
import json
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
EVIDENCE = Path('compliance/evidence/mermaid-remedies')
RESOURCE = Path('MacDown2/Packages/MacDownKit/Sources/DiagramRendering/Resources/mermaid.min.js')
BASE_SHA = '581ed7d74bd9048d0e3a91363927d72ef22942d7722546b27f7cc29e35390eb8'
PLAN_SHA = 'bd26b0ab8e8b1488e5979e14f404e6bde4c3d4830fee2e3d9d0f126f1f26dfd0'
DISTRIBUTION_NOTICE_SHA = '7a727a4017b3dbbfde4305807ac87463169148292acd061bbd58277c71334cbd'
EXPECTED = {
    'khroma_color_channels': 'khroma-channel',
    'katex_settings': 'katex-settings',
    'katex_namespace': 'katex-namespace',
    'natural_spline': 'natural-spline',
    'entity_decode': 'entity-decode',
    'mermaid_rectangle': 'mermaid-rectangle',
    'rough_flatness': 'flatness',
    'yaml_exception': 'yaml-error',
    'yaml_omap_keys': 'yaml-omap',
    'yaml_merge_keys': 'yaml-merge-keys',
    'dagre_feedback_queue': 'dagre-feedback-queue',
    'dagre_rectangle': 'dagre-rectangle',
    'rounded_wrappers': 'round',
    'cytoscape_path_declarations': 'remove',
    'affinity_declarations': 'remove',
    'rounded_scratch': 'remove',
    'hsl_channel_helper': 'hsl',
    'hsl_channel_use': 'hsl-use',
    'cytoscape_path_implementations': 'remove',
    'cytoscape_normalized_closeness': 'remove',
    'cytoscape_normalized_closeness_aliases': 'remove',
    'affinity_initializer': 'empty-affinity-mixin',
    'cytoscape_path_registration': 'remove',
    'rounded_initializer': 'remove',
    'webgl_shape_distances': 'cytoscape-webgl-shapes',
    'seed_1': 'seed',
    'gantt_unique_sections': 'gantt',
    'seed_2': 'seed',
    'venn_label_wrap': 'venn-wrap',
}


def sha(data):
    return hashlib.sha256(data).hexdigest()


def distribution_notice(root):
    notice = (root / EVIDENCE / 'katex-notice.js').read_bytes()
    if sha(notice) != DISTRIBUTION_NOTICE_SHA:
        raise ValueError('Mermaid KaTeX distribution notice changed')
    return notice


def mermaid_body(root, shipped):
    notice = distribution_notice(root)
    if not shipped.endswith(notice):
        raise ValueError('Mermaid KaTeX distribution notice is missing or changed')
    return shipped[:-len(notice)]


def recipe(root, name):
    if name == 'remove':
        return b''
    if name == 'empty-affinity-mixin':
        return b'zht={},'
    if name == 'hsl-use':
        return b'r=[...hslRgbChannels(n,i,a),o]'
    if name in ('mermaid-rectangle', 'dagre-rectangle'):
        body = (root / EVIDENCE / 'rectangle.js').read_bytes().strip()
        signature = b'function intersectRectangle(rect, point, allowCenter)'
        mermaid_guard = body.index(b'  if (allowCenter ')
        dagre_guard = body.index(b'  if (!allowCenter ')
        geometry = body.index(b'  const xTime ')
        if name == 'mermaid-rectangle':
            body = body[:dagre_guard] + body[geometry:]
            return body.replace(signature, b'function(rect, point)').replace(b'if (allowCenter && ', b'if (')
        body = body[:mermaid_guard] + body[dagre_guard:]
        return body.replace(signature, b'function S9(rect, point)').replace(b'if (!allowCenter && ', b'if (')
    if name == 'cytoscape-webgl-shapes':
        source = (root / EVIDENCE / 'cytoscape-webgl-shapes.glsl').read_text().strip()
        shapes = source.removeprefix('float ').split('\n\nfloat ')
        assignments = (
            binding + '=' + json.dumps('float ' + shape + '\n')
            for binding, shape in zip(('kmt', 'Emt', 'Amt', 'Rmt'), shapes, strict=True)
        )
        return (','.join(assignments) + ',').encode()
    body = (root / EVIDENCE / (name + '.js')).read_bytes().strip()
    if name in ('khroma-channel', 'dagre-feedback-queue'):
        return body
    # KaTeX 0adf7e77 own-property checks, adapted to the 0.16.47 bundle.
    if name == 'katex-settings':
        return body.replace(b'getDefaultValue(', b'Uze(').replace(
            b'getImplicitDefault(', b'Hze(').replace(b'applySetting(', b'Yze(')
    if name == 'katex-namespace':
        return body.removeprefix(b'class Namespace {').removesuffix(b'}').replace(
            b'new ParseError(', b'new Nt(')
    if name == 'natural-spline':
        return body.replace(b'function naturalControlPoints(', b'function kie(')
    if name == 'venn-wrap':
        return body.replace(b'function wrapVennLabels(', b'function dX(')
    if name == 'entity-decode':
        return body.replace(b'function decodeEntities(', b'function(').replace(
            b'entityTextDecoder', b'r4')
    if name == 'hsl':
        return b';' + body + b'\n'
    if name == 'yaml-error':
        return body.replace(b'class YAMLException ', b'class t ').replace(
            b'formatError(', b'e(') + b'\ns(t,"YAMLException2");return '
    if name == 'yaml-omap':
        # Verbatim js-yaml 4.3.3 lib/type/omap.js resolver, bound to the
        # bundle's module-local hasOwnProperty and toString helpers.
        return body.replace(b'function resolveYamlOmap (', b'function n(').replace(
            b'_hasOwnProperty.call(', b't.call(').replace(b'_toString.call(', b'r.call(') + (
            b'\ns(n,"resolveYamlOmap");')
    if name == 'yaml-merge-keys':
        # Verbatim js-yaml 4.3.3 lib/loader.js merge budget, key normalisation
        # and mapping-pair storage, bound to the bundle's module-local helpers.
        for old, new in ((b'function mergeMappings (', b'function ne('), (b'mergeMappings(state', b'ne(state'),
                         (b'function storeMappingPair (', b'function Z('), (b'throwError(', b'L('),
                         (b'common.isObject(', b'e.isObject('), (b'_hasOwnProperty.call(', b'i.call('),
                         (b'setProperty(', b'N('), (b'_class(', b'x(')):
            body = body.replace(old, new)
        return body + b'\ns(ne,"mergeMappings");s(Z,"storeMappingPair");'
    if name == 'seed':
        return b'n.nextDouble=' + body.replace(b'function nextDouble(', b'function(').replace(b'seedState.', b'n.')
    if name == 'gantt':
        return body.replace(b'function uniqueGanttSections(', b'function M(') + b'\n'
    if name == 'flatness':
        return body.replace(b'function cubicChordError(', b'function(')
    return body.replace(b'function drawPreparedCorner(', b'function gTe(').replace(
        b'function prepareCorner(', b'function qF(') + b'\n'


def read_manifest(root):
    encoded = (root / EVIDENCE / 'spans.json').read_bytes()
    if sha(encoded) != PLAN_SHA:
        raise ValueError('Mermaid reviewed splice manifest changed')
    manifest = json.loads(encoded)
    if manifest['schema'] != 1 or manifest['base_sha256'] != BASE_SHA:
        raise ValueError('Mermaid patch baseline changed')
    rows = manifest['splices']
    if [(row['id'], row['recipe']) for row in rows] != list(EXPECTED.items()):
        raise ValueError('Mermaid patch scope or order changed')
    previous = 0
    for row in rows:
        if not previous < row['start'] < row['end'] < manifest['base_size']:
            raise ValueError('Invalid Mermaid splice geometry')
        previous = row['end']
    return manifest


def apply(root, upstream):
    manifest = read_manifest(root)
    if len(upstream) != manifest['base_size'] or sha(upstream) != BASE_SHA:
        raise ValueError('Mermaid input is not the pinned npm bundle')
    result = []
    end = 0
    for row in manifest['splices']:
        start = row['start']
        leading = upstream[end:start]
        end = row['end']
        if sha(leading) != row['leading_sha256'] or sha(upstream[start:end]) != row['original_sha256']:
            raise ValueError('Mermaid splice differs from pinned input: ' + row['id'])
        result.extend((leading, recipe(root, row['recipe'])))
    tail = upstream[end:]
    if sha(tail) != manifest['tail_sha256']:
        raise ValueError('Mermaid upstream tail differs')
    return b''.join((*result, tail, distribution_notice(root)))


def verify(root, shipped):
    """Verify the replacement bytes and preserve all unmodified upstream ranges."""
    shipped = mermaid_body(root, shipped)
    manifest = read_manifest(root)
    original_end = current_end = 0
    for row in manifest['splices']:
        current_start = current_end + row['start'] - original_end
        if sha(shipped[current_end:current_start]) != row['leading_sha256']:
            raise ValueError('Mermaid unchanged bytes differ: ' + row['id'])
        replacement = recipe(root, row['recipe'])
        current_end = current_start + len(replacement)
        if shipped[current_start:current_end] != replacement:
            raise ValueError('Mermaid replacement differs: ' + row['id'])
        original_end = row['end']
    if sha(shipped[current_end:]) != manifest['tail_sha256']:
        raise ValueError('Mermaid unchanged tail differs')


def verify_link(root, shipped, historical_sha):
    """Accept the original for historical fixture replays, or prove its exact splices."""
    if historical_sha != BASE_SHA:
        raise ValueError('Mermaid historical pin differs')
    if sha(shipped) != historical_sha:
        verify(root, shipped)


def historical_bundle(root, shipped, upstream):
    if sha(upstream) != BASE_SHA:
        raise ValueError('Mermaid historical bundle differs')
    if shipped != upstream and shipped != apply(root, upstream):
        raise ValueError('Mermaid distribution differs from the scoped source replay')
    return upstream


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--upstream', type=Path, help='exact npm bundle to replay')
    parser.add_argument('--output', type=Path, help='new output path for replay')
    args = parser.parse_args()
    if args.output:
        if not args.upstream:
            parser.error('--output requires --upstream')
        expected = apply(ROOT, args.upstream.read_bytes())
        verify(ROOT, expected)
        with args.output.open('xb') as stream:
            stream.write(expected)
    else:
        shipped = (ROOT / RESOURCE).read_bytes()
        verify(ROOT, shipped)
        if args.upstream and shipped != apply(ROOT, args.upstream.read_bytes()):
            raise ValueError('Mermaid checked-in output is not the replay result')
        print('Mermaid exact remediation splices verified')


if __name__ == '__main__':
    main()
