#!/usr/bin/env python3
"""Resolve the active Graphviz and Expat project compiler prerequisites."""

import argparse
from collections import Counter, defaultdict
import gzip
import hashlib
import io
import json
from pathlib import Path, PurePosixPath
import posixpath
import re
import tarfile

CAPTURE_SHA = 'f39777a7fdaed9d1106f84a83ab49f63226091d7e883620d4b84e7771cd7cd6c'
VIZ_RULE_SHA = 'a6cedd25cfca1986fa9e5efbf4f42d53d672a01a9dce98b6e9e632324da15f40'
GRAPHVIZ_TAR_SHA = '8abe6291c8bd33567cb5bd53bf426275c3332123987cb1be24b7dbff2fd4c051'
EXPAT_SHA = 'b8ece2437692dad44d851c4532723390a5a330990007706be9c8d2b90d294f36'
VIZ_C_SHA = '98a136782d13a293f2ecea4f5f7e0dbf7f5ee34ccc7c5d1da6cb07cfad7d1492'
SYSTEM_PREFIXES = ('/emsdk/upstream/', '/sdk-capture-cache/sysroot/include/')
PREFIX_HEADERS = {
    '/prefix/include/expat.h': 'expat/lib/expat.h',
    '/prefix/include/expat_external.h': 'expat/lib/expat_external.h',
    '/prefix/include/graphviz/arith.h': 'graphviz/lib/common/arith.h',
    '/prefix/include/graphviz/cdt.h': 'graphviz/lib/cdt/cdt.h',
    '/prefix/include/graphviz/cgraph.h': 'graphviz/lib/cgraph/cgraph.h',
    '/prefix/include/graphviz/geom.h': 'graphviz/lib/common/geom.h',
    '/prefix/include/graphviz/gvc.h': 'graphviz/lib/gvc/gvc.h',
    '/prefix/include/graphviz/gvcext.h': 'graphviz/lib/gvc/gvcext.h',
    '/prefix/include/graphviz/gvplugin.h': 'graphviz/lib/gvc/gvplugin.h',
    '/prefix/include/graphviz/pathgeom.h': 'graphviz/lib/pathplan/pathgeom.h',
    '/prefix/include/graphviz/textspan.h': 'graphviz/lib/common/textspan.h',
    '/prefix/include/graphviz/types.h': 'graphviz/lib/common/types.h',
    '/prefix/include/graphviz/usershape.h': 'graphviz/lib/common/usershape.h',
}
CONFIG_INPUTS = {
    'graphviz/config.h': ('config.h.in', 'configure', 'configure.ac'),
    'expat/expat_config.h': ('expat_config.h.in', 'configure', 'configure.ac'),
}
CONFIG_OUTPUTS = {
    'graphviz/config.h': ('graphviz-config.h', '8c42307825c680bab30eec695b8068015897b54c18f005d5e4a31d4727ffd6b0'),
    'expat/expat_config.h': ('expat-config.h', '3293bfca0372dc67f24afe62f6c9ce2ef4453101c1db462ac4c88263fc17ab3f'),
}
CONFIG_CAPTURE = {
    'url': 'https://github.com/Joncallim/mostlytext/actions/runs/46927399889',
    'artifact_id': 15631482592,
    'source_head': 'a58b5b9d343ca194e8283a61a07e3b2093af600c',
    'backend_sha256': '897b19098268daa8aa44ed93062fcc90816a1f72b137b229f520f556100cb471',
    'backend_map_sha256': '78241c2b7bcf80360eac83b73142ec56118e39e8afe528b4633fd3faa1b08a0b',
    'why_extract_sha256': 'f30c3951efdc33256c05e34e6f61ad17fbbce5149e702b19d61e50927816371d',
}


def sha(body):
    return hashlib.sha256(body).hexdigest()


def require(condition, message):
    if not condition:
        raise ValueError(message)


def archive_files(body, prefix, wanted):
    result = {}
    with tarfile.open(fileobj=io.BytesIO(body)) as source:
        for entry in source:
            if not entry.name.startswith(prefix + '/'):
                continue
            path = entry.name.removeprefix(prefix + '/')
            if path in wanted:
                require(entry.isfile() and path not in result, f'Invalid source member: {path}')
                result[path] = source.extractfile(entry).read()
    require(result.keys() == wanted, f'Missing source members: {sorted(wanted - result.keys())}')
    return result


