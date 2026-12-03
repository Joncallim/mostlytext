#!/usr/bin/env python3
"""Assemble or verify an unpublished Graphviz corresponding-source review package.

This package deliberately retains a review-only status. In particular compiler
runtime completeness, independent provenance review, approval and publication
are not established by packaging the already checked inputs.
"""
import argparse
import gzip
import hashlib
import importlib.util
import io
import json
from pathlib import Path
import tarfile
from tempfile import TemporaryDirectory

import verify_libcxx_notices
import verify_graphviz_label_renderer as label_renderer
import verify_viz_renderer

ROOT = Path(__file__).resolve().parents[2]
LIMITS = ('Local source-review package only. Not approved as the complete corresponding-source offer.\n'
          'Includes exact publisher Graphviz/Viz/Expat source archives and npm output, source-build\n'
          'records, current notices and reproduction instructions. Private build-machine paths\n'
          'in copied reproduction READMEs are replaced in this review package; the original\n'
          'historical evidence remains in the repository. No application binary, signing\n'
          'credential or private file is included. The npm package contains the already-public\n'
          'JavaScript/WebAssembly renderer, not a MostlyText application.\n'
          'Remaining: independent source/build and embedded/runtime attribution review, exact\n'
          'compiler/sysroot/build-tool inputs where required, explicit source-only publication\n'
          'authorization, stable hosting and anonymous retrieval. Do not mark source_offer verified.\n'
          'Emscripten root notices and the scoped CPL/VPSC, Expat, Emscripten,\n'
          'Arm, qsort, Sun math, LLVM libc and mimalloc candidate texts do not\n'
          'complete all per-file notice coverage or CPL/EPL interpretation.\n'
          'Included image/reproduction/link receipts are review evidence, not a self-contained\n'
          'compiler environment or approval of final retained-code/source/rights completeness.\n'
          'The pinned Emscripten source archive is a candidate source reference,\n'
          'not proof that every compiler-image file came from that exact revision.\n'
          'The source-only publication authorization in compliance/ARCHIVE_PLAN.md still applies.\n')

REPRODUCTION_FILES = {
    'viz-compiler-image': ('README.md', 'manifest.json', 'index.json', 'amd64-manifest.json',
                           'amd64-config.json', 'layer-verification.json', 'selected-files.json'),
    'graphviz-backend-reproduction': ('README.md', 'result.json', 'upstream-Dockerfile', 'UPSTREAM-LICENSE.txt'),
    'viz-renderer-reproduction': ('README.md', 'result.json', 'node-reference.json', 'npm-publisher.json',
                                 'package-lock.json', 'dependencies.json', 'SHASUMS256.txt'),
    'graphviz-link-inputs': ('README.md', 'result.json', 'backend.map', 'why-extract.tsv',
                             'audit_union.py', 'union-review.json', 'source_candidates.py',
                             'source-candidates.json', 'map_graphviz_build_rules.py',
                             'build-rule-mapping.json', 'map_emscripten_build_rules.py',
                             'emscripten-build-rule-mapping.json', 'map_unique_build_rules.py',
                             'unique-build-rule-mapping.json', 'compare_image_source.py',
                             'image-source-comparison.json', 'prepare_candidate_notices.py',
                             'candidate-notices.json', 'audit_source_license_signals.py',
                             'file-license-signals.json', 'prepare_additional_notices.py',
                             'additional-notices.json', 'select_source_review.py',
                             'selected-source-review.json', 'js-import-source-map.json', 'verify-js-imports.py',
                             'js-startup-source-map.json', 'verify-js-startup.py', 'vpsc-grant-scope.md',
                             'verify-generated-parsers.py', 'generated-parsers.json',
                             'generated-parsers-review.md', 'flex-copying.txt',
                             'spacing-review.md', 'spacing-tables.json', 'spacing-font-references.json',
                             'spacing-system-font-reference.json', 'verify-system-font-widths.py',
                             'measure-font-widths.swift', 'verify-spacing-tables.py',
                             'taper-review.md', 'rtree-hilbert-review.md', 'backend-js-review.md', 'backend-js-origin-map.json', 'backend-js-route-data.json',
                             'backend-js-statement-index.json', 'verify-backend-js-origin.cjs',
                             'js-backend-template-source-image-matches.json', 'js-path-lineage.json',
                             'verify-node-path-lineage.cjs', 'node-v0.10.0-PATH-HEADER.txt', 'refstr-murmurhash.json', 'active-renderer-link-delta.json',
                             'compiler-header-sources.json', 'compiler-header-sources.tsv'),
    'libcxx-image-notices': ('README.md', 'manifest.json'),
}

# These five historical READMEs name private locations of retained raw build
# artifacts. Their source/build facts remain verbatim; only the machine-local
# location is omitted from the package intended for eventual public review.
PRIVATE_BUILD_LOCATIONS = {
    'viz-compiler-image': 'viz-compiler-image-20261104',
    'graphviz-backend-reproduction': 'graphviz-backend-rebuild-20261104',
    'viz-renderer-reproduction': 'viz-renderer-rebuild-20261104',
    'graphviz-link-inputs': 'graphviz-link-inputs-20261104',
    'libcxx-image-notices': 'libcxx-image-notices-20261104',
}
PRIVATE_PATH_MARKERS = (b'/Users/', b'/Volumes/')


