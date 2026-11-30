#!/usr/bin/env python3
"""Corroborate the single-basename linker leads against pinned source rules.

These are source routes, not compiled-object identity, final retained-code proof,
or a licence determination. The 107 ambiguous routes have separate checks.
"""

import argparse
import ast
import hashlib
import json
from pathlib import Path, PurePosixPath
import re
import tarfile


HERE = Path(__file__).resolve().parent


def sha(body):
    return hashlib.sha256(body).hexdigest()


def source_files(path, expected):
    if sha(path.read_bytes()) != expected:
        raise ValueError('Pinned source archive changed: ' + path.name)
    files = {}
    with tarfile.open(path, 'r:gz') as archive:
        for member in archive:
            if not member.isfile() or '/' not in member.name:
                continue
            relative = member.name.split('/', 1)[1]
            if relative in files:
                raise ValueError('Duplicate source path: ' + relative)
            files[relative] = archive.extractfile(member).read()
    return files


def graphviz_rule(path, archive, files):
    rule = str(PurePosixPath(path).parent / 'Makefile.am')
    body = files[rule].decode('utf-8')
    # Automake source lists may span backslash-newline continuations. Checking
    # the SOURCES assignment excludes incidental header/comment mentions.
    assignments = [line.split('=', 1)[1].split('#', 1)[0]
                   for line in body.replace('\\\n', ' ').splitlines()
                   if re.match(r'^\w+_SOURCES\s*=', line)]
    filename = PurePosixPath(path).name
    if not any(re.search(r'(?<![\w.])' + re.escape(filename) + r'(?![\w.])', value)
               for value in assignments):
        raise ValueError('Graphviz source absent from Automake SOURCES: ' + path)
    rules = [{'path': rule, 'sha256': sha(files[rule])}]
    parent = {
        'libgvc.a': 'lib/gvc/Makefile.am',
        'libgvplugin_dot_layout.a': 'plugin/dot_layout/Makefile.am',
        'libgvplugin_neato_layout.a': 'plugin/neato_layout/Makefile.am',
    }.get(archive)
    if parent and parent != rule:
        library = PurePosixPath(path).parent.name
        link = f'lib/{library}/lib{library}_C.la'
        plugin = files[parent].decode('utf-8')
        parent_rule = {'path': parent, 'sha256': sha(files[parent]), 'linked_source_library': link}
        if archive == 'libgvplugin_neato_layout.a' and library == 'vpsc':
            # Autoconf sets the optional VPSC archive path. The plugin uses
            # its substituted variable in the installed library's link rule.
            target = 'libgvplugin_neato_layout_la_LIBADD'
            links = re.search(r'^' + target + r'\s*=([^\n]*)',
                              plugin.replace('\\\n', ' '), re.MULTILINE)
            configure = files['configure.ac'].decode('utf-8')
            assignment = "IPSEPCOLA_LIBS='$(top_builddir)/" + link + "'"
            configure_lines = {line.strip() for line in configure.splitlines()}
            if (not links or '$(IPSEPCOLA_LIBS)' not in links[1].split('#', 1)[0].split()
                    or assignment not in configure_lines
                    or 'AC_SUBST([IPSEPCOLA_LIBS])' not in configure_lines):
                raise ValueError('Graphviz aggregate rule lacks source-library link: ' + path)
            parent_rule['configure_variable'] = 'IPSEPCOLA_LIBS'
            rules.extend([parent_rule, {'path': 'configure.ac', 'sha256': sha(files['configure.ac'])}])
        elif link in plugin:
            rules.append(parent_rule)
        else:
            raise ValueError('Graphviz aggregate rule lacks source-library link: ' + path)
    return rules


def expat_rule(path, files):
    filename = PurePosixPath(path).name
    rules = []
    for rule in ('lib/Makefile.am', 'CMakeLists.txt'):
        body = files[rule].decode('utf-8')
        if not re.search(r'(?<![\w.])' + re.escape(filename) + r'(?![\w.])', body):
            raise ValueError('Expat source absent from build rule: ' + path)
        rules.append({'path': rule, 'sha256': sha(files[rule])})
    return rules


def class_body(source, name):
    classes = {node.name: node for node in ast.parse(source).body if isinstance(node, ast.ClassDef)}
    return ast.get_source_segment(source, classes[name])


def assigned_lists(body, name):
    return [ast.literal_eval(match) for match in re.findall(
        r'\b' + re.escape(name) + r'\s*(?:\+)?=\s*(\[[\s\S]*?\])', body)]


