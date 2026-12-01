#!/usr/bin/env python3
"""Bind retained D2 JavaScript to publisher sources without executing it."""

import argparse
from collections import defaultdict
import hashlib
import json
from pathlib import Path
import re
import tarfile


D2 = '581c91096b62d644fb5168313142c836b7e68e74'
PACKAGE_IDS = (
    ('dagre', '0.8.5', 'LICENSE'),
    ('graphlib', '2.1.8', 'LICENSE'),
    ('lodash', '4.17.15', 'LICENSE'),
    ('browser-pack', '6.1.0', 'LICENSE'),
    ('roughjs', '4.0.4', 'LICENSE'),
    ('mathjax-full', '3.2.2', 'LICENSE'),
    ('mhchemparser', '4.1.1', 'LICENSE.txt'),
)
PATHS = (
    'd2layouts/d2dagrelayout/dagre.js',
    'd2layouts/d2dagrelayout/dagre.js.br',
    'd2layouts/d2dagrelayout/NOTICE.txt',
    'd2renderers/d2sketch/rough.js',
    'd2renderers/d2latex/mathjax.js',
    'd2renderers/d2latex/mathjax.js.br',
)


def identity(data):
    return {'bytes': len(data), 'sha256': hashlib.sha256(data).hexdigest()}


def require(condition, detail):
    if not condition:
        raise ValueError(detail)


def package_member(archive, name):
    member = archive.getmember('package/' + name)
    require(member.isfile() and member.size < 16 * 1024 * 1024, 'Unexpected publisher package member')
    return archive.extractfile(member).read()


def verify(source, packages):
    inputs = {path: (source / path).read_bytes() for path in PATHS}
    project = {}
    licences = {}
    archives = {}
    for name, version, licence in PACKAGE_IDS:
        archive = packages / f'{name}-{version}.tgz'
        with tarfile.open(archive) as package:
            manifest = json.loads(package_member(package, 'package.json'))
            require(manifest['name'] == name and manifest['version'] == version,
                    'Unexpected publisher package identity')
            licences[name] = package_member(package, licence)
        project[name] = {'version': version, 'licence_source': licence, 'licence': identity(licences[name]),
                         'url': f'https://registry.npmjs.org/{name}/-/{name}-{version}.tgz',
                         'archive': identity(archive.read_bytes())}
        archives[name] = archive
    with tarfile.open(archives['dagre']) as dagre:
        raw = package_member(dagre, 'dist/dagre.js')
        minified = package_member(dagre, 'dist/dagre.min.js')
    retained = inputs[PATHS[0]]
    old_lines = minified.splitlines()
    new_lines = retained.splitlines()
    require(len(old_lines) == len(new_lines), 'Dagre publisher bundle line count differs')
    comment_lines = []
    for number, (old, new) in enumerate(zip(old_lines, new_lines), 1):
        if old != new:
            require(old.lstrip().startswith((b'* ', b'// ')) and new.lstrip().startswith((b'* ', b'// ')),
                    f'Dagre changes executable bytes at line {number}')
            comment_lines.append(number)
    require(len(comment_lines) == 8, 'Dagre comment-only difference count changed')
    require(licences['dagre'].strip() in retained and licences['graphlib'] == licences['dagre'],
            'Dagre/Graphlib MIT text differs')
    with tarfile.open(archives['graphlib']) as graphlib:
        index = package_member(graphlib, 'index.js')
    graphlib_header = index[:index.index(b'*/') + 2]
    require(graphlib_header in retained and b'Redistribution' in graphlib_header,
            'Graphlib index file grant differs')
    licences['graphlib-index'] = graphlib_header + b'\n'
    with tarfile.open(archives['browser-pack']) as packing:
        prelude = package_member(packing, '_prelude.js').strip()
    require(raw.count(prelude) == 1, 'Browser Pack prelude differs')

    modules = {int(match[1]): match[2].strip() for match in re.finditer(
        rb'(\d+):\[function\(require,module,exports\)\{\n(.*?)\n\},(\{[^\n]*?\})\]', raw, re.S)}
    require(set(modules) == set(range(1, 289)), 'Dagre publisher Browserify module set differs')
    with tarfile.open(archives['lodash']) as lodash:
        sources = defaultdict(list)
        for member in lodash:
            if member.isfile() and member.name.startswith('package/') and member.name.endswith('.js'):
                sources[lodash.extractfile(member).read().strip()].append(member.name.removeprefix('package/'))
        free_global = package_member(lodash, '_freeGlobal.js').strip()
    lodash_modules = {}
    for number in range(51, 289):
        module = modules[number]
        if number == 158:
            require(module.startswith(b'(function (global){\n' + free_global + b'\n\n}).call(this,'),
                    'Lodash _freeGlobal differs inside Browserify wrapper')
            module = free_global
        matches = sources[module]
        require(matches, f'No exact Lodash module source for {number}')
        lodash_modules[str(number)] = {'paths': sorted(matches), **identity(module)}

    require(licences['roughjs'].splitlines()[2] in inputs[PATHS[3]], 'Rough.js copyright differs')
    with tarfile.open(archives['mhchemparser']) as chemistry:
        header = package_member(chemistry, 'src/mhchemParser.ts')[:1143]
    require(inputs[PATHS[4]].count(header) == 1, 'MathJax mhchem header differs')
    official_source = packages / 'MathJax-src-ad8f5c21cb810236551da8c6512ba733e67357ee.tar.gz'
    with tarfile.open(official_source) as mathjax:
        licence = mathjax.extractfile('MathJax-src-ad8f5c21cb810236551da8c6512ba733e67357ee/LICENSE').read()
        require(licence == licences['mathjax-full'], 'MathJax official source and package licence differ')
    return {
        'schema': 1,
        'd2_revision': D2,
        'd2_retained_files': {path: identity(data) for path, data in inputs.items()},
        'packages': project,
        'graphlib_index_header': identity(licences['graphlib-index']),
        'browser_pack_readable_dist_prelude': identity(prelude),
        'dagre_changed_comment_lines': comment_lines,
        'lodash_module_sources': lodash_modules,
        'mathjax_source': identity(official_source.read_bytes()),
        'mhchem_embedded_header': identity(header),
    }, licences


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('source', type=Path)
    parser.add_argument('packages', type=Path)
    args = parser.parse_args()
    print(json.dumps(verify(args.source, args.packages)[0], indent=2, sort_keys=True))
