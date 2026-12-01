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
POV_NAME = 'gvrender_core_pov.c'
POV_PATH = 'graphviz-16.0.0/plugin/core/' + POV_NAME
REPLACED = {POV_NAME, 'xlabels.c', 'xlabels.h', 'spatial.c', 'spatial.h', 'Makefile.am', 'Makefile.in'}
REMOVED = {'index.c', 'index.h', 'node.c', 'node.h', 'rectangle.c', 'rectangle.h', 'split.q.c', 'split.q.h'}


def digest(data):
    return hashlib.sha256(data).hexdigest()


def apply(upstream, source, destination):
    archive = upstream.read_bytes()
    patch = json.loads((source/'patch.json').read_text())
    if (digest(archive) != patch['original_sha256']
            or set(patch['changes']) != REPLACED or set(patch['removed']) != REMOVED):
        raise ValueError('Graphviz label source identities or scope differ')
    replacements = {name: (source/name).read_bytes() for name in REPLACED}
    if any(digest(body) != patch['changes'][name]['replacement'] for name, body in replacements.items()):
        raise ValueError('Graphviz label replacement differs')
    with tarfile.open(fileobj=io.BytesIO(archive), mode='r:gz') as original:
        names = original.getnames()
        if len(set(names)) != len(names):
            raise ValueError('Repeated Graphviz source member')
        for rel in REPLACED | REMOVED:
            name = POV_PATH if rel == POV_NAME else PREFIX + rel
            expected = patch['removed'][rel] if rel in REMOVED else patch['changes'][rel]['original']
            if expected is None:
                if name in names:
                    raise ValueError('Unexpected existing Graphviz source: '+name)
            else:
                member = original.getmember(name)
                if not member.isfile() or digest(original.extractfile(member).read()) != expected:
                    raise ValueError('Graphviz source differs: '+name)
        with destination.open('xb') as raw, gzip.GzipFile(filename='',fileobj=raw,mode='wb',mtime=0) as gz:
            with tarfile.open(fileobj=gz,mode='w',format=tarfile.PAX_FORMAT) as out:
                for member in original:
                    rel = POV_NAME if member.name == POV_PATH else member.name.removeprefix(PREFIX)
                    if rel in REMOVED:
                        continue
                    if rel in replacements:
                        data = replacements.pop(rel)
                        member.size = len(data)
                        out.addfile(member, io.BytesIO(data))
                    else:
                        out.addfile(member, original.extractfile(member) if member.isfile() else None)
                for rel,data in sorted(replacements.items()):
                    member = tarfile.TarInfo(PREFIX+rel)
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