def sha(body):
    return hashlib.sha256(body).hexdigest()


def add_body(bodies, name, body):
    if name in bodies:
        raise ValueError('Source-review destination collision: ' + name)
    bodies[name] = body


def review_copy(folder, name, body):
    if name != 'README.md' or folder not in PRIVATE_BUILD_LOCATIONS:
        return body
    private_path = (f'`/Volumes/Fast SSD/CORTANA-Builds/'
                    f'{PRIVATE_BUILD_LOCATIONS[folder]}`').encode()
    if body.count(private_path) != 1:
        raise ValueError('Expected private build location changed: ' + folder)
    return body.replace(private_path, b'`private build evidence retained by the project`')


def require_no_private_paths(bodies):
    for name, body in bodies.items():
        if name.startswith('upstream/'):
            continue  # Publisher source archives are kept byte-identical.
        if any(marker in body for marker in PRIVATE_PATH_MARKERS):
            raise ValueError('Private build path remains in review package: ' + name)


def reproduction_evidence(root):
    # These existing validators bind the complete dependency chains and shipped
    # renderer. Copy only the explicit review allowlist after they succeed.
    verify_libcxx_notices.verify(root)
    verify_viz_renderer.verify(root)
    return {'evidence/reproduction/compliance/evidence/' + folder + '/' + name:
            review_copy(folder, name, (root / 'compliance/evidence' / folder / name).read_bytes())
            for folder, names in REPRODUCTION_FILES.items() for name in names}


