#!/usr/bin/env python3
"""Bind the active Graphviz compiler dependencies to the exact source inputs."""

import argparse
from collections import defaultdict
import gzip
import hashlib
import io
import json
from pathlib import Path
import re
import tarfile
import textwrap
from types import SimpleNamespace

EMSCRIPTEN_SHA = 'd34ff1cb0ab99f74c0aefd4641f7a514754f2f6218d540d135ef1cf8467b08ba'
PROJECTION_TAR_SHA = '663c67c982862f730d96176bf773b79302f220681dea1a05ada143c518faa2f2'
CLANG_REVISION = '7b58716d96c3ae4c0c4e6f72e29b16137bb6224b'
CLANG_PREFIX = '/emsdk/upstream/lib/clang/23/include/'
SYSROOT_PREFIX = '/emsdk/upstream/emscripten/cache/sysroot/include/'
DIAGNOSTIC_SYSROOT_PREFIX = b'/sdk-capture-cache/sysroot/include/'
WASI_SHA = 'cdc5d567c1cdd274e844d480b6a9d1595e465a10605a75aacde29d255dfd7705'
LLVM_LICENSE_SHA = '8d85c1057d742e597985c7d4e6320b015a9139385cff4cbae06ffc0ebe89afee'
GENERATOR_FILES = ('tools/system_libs.py', 'emscripten-version.txt')
DEPENDENCY_PATH = re.compile(rb'/emsdk/upstream/[^\\\s]+')


def sha(body):
    return hashlib.sha256(body).hexdigest()


def version_header(generator):
    version = generator['emscripten-version.txt'].decode().strip().split('-', 1)[0]
    major, minor, tiny = map(int, version.split('.'))
    helper = SimpleNamespace(EMSCRIPTEN_VERSION_MAJOR=major, EMSCRIPTEN_VERSION_MINOR=minor,
                             EMSCRIPTEN_VERSION_TINY=tiny)
    prefix = "utils.write_file(version_file, textwrap.dedent(f" + "'''" + chr(92) + chr(10)
    template = generator['tools/system_libs.py'].decode().split(prefix, 1)[1].split("'''))", 1)[0]
    return textwrap.dedent(template).format(utils=helper).encode()


def captured_dependencies(folder, report):
    capture = folder / 'installed-header-capture'
    files = {name: (capture / name).read_bytes() for name in
             ('automake-deps.tar.gz', 'automake-headers.json', 'viz-headers.json',
              'viz.d', 'viz-active.d')}
    if {name: sha(body) for name, body in files.items()} != report['capture_artifacts']:
        raise ValueError('Compiler dependency capture digest differs')
    diagnostic = files['viz-active.d']
    if (DIAGNOSTIC_SYSROOT_PREFIX not in diagnostic
            or diagnostic.replace(DIAGNOSTIC_SYSROOT_PREFIX, SYSROOT_PREFIX.encode()) != files['viz.d']):
        raise ValueError('Viz compiler cache changes its wrapper dependencies')

    def installed_paths(body):
        return {value.decode().rstrip(':') for value in DEPENDENCY_PATH.findall(body)}

    paths = set()
    count = 0
    with tarfile.open(capture / 'automake-deps.tar.gz') as archive:
        for entry in archive:
            if not entry.isfile() or not entry.name.endswith('.Plo') or entry.size > 512 * 1024:
                raise ValueError('Unexpected Automake dependency input')
            paths.update(installed_paths(archive.extractfile(entry).read()))
            count += 1
    if count != 264:
        raise ValueError('Compiler dependency file count differs')

    seen = {}
    for label, expected in (('automake', paths), ('viz', installed_paths(files['viz.d']))):
        scoped = json.loads(files[f'{label}-headers.json'])
        if CLANG_REVISION not in scoped['clang'] or set(scoped['headers']) != expected:
            raise ValueError(f'{label} header capture differs from compiler dependency output')
        for installed, row in scoped['headers'].items():
            signature = (row['bytes'], row['sha256'])
            if row['resolved'] != installed or seen.setdefault(installed, signature) != signature:
                raise ValueError(f'Inconsistent compiler header capture: {installed}')
    if seen != {path: (row['bytes'], row['sha256']) for path, row in report['headers'].items()}:
        raise ValueError('Recorded installed header map differs from raw captured paths')


