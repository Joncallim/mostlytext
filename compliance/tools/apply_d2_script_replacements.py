#!/usr/bin/env python3
"""Rebuild and apply the reviewed MathJax, Rough.js and Dagre source changes."""

import argparse
import hashlib
import json
from pathlib import Path
import shutil
import subprocess
import tarfile
import tempfile
import zipfile

ROOT = Path(__file__).resolve().parents[2]
EVIDENCE = ROOT / 'compliance/evidence/d2-script-correspondence'
LATEX = 'd2renderers/d2latex/'
DAGRE = 'd2layouts/d2dagrelayout/dagre.js'
ROUGH = 'd2renderers/d2sketch/rough.js'


def record(body):
    return {'bytes': len(body), 'sha256': hashlib.sha256(body).hexdigest()}


def checked_file(path, expected):
    if path.is_symlink() or path.stat().st_size != expected['bytes']:
        raise ValueError(f'Unexpected size or type for D2 input {path.name}')
    data = path.read_bytes()
    if record(data) != expected:
        raise ValueError(f'Unexpected content for D2 input {path.name}')
    return data


def expand(archive, destination):
    destination.mkdir()
    with tarfile.open(archive, 'r:gz') as package:
        members = package.getmembers()
        roots = {item.name.split('/', 1)[0] for item in members}
        names = [item.name for item in members]
        if len(roots) != 1 or len(set(names)) != len(names):
            raise ValueError(f'Unexpected archive structure: {archive.name}')
        package.extractall(destination, members=members, filter='data')
    return destination / roots.pop()


def bundle(entry, outfile, work, esbuild):
    subprocess.run([str(esbuild), entry, '--bundle', '--platform=browser', '--target=es2017',
                    '--format=iife', '--minify', '--legal-comments=inline', '--log-level=error',
                    '--metafile=' + outfile + '.inputs.json', '--outfile=' + outfile], cwd=work, check=True)
    return (work / outfile).read_bytes()


def brotli(data):
    command = '''const z=require('node:zlib'), data=require('node:fs').readFileSync(0);
    const raw=z.brotliCompressSync(data, {params:{[z.constants.BROTLI_PARAM_MODE]:z.constants.BROTLI_MODE_TEXT,
        [z.constants.BROTLI_PARAM_QUALITY]:11,[z.constants.BROTLI_PARAM_SIZE_HINT]:data.length}});
    if (!z.brotliDecompressSync(raw).equals(data)) throw Error('D2 Brotli roundtrip');
    process.stdout.write(raw);'''
    return subprocess.run(['node', '-e', command], input=data, capture_output=True, check=True).stdout