def payload(root, inputs, emscripten_source=None, image_inputs=None):
    path = root / 'compliance/evidence/viz-js-3.30.0/audit-source-inputs.py'
    spec = importlib.util.spec_from_file_location('graphviz_source_inputs', path)
    audit = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(audit)
    report = audit.audit(inputs, root)
    expected = json.loads((root / 'compliance/evidence/viz-js-3.30.0/source-audit.json').read_text())
    if report != expected:
        raise ValueError('Graphviz source audit differs from committed report')
    mapping_path = root / 'compliance/evidence/graphviz-link-inputs/map_graphviz_build_rules.py'
    mapping_spec = importlib.util.spec_from_file_location('graphviz_build_rule_mapping', mapping_path)
    mapping_module = importlib.util.module_from_spec(mapping_spec)
    mapping_spec.loader.exec_module(mapping_module)
    mapped = mapping_module.map_routes(inputs / 'graphviz-16.0.0.tar.gz')
    recorded_mapping = json.loads((root / 'compliance/evidence/graphviz-link-inputs/build-rule-mapping.json').read_text())
    if mapped != recorded_mapping:
        raise ValueError('Graphviz build-rule source mapping differs from the pinned archive')
    if emscripten_source is None:
        raise ValueError('Pinned Emscripten source is required for build-rule mapping')
    sysroot_mapping_path = root / 'compliance/evidence/graphviz-link-inputs/map_emscripten_build_rules.py'
    sysroot_spec = importlib.util.spec_from_file_location('emscripten_build_rule_mapping', sysroot_mapping_path)
    sysroot_module = importlib.util.module_from_spec(sysroot_spec)
    sysroot_spec.loader.exec_module(sysroot_module)
    mapped_sysroot = sysroot_module.map_routes(emscripten_source)
    recorded_sysroot = json.loads((root / 'compliance/evidence/graphviz-link-inputs/emscripten-build-rule-mapping.json').read_text())
    if mapped_sysroot != recorded_sysroot:
        raise ValueError('Emscripten build-rule source mapping differs from pinned source')
    signal_path = root / 'compliance/evidence/graphviz-link-inputs/audit_source_license_signals.py'
    signal_spec = importlib.util.spec_from_file_location('graphviz_source_license_signals', signal_path)
    signal_audit = importlib.util.module_from_spec(signal_spec)
    signal_spec.loader.exec_module(signal_audit)
    fresh_signals = signal_audit.audit(inputs, emscripten_source)
    recorded_signals = json.loads((root / 'compliance/evidence/graphviz-link-inputs/file-license-signals.json').read_text())
    if fresh_signals != recorded_signals:
        raise ValueError('Graphviz candidate source licence signals differ from committed index')
    candidates_path = root / 'compliance/evidence/graphviz-link-inputs/source_candidates.py'
    candidates_spec = importlib.util.spec_from_file_location('graphviz_source_candidates', candidates_path)
    candidates_module = importlib.util.module_from_spec(candidates_spec)
    candidates_spec.loader.exec_module(candidates_module)
    # Re-derive all basename leads from the pinned archives and link union,
    # then corroborate the 382 single-source leads against their build rules.
    candidate_inputs = {'graphviz-16.0.0.tar.gz': inputs / 'graphviz-16.0.0.tar.gz',
                        'expat-2.8.4.tar.gz': inputs / 'expat-2.8.4.tar.gz',
                        'emscripten-263db4cf.tar.gz': emscripten_source}
    with TemporaryDirectory() as candidate_dir:
        for name, source in candidate_inputs.items():
            (Path(candidate_dir) / name).symlink_to(source.resolve())
        fresh_candidates = candidates_module.generate(Path(candidate_dir))
        unique_path = root / 'compliance/evidence/graphviz-link-inputs/map_unique_build_rules.py'
        unique_spec = importlib.util.spec_from_file_location('graphviz_unique_build_rules', unique_path)
        unique_module = importlib.util.module_from_spec(unique_spec)
        unique_spec.loader.exec_module(unique_module)
        unique_mapping = unique_module.map_routes(Path(candidate_dir))
    recorded_candidates = json.loads((root / 'compliance/evidence/graphviz-link-inputs/source-candidates.json').read_text())
    if fresh_candidates != recorded_candidates:
        raise ValueError('Graphviz basename source candidates differ from pinned archives')
    recorded_unique = json.loads((root / 'compliance/evidence/graphviz-link-inputs/unique-build-rule-mapping.json').read_text())
    if unique_mapping != recorded_unique:
        raise ValueError('Graphviz single-basename build-rule mapping differs from pinned inputs')
    selection_path = root / 'compliance/evidence/graphviz-link-inputs/select_source_review.py'
    selection_spec = importlib.util.spec_from_file_location('graphviz_selected_source_review', selection_path)
    selection_module = importlib.util.module_from_spec(selection_spec)
    selection_spec.loader.exec_module(selection_module)
    selected_review = selection_module.select(inputs / 'viz-source-99da545.tar.gz')
    recorded_review = json.loads((root / 'compliance/evidence/graphviz-link-inputs/selected-source-review.json').read_text())
    if selected_review != recorded_review:
        raise ValueError('Graphviz selected-source review differs from pinned inputs')
    if emscripten_source is None:
        raise ValueError('Pinned Emscripten source is required for scoped notices')
    additional_path = root / 'compliance/evidence/graphviz-link-inputs/prepare_additional_notices.py'
    additional_spec = importlib.util.spec_from_file_location('graphviz_additional_notices', additional_path)
    additional = importlib.util.module_from_spec(additional_spec)
    additional_spec.loader.exec_module(additional)
    fresh_notices, fresh_report = additional.prepare(inputs, emscripten_source)
    recorded_report = json.loads((root / 'compliance/evidence/graphviz-link-inputs/additional-notices.json').read_text())
    if fresh_report != recorded_report:
        raise ValueError('Graphviz scoped file notices differ from pinned source')
    for name, body in fresh_notices.items():
        if (root / 'compliance/licenses' / name).read_bytes() != body:
            raise ValueError('Graphviz scoped file notice differs from pinned source: ' + name)
    link_evidence = root / 'compliance/evidence/graphviz-link-inputs'
    parser_spec = importlib.util.spec_from_file_location(
        'graphviz_generated_parsers', link_evidence / 'verify-generated-parsers.py')
    parser_verifier = importlib.util.module_from_spec(parser_spec)
    parser_spec.loader.exec_module(parser_verifier)
    generated = parser_verifier.verify(
        root, inputs / 'graphviz-16.0.0.tar.gz', link_evidence / 'flex-copying.txt')
    if generated != json.loads((link_evidence / 'generated-parsers.json').read_text()):
        raise ValueError('Graphviz emitted parser tables differ from committed evidence')
    bodies = {'README.txt': LIMITS.encode()}
    bodies.update(reproduction_evidence(root))
    if emscripten_source is None or image_inputs is None:
        raise ValueError('Pinned Emscripten source and raw compiler image are required')
    image_comparator_path = root / 'compliance/evidence/graphviz-link-inputs/compare_image_source.py'
    image_spec = importlib.util.spec_from_file_location('graphviz_image_source_comparison', image_comparator_path)
    image_comparator = importlib.util.module_from_spec(image_spec)
    image_spec.loader.exec_module(image_comparator)
    fresh_comparison = image_comparator.compare(root, image_inputs, emscripten_source)
    committed_comparison = json.loads((root / 'compliance/evidence/graphviz-link-inputs/image-source-comparison.json').read_text())
    import_path = root / 'compliance/evidence/graphviz-link-inputs/verify-js-imports.py'
    import_spec = importlib.util.spec_from_file_location('graphviz_js_imports', import_path)
    import_verifier = importlib.util.module_from_spec(import_spec)
    import_spec.loader.exec_module(import_verifier)
    import_verifier.verify(root, inputs, emscripten_source, image_inputs)
    startup_path = root / 'compliance/evidence/graphviz-link-inputs/verify-js-startup.py'
    startup_spec = importlib.util.spec_from_file_location('graphviz_js_startup', startup_path)
    startup_verifier = importlib.util.module_from_spec(startup_spec)
    startup_spec.loader.exec_module(startup_verifier)
    startup_verifier.verify(root, inputs, emscripten_source, image_inputs)
    if fresh_comparison != committed_comparison:
        raise ValueError('Compiler-image source comparison differs from committed evidence')
    image_comparator.verify_headers(root, image_inputs, emscripten_source)
    for name in audit.ARCHIVES:
        bodies['upstream/' + name] = (inputs / name).read_bytes()
    if emscripten_source is not None:
        body = emscripten_source.read_bytes()
        if sha(body) != 'd34ff1cb0ab99f74c0aefd4641f7a514754f2f6218d540d135ef1cf8467b08ba':
            raise ValueError('Emscripten source reference changed')
        bodies['upstream/emscripten-263db4cf-source-reference.tar.gz'] = body
    for name in ['source-audit.json', 'downloads.json', 'audit-source-inputs.py']:
        bodies['evidence/' + name] = (root / 'compliance/evidence/viz-js-3.30.0' / name).read_bytes()
    bodies['evidence/ARCHIVE_PLAN.md'] = (root / 'compliance/ARCHIVE_PLAN.md').read_bytes()
    for name in ['compliance/evidence/compiler-rt-source-notices/manifest.json',
                 'compliance/tools/verify_compiler_rt_notices.py']:
        bodies['evidence/compiler-rt/' + Path(name).name] = (root / name).read_bytes()
    for name in ['THIRD_PARTY_NOTICES.md', 'sbom.cdx.json']:
        bodies['distribution-snapshot/' + name] = (root / 'compliance/generated' / name).read_bytes()
    inv = json.loads((root / 'compliance/inventory.json').read_text())
    ids = {'viz-js', 'expat', 'graphviz-rbtree', 'graphviz-ellipse-maisonobe',
           'graphviz-clang-compiler-headers', 'graphviz-wasi-api-header',
           'graphviz-libcxx-unicode-format-tables', 'graphviz-libcxx-atomic-sandia',
           'graphviz-libunwind-sdk-header', 'graphviz-musl-arm-parameter-header',
           'graphviz-colorbrewer-palettes', 'graphviz-graphics-gems-root-finder',
           'graphviz-ortho-seidel',
           'graphviz-xorg-rgb-table', 'graphviz-w3c-svg-colour-keywords', 'graphviz-w3c-iso-html4-entities',
           'graphviz-randomkit', 'graphviz-murmurhash64a', 'renderer-build-bison-skeleton', 'renderer-build-emscripten', 'graphviz-emscripten-js-imports', 'graphviz-emscripten-js-startup',
           'graphviz-emscripten-js-glue', 'graphviz-emscripten-installed-header-notices',
           'graphviz-taper-moskowitz',
           'compiler-rt-publisher-root-notices', 'libcxx-recorded-image-root-notices', 'libcxxabi-recorded-image-root-notices',
           'graphviz-vpsc-cpl-candidate-notice', 'graphviz-emscripten-newer-header-candidate-notice',
           'graphviz-musl-arm-math-candidate-notice', 'graphviz-llvm-libc-candidate-notice',
           'graphviz-mimalloc-candidate-notice', 'graphviz-dlmalloc-public-domain-notice',
           'graphviz-musl-qsort-candidate-notice', 'graphviz-musl-sun-math-candidate-notices'}
    selected = [r for r in inv['components'] if r['id'] in ids]
    if {r['id'] for r in selected} != ids:
        raise ValueError('Expected Graphviz and nested source notice records')
    bodies['evidence/selected-inventory.json'] = (json.dumps(selected, indent=2, sort_keys=True) + '\n').encode()
    for row in selected:
        for text in row['licence_texts']:
            body = (root / text['path']).read_bytes()
            if sha(body) != text['sha256']:
                raise ValueError('Source-review notice digest changed')
            add_body(bodies, 'notices/' + Path(text['path']).name, body)
    allocator = next(row for row in selected if row['id'] == 'graphviz-dlmalloc-public-domain-notice')
    text = allocator['licence_texts'][0]
    source_name = 'emscripten-' + text['upstream_revision'] + '/' + text['upstream_path']
    with tarfile.open(emscripten_source, 'r:gz') as archive:
        source_member = archive.getmember(source_name)
        if not source_member.isfile() or source_member.size > 512 * 1024:
            raise ValueError('dlmalloc source is not a bounded regular file')
        source = archive.extractfile(source_member).read()
    upstream_notice = source[text['byte_start']:text['byte_end_exclusive']]
    if upstream_notice != bodies['notices/' + Path(text['path']).name]:
        raise ValueError('dlmalloc notice differs from its exact source declaration')
    require_no_private_paths(bodies)
    manifest = {'schema': 1, 'status': 'local-review-only; incomplete approval/publication gates',
                'graphviz_revision': audit.GRAPHVIZ_REVISION, 'viz_revision': audit.VIZ_REVISION,
                'expat_revision': audit.EXPAT_REVISION,
                'files': [{'path': k, 'size': len(v), 'sha256': sha(v)} for k, v in sorted(bodies.items())]}
    bodies['manifest.json'] = (json.dumps(manifest, indent=2, sort_keys=True) + '\n').encode()
    return bodies, manifest


