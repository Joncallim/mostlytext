#!/usr/bin/env python3
"""Make a disposable Go 1.27.5 SDK copy with the preferred-source files of revision 10.

usage: install_d2_go_sdk_files.py GO_ROOT GO_SOURCE_ARCHIVE BROWSER_REPLAY OUTPUT

GO_ROOT is an official Go 1.27.5 distribution (the directory above bin/go).
GO_SOURCE_ARCHIVE is preferred-source/go1.27.5-mostlytext.tar.gz and
BROWSER_REPLAY is preferred-source/browser-replay.json. Each listed SDK file is
checked against its official hash, replaced with the archive member and checked
again. OUTPUT must not exist.
"""

import hashlib
import json
import shutil
import sys
import tarfile
from pathlib import Path


def sha(data):
    return hashlib.sha256(data).hexdigest()


def main(go_root, archive, replay, output):
    go_root, output = Path(go_root), Path(output)
    records = json.loads(Path(replay).read_bytes())['go_sdk_files']
    if sha(Path(archive).read_bytes()) != json.loads(Path(replay).read_bytes())['go_source_sha256']:
        raise SystemExit('Go source archive differs from browser-replay.json')
    shutil.copytree(go_root, output, symlinks=True)
    with tarfile.open(archive, 'r:gz') as source:
        for record in records:
            member = record['path']
            target = output / member.removeprefix('go/')
            if sha(target.read_bytes()) != record['upstream_sha256']:
                raise SystemExit(f'SDK file is not the official Go 1.27.5 file: {member}')
            body = source.extractfile(member).read()
            if sha(body) != record['replacement_sha256']:
                raise SystemExit(f'archive member differs from browser-replay.json: {member}')
            target.chmod(0o644)
            target.write_bytes(body)
            print(record['replacement_sha256'], member)


if __name__ == '__main__':
    if len(sys.argv) != 5:
        raise SystemExit(__doc__)
    main(*sys.argv[1:])