def replacement_bodies(source, evidence, inputs, esbuild):
    audit = json.loads((evidence / 'source.json').read_bytes())
    originals = {name: checked_file(source / name, pin['original']) for name, pin in audit['files'].items()}
    for name, expected in audit['archives'].items():
        checked_file(inputs / name, expected)
    if hashlib.sha256(esbuild.read_bytes()).hexdigest() != audit['esbuild']['sha256']:
        raise ValueError('D2 build requires the pinned esbuild executable')
    node_version = subprocess.check_output(['node', '-p', 'process.version + " " + process.versions.brotli'], text=True).strip()
    if node_version != audit['node'] + ' ' + audit['brotli']:
        raise ValueError('D2 script build requires the pinned Node and Brotli versions')

    with tempfile.TemporaryDirectory() as directory:
        work = Path(directory)
        modules = work / 'node_modules'
        modules.mkdir()
        for component, archive in (('mathjax-full', 'mathjax-full-3.2.2.tgz'),
                                   ('mhchemparser', 'mhchemparser-4.1.1.tgz')):
            package = expand(inputs / archive, work / component)
            package.rename(modules / component)
        shutil.copyfile(evidence / 'mathjax-entry.cjs', work / 'entry.cjs')
        maths = bundle('entry.cjs', 'mathjax.js', work, esbuild)
        math_inputs = json.loads((work / 'mathjax.js.inputs.json').read_bytes())['inputs']
        if (len(math_inputs) != 254 or any(name != 'entry.cjs' and not name.startswith(
                ('node_modules/mathjax-full/js/', 'node_modules/mhchemparser/')) for name in math_inputs)):
            raise ValueError('D2 MathJax build graph differs')

        rough = expand(inputs / 'rough-source-gitHead-35302b8f.tar.gz', work / 'rough')
        subprocess.run(['patch', '-s', '-p1'], input=(evidence / 'rough-path.patch').read_bytes(),
                       cwd=rough, check=True)
        shutil.copyfile(evidence / 'rough-entry.ts', rough / 'entry.ts')
        sketch = bundle('entry.ts', 'rough.js', rough, esbuild)

    pin = audit['dagre_function']
    dagre_old = originals[DAGRE]
    first, last = pin['offset'], pin['offset'] + pin['bytes']
    if hashlib.sha256(dagre_old[first:last]).hexdigest() != pin['sha256']:
        raise ValueError('D2 Dagre replacement range does not match its ancestor')
    dagre = dagre_old[:first] + (evidence / 'dagre-intersect.js').read_bytes().rstrip() + dagre_old[last:]
    output = {name: (evidence / Path(name).name).read_bytes()
              for name in originals if name.endswith('.go')}
    output.update({LATEX + 'mathjax.js': maths, LATEX + 'mathjax.js.br': brotli(maths),
                   LATEX + 'polyfills.js': None, ROUGH: sketch, DAGRE: dagre,
                   DAGRE + '.br': brotli(dagre), 'd2layouts/d2dagrelayout/NOTICE.txt': originals['d2layouts/d2dagrelayout/NOTICE.txt']})
    for name, body in output.items():
        if (record(body) if body is not None else None) != audit['files'][name]['current']:
            raise ValueError(f'D2 rebuilt script or patch differs: {name}')
    return output



def apply_module_overrides(source, evidence, modules):
    """Project the pinned Go inputs, omitting the three replaced source bodies."""
    variants = json.loads((evidence / 'module-overrides.json').read_bytes())
    outputs = {}
    replace = []
    for entry in variants:
        path = modules / entry['filename']
        if hashlib.sha256(path.read_bytes()).hexdigest() != entry['zip_sha256']:
            raise ValueError(f'D2 module archive differs: {path.name}')
        mod, version, identifier = entry['module'], entry['version'], entry['id']
        source_prefix = f'{mod}@{version}/'
        with zipfile.ZipFile(path) as upstream:
            for name, digest in entry['files'].items():
                original = upstream.read(source_prefix + name)
                if record(original)['sha256'] != digest:
                    raise ValueError(f'D2 module source differs: {mod}/{name}')
                replacement = entry['replacements'].get(name)
                body = original if replacement is None else (evidence / Path(name).name).read_bytes()
                if replacement is not None and record(body)['sha256'] != replacement:
                    raise ValueError(f'D2 module replacement differs: {mod}/{name}')
                outputs[source / 'module-overrides' / identifier / name] = body
        replace.append(f'replace {mod} => ./module-overrides/{identifier}\n')
    # The build paths have distinct main modules; the native bridge adds its own
    # equivalent directives relative to the staged D2 tree.
    go_mod = source / 'go.mod'
    contents = go_mod.read_text()
    if any('module-overrides/' + entry['id'] in contents for entry in variants):
        raise ValueError('D2 module replacements are already present')
    for path, data in outputs.items():
        path.parent.mkdir(parents=True, exist_ok=True)
        with path.open('xb') as output:
            output.write(data)
    go_mod.write_text(contents + ''.join('\n' + statement for statement in replace))


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('source', type=Path)
    parser.add_argument('--evidence', type=Path, default=EVIDENCE)
    parser.add_argument('--inputs', type=Path, required=True)
    parser.add_argument('--esbuild', type=Path, required=True)
    parser.add_argument('--module-zips', type=Path, help='Optional verified original module ZIPs for projecting replacements')
    args = parser.parse_args()
    output = replacement_bodies(args.source, args.evidence, args.inputs, args.esbuild.resolve())
    for name, data in output.items():
        path = args.source / name
        if data is None:
            path.unlink()
        else:
            path.write_bytes(data)
    if args.module_zips:
        apply_module_overrides(args.source, args.evidence, args.module_zips)
    print(f'Verified and applied {len(output)} D2 script source records')


if __name__ == '__main__':
    main()