CURRENT_TAR_SHA256 = '60cca2b71ccc02d845411b7b87a19f617bcfb7901e07324a72b33fbf5a337310'
EMSCRIPTEN_REFERENCE = 'upstream/emscripten-263db4cf-source-reference.tar.gz'
EMSCRIPTEN_PROJECTION = 'upstream/emscripten-263db4cf-source-projection.tar.gz'
EMSCRIPTEN_PROJECTION_TAR_SHA256 = '663c67c982862f730d96176bf773b79302f220681dea1a05ada143c518faa2f2'
EMSCRIPTEN_DOCUMENTATION_FONTS = (
    'emscripten-263db4cffa6f9fc2ec514a70abac81362ea41849/'
    'site/source/_themes/emscripten_sphinx_rtd_theme/static/css/fonts/'
)
CURRENT_LIMITS = """MostlyText Graphviz source review, current renderer.
This archive is private review material. Check the member hashes in manifest.json.
It contains the modified Graphviz sources, Viz.js wrapper, Expat and the
reviewed Emscripten source projection, excluding the documentation theme font
files. The projection receipt identifies the complete original archive
and every omitted file. This package omits the predecessor Graphviz source
archive, precompiled npm renderer and the old external-label index files.
Historical licence and audit receipts are supplied as review evidence. The
current compiler-dependency ledger covers Viz, Graphviz and Expat sources. It
includes the exact Clang resource headers and the pinned Emscripten header inputs.
The original W3C HTML 4.01 DTD entity data and scoped colour attributions
accompany the Graphviz sources. Both historical HTML document mirrors
and the older POV-Ray palette are excluded.
The W3C notice for three CSS 2.1 excerpts in the Graphviz source comments
is in notices/graphviz-css21--W3C-DOCUMENT.txt.
Anonymous retrieval remains to be verified for any public location.

To rebuild on Linux amd64 with Docker, use wrapper-context as the build context.
Add the exact Node archive described by the node-reference receipt. Download
all pinned npm objects listed in dependencies.json to wrapper-context/package-tarballs,
using each object key as the filename. Check size and SHA-256 before building.
The npm lock, Graphviz/Viz/Expat inputs and exact compiler image are already
pinned by the supplied context. Run this command from the package root:

  docker build --platform linux/amd64 --no-cache --network=none --output type=local,dest=out wrapper-context

Compare the five outputs and Node/npm versions with
evidence/current-renderer/result.json.
The uncompressed Graphviz tar hash binds exact source content and metadata across
hosts with different gzip implementations. The hosted compressed hash remains
recorded separately. The predecessor npm output is unnecessary for this build.

To replay the active source-route and installed compiler-header evidence from
this package without the application repository, run:

  python3 evidence/current-renderer/verify-active-link.py evidence/reproduction/compliance/evidence/graphviz-link-inputs evidence/current-renderer/overlay evidence/current-renderer --routes evidence/current-renderer/source-routes.tsv
  python3 evidence/installed-headers/verify-installed-headers.py upstream/emscripten-263db4cf-source-projection.tar.gz --notice notices/graphviz-emscripten-installed-headers--MIT-NCSA.txt
  python3 evidence/current-renderer/verify-sdk-link-notices.py evidence/current-renderer/source-routes.tsv upstream/emscripten-263db4cf-source-projection.tar.gz evidence/reproduction/compliance/evidence/graphviz-link-inputs notices evidence/current-renderer/sdk-link-notices.tsv
  python3 evidence/current-renderer/verify-sdk-dependencies.py --source upstream/emscripten-263db4cf-source-projection.tar.gz --installed evidence/installed-headers --notices notices
  python3 evidence/current-renderer/verify-js-emission.py --backend /path/to/rebuilt/backend.js --notice notices/graphviz-emscripten-web-reader--MIT.txt
  python3 evidence/installed-headers/verify-project-inputs.py wrapper-context/graphviz-16.0.0.tar.gz wrapper-context/expat-2.8.4.tar.gz wrapper-context/viz.c

"""