def verify(folder, emscripten, notice=None):
    report = json.loads((folder / 'installed-header-inputs.json').read_text())
    if report['clang_revision'] != CLANG_REVISION:
        raise ValueError('Compiler source reference differs')
    if sha(emscripten) != EMSCRIPTEN_SHA:
        with gzip.GzipFile(fileobj=io.BytesIO(emscripten)) as projected_tar:
            if hashlib.file_digest(projected_tar, 'sha256').hexdigest() != PROJECTION_TAR_SHA:
                raise ValueError('Compiler source projection differs')
    captured_dependencies(folder, report)
    sources = defaultdict(list)
    generator = {}
    notice_headers = {}
    required = {row['sha256'] for row in report['headers'].values()}
    with tarfile.open(fileobj=io.BytesIO(emscripten), mode='r:gz') as archive:
        for entry in archive:
            name = entry.name.partition('/')[2]
            if not entry.isfile() or not name.startswith(('system/', *GENERATOR_FILES)):
                continue
            body = archive.extractfile(entry).read()
            digest = sha(body)
            if name in GENERATOR_FILES:
                generator[name] = body
            if digest in required:
                sources[digest].append((name, len(body)))
                if notice is not None and name.startswith('system/include/emscripten/'):
                    block = re.match(rb'/\*\n \* Copyright \d{4} The Emscripten Authors\.[\s\S]*?\n \*/', body)
                    if (block is None or b'University of Illinois/NCSA Open Source License' not in block[0]
                            or name in notice_headers):
                        raise ValueError(f'Installed Emscripten copyright header differs: {name}')
                    notice_headers[name] = block[0]
    path = folder / 'clang-header-source'
    kept = {'LICENSE.txt'}
    origin = json.loads((folder / 'clang-header-origin.json').read_text())
    if origin['revision'] != CLANG_REVISION:
        raise ValueError('Clang header origin is from a different commit')
    if sha((path / 'LICENSE.txt').read_bytes()) != LLVM_LICENSE_SHA:
        raise ValueError('Clang source licence differs')
    if sha((folder / 'wasi-api-upstream.h').read_bytes()) != WASI_SHA:
        raise ValueError('Original WASI API file differs')
    for installed, row in report['headers'].items():
        digest, size, scope = row['sha256'], row['bytes'], row['sources']
        if installed.startswith(CLANG_PREFIX):
            name = installed.removeprefix(CLANG_PREFIX)
            if not re.fullmatch(r'[a-z_]+[a-z_0-9]*[.]h', name):
                raise ValueError(f'Unexpected Clang header: {name}')
            body = (path / name).read_bytes()
            kept.add(name)
            ok = (len(body) == size and sha(body) == digest and scope == ['clang/lib/Headers/' + name])
        elif installed == SYSROOT_PREFIX + 'emscripten/version.h':
            body = version_header(generator)
            ok = len(body) == size and sha(body) == digest and scope == list(GENERATOR_FILES)
        elif installed.startswith(SYSROOT_PREFIX):
            ok = scope == sorted(name for name, length in sources[digest] if length == size) and bool(scope)
        else:
            ok = False
        if not ok:
            raise ValueError(f'Installed compiler header source differs: {installed}')
    if len(kept) != 28 or {p.name for p in path.iterdir()} != kept:
        raise ValueError('Retained Clang source header set differs')
    if set(origin['files']) != kept:
        raise ValueError('Clang Git source set differs')
    for name, record in origin['files'].items():
        content = (path / name).read_bytes()
        source = 'llvm/LICENSE.TXT' if name == 'LICENSE.txt' else 'clang/lib/Headers/' + name
        git_header = b'blob %d' % len(content) + bytes(1)
        if record != {'source': source, 'blob': hashlib.sha1(git_header + content).hexdigest()}:
            raise ValueError(f'Clang source Git object differs: {source}')
    if len(report['headers']) != 731:
        raise ValueError('Installed dependency capture cardinality differs')
    if notice is not None:
        sections = [f'Source: {name}\n'.encode() + block for name, block in sorted(notice_headers.items())]
        if len(sections) != 7 or notice != b'\n\n'.join(sections) + b'\n':
            raise ValueError('Installed Emscripten copyright notice differs from the captured headers')
    return len(report['headers'])


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('emscripten_source', type=Path)
    parser.add_argument('--notice', type=Path, help='Verify the seven captured compiler copyright notices')
    args = parser.parse_args()
    notice = args.notice.read_bytes() if args.notice else None
    print(f'{verify(Path(__file__).parent, args.emscripten_source.read_bytes(), notice)} installed headers verified')
