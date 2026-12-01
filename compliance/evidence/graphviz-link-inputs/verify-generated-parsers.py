#!/usr/bin/env python3
"""Verify exact Graphviz parser tables in historical and current renderer bytes."""

import argparse
import hashlib
import json
from pathlib import Path
import re
import struct
import tarfile

HISTORICAL_BUNDLE = 'compliance/evidence/viz-renderer-reproduction/historical-viz-global.js'
ROOT_PATH = 'MacDown2/Packages/MacDownKit/Sources/GraphvizRendering/Resources/viz-global.js'
EVIDENCE = 'compliance/evidence/graphviz-link-inputs'
NOTICE = 'compliance/licenses/renderer-build-bison-skeleton--NOTICE.txt'
GRAPHVIZ = '36a1de1aaf5a2023b14f95170a5f8f0b12522d1c305b517fc261966597050749'
VIZ = 'c857641af952c8f82ac7243917f8563959046e5cfc44d7e84eff9a2b470f5eab'
WASM = 'f33777bcb9d25f5d9a8181f1553dea793bff5e80a47ba0a7520ef9b7c6996078'
FLEX = '97fd685958d93be7f8dab939bb8161dbd6afb0718c63bfc337c24321aea44273'
PARSERS = (
    ('lib/cgraph/grammar.c', 'lib/cgraph/grammar.h', 'lib/cgraph/grammar.y',
     'libcgraph.a(grammar.o)', 'agread', 'aagparse'),
    ('lib/common/htmlparse.c', 'lib/common/htmlparse.h', 'lib/common/htmlparse.y',
     'libgvc.a(libcommon_C_la-htmlparse.o)', 'parseHTML', 'parseHTML'),
    ('lib/cgraph/scan.c', None, 'lib/cgraph/scan.l',
     'libcgraph.a(scan.o)', 'aaglex', 'aaglex'),
)
BISON_TABLES = {'yytranslate', 'yypact', 'yydefact', 'yytable', 'yycheck', 'yyr1', 'yyr2'}
FLEX_TABLES = {'yy_accept', 'yy_ec', 'yy_meta', 'yy_base', 'yy_def', 'yy_nxt', 'yy_chk'}
TYPES = {'yytype_int8': 'b', 'yytype_int16': 'h', 'flex_int16_t': 'h', 'YY_CHAR': 'B'}


def require(condition, message):
    if not condition:
        raise ValueError(message)


def sha(body):
    return hashlib.sha256(body).hexdigest()


def pinned(body, digest, label):
    require(sha(body) == digest, f'Digest mismatch for {label}')
    return body


def wasm_payload(wrapper):
    matches = re.findall(r"'(\\0asm(?:[^'\\]|\\.)*)'", wrapper.decode(), re.S)
    require(len(matches) == 1, 'Expected one shipped WASM literal')
    escapes = {'r': '\r', 'n': '\n', '\\': '\\', "'": "'", '0': '\0',
               'b': '\b', 'f': '\f', 't': '\t', 'v': '\v'}

    def unescape(match):
        token = match[1]
        return chr(int(token[1:], 16)) if len(token) == 3 else escapes[token]

    literal = re.sub(r'\\(x[0-9a-fA-F]{2}|.)', unescape, matches[0])
    wasm = bytes(~ord(character) >> 8 & ord(character) for character in literal)
    return wasm


