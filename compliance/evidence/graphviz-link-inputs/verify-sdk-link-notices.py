#!/usr/bin/env python3
"""Check the notice coverage of the exact active Graphviz SDK link routes."""

import argparse
from collections import Counter, defaultdict
import csv
import gzip
import hashlib
import io
import json
from pathlib import Path
import tarfile


SOURCE_SHA = 'd34ff1cb0ab99f74c0aefd4641f7a514754f2f6218d540d135ef1cf8467b08ba'
PROJECTION_TAR_SHA = '663c67c982862f730d96176bf773b79302f220681dea1a05ada143c518faa2f2'
LLVM_HEADER = b'SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception'
STACK_SOURCES = {'system/lib/compiler-rt/stack_limits.S', 'system/lib/compiler-rt/stack_ops.S'}
ROOTS = {
    'emscripten': {'LICENSE': 'renderer-build-emscripten--LICENSE.txt',
                   'AUTHORS': 'renderer-build-emscripten--AUTHORS.txt'},
    'musl': {'system/lib/libc/musl/COPYRIGHT': 'renderer-build-emscripten--MUSL-COPYRIGHT.txt'},
    'compiler-rt': {'system/lib/compiler-rt/LICENSE.TXT': 'compiler-rt--LICENSE.txt',
                    'system/lib/compiler-rt/CREDITS.TXT': 'compiler-rt--CREDITS.txt'},
    'libcxx': {'system/lib/libcxx/LICENSE.TXT': 'libcxx--LICENSE.txt',
               'system/lib/libcxx/CREDITS.TXT': 'libcxx--CREDITS.txt'},
    'libcxxabi': {'system/lib/libcxxabi/LICENSE.TXT': 'libcxxabi--LICENSE.txt',
                  'system/lib/libcxxabi/CREDITS.TXT': 'libcxxabi--CREDITS.txt'},
}
EXPECTED = {'emscripten': 23, 'musl': 224, 'compiler-rt': 15, 'libcxx': 13, 'libcxxabi': 9}


def sha(data):
    return hashlib.sha256(data).hexdigest()


def authority(path):
    if path in STACK_SOURCES:
        return 'emscripten'
    for family in ('compiler-rt', 'libcxx', 'libcxxabi'):
        if path.startswith(f'system/lib/{family}/'):
            return family
    if path.startswith('system/lib/libc/musl/'):
        return 'musl'
    if path.startswith(('system/lib/libc/', 'system/lib/pthread/')) or path == 'system/lib/dlmalloc.c':
        return 'emscripten'
    raise ValueError(f'Unclassified SDK source: {path}')


def scope_notices(evidence):
    extra = json.loads((evidence / 'additional-notices.json').read_bytes())['notices']
    older = json.loads((evidence / 'candidate-notices.json').read_bytes())
    paths = defaultdict(dict)
    for name in ('graphviz-emscripten-newer-headers--MIT-NCSA.txt', 'graphviz-musl-arm-math--MIT.txt'):
        entry = extra[name]
        for path in entry['source_paths']:
            paths[path][name] = entry['sha256']
    for entry in [*older['sun_math'], older['qsort']]:
        for path in (entry['source_paths'] if 'source_paths' in entry else [entry['source_path']]):
            paths[path][entry['notice']] = entry['notice_sha256']
    return paths


def verify(routes, archive, evidence, notices):
    if sha(archive) != SOURCE_SHA:
        with gzip.GzipFile(fileobj=io.BytesIO(archive)) as projected_tar:
            if hashlib.file_digest(projected_tar, 'sha256').hexdigest() != PROJECTION_TAR_SHA:
                raise ValueError('Emscripten source projection differs')
    rows = list(csv.DictReader(io.StringIO(routes.decode()), delimiter='\t'))
    if len(rows) != 486 or len({row['archive-member'] for row in rows}) != 486:
        raise ValueError('Active Graphviz link route set changed')
    sdk = {row['archive-member']: row for row in rows if row['source-family'] == 'emscripten'}
    roots = {name: notice for texts in ROOTS.values() for name, notice in texts.items()}
    wanted = set(roots) | {row['source-path'] for row in sdk.values()}
    sources = {}
    with tarfile.open(fileobj=io.BytesIO(archive), mode='r:gz') as upstream:
        for member in upstream:
            path = member.name.partition('/')[2]
            if path in wanted:
                if path in sources or not member.isfile():
                    raise ValueError(f'Invalid SDK source member: {path}')
                sources[path] = upstream.extractfile(member).read()
    if set(sources) != wanted:
        raise ValueError('Active SDK source member is missing')
    for path, name in roots.items():
        if notices[name] != sources[path]:
            raise ValueError(f'Distributed SDK root text differs: {name}')
    allocator = 'graphviz-dlmalloc--PUBLIC-DOMAIN.txt'
    if notices[allocator] != sources['system/lib/dlmalloc.c'][1656:1917]:
        raise ValueError('Distributed allocator exception differs')
    comparison = json.loads((evidence / 'image-source-comparison.json').read_bytes())
    image_matches = {
        (f"{row['archive']}({row['member']})", row['source_path'], row['image_sha256'])
        for row in comparison['candidate_comparisons']
        if row['equal'] and row['image_sha256'] == row['reference_sha256']
    }
    scoped = scope_notices(evidence)
    counts = Counter()
    entries = ['archive-member\tsource-path\tsha256\troot\tnotices']
    for member, row in sorted(sdk.items()):
        path = row['source-path']
        body = sources[path]
        digest = row['sha256']
        if sha(body) != digest or (member, path, digest) not in image_matches:
            raise ValueError(f'Active SDK source digest differs: {path}')
        family = authority(path)
        counts[family] += 1
        if family in ('compiler-rt', 'libcxx', 'libcxxabi') and LLVM_HEADER not in body[:1000]:
            raise ValueError(f'Expected LLVM exception marker is missing: {path}')
        required = list(ROOTS[family].values())
        for name, digest in scoped.get(path, {}).items():
            if sha(notices[name]) != digest:
                raise ValueError(f'Distributed scoped notice differs: {name}')
            required.append(name)
        if path == 'system/lib/dlmalloc.c':
            required.append(allocator)
        entries.append('\t'.join([member, path, row['sha256'], family, ','.join(sorted(required))]))
    if counts != EXPECTED:
        raise ValueError('Active SDK source family counts differ')
    return ('\n'.join(entries) + '\n').encode()


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    for option in ('routes', 'archive', 'evidence', 'notices', 'ledger'):
        parser.add_argument(option, type=Path)
    args = parser.parse_args()
    notices = {path.name: path.read_bytes() for path in args.notices.glob('*.txt')}
    if verify(args.routes.read_bytes(), args.archive.read_bytes(), args.evidence, notices) != args.ledger.read_bytes():
        raise ValueError('Active SDK notice ledger differs')
    print('284 active SDK source routes and their distributed notices verified')