def project_emscripten_reference(reference):
    """Project the already verified reference for the source-only download."""
    omitted = []
    result = io.BytesIO()
    with tarfile.open(fileobj=io.BytesIO(reference), mode='r:gz') as source:
        with gzip.GzipFile(fileobj=result, mode='wb', compresslevel=9, filename='', mtime=0) as compressed:
            with tarfile.open(fileobj=compressed, mode='w|', format=tarfile.PAX_FORMAT,
                              pax_headers=source.pax_headers) as projected:
                for member in source:
                    if member.name.startswith(EMSCRIPTEN_DOCUMENTATION_FONTS):
                        if not member.isfile():
                            raise ValueError('Unexpected Emscripten documentation font member type')
                        data = source.extractfile(member).read()
                        omitted.append({'path': member.name, 'size': len(data), 'sha256': sha(data)})
                        continue
                    projected.addfile(member, source.extractfile(member) if member.isfile() else None)
    body = result.getvalue()
    with gzip.GzipFile(fileobj=io.BytesIO(body)) as uncompressed:
        digest = hashlib.file_digest(uncompressed, 'sha256').hexdigest()
    if len(omitted) != 17 or digest != EMSCRIPTEN_PROJECTION_TAR_SHA256:
        raise ValueError('Emscripten source projection differs from the reviewed tar')
    return body, {'reference_sha256': sha(reference), 'projection_tar_sha256': digest,
                  'projection_sha256': sha(body), 'omitted_files': omitted}


