#!/usr/bin/env python3
"""Construct the Graphviz source archive for the static label index build."""
import argparse
import gzip
import hashlib
import io
import json
from pathlib import Path
import tarfile

PREFIX = 'graphviz-16.0.0/lib/label/'
CYLINDER_SOURCE = 'graphviz-16.0.0/lib/common/shapes.c'
CYLINDER_START = b'/* cylinder:\n * Code based on PostScript version by Brandon Rhodes.'
CYLINDER_END = b'static const char *side_port[]'
OBSTACLE_ROUTE_SOURCE = 'graphviz-16.0.0/lib/pathplan/shortestpth.c'
OBSTACLE_ROUTE_START = b'static const COORD unseen'
OBSTACLE_ROUTE_END = b'/* makePath:'
EXTRA_PATHS = {
    'common-HTMLlat1.ent': 'lib/common/HTMLlat1.ent',
    'common-HTMLspecial.ent': 'lib/common/HTMLspecial.ent',
    'common-HTMLsymbol.ent': 'lib/common/HTMLsymbol.ent',
    'common-Makefile.am': 'lib/common/Makefile.am',
    'common-Makefile.in': 'lib/common/Makefile.in',
    'common-entities.html': 'lib/common/entities.html',
    'demo-HTMLlat1.ent': 'tclpkg/gdtclft/demo/HTMLlat1.ent',
    'demo-HTMLspecial.ent': 'tclpkg/gdtclft/demo/HTMLspecial.ent',
    'demo-HTMLsymbol.ent': 'tclpkg/gdtclft/demo/HTMLsymbol.ent',
    'demo-Makefile.am': 'tclpkg/gdtclft/demo/Makefile.am',
    'demo-Makefile.in': 'tclpkg/gdtclft/demo/Makefile.in',
    'demo-entities.html': 'tclpkg/gdtclft/demo/entities.html',
    'entities.py': 'lib/common/entities.py',
    'entities.tcl': 'tclpkg/gdtclft/demo/entities.tcl',
    'graphviz.spec': 'graphviz.spec',
    'graphviz.spec.fedora': 'redhat/graphviz.spec.fedora',
    'graphviz.spec.fedora.in': 'redhat/graphviz.spec.fedora.in',
    'graphviz.spec.rhel': 'redhat/graphviz.spec.rhel',
    'xml.c': 'lib/util/xml.c',
    'neatogen-neatoprocs.h': 'lib/neatogen/neatoprocs.h',
    'neatogen-neato.h': 'lib/neatogen/neato.h',
    'neatogen-matinv.c': 'lib/neatogen/matinv.c',
    'neatogen-lu.c': 'lib/neatogen/lu.c',
    'neatogen-circuit.c': 'lib/neatogen/circuit.c',
    'neatogen-Makefile.in': 'lib/neatogen/Makefile.in',
    'neatogen-Makefile.am': 'lib/neatogen/Makefile.am',
}
PATCH_PATHS = {name: 'graphviz-16.0.0/' + relative for name, relative in EXTRA_PATHS.items()}
PATCH_PATHS['gvrender_core_pov.c'] = 'graphviz-16.0.0/plugin/core/gvrender_core_pov.c'
PATCH_FILES = {value: name for name, value in PATCH_PATHS.items()}
REMOVED = {'index.c', 'index.h', 'node.c', 'node.h', 'rectangle.c', 'rectangle.h', 'split.q.c', 'split.q.h',
           'common-entities.html', 'demo-entities.html',
           'neatogen-lu.c', 'neatogen-matinv.c'}
REPLACED = {'xlabels.c', 'xlabels.h', 'spatial.c', 'spatial.h', 'Makefile.am', 'Makefile.in'}
REPLACED.update(set(PATCH_PATHS) - REMOVED)


def digest(data):
    return hashlib.sha256(data).hexdigest()