def initial_memory(wasm):
    # This exact module uses only active data segments in memory zero.
    def byte(offset, stop):
        require(offset < stop, 'Unexpected end of WASM data')
        return wasm[offset]

    def leb(offset, stop, signed=False):
        result = 0
        for shift in range(0, 35, 7):
            current = byte(offset, stop)
            result |= (current & 127) << shift
            offset += 1
            if current < 128:
                if signed and current & 64:
                    result -= 1 << (shift + 7)
                return result, offset
        raise ValueError('Overlong WASM integer')

    require(wasm[:8] == b'\x00asm\x01\0\0\0', 'Invalid WASM header')
    cursor = 8
    while cursor < len(wasm):
        section = wasm[cursor]
        length, cursor = leb(cursor + 1, len(wasm))
        end = cursor + length
        require(end <= len(wasm), 'Section extends past WASM payload')
        if section == 11:
            break
        cursor = end
    else:
        raise ValueError('WASM data section absent')

    count, cursor = leb(cursor, end)
    memory = bytearray()
    for _ in range(count):
        flags, cursor = leb(cursor, end)
        require(flags in (0, 2), 'Unexpected passive data segment')
        if flags == 2:
            index, cursor = leb(cursor, end)
            require(index == 0, 'Unexpected WASM memory index')
        require(byte(cursor, end) == 65, 'Data offset is not i32.const')
        address, cursor = leb(cursor + 1, end, signed=True)
        require(byte(cursor, end) == 11, 'Data offset expression is not terminated')
        length, cursor = leb(cursor + 1, end)
        stop = address + length
        require(cursor + length <= end and 0 <= address <= stop <= 2 * len(wasm),
                'Data segment exceeds bounds')
        if stop > len(memory):
            memory.extend(b'\0' * (stop - len(memory)))
        memory[address:stop] = wasm[cursor:cursor + length]
        cursor += length
    require(cursor == end, 'WASM data section length differs')
    return count, bytes(memory)


def source_files(archive):
    paths = {path for entry in PARSERS for path in entry[:3] if path}
    prefix = 'graphviz-16.0.0/'
    with tarfile.open(archive, 'r:gz') as package:
        sources = {}
        for member in package:
            path = member.name.removeprefix(prefix)
            if not member.name.startswith(prefix) or path not in paths:
                continue
            require(member.isfile() and path not in sources and member.size <= 1024 * 1024,
                    f'Unexpected Graphviz source member {path}')
            with package.extractfile(member) as source:
                sources[path] = source.read()
    require(sources.keys() == paths, 'Graphviz grammar/scanner inputs incomplete')
    return sources


def tables(source, expected, memory):
    arrays = re.finditer(
        r'static const (yytype_int8|yytype_int16|flex_int16_t|YY_CHAR)'
        r' (yy\w*)\[\d*\]\s*=\s*\{(.*?)\}', source.decode(), re.S)
    found = {}
    for array in arrays:
        kind, name, values = array.groups()
        if name not in expected:
            continue
        numbers = [int(value) for value in values.strip().rstrip(',').split(',')]
        data = struct.pack(f'<{len(numbers)}{TYPES[kind]}', *numbers)
        offset = memory.find(data)
        require(offset >= 0 and memory.find(data, offset + 1) < 0 and name not in found,
                f'No unique complete WASM initialization for {name}')
        found[name] = {'bytes': len(data), 'memory_offset': offset, 'sha256': sha(data)}
    require(found.keys() == expected, 'Parser table source set differs')
    return found