def current_payload(root, inputs, emscripten_source, image_inputs):
    bodies, manifest = payload(root, inputs, emscripten_source, image_inputs)
    receipt = label_renderer.verify(root)
    header_folder = root / 'compliance/evidence/graphviz-link-inputs'
    path = header_folder / 'verify-installed-headers.py'
    spec = importlib.util.spec_from_file_location('graphviz_installed_headers', path)
    installed_headers = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(installed_headers)
    header_notice = bodies['notices/graphviz-emscripten-installed-headers--MIT-NCSA.txt']
    reference = bodies[EMSCRIPTEN_REFERENCE]
    if installed_headers.verify(header_folder, reference, header_notice) != 731:
        raise ValueError('Active Graphviz installed header set changed')
    for name in ('installed-header-inputs.json', 'installed-header-review.md',
                 'verify-installed-headers.py', 'wasi-api-upstream.h', 'clang-header-origin.json'):
        bodies['evidence/installed-headers/' + name] = (header_folder / name).read_bytes()
    for name in ('clang-header-source', 'installed-header-capture'):
        for item in sorted((header_folder / name).iterdir()):
            bodies[f'evidence/installed-headers/{name}/{item.name}'] = item.read_bytes()
    folder = root / label_renderer.PACKET
    path = header_folder / 'verify-active-link.py'
    spec = importlib.util.spec_from_file_location('graphviz_current_link', path)
    active_link = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(active_link)
    routes = active_link.verify(header_folder, folder / 'source-overlay')
    source_routes = active_link.encode_routes(routes)
    bodies['evidence/current-renderer/source-routes.tsv'] = source_routes
    path = header_folder / 'verify-sdk-link-notices.py'
    spec = importlib.util.spec_from_file_location('graphviz_sdk_notice_coverage', path)
    sdk_notices = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(sdk_notices)
    notices = {Path(name).name: body for name, body in bodies.items() if name.startswith('notices/')}
    reviewed = sdk_notices.verify(source_routes, reference, header_folder, notices)
    if reviewed != (header_folder / 'sdk-link-notices.tsv').read_bytes():
        raise ValueError('Active SDK notice ledger differs from the current source routes')
    for name in ('verify-sdk-link-notices.py', 'sdk-link-notices.tsv', 'sdk-link-notices.md'):
        bodies['evidence/current-renderer/' + name] = (header_folder / name).read_bytes()
    path = header_folder / 'verify-sdk-dependencies.py'
    spec = importlib.util.spec_from_file_location('graphviz_sdk_dependencies', path)
    sdk_dependencies = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(sdk_dependencies)
    projection, projection_record = project_emscripten_reference(reference)
    del bodies[EMSCRIPTEN_REFERENCE]
    bodies[EMSCRIPTEN_PROJECTION] = projection
    bodies['evidence/current-renderer/emscripten-source-projection.json'] = (
        json.dumps(projection_record, indent=2, sort_keys=True) + '\n').encode()
    if installed_headers.verify(header_folder, projection, header_notice) != 731:
        raise ValueError('Projected Graphviz installed header set changed')
    if sdk_notices.verify(source_routes, projection, header_folder, notices) != reviewed:
        raise ValueError('Projected Graphviz SDK notice sources changed')
    sdk_dependencies.verify(
        header_folder, projection, header_folder, notices)
    for name in ('verify-sdk-dependencies.py', 'sdk-dependency-origins.json', 'sdk-dependencies.json.gz',
                 'sdk-dependency-review.md', 'sdk-clang-unwind.h', 'active-renderer-link-delta.json'):
        bodies['evidence/current-renderer/' + name] = (header_folder / name).read_bytes()
    path = header_folder / 'verify-js-emission.py'
    spec = importlib.util.spec_from_file_location('graphviz_js_emission', path)
    js_emission = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(js_emission)
    js_emission.verify_source(header_folder, projection,
                              notices['graphviz-emscripten-web-reader--MIT.txt'])
    for name in ('verify-js-emission.py', 'js-emission.json', 'js-emission-original.js.gz',
                 'js-emission-postclean.js.gz', 'js-emission-factory.js.gz',
                 'backend-js-emission-review.md', 'generated-data.json'):
        bodies['evidence/current-renderer/' + name] = (header_folder / name).read_bytes()
    for name in ('backend.map.gz', 'why-extract.tsv.gz', 'verify-active-link.py',
                 'current-parser-functions.json', 'parser-function-review.md',
                 'parser-generator-reproduction.json', 'replay-parser-functions.cjs',
                 'verify-parser-functions.py'):
        bodies['evidence/current-renderer/' + name] = (header_folder / name).read_bytes()
    parser_functions = json.loads(bodies['evidence/current-renderer/current-parser-functions.json'])
    active_map = gzip.decompress(bodies['evidence/current-renderer/backend.map.gz'])
    if (parser_functions['renderer_sha256'] != receipt['outputs']['viz-global.js']['sha256']
            or parser_functions['link_map_sha256'] != sha(active_map)):
        raise ValueError('Graphviz parser function evidence differs from the active renderer or map')
    path = folder / 'apply-source-overlay.py'
    spec = importlib.util.spec_from_file_location('graphviz_current_source_overlay', path)
    overlay = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(overlay)
    original = inputs / 'graphviz-16.0.0.tar.gz'
    with TemporaryDirectory() as temp:
        modified = Path(temp) / 'graphviz-16.0.0.tar.gz'
        overlay.apply(original, folder / 'source-overlay', modified)
        with gzip.open(modified) as uncompressed:
            if hashlib.file_digest(uncompressed, 'sha256').hexdigest() != CURRENT_TAR_SHA256:
                raise ValueError('Current Graphviz uncompressed source tar differs')
        verify_path = header_folder / 'verify-generated-data.py'
        spec = importlib.util.spec_from_file_location('graphviz_generated_data', verify_path)
        generated_data = importlib.util.module_from_spec(spec)
        spec.loader.exec_module(generated_data)
        expected = json.loads((header_folder / 'generated-data.json').read_text())
        del expected['pov_removal']
        if generated_data.verify(modified, root / label_renderer.RESOURCE,
                                 header_folder / 'xorg-reference-rgb.txt') != expected:
            raise ValueError('Graphviz emitted colour or entity table receipt differs')
        bodies['wrapper-context/graphviz-16.0.0.tar.gz'] = modified.read_bytes()
    del bodies['upstream/graphviz-16.0.0.tar.gz']
    del bodies['upstream/viz-3.30.0.tgz']
    for name in ('viz-source-99da545.tar.gz', 'expat-2.8.4.tar.gz'):
        bodies['wrapper-context/' + name] = bodies.pop('upstream/' + name)
    renderer = label_renderer.renderer
    original_recipe = root / 'compliance/evidence/graphviz-backend-reproduction/upstream-Dockerfile'
    recipe = renderer.recipe(original_recipe.read_bytes(), root)
    if renderer.backend.record(recipe) != receipt['inherited_context']['Dockerfile']:
        raise ValueError('Current Graphviz build recipe differs')
    bodies['wrapper-context/Dockerfile'] = recipe
    with tarfile.open(fileobj=io.BytesIO(bodies['wrapper-context/viz-source-99da545.tar.gz'])) as upstream:
        for name in ('viz.c', 'pre.js'):
            path = f'viz-js-{renderer.backend.REVISION}/packages/viz/backend/{name}'
            body = renderer.backend.selected_member(upstream, path)
            if renderer.backend.record(body) != receipt['inherited_context'][name]:
                raise ValueError(f'Current Viz wrapper input differs: {name}')
            bodies['wrapper-context/' + name] = body
    project_path = header_folder / 'verify-project-inputs.py'
    spec = importlib.util.spec_from_file_location('graphviz_project_inputs', project_path)
    project_inputs = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(project_inputs)
    project_ledger, project_receipt = project_inputs.verify(
        header_folder, bodies['wrapper-context/graphviz-16.0.0.tar.gz'],
        bodies['wrapper-context/expat-2.8.4.tar.gz'], bodies['wrapper-context/viz.c'])
    if (project_ledger != (header_folder / 'project-inputs.tsv').read_bytes()
            or project_receipt != json.loads((header_folder / 'project-inputs.json').read_bytes())):
        raise ValueError('Graphviz project dependency evidence differs')
    configs = project_receipt['configuration_capture']
    active_why = gzip.decompress(bodies['evidence/current-renderer/why-extract.tsv.gz'])
    if (configs['backend_sha256'] != receipt['outputs']['backend.js']['sha256']
            or configs['backend_map_sha256'] != renderer.backend.sha(active_map)
            or configs['why_extract_sha256'] != renderer.backend.sha(active_why)):
        raise ValueError('Graphviz configuration capture is from a different link')
    for record in project_receipt['generated_configuration_inputs'].values():
        name = record['output']['name']
        add_body(bodies, 'evidence/installed-headers/generated-configs/' + name,
                 (header_folder / 'generated-configs' / name).read_bytes())
    project_inputs.verify_ortho_origin(
        header_folder, project_ledger, active_map, receipt['outputs']['viz-global.js']['sha256'],
        bodies['notices/graphviz-ortho-seidel--PUBLIC-DOMAIN.txt'])
    ast_notice = 'graphviz-ast--EPL-1.0.txt'
    ast_terms = (header_folder / ast_notice).read_bytes()
    project_inputs.verify_archived_ast_origin(
        header_folder, project_ledger,
        {'backend.map': active_map, 'why-extract.tsv': active_why},
        ast_terms)
    add_body(bodies, 'notices/' + ast_notice, ast_terms)
    for name in ('ast-source-only.md', 'ast-source-only.json'):
        add_body(bodies, 'evidence/installed-headers/' + name, (header_folder / name).read_bytes())
    for name in ('verify-project-inputs.py', 'project-inputs.tsv', 'project-inputs.json',
                 'project-input-review.md', 'ortho-origin.json', 'ortho-runtime.json', 'verify-ortho.cjs'):
        add_body(bodies, 'evidence/installed-headers/' + name, (header_folder / name).read_bytes())
    for name in ('verify-generated-data.py', 'verify-generated-parsers.py', 'generated-data.json',
                 'generated-data-review.md', 'xorg-reference-rgb.txt'):
        bodies['evidence/generated-data/' + name] = (header_folder / name).read_bytes()
    for name in ('result.json', 'renderer-result.json', 'colour-origin-result.json',
                 'qualify-colour-origin.cjs', 'cylinder-geometry.json', 'qualify-cylinder.cjs', 'cylinder-oracle.c',
                 'GRAPHVIZ-CYLINDER-REMEDY.md', 'current-parser-tables.json',
                 'GRAPHVIZ-OBSTACLE-ROUTE-REMEDY.md', 'obstacle-route-oracle.c',
                 'qualify-obstacle-route.cjs', 'obstacle-route-renderer.json',
                 'current-spacing-tables.json', 'GRAPHVIZ-LABEL-REMEDY.md', 'apply-source-overlay.py',
                 'circuit-layouts.json', 'qualify-circuit.cjs', 'GRAPHVIZ-CIRCUIT-REMEDY.md'):
        bodies['evidence/current-renderer/' + name] = (folder / name).read_bytes()
    for name in ('node-reference.json', 'dependencies.json'):
        bodies[name] = (root / renderer.PACKET / name).read_bytes()
    for path in sorted((folder / 'source-overlay').iterdir()):
        if not path.is_file() or path.is_symlink():
            raise ValueError('Unexpected Graphviz source overlay member')
        bodies['evidence/current-renderer/overlay/' + path.name] = path.read_bytes()
    notice = 'graphviz-css21--W3C-DOCUMENT.txt'
    add_body(bodies, 'notices/' + notice, (header_folder / notice).read_bytes())
    bodies['README.txt'] = CURRENT_LIMITS.encode()
    del bodies['manifest.json']
    require_no_private_paths(bodies)
    manifest['status'] = 'local-review-only; current runtime; incomplete source and publication review'
    manifest['renderer_sha256'] = receipt['outputs']['viz-global.js']['sha256']
    manifest['source_tar_sha256'] = CURRENT_TAR_SHA256
    manifest['files'] = [{'path': k, 'size': len(v), 'sha256': sha(v)} for k, v in sorted(bodies.items())]
    bodies['manifest.json'] = (json.dumps(manifest, indent=2, sort_keys=True) + '\n').encode()
    return bodies, manifest