def apply(upstream, source, destination):
    archive = upstream.read_bytes()
    patch = json.loads((source/'patch.json').read_text())
    if (digest(archive) != patch['original_sha256']
            or set(patch['changes']) != REPLACED or set(patch['removed']) != REMOVED
            or patch['overlay_paths'] != EXTRA_PATHS):
        raise ValueError('Graphviz label source identities or scope differ')
    replacements = {name: (source/name).read_bytes() for name in REPLACED}
    if any(digest(body) != patch['changes'][name]['replacement'] for name, body in replacements.items()):
        raise ValueError('Graphviz label replacement differs')
    with tarfile.open(fileobj=io.BytesIO(archive), mode='r:gz') as original:
        names = original.getnames()
        if len(set(names)) != len(names):
            raise ValueError('Repeated Graphviz source member')
        for rel in REPLACED | REMOVED:
            name = PATCH_PATHS.get(rel, PREFIX + rel)
            expected = patch['removed'][rel] if rel in REMOVED else patch['changes'][rel]['original']
            if expected is None:
                if name in names:
                    raise ValueError('Unexpected existing Graphviz source: '+name)
            else:
                member = original.getmember(name)
                if not member.isfile() or digest(original.extractfile(member).read()) != expected:
                    raise ValueError('Graphviz source differs: '+name)
        cylinder = patch.get('cylinder')
        cylinder_body = None
        if cylinder is not None:
            body = original.extractfile(CYLINDER_SOURCE).read()
            fragment = (source / 'cylinder.inc').read_bytes()
            if (digest(body) != cylinder['original']
                    or digest(fragment) != cylinder['fragment']
                    or body.count(CYLINDER_START) != 1 or body.count(CYLINDER_END) != 1):
                raise ValueError('Graphviz cylinder source differs')
            before, _, legacy = body.partition(CYLINDER_START)
            _, boundary, after = legacy.partition(CYLINDER_END)
            if not boundary:
                raise ValueError('Graphviz cylinder source boundary differs')
            cylinder_body = before + fragment + b"\n" + boundary + after
            if digest(cylinder_body) != cylinder['replacement']:
                raise ValueError('Graphviz cylinder replacement differs')
        route_body = None
        if 'obstacle_route' in patch:
            route = patch['obstacle_route']
            body = original.extractfile(OBSTACLE_ROUTE_SOURCE).read()
            fragment = (source / 'obstacle-shortest-path.inc').read_bytes()
            if (digest(body) != route['original']
                    or digest(fragment) != route['fragment']
                    or body.count(OBSTACLE_ROUTE_START) != 1 or body.count(OBSTACLE_ROUTE_END) != 1):
                raise ValueError('Graphviz obstacle route source differs')
            start = body.index(OBSTACLE_ROUTE_START)
            end = body.index(OBSTACLE_ROUTE_END, start)
            route_body = body[:start] + fragment + b'\n' + body[end:]
            if digest(route_body) != route['replacement']:
                raise ValueError('Graphviz obstacle route replacement differs')
        with destination.open('xb') as raw, gzip.GzipFile(filename='',fileobj=raw,mode='wb',mtime=0) as gz:
            with tarfile.open(fileobj=gz,mode='w',format=tarfile.PAX_FORMAT) as out:
                for member in original:
                    rel = PATCH_FILES.get(member.name, member.name.removeprefix(PREFIX))
                    if rel in REMOVED:
                        continue
                    if member.name == CYLINDER_SOURCE and cylinder_body is not None:
                        member.size = len(cylinder_body)
                        out.addfile(member, io.BytesIO(cylinder_body))
                    elif member.name == OBSTACLE_ROUTE_SOURCE and route_body is not None:
                        member.size = len(route_body)
                        out.addfile(member, io.BytesIO(route_body))
                    elif rel in replacements:
                        data = replacements.pop(rel)
                        member.size = len(data)
                        out.addfile(member, io.BytesIO(data))
                    else:
                        out.addfile(member, original.extractfile(member) if member.isfile() else None)
                for rel,data in sorted(replacements.items()):
                    member = tarfile.TarInfo(PATCH_PATHS.get(rel, PREFIX + rel))
                    member.size = len(data)
                    member.mode = 0o644
                    out.addfile(member, io.BytesIO(data))
    return digest(destination.read_bytes())


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    for field in ('upstream','source','destination'):
        parser.add_argument(field, type=Path)
    args = parser.parse_args()
    print(apply(args.upstream,args.source,args.destination))
