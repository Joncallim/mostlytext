#!/usr/bin/env python3
"""Replay the supported-domain Goja integer-power comparison with pinned Go."""

import argparse
import hashlib
import json
import os
from pathlib import Path
import shutil
import subprocess
import tempfile
import zipfile

HERE = Path(__file__).resolve().parent


def sha(data):
    return hashlib.sha256(data).hexdigest()


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('go', type=Path)
    parser.add_argument('original_goja_zip', type=Path)
    args = parser.parse_args()
    records = json.loads((HERE / 'module-overrides.json').read_bytes())
    pin = next(item for item in records if item['id'] == 'goja')
    if sha(args.original_goja_zip.read_bytes()) != pin['zip_sha256']:
        raise ValueError('Unexpected original Goja archive')
    name = 'ipow.go'
    with zipfile.ZipFile(args.original_goja_zip) as source:
        old = source.read(f"{pin['module']}@{pin['version']}/{name}")
    current = (HERE / name).read_bytes()
    if sha(old) != pin['files'][name] or sha(current) != pin['replacements'][name]:
        raise ValueError('Integer-power source receipt differs')
    env = dict(os.environ, GOWORK='off', GOPROXY='off', GOSUMDB='off', GOTOOLCHAIN='local', GOENV='off')
    with tempfile.TemporaryDirectory() as directory:
        stage = Path(directory)
        (stage / 'legacy.go').write_bytes(old.replace(b'package goja', b'package main', 1)
                                        .replace(b'func ipow(', b'func legacy(', 1))
        (stage / 'current.go').write_bytes(current.replace(b'package goja', b'package main', 1))
        shutil.copyfile(HERE / 'ipow-compare.go', stage / 'compare.go')
        output = subprocess.check_output([str(args.go.resolve()), 'run', 'compare.go', 'legacy.go', 'current.go'],
                                         cwd=stage, env=env, text=True)
    if output.strip() != '547568 comparisons, 0 differences':
        raise ValueError(output)
    print(output, end='')


if __name__ == '__main__':
    main()