def encode(bodies):
    result = io.BytesIO()
    with gzip.GzipFile(fileobj=result, mode='wb', filename='', mtime=0) as compressed:
        with tarfile.open(fileobj=compressed, mode='w', format=tarfile.USTAR_FORMAT) as archive:
            for name, body in sorted(bodies.items()):
                entry = tarfile.TarInfo(name)
                entry.size, entry.mode, entry.mtime = len(body), 0o644, 0
                archive.addfile(entry, io.BytesIO(body))
    return result.getvalue()


def verify_archive(path, bodies):
    with tarfile.open(path) as archive:
        members = archive.getmembers()
        names = [m.name for m in members]
        if len(set(names)) != len(names) or set(names) != set(bodies):
            raise ValueError('Source-review member set differs or is duplicated')
        for member in members:
            if not member.isfile() or archive.extractfile(member).read() != bodies[member.name]:
                raise ValueError('Source-review member type or contents changed')


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--root', type=Path, default=ROOT)
    parser.add_argument('--inputs', type=Path, required=True)
    parser.add_argument('--output', type=Path, required=True)
    parser.add_argument('--emscripten-source', type=Path, required=True,
                        help='Pinned Emscripten source reference required by the candidate index')
    parser.add_argument('--image-inputs', type=Path, required=True,
                        help='Retained raw compiler image graph and layers for source replay')
    parser.add_argument('--verify-only', action='store_true')
    parser.add_argument('--current-renderer', action='store_true', help='Prepare the modified Graphviz source and current Viz.js recipe')
    args = parser.parse_args()
    prepare = current_payload if args.current_renderer else payload
    bodies, manifest = prepare(args.root, args.inputs, args.emscripten_source, args.image_inputs)
    if not args.verify_only:
        body = encode(bodies)
        if args.output.exists() and args.output.read_bytes() != body:
            raise ValueError('Refusing to overwrite a different prepared source package')
        if not args.output.exists():
            with args.output.open('xb') as output:
                output.write(body)
    verify_archive(args.output, bodies)
    print(json.dumps({'archive_sha256': sha(args.output.read_bytes()), 'files': len(manifest['files']),
                      'status': manifest['status'], 'manifest': manifest}, indent=2, sort_keys=True))


if __name__ == '__main__':
    main()