def verify(root, archive, flex_copying):
    pinned(archive.read_bytes(), GRAPHVIZ, 'Graphviz 16.0.0 source archive')
    copying = pinned(flex_copying.read_bytes(), FLEX, 'Flex v2.6.4 COPYING')
    require(b'You are free to do whatever you please with scanners generated using flex;' in copying
            and b'for them, you are not even bound by the above copyright.' in copying,
            'Flex generated-output grant differs')
    sources = source_files(archive)
    # Preserve the original receipt's path key, which named the shipped file at
    # the historical revision. The bytes are now outside the app resources.
    wrapper = pinned((root / HISTORICAL_BUNDLE).read_bytes(), VIZ, HISTORICAL_BUNDLE)
    count, memory = initial_memory(pinned(wasm_payload(wrapper), WASM, 'historical embedded WASM'))
    notice = (root / NOTICE).read_bytes().rstrip()
    link = (root / EVIDENCE / 'backend.map').read_bytes()
    extraction = (root / EVIDENCE / 'why-extract.tsv').read_bytes()
    report = {
        'schema': 1,
        'scope': 'Exact generated-source tables in final initialized WASM data, plus link-stage routes. '
                 'The result does not identify every optimized function or clear other inputs.',
        'input_sha256': {
            'graphviz-16.0.0.tar.gz': GRAPHVIZ,
            ROOT_PATH: VIZ,
            'embedded-wasm': WASM,
            EVIDENCE + '/backend.map': sha(link),
            EVIDENCE + '/why-extract.tsv': sha(extraction),
            NOTICE: sha((root / NOTICE).read_bytes()),
            'flex-v2.6.4-COPYING': FLEX,
        },
        'flex_grant_reference': 'https://raw.githubusercontent.com/westes/flex/v2.6.4/COPYING',
        'wasm_data_segments': count,
        'initial_memory_sha256': sha(memory),
        'parsers': {},
    }
    for path, header, input_path, member, extraction_symbol, link_symbol in PARSERS:
        match = member.encode()
        require(any(entry.endswith(b'\t' + extraction_symbol.encode())
                    and entry.split(b'\t')[1].endswith(b'/' + match)
                    for entry in extraction.splitlines()[1:]),
                f'Archive extraction route differs for {member}')
        require(b'/' + match + b':(' + link_symbol.encode() + b')' in link,
                f'Link-map symbol route differs for {member}')
        source = sources[path]
        require(b'Eclipse Public License v2.0' in sources[input_path]
                and b'"' + b'../../' + input_path.encode() + b'"' in source,
                f'Preferred input attribution or line route differs for {path}')
        if header:
            require(b'#define YYBISON_VERSION "3.8.2"' in source
                    and b'#define YYSKELETON_NAME "yacc.c"' in source,
                    f'Unexpected Bison version or skeleton in {path}')
            for artifact in (source, sources[header]):
                require(artifact.replace(b'Bison interface for', b'Bison implementation for', 1)
                        .startswith(notice), 'Generated Bison combination notice differs')
            generator = 'GNU Bison 3.8.2 yacc.c'
            grant = 'GPL-3.0-or-later WITH Bison-exception-2.2 for the emitted Bison skeleton'
            expected = BISON_TABLES
        else:
            version = re.findall(rb'^#define YY_FLEX_(?:MAJOR|MINOR|SUBMINOR)_VERSION (\d+)$',
                                 source, re.M)
            require(version == [b'2', b'6', b'4'], 'Unexpected Flex version')
            generator = 'Westes Flex 2.6.4'
            grant = 'Flex v2.6.4 COPYING generated-scanner grant for the emitted skeleton'
            expected = FLEX_TABLES
        source_set = {name: sha(sources[name]) for name in (path, header, input_path) if name}
        report['parsers'][path] = {
            'source_sha256': source_set,
            'archive_member': member,
            'extraction_symbol': extraction_symbol,
            'link_map_symbol': link_symbol,
            'generator': generator,
            'skeleton_grant': grant,
            'preferred_input_license': 'EPL-2.0',
            'exact_retained_tables': tables(source, expected, memory),
        }
    return report


def verify_current(root, archive):
    pinned(archive.read_bytes(), GRAPHVIZ, 'Graphviz 16.0.0 source archive')
    sources = source_files(archive)
    wrapper = (root / ROOT_PATH).read_bytes()
    wasm = wasm_payload(wrapper)
    count, memory = initial_memory(wasm)
    historic = json.loads((root / EVIDENCE / 'generated-parsers.json').read_bytes())
    report = {
        'schema': 1,
        'scope': 'Current WASM table correspondence. Historical link offsets do not describe this resource.',
        'graphviz_generated_source_archive_sha256': GRAPHVIZ,
        'resource': ROOT_PATH,
        'renderer_sha256': sha(wrapper),
        'wasm_sha256': sha(wasm),
        'data_segments': count,
        'tables': {},
    }
    for path, header, _, _, _, _ in PARSERS:
        old_tables = historic['parsers'][path]['exact_retained_tables']
        new_tables = tables(sources[path], BISON_TABLES if header else FLEX_TABLES, memory)
        require({k: v['sha256'] for k, v in old_tables.items()} ==
                {k: v['sha256'] for k, v in new_tables.items()}, f'Current parser table body differs: {path}')
        report['tables'][path] = new_tables
    return report


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--root', required=True, type=Path)
    parser.add_argument('--graphviz-source', required=True, type=Path)
    parser.add_argument('--flex-copying', required=True, type=Path)
    parser.add_argument('--current', action='store_true')
    args = parser.parse_args()
    report = (verify_current(args.root, args.graphviz_source) if args.current
              else verify(args.root, args.graphviz_source, args.flex_copying))
    print(json.dumps(report, indent=2, sort_keys=True))
