#!/usr/bin/env python3
"""Build an offline file GOPROXY from a verified D2 source-review archive."""

import argparse
import hashlib
import io
import json
import tarfile
import zipfile
from pathlib import Path

CURRENT_OVERRIDES = {
    'original-review/modules/07/source.zip': 'go-colorful',
    'original-review/modules/08/source.zip': 'csscolorparser',
    'native-source/modules/goja/source.zip': 'goja',
}


def sha(data):
    return hashlib.sha256(data).hexdigest()


def write_new(path, body):
    path.parent.mkdir(parents=True, exist_ok=True)
    with path.open('xb') as stream:
        stream.write(body)



MODULE_PROJECTIONS = {
    'original-review/modules/05/source.zip': 'regexp2',
    'original-review/modules/06/source.zip': 'freetype',
    'native-source/modules/pprof/source.zip': 'pprof',
}


def projected_module_path(entry):
    return 'preferred-source/go-modules/' + MODULE_PROJECTIONS[entry] + '.zip'


def project_module(body, record):
    """Keep every source member except the reviewed non-build fixtures."""
    if sha(body) != record['zip_sha256']:
        raise ValueError('Pinned upstream Go module ZIP differs')
    root = f"{record['module']}@{record['version']}/"
    selected, excluded = record['selected'], record['excluded']
    if selected.keys() & excluded.keys():
        raise ValueError('Optional fixtures overlap selected Go module source')
    projection = io.BytesIO()
    with zipfile.ZipFile(io.BytesIO(body)) as source, zipfile.ZipFile(projection, 'w') as output:
        names = sorted(source.namelist())
        if (len(names) != len(set(names))
                or any(not name.startswith(root) or '..' in Path(name).parts for name in names)):
            raise ValueError('Unsafe module source projection')
        members = {name.removeprefix(root) for name in names}
        if not (selected.keys() | excluded.keys()) <= members:
            raise ValueError('Reviewed Go module member missing')
        for name in names:
            data = source.read(name)
            relative = name.removeprefix(root)
            identity = selected.get(relative) or excluded.get(relative)
            if identity and (len(data) != identity['bytes'] or sha(data) != identity['sha256']):
                raise ValueError(f'Reviewed Go module member differs: {relative}')
            if relative not in excluded:
                output.writestr(zipfile.ZipInfo(name), data)
    return projection.getvalue()


def read_seed_input(source, entry, projections, upstream):
    if entry not in projections:
        return source.extractfile(entry).read()
    name = MODULE_PROJECTIONS[entry] + '.zip'
    if upstream is None:
        raise ValueError(f'Missing --upstream-module-dir for {name}')
    path = upstream / name
    if not path.is_file():
        raise ValueError(f'Missing pinned upstream Go module ZIP: {name}')
    body = path.read_bytes()
    expected = source.extractfile(projected_module_path(entry)).read()
    if project_module(body, projections[entry]) != expected:
        raise ValueError('Offered Go projection differs from the pinned upstream ZIP')
    return body


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--archive', type=Path, required=True)
    parser.add_argument('--output', type=Path, required=True)
    parser.add_argument('--upstream-module-dir', type=Path,
                        help='verified original module ZIPs for the source projections')
    parser.add_argument('--include-native', action='store_true',
                        help='also seed the three Quick Look-only module ZIPs')
    args = parser.parse_args()
    if args.output.exists() and any(args.output.iterdir()):
        raise ValueError('output proxy must be empty')
    args.output.mkdir(parents=True, exist_ok=True)
    with tarfile.open(args.archive, 'r:gz') as source:
        members = source.getmembers()
        if any(not m.isfile() or m.name.startswith('/') or '..' in Path(m.name).parts for m in members):
            raise ValueError('unsafe source-review member')
        names = [m.name for m in members]
        if len(names) != len(set(names)):
            raise ValueError('duplicate source-review member')
        manifest = json.load(source.extractfile('manifest.json'))
        for row in manifest['files']:
            body = source.extractfile(row['path']).read()
            if len(body) != row['size'] or sha(body) != row['sha256']:
                raise ValueError('source-review manifest mismatch')
        rows = []
        seeds = []
        entries = [f'original-review/modules/{number:02}/source.zip' for number in range(1, 17)]
        if args.include_native:
            entries.extend(f'native-source/modules/{name}/source.zip'
                           for name in ('goja', 'pprof', 'sourcemap'))
        overrides = manifest.get('module_overrides', {})
        if overrides:
            if (overrides != CURRENT_OVERRIDES or set(overrides) & set(names)
                    or 'preferred-source/mostlytext-d2-source.tar.gz' not in names):
                raise ValueError('Unexpected D2 source override set')
            entries = [entry for entry in entries if entry not in overrides]
        projections = manifest.get('module_projections', {})
        if 'module_projections' in manifest and (
                projections.keys() != MODULE_PROJECTIONS.keys() or set(projections) & set(names)
                or any(projected_module_path(entry) not in names for entry in projections)):
            raise ValueError('Unexpected projected Go module set')
        for entry in entries:
            body = read_seed_input(source, entry, projections, args.upstream_module_dir)
            with zipfile.ZipFile(io.BytesIO(body)) as module_zip:
                files = module_zip.namelist()
                roots = {name.split('@', 1)[0] + '@' + name.split('@', 1)[1].split('/', 1)[0]
                         for name in files if '@' in name}
                if len(roots) != 1:
                    raise ValueError(f'{entry}: unexpected ZIP root')
                root = roots.pop()
                module, version = root.rsplit('@', 1)
                if any(name.startswith('/') or '..' in Path(name).parts or not name.startswith(root + '/')
                       for name in files):
                    raise ValueError(f'{entry}: unsafe ZIP path')
                mod_path = root + '/go.mod'
                mod = module_zip.read(mod_path) if mod_path in files else f'module {module}\n'.encode()
            escaped = ''.join('!' + char.lower() if char.isupper() else char for char in module)
            target = args.output / escaped / '@v'
            seeds.extend(((target / f'{version}.zip', body), (target / f'{version}.mod', mod),
                          (target / f'{version}.info', (json.dumps({'Version': version}) + '\n').encode())))
            rows.append({'module': module, 'version': version, 'zip_sha256': sha(body),
                         'mod_sha256': sha(mod)})
    for path, data in seeds:
        write_new(path, data)
    print(json.dumps({'source_archive_sha256': sha(args.archive.read_bytes()),
                      'module_count': len(rows), 'modules': rows}, indent=2))


if __name__ == '__main__':
    main()