def dependencies(body):
    first_line = re.sub(rb'\\\r?\n', b' ', body).splitlines()[0]
    target, colon, inputs = first_line.partition(b':')
    require(bool(target and colon and inputs), 'Missing primary compiler dependency rule')
    return inputs.decode('utf-8').split()


def capture(folder):
    capture_dir = folder / 'installed-header-capture'
    dep_archive = (capture_dir / 'automake-deps.tar.gz').read_bytes()
    viz_rule = (capture_dir / 'viz-active.d').read_bytes()
    require(sha(dep_archive) == CAPTURE_SHA and sha(viz_rule) == VIZ_RULE_SHA, 'Project compiler capture differs')
    compiled = defaultdict(set)
    installed = defaultdict(set)
    aliases = set()
    rules = set()

    def record(owner, base, body):
        require(owner not in rules, f'Duplicate compiler rule: {owner}')
        rules.add(owner)
        for dependency in dependencies(body):
            if dependency.startswith(SYSTEM_PREFIXES):
                continue  # Bound by the installed compiler and SDK checks.
            if dependency.startswith('/'):
                require(dependency in PREFIX_HEADERS, f'Unknown installed dependency: {dependency}')
                source = PREFIX_HEADERS[dependency]
                installed[source].add(dependency)
                aliases.add(dependency)
            else:
                source = posixpath.normpath(posixpath.join(base, dependency))
                require(source.startswith(('graphviz/', 'expat/', 'viz/')),
                        f'Invalid project compiler dependency: {source}')
            compiled[source].add(owner)

    with tarfile.open(fileobj=io.BytesIO(dep_archive)) as archive:
        for entry in archive:
            rule = PurePosixPath(entry.name)
            require(entry.isfile() and rule.parent.name == '.deps' and '..' not in rule.parts
                    and rule.parts[0] in ('graphviz', 'expat') and rule.suffix == '.Plo' and entry.size <= 512 * 1024,
                    f'Unexpected dependency member: {entry.name}')
            record(entry.name, str(rule.parent.parent), archive.extractfile(entry).read())
    record('viz-active.d', 'viz', viz_rule)
    require(len(rules) == 267 and aliases == PREFIX_HEADERS.keys(), 'Project compiler capture scope differs')
    return compiled, installed


def verify(folder, graphviz, expat, viz_c):
    with gzip.GzipFile(fileobj=io.BytesIO(graphviz)) as raw:
        require(hashlib.file_digest(raw, 'sha256').hexdigest() == GRAPHVIZ_TAR_SHA, 'Graphviz source tar differs')
    require(sha(expat) == EXPAT_SHA and sha(viz_c) == VIZ_C_SHA, 'Expat or Viz source bytes differ')
    compiled, installed = capture(folder)
    wanted = defaultdict(set)
    for path in compiled.keys() - CONFIG_INPUTS.keys() - {'viz/viz.c'}:
        project, _, relative = path.partition('/')
        wanted[project].add(relative)
    for path, names in CONFIG_INPUTS.items():
        wanted[path.partition('/')[0]].update(names)
    for source in PREFIX_HEADERS.values():
        project, _, relative = source.partition('/')
        makefile = str(PurePosixPath(relative).with_name('Makefile.am'))
        wanted[project].add(makefile)

    sources = {
        'graphviz': archive_files(graphviz, 'graphviz-16.0.0', wanted['graphviz']),
        'expat': archive_files(expat, 'expat-2.8.4', wanted['expat']),
        'viz': {'viz.c': viz_c},
    }
    for source in PREFIX_HEADERS.values():
        project, _, relative = source.partition('/')
        makefile = str(PurePosixPath(relative).with_name('Makefile.am'))
        directive = 'pkginclude_HEADERS' if project == 'graphviz' else 'include_HEADERS'
        name = PurePosixPath(relative).name
        declarations = re.sub(rb'\\\r?\n', b' ', sources[project][makefile]).decode()
        match = re.search(rf'(?m)^\s*{directive}\s*=([^\n]*)', declarations)
        require(bool(match and name in match[1].split()), f'No archive install rule for {source}')

    rows = []
    generated = {}
    for path, rules in sorted(compiled.items()):
        project, _, relative = path.partition('/')
        if path in CONFIG_INPUTS:
            name, expected = CONFIG_OUTPUTS[path]
            body = (folder / 'generated-configs' / name).read_bytes()
            require(sha(body) == expected, f'Generated compiler configuration differs: {path}')
            generated[path] = {
                'compiler_rules': len(rules),
                'recipe_inputs': {name: sha(sources[project][name]) for name in CONFIG_INPUTS[path]},
                'output': {'name': name, 'bytes': len(body), 'sha256': expected},
            }
            continue
        body = sources[project][relative]
        rows.append((path, len(body), sha(body), len(rules), ','.join(sorted(installed.get(path, ())))))
    counts = dict(Counter(row[0].partition('/')[0] for row in rows))
    require(counts == {'expat': 25, 'graphviz': 456, 'viz': 1} and set(generated) == CONFIG_INPUTS.keys(),
            f'Compiled source ledger scope differs: {counts}')
    ledger = 'path\tbytes\tsha256\trules\tinstalled_path\n' + ''.join(
        '\t'.join(map(str, row)) + '\n' for row in rows)
    receipt = {
        'compile_rules': 267, 'source_inputs': counts, 'installed_aliases': len(PREFIX_HEADERS),
        'generated_configuration_inputs': generated, 'ledger_sha256': sha(ledger.encode()),
        'configuration_capture': CONFIG_CAPTURE,
    }
    return ledger.encode(), receipt


