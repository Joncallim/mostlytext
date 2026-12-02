#!/usr/bin/env python3
"""Replay the final Emscripten JavaScript assembly for the active Graphviz backend."""

import argparse
import gzip
import hashlib
import io
import json
from pathlib import Path
import tarfile


BACKEND_SHA256 = 'd2e0ce287c5f37120b9b8f98850fe95b77c40d7fff956c4c5c76c14124dd5c41'
WASM_MARKER = b'"<<< WASM_BINARY_DATA >>>"'
BODY_MARKER = b'"<<< INNER_JS_CODE >>>"'


def sha(payload):
    return hashlib.sha256(payload).hexdigest()


def substitute(payload, marker, value):
    if payload.count(marker) != 1:
        raise ValueError(f'Unexpected Graphviz compiler placeholder: {marker!r}')
    return payload.replace(marker, value)


def verify_stages(evidence, reader_notice):
    receipt = json.loads((evidence / 'js-emission.json').read_bytes())
    if receipt['backend_sha256'] != BACKEND_SHA256:
        raise ValueError('Generated JavaScript receipt differs from the active Graphviz backend')
    stages = {}
    for name in ('original', 'postclean', 'factory'):
        stage = gzip.decompress((evidence / f'js-emission-{name}.js.gz').read_bytes())
        if sha(stage) != receipt['stages'][name]['sha256']:
            raise ValueError(f'Graphviz compiler stage differs: {name}')
        stages[name] = stage
    loader = stages['original'].split(b'// include: web_or_worker_shell_read.js\n', 1)[1]
    loader = loader.split(b'// end include: web_or_worker_shell_read.js\n', 1)[0]
    expected = loader[:loader.index(b'*/') + 2] + b'\n'
    if expected != reader_notice or sha(expected) != receipt['reader']['notice_sha256']:
        raise ValueError('Graphviz Web Worker reader notice differs from the emitted original')
    if b'await fetch(url,{credentials:"same-origin"})' not in stages['postclean']:
        raise ValueError('Graphviz Web Worker reader is absent after optimization')
    return receipt, stages


def verify_source(evidence, source, reader_notice):
    receipt, _ = verify_stages(evidence, reader_notice)
    generated_data = json.loads((evidence / 'generated-data.json').read_bytes())
    if receipt['decoded_wasm']['sha256'] != generated_data['wasm_sha256']:
        raise ValueError('Graphviz emitted WebAssembly differs from the generated data receipt')
    reader = receipt['reader']
    if reader['member'] != 'src/web_or_worker_shell_read.js':
        raise ValueError('Unexpected Graphviz Web Worker reader source member')
    with tarfile.open(fileobj=io.BytesIO(source)) as archive:
        name = 'emscripten-263db4cffa6f9fc2ec514a70abac81362ea41849/' + reader['member']
        body = archive.extractfile(name).read()
    if sha(body) != reader['source_sha256'] or not body.startswith(reader_notice):
        raise ValueError('Graphviz Web Worker reader source differs from the pinned SDK')


def verify(evidence, backend, reader_notice):
    receipt, stages = verify_stages(evidence, reader_notice)
    if sha(backend) != BACKEND_SHA256:
        raise ValueError('Generated JavaScript differs from the active Graphviz backend')
    start, end = receipt['wasm_literal_byte_range']
    if not (0 < start < end < len(backend)):
        raise ValueError('Invalid Graphviz WebAssembly literal range')
    literal = backend[start:end]
    before = b'function findWasmBinary(){return binaryDecode('
    if not backend[:start].endswith(before) or backend[end:end + 2] != b')}':
        raise ValueError('Graphviz WebAssembly literal is outside the recorded loader')
    body = substitute(stages['postclean'], WASM_MARKER, literal)
    wrapped = substitute(stages['factory'], BODY_MARKER, body)
    for placeholder, expansion in (
        (b'EMSCRIPTEN$IMPORT$META', b'import.meta'),
        (b'EMSCRIPTEN$AWAIT$IMPORT', b'await import'),
        (b'EMSCRIPTEN$AWAIT(', b'await ('),
    ):
        wrapped = wrapped.replace(placeholder, expansion)
    if wrapped != backend:
        raise ValueError('Final Graphviz JavaScript replay differs')


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--backend', type=Path, required=True)
    parser.add_argument('--notice', type=Path, required=True)
    parser.add_argument('--evidence', type=Path, default=Path(__file__).resolve().parent)
    args = parser.parse_args()
    backend = args.backend.read_bytes()
    verify(args.evidence, backend, args.notice.read_bytes())
    print(f'Graphviz backend JavaScript replay matched all {len(backend):,} bytes')


if __name__ == '__main__':
    main()
