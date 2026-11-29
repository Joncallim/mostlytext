#!/usr/bin/env python3
"""Narrow pinned Emscripten sysroot objects using its actual library source rules.

This establishes source routes for link-stage archive members. It does not
reproduce compiled object bytes, decide licence terms, or prove final retention.
"""

import argparse
import ast
import hashlib
import json
from pathlib import Path
import tarfile


HERE = Path(__file__).resolve().parent
SOURCE_SHA = 'd34ff1cb0ab99f74c0aefd4641f7a514754f2f6218d540d135ef1cf8467b08ba'
RULE_SHA = '9fb182d4f5aa9d74a321e1ba9697178aeaf8d7f642717b67ed566bcb05a48f0b'
RULE_PATH = 'tools/system_libs.py'


def sha(body):
    return hashlib.sha256(body).hexdigest()


def source_files(archive):
    if sha(archive.read_bytes()) != SOURCE_SHA:
        raise ValueError('Pinned Emscripten source archive changed')
    files = {}
    with tarfile.open(archive, 'r:gz') as tar:
        for member in tar:
            if not member.isfile() or '/' not in member.name:
                continue
            path = member.name.split('/', 1)[1]
            if path in files:
                raise ValueError('Duplicate Emscripten source path: ' + path)
            files[path] = tar.extractfile(member).read()
    if sha(files[RULE_PATH]) != RULE_SHA:
        raise ValueError('Pinned Emscripten build rule changed')
    return files


def literal_names(node):
    return set(ast.literal_eval(node))


def source_rules(body):
    """Read the small source-selection subset used by the ambiguous objects."""
    classes = {node.name: node for node in ast.parse(body).body
               if isinstance(node, ast.ClassDef)}
    names = {}
    methods = {}
    for name in ('libc', 'libc_optz', 'llvmlibc', 'libmalloc'):
        cls = classes[name]
        names[name] = next(ast.literal_eval(node.value) for node in cls.body
                           if isinstance(node, ast.Assign)
                           and any(isinstance(target, ast.Name) and target.id == 'name'
                                   for target in node.targets))
        methods[name] = next(node for node in cls.body
                             if isinstance(node, ast.FunctionDef) and node.name == 'get_files')
    if names != {'libc': 'libc', 'libc_optz': 'libc_optz',
                 'llvmlibc': 'libllvmlibc', 'libmalloc': 'libmalloc'}:
        raise ValueError('Emscripten library identities changed')

    libc = methods['libc']
    ignored = []
    direct = set()
    for node in ast.walk(libc):
        if isinstance(node, ast.Assign) and any(isinstance(target, ast.Name) and target.id == 'ignore'
                                                for target in node.targets) and isinstance(node.value, ast.List):
            ignored.append(literal_names(node.value))
        if isinstance(node, ast.AugAssign) and isinstance(node.target, ast.Name) and node.target.id == 'ignore' and isinstance(node.value, ast.List):
            ignored.append(literal_names(node.value))
        if not isinstance(node, ast.Call) or not isinstance(node.func, ast.Name) or node.func.id != 'files_in_path':
            continue
        kwargs = {item.arg: item.value for item in node.keywords}
        if 'path' in kwargs and 'filenames' in kwargs and isinstance(kwargs['filenames'], ast.List):
            path = ast.literal_eval(kwargs['path'])
            direct.update(path + '/' + filename for filename in literal_names(kwargs['filenames']))
    if len(ignored) < 2 or 'time' not in ignored[0] or 'signal' not in ignored[0] or 'pthread_sigmask.c' not in set.union(*ignored):
        raise ValueError('Emscripten musl exclusion rules changed')
    if not {'system/lib/libc/mktime.c', 'system/lib/libc/pthread_sigmask.c',
            'system/lib/libc/raise.c', 'system/lib/libc/sigaction.c',
            'system/lib/libc/musl/src/time/clock_gettime.c'} <= direct:
        raise ValueError('Emscripten explicit libc sources changed')
    libc_text = ast.get_source_segment(body, libc)
    optz_text = ast.get_source_segment(body, methods['libc_optz'])
    malloc_text = ast.get_source_segment(body, methods['libmalloc'])
    if "glob_in_path('system/lib/libc/compat', '*.c')" not in libc_text:
        raise ValueError('Emscripten libc compatibility sources changed')
    if "path='system/lib/libc/musl/src/string'" not in optz_text or "filenames=['memcmp.c']" not in optz_text:
        raise ValueError('Emscripten optimized libc source changed')
    if "utils.path_from_root('system/lib/libc/sbrk.c')" not in malloc_text:
        raise ValueError('Emscripten dlmalloc source changed')
    return ignored, direct