def verify_ortho_origin(folder, ledger, link_map, renderer_sha, notice):
    origin = json.loads((folder / 'ortho-origin.json').read_bytes())
    runtime_data = (folder / 'ortho-runtime.json').read_bytes()
    runtime = json.loads(runtime_data)
    require(runtime['renderer_sha256'] == renderer_sha and sha(runtime_data) == origin['runtime_receipt_sha256'],
            'Orthogonal Graphviz runtime evidence differs')
    require(sha(link_map) == origin['active_link_map_sha256'], 'Orthogonal Graphviz link evidence differs')
    pattern = rb'/prefix/lib/libgvc[.]a\(trapezoid[.]o\):\(([^)]+)\)'
    symbols = sorted({value.decode() for value in re.findall(pattern, link_map)})
    require(symbols == origin['active_link_symbols'] and 'construct_trapezoids' in symbols,
            'Orthogonal Graphviz link symbols differ')
    rows = [line.split('\t') for line in ledger.decode().splitlines()[1:]]
    inputs = {path: {'bytes': int(size), 'sha256': digest} for path, size, digest, *_ in rows}
    for path, record in origin['graphviz_inputs'].items():
        require(inputs.get(path) == record, f'Orthogonal Graphviz source differs: {path}')
    require(sha(notice) == origin['graphics_gems_files']['README']['sha256'],
            'Graphics Gems V author dedication differs')



def verify_archived_ast_origin(folder, ledger, traces, notice):
    origin = json.loads((folder / 'ast-source-only.json').read_bytes())
    rows = [line.split('\t') for line in ledger.decode().splitlines()[1:]]
    archived_source = next(({'bytes': int(size), 'sha256': digest}
                            for path, size, digest, *_ in rows
                            if path == 'graphviz/lib/ast/strmatch.c'), None)
    require(archived_source == origin['graphviz'], 'Archived Graphviz shell matcher differs')
    require(traces.keys() == origin['link_record'].keys(), 'Graphviz shell-matcher traces are incomplete')
    symbols = rb'libast|libexpr|libgvpr|strmatch|strgrpmatch|exeval|exparse'
    for name, body in traces.items():
        require({'bytes': len(body), 'sha256': sha(body)} == origin['link_record'][name],
                'Graphviz shell matcher link evidence differs')
        require(re.search(symbols, body, re.I) is None, 'Graphviz shell matcher is in the active link')
    require({'bytes': len(notice), 'sha256': sha(notice)} == origin['reference_license'],
            'AT&T AST source terms differ')


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('graphviz', type=Path, help='active wrapper-context Graphviz archive')
    parser.add_argument('expat', type=Path, help='pinned Expat archive')
    parser.add_argument('viz_c', type=Path, help='pinned Viz wrapper C source')
    args = parser.parse_args()
    folder = Path(__file__).resolve().parent
    ledger, receipt = verify(folder, args.graphviz.read_bytes(), args.expat.read_bytes(), args.viz_c.read_bytes())
    require(ledger == (folder / 'project-inputs.tsv').read_bytes(), 'Active project source ledger differs')
    require(receipt == json.loads((folder / 'project-inputs.json').read_bytes()), 'Project source receipt differs')
    print(json.dumps(receipt, indent=2, sort_keys=True))


if __name__ == '__main__':
    main()
