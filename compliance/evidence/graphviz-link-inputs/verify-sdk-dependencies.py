#!/usr/bin/env python3
"""Verify the source identities of the active Graphviz SDK compiler dependencies."""

import argparse
import csv
import gzip
import hashlib
import io
import json
from pathlib import Path
import tarfile


SOURCE_SHA256 = 'd34ff1cb0ab99f74c0aefd4641f7a514754f2f6218d540d135ef1cf8467b08ba'
PROJECTION_TAR_SHA = '663c67c982862f730d96176bf773b79302f220681dea1a05ada143c518faa2f2'


def sha(body):
    return hashlib.sha256(body).hexdigest()


def verify(evidence, source, installed, notices):
    document = json.loads((evidence / 'sdk-dependency-origins.json').read_bytes())
    payload = (evidence / 'sdk-dependencies.json.gz').read_bytes()
    if document['source_sha256'] != SOURCE_SHA256:
        raise ValueError('Graphviz SDK compiler source digest differs')
    if sha(source) != SOURCE_SHA256:
        with gzip.GzipFile(fileobj=io.BytesIO(source)) as projected_tar:
            if hashlib.file_digest(projected_tar, 'sha256').hexdigest() != PROJECTION_TAR_SHA:
                raise ValueError('Emscripten source projection differs')
    if sha(payload) != document['capture_sha256']:
        raise ValueError('Graphviz SDK compiler capture digest differs')
    capture = json.loads(gzip.decompress(payload))
    direct_folder = installed / 'installed-header-capture'
    direct = (direct_folder / 'viz-active.d').read_bytes()
    build_cache = b'/sdk-capture-cache/sysroot/'
    reviewed_cache = b'/emsdk/upstream/emscripten/cache/sysroot/'
    if (sha(direct) != document['direct_wrapper_dependencies_sha256']
            or direct.replace(build_cache, reviewed_cache) != (direct_folder / 'viz.d').read_bytes()):
        raise ValueError('Graphviz direct wrapper dependency paths differ')
    direct_header_records = json.loads((direct_folder / 'viz-headers.json').read_bytes())['headers']
    for path, row in direct_header_records.items():
        if not path.encode().startswith(reviewed_cache):
            continue
        alias = path.encode().replace(reviewed_cache, build_cache, 1)
        if alias not in direct or capture['file_sha256'].get(alias.decode()) != row['sha256']:
            raise ValueError(f'Graphviz direct wrapper header differs in the active cache: {path}')
    active = json.loads((evidence / 'active-renderer-link-delta.json').read_bytes())
    if document['backend'] != active['backend'] or document['graphviz_source'] != active['graphviz_source']:
        raise ValueError('Graphviz SDK compiler capture does not match the active backend')

    routes = csv.DictReader((evidence / 'sdk-link-notices.tsv').read_text().splitlines(), delimiter='\t')
    observed = {}
    routes = list(routes)
    if len(routes) != document['active_archive_members']:
        raise ValueError('Graphviz SDK compiler capture lacks an active archive member')
    for route in routes:
        archive, member = route['archive-member'].removesuffix(')').split('(')
        key = f"{archive.removesuffix('.a')}-tmp/{member}"
        row = capture['objects'][key]
        dependencies = row['dependencies']
        if not row['compiler_rule'] or not any(
            path.endswith('/' + route['source-path']) and capture['file_sha256'][path] == route['sha256']
            for path in dependencies
        ):
            raise ValueError(f'No matching compiler dependency for {key}')
        observed.update({path: capture['file_sha256'][path] for path in dependencies})
    if len(observed) != document['distinct_compiler_input_paths']:
        raise ValueError('Graphviz SDK compiler dependency count differs')

    existing = json.loads((installed / 'installed-header-inputs.json').read_bytes())['headers']
    installed_digests = {row['sha256'] for row in existing.values()}
    from_archive = document['source_members']
    from_clang = document['clang_members']
    if set(from_archive) & set(from_clang):
        raise ValueError('Graphviz SDK dependency has multiple assigned source routes')
    new_paths = {path for path, digest in observed.items() if digest not in installed_digests}
    if new_paths != set(from_archive) | set(from_clang):
        raise ValueError('Incomplete Graphviz SDK dependency source ledger')
    if len(observed) - len(new_paths) != document['matches_previously_reviewed_header_digests']:
        raise ValueError('Previously reviewed Graphviz SDK dependency count differs')

    archive_paths = set(from_archive.values()) | set(document['notice_inputs'])
    bodies = {}
    with tarfile.open(fileobj=io.BytesIO(source)) as archive:
        for member in archive:
            name = member.name.partition('/')[2]
            if name in archive_paths and member.isfile() and name not in bodies:
                bodies[name] = archive.extractfile(member).read()
    if set(bodies) != archive_paths:
        raise ValueError('Graphviz SDK dependency source is missing from the reviewed archive')
    for path, member in from_archive.items():
        if sha(bodies[member]) != observed[path]:
            raise ValueError(f'Graphviz SDK archive member differs: {member}')
    for path, name in from_clang.items():
        if sha((evidence / name).read_bytes()) != observed[path]:
            raise ValueError(f'Graphviz SDK Clang header differs: {name}')
    for member, digest in document['notice_inputs'].items():
        if sha(bodies[member]) != digest:
            raise ValueError(f'Graphviz SDK notice input differs: {member}')
    verify_notices(bodies, notices)
    return len(observed)


def verify_notices(bodies, notices):
    for basename in ('escaped_output', 'extended_grapheme_cluster', 'indic_conjunct_break', 'width_estimation'):
        header = bodies[f'system/lib/libcxx/include/__format/{basename}_table.h']
        header = header.split(b'\n#ifndef', 1)[0]
        start = header.index(b'// UNICODE, INC.')
        lines = header[start:].strip().splitlines()
        unicode_notice = b'\n'.join(line[2:].removeprefix(b' ') for line in lines) + b'\n'
        if unicode_notice != notices['graphviz-sdk-libcxx-unicode--NOTICE.txt']:
            raise ValueError(f'Graphviz SDK Unicode notice differs from {basename}')
    atomic = bodies['system/lib/libcxx/include/__atomic/atomic_ref.h']
    start = atomic.index(b'//       Copyright (2022)')
    atomic_notice = atomic[start:].split(b'\n//\n//===', 1)[0] + b'\n'
    if atomic_notice != notices['graphviz-sdk-libcxx-atomic--NOTICE.txt']:
        raise ValueError('Graphviz SDK atomic rights notice differs')
    arm = bodies['system/lib/libc/musl/src/math/exp_data.h']
    arm_notice = arm.split(b'*/', 1)[0] + b'*/\n'
    if arm_notice != notices['graphviz-sdk-musl-arm-data--NOTICE.txt']:
        raise ValueError('Graphviz SDK Arm data header notice differs')
    if notices['graphviz-sdk-libunwind--LICENSE.txt'] != bodies['system/lib/libunwind/LICENSE.TXT']:
        raise ValueError('Graphviz SDK libunwind root licence differs')


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--source', type=Path, required=True)
    parser.add_argument('--evidence', type=Path, default=Path(__file__).resolve().parent)
    parser.add_argument('--installed', type=Path, default=Path(__file__).resolve().parent)
    parser.add_argument('--notices', type=Path, required=True)
    args = parser.parse_args()
    notices = {item.name: item.read_bytes() for item in args.notices.glob('graphviz-sdk-*.txt')}
    count = verify(args.evidence, args.source.read_bytes(), args.installed, notices)
    print(f'{count} Graphviz SDK compiler dependency paths verified')


if __name__ == '__main__':
    main()