def emscripten_rule(archive, member, path, source, existing, ignored, direct):
    reason = existing.route(archive, member, {'path': path}, ignored, direct)
    if reason:
        return reason
    classes = {
        'libc++-noexcept.a': 'libcxx',
        'libc++abi-noexcept.a': 'libcxxabi',
        'libcompiler_rt.a': 'libcompiler_rt',
        'libc_optz.a': 'libc_optz',
        'libdlmalloc.a': 'libmalloc',
        'libnoexit.a': 'libnoexit',
        'libstubs.a': 'libstubs',
    }
    name = classes.get(archive)
    if name is None:
        raise ValueError('No Emscripten build class for ' + archive)
    body = class_body(source, name)
    filename = PurePosixPath(path).name
    if archive == 'libc++-noexcept.a':
        valid = (path.startswith('system/lib/libcxx/src/')
                 and "src_glob = '**/*.cpp'" in body
                 and filename not in assigned_lists(body, 'src_glob_exclude')[0])
    elif archive == 'libc++abi-noexcept.a':
        valid = (path.startswith('system/lib/libcxxabi/src/')
                 and filename in set().union(*map(set, assigned_lists(body, 'filenames')))
                 and (filename != 'cxa_noexception.cpp' or 'case Exceptions.NONE:' in body))
    elif archive == 'libcompiler_rt.a':
        builtins = (path.startswith('system/lib/compiler-rt/lib/builtins/')
                    and "src_files = glob_in_path(src_dir, '*.c', excludes=excludes)" in body
                    and filename not in assigned_lists(body, 'excludes')[0])
        explicit = (path.startswith('system/lib/compiler-rt/')
                    and "path='system/lib/compiler-rt'" in body
                    and filename in set().union(*map(set, assigned_lists(body, 'filenames'))))
        valid = builtins or explicit
    elif archive == 'libc_optz.a':
        valid = (path.startswith(('system/lib/libc/', 'system/lib/libc/musl/src/math/'))
                 and filename in set().union(*map(set, assigned_lists(body, 'filenames')))
                 and 'def get_libcall_files(self):' in body)
    elif archive == 'libdlmalloc.a':
        valid = path == 'system/lib/dlmalloc.c' and "'dlmalloc': 'dlmalloc.c'" in body
    elif archive in ('libnoexit.a', 'libstubs.a'):
        valid = filename in assigned_lists(body, 'src_files')[0]
    if not valid:
        raise ValueError('Emscripten source absent from selected class rule: ' + path)
    return name + ': pinned source rule'


def map_routes(inputs):
    candidates = json.loads((HERE / 'source-candidates.json').read_text())
    archives = candidates['source_archives']
    sources = {family: source_files(inputs / value['name'], value['sha256'])
               for family, value in archives.items()}
    image = json.loads((HERE / 'image-source-comparison.json').read_text())
    image_rows = {(row['archive'], row['member'], row['source_path']): row
                  for row in image['candidate_comparisons']}
    path = HERE / 'map_emscripten_build_rules.py'
    import importlib.util
    spec = importlib.util.spec_from_file_location('pinned_emscripten_rules', path)
    existing = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(existing)
    source = sources['emscripten'][existing.RULE_PATH].decode('utf-8')
    if sha(source.encode()) != existing.RULE_SHA:
        raise ValueError('Pinned Emscripten source rule changed')
    ignored, direct = existing.source_rules(source)
    selected = []
    for row in candidates['members']:
        options = row['basename_candidates']
        if len(options) != 1:
            continue
        family = row['source_archive'].split('-', 1)[0]
        option = options[0]
        path = option['path']
        if sha(sources[family][path]) != option['sha256']:
            raise ValueError('Selected source digest changed: ' + path)
        record = {'archive': row['archive'], 'member': row['member'],
                  'source_path': path, 'source_sha256': option['sha256']}
        if family == 'graphviz':
            record['build_rules'] = graphviz_rule(path, row['archive'], sources[family])
        elif family == 'expat':
            record['build_rules'] = expat_rule(path, sources[family])
        elif family == 'emscripten':
            comparison = image_rows[(row['archive'], row['member'], path)]
            if comparison['equal'] is not True or comparison['image_sha256'] != option['sha256']:
                raise ValueError('Selected Emscripten source differs from compiler image: ' + path)
            record['rule'] = emscripten_rule(row['archive'], row['member'], path, source,
                                            existing, ignored, direct)
            record['image_layer'] = comparison['image_layer']
        else:
            raise ValueError('Unknown source family: ' + family)
        selected.append(record)
    if len(selected) != 382 or len({(row['archive'], row['member']) for row in selected}) != 382:
        raise ValueError('Unique-basename route census changed')
    return {'schema': 1, 'scope': 'Pinned build-rule corroboration for 382 single-basename linker leads; no object-byte or legal conclusion',
            'source_archives': archives, 'emscripten_rule_sha256': existing.RULE_SHA,
            'mapped': sorted(selected, key=lambda row: (row['archive'], row['member']))}


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--inputs', required=True, type=Path)
    parser.add_argument('--output', required=True, type=Path)
    args = parser.parse_args()
    result = map_routes(args.inputs)
    args.output.write_text(json.dumps(result, indent=2, sort_keys=True) + '\n')
    print(json.dumps({'mapped': len(result['mapped'])}))


if __name__ == '__main__':
    main()