def route(archive, member, candidate, ignored, direct):
    path = candidate['path']
    if archive == 'libc_optz.a':
        return 'libc_optz.get_files: explicit memcmp' if path == 'system/lib/libc/musl/src/string/memcmp.c' and member == 'memcmp.o' else None
    if archive == 'libdlmalloc.a':
        return 'libmalloc.get_files: explicit sbrk' if path == 'system/lib/libc/sbrk.c' and member == 'sbrk.o' else None
    if archive != 'libc.a':
        return None
    if path in direct:
        return 'libc.get_files: explicit source'
    if path.startswith('system/lib/libc/compat/') and path.endswith('.c'):
        return 'libc.get_files: compatibility glob'
    prefix = 'system/lib/libc/musl/src/'
    if not path.startswith(prefix) or not path.endswith('.c'):
        return None
    relative = path.removeprefix(prefix)
    if relative.split('/', 1)[0] in ignored[0] or relative.rsplit('/', 1)[-1] in set.union(*ignored):
        return None
    return 'libc.get_files: musl source walk'


def map_routes(archive):
    files = source_files(archive)
    ignored, direct = source_rules(files[RULE_PATH].decode('utf-8'))
    rows = json.loads((HERE / 'source-candidates.json').read_text())['members']
    image = json.loads((HERE / 'image-source-comparison.json').read_text())
    image_rows = {(row['archive'], row['member'], row['source_path']): row
                  for row in image['candidate_comparisons']}
    if len(image_rows) != len(image['candidate_comparisons']):
        raise ValueError('Duplicate compiler-image source comparison')
    selected = []
    for row in rows:
        if row['source_archive'] != 'emscripten-263db4cf.tar.gz' or len(row['basename_candidates']) < 2:
            continue
        options = []
        for candidate in row['basename_candidates']:
            reason = route(row['archive'], row['member'], candidate, ignored, direct)
            if reason:
                options.append((candidate, reason))
        if len(options) != 1:
            raise ValueError('Build rules did not select exactly one source for ' + row['archive'] + '(' + row['member'] + ')')
        candidate, reason = options[0]
        path = candidate['path']
        digest = sha(files[path])
        comparison = image_rows[(row['archive'], row['member'], path)]
        if digest != candidate['sha256'] or digest != comparison['image_sha256'] or comparison['equal'] is not True:
            raise ValueError('Selected source differs from pinned candidate/image: ' + path)
        selected.append({'archive': row['archive'], 'member': row['member'],
                         'source_path': path, 'source_sha256': digest,
                         'rule': reason, 'image_layer': comparison['image_layer']})
    if len(selected) != 91 or len({(row['archive'], row['member']) for row in selected}) != 91:
        raise ValueError('Emscripten ambiguous-object census changed')
    image_tool = next(row for row in json.loads((HERE.parent / 'viz-compiler-image/selected-files.json').read_text())['files']
                      if row['path'] == 'emsdk/upstream/emscripten/tools/system_libs.py')
    if image_tool['sha256'] != RULE_SHA:
        raise ValueError('Compiler image has different Emscripten build rules')
    return {'schema': 1, 'source_archive_sha256': SOURCE_SHA,
            'build_rule': {'path': RULE_PATH, 'sha256': RULE_SHA,
                           'image_layer': image_tool['layer']},
            'scope': 'pinned Emscripten source routes; no object-byte, optimized-retention or legal conclusion',
            'mapped': sorted(selected, key=lambda row: (row['archive'], row['member'])),
            'unresolved': []}


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument('--archive', type=Path, required=True)
    parser.add_argument('--output', type=Path)
    args = parser.parse_args()
    result = map_routes(args.archive)
    if args.output:
        args.output.write_text(json.dumps(result, indent=2) + '\n')
    else:
        print(json.dumps(result, indent=2))


if __name__ == '__main__':
    main()
