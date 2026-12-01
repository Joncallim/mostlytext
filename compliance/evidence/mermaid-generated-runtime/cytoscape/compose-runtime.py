#!/usr/bin/env python3
"""Account for the exact Cytoscape prebundle input in MostlyText's Mermaid binary."""

import argparse
from collections import Counter
import hashlib
import json
from pathlib import Path
import sys


def sha(value):
    return hashlib.sha256(value).hexdigest()


def running_offsets(lines, encoding, units):
    total = 0
    for line in lines:
        yield total
        total += len(line.encode(encoding)) // units + 1


def check(root, archive, build, helper_record, babel_record):
    sys.path.insert(0, str(root / 'compliance/tools'))
    from source_map_evidence import MappingIndex, mapped_positions
    import patch_mermaid_remedies as patch

    original = (archive / 'mermaid.min.js').read_bytes()
    official_map = (archive / 'mermaid.min.js.map').read_bytes()
    shipped = (root / patch.RESOURCE).read_bytes()
    compiled_path = build / 'build/cytoscape.esm.mjs'
    compiled = compiled_path.read_bytes()
    companion_map = compiled_path.with_suffix('.mjs.map').read_bytes()
    record = json.loads(helper_record.read_bytes())
    babel = [helper for helper in json.loads(babel_record.read_bytes())['helpers'] if helper['kind'] == 'babel7']
    for helper in babel:
        helper['id'] = helper['name']
    if sha(official_map) != '43cd977e8e0f351d6c47d31302c564f1c21fdc1e0be0d9e46370ee5e23cea004':
        raise ValueError('Unknown original Mermaid map')
    if patch.apply(root, original) != shipped:
        raise ValueError('Mermaid differs from exact original and scoped recipes')
    upstream = json.loads(official_map)
    target = next(index for index,path in enumerate(upstream['sources']) if path.endswith('cytoscape.esm.mjs'))
    embedded = upstream['sourcesContent'][target]
    if compiled != embedded.encode() + b'//# sourceMappingURL=cytoscape.esm.mjs.map\n':
        raise ValueError('Cytoscape replay differs from exact npm prebundle')
    if sha(embedded.encode()) != record['artifactSha256']:
        raise ValueError('Cytoscape generated wrapper receipt differs')
    for item in [*record['scopes'], *babel]:
        start,end = item['range']
        source_range = embedded.encode('utf-16-le')[2*start:2*end].decode('utf-16-le').encode()
        if sha(source_range) != item['sha256']:
            raise ValueError('Cytoscape wrapper digest differs')

    inside = json.loads(companion_map)
    mini = MappingIndex(inside, compiled.decode())
    packages = {'lodash':{'source_count':0,'mapped_positions':0},
                'heap':{'source_count':0,'mapped_positions':0},
                'gl-matrix':{'source_count':0,'mapped_positions':0}}
    for i,path in enumerate(inside['sources']):
        prefix = '../node_modules/'
        if not path.startswith(prefix):
            continue
        package = path.removeprefix(prefix).split('/', 1)[0]
        body = inside['sourcesContent'][i].encode()
        if (build/path.removeprefix('../')).read_bytes() != body:
            raise ValueError('Cytoscape nested package source differs: ' + path)
        packages[package]['source_count'] += 1

    encoded_lines = {}
    original_text=original.decode()
    generated = original_text.split('\n')
    original_offsets = list(running_offsets(generated,'utf-8',1))
    embedded_lines = embedded.split('\n')
    embedded_offsets = list(running_offsets(embedded_lines,'utf-16-le',2))
    ranges = [(row['start'],row['end']) for row in patch.read_manifest(root)['splices']]
    categories = Counter()
    seen_sources = Counter()
    for line,column,idx,sline,scolumn in mapped_positions(upstream,original_text):
        if idx != target:
            continue
        source_pos = embedded_offsets[sline]+scolumn
        wrapper = next((item for item in record['scopes'] if item['range'][0] <= source_pos < item['range'][1]), None)
        if wrapper:
            category = 'rollupPluginCommonjs'
            seen_sources[wrapper['id']] += 1
        elif helper := next((item for item in babel if item['range'][0] <= source_pos < item['range'][1]), None):
            category = 'babel7Helpers'
            seen_sources[helper['id']] += 1
        else:
            source = mini.source_at(sline,scolumn)
            if source is None:
                token = embedded_lines[sline].encode('utf-16-le')[2*scolumn:2*scolumn+2].decode('utf-16-le')
                if token in ('}', ')'):
                    category = 'closingDelimiters'
                elif sline == 0 and token == '/' and embedded_lines[sline].startswith('/**'):
                    category = 'fileBanner'
                elif embedded_lines[sline].strip() in ('var _Math$hypot;', 'var printLayoutInfo;'):
                    category = 'uninitializedLocals'
                else:
                    raise ValueError(f'Unclassified Cytoscape source position {sline+1}:{scolumn+1}')
                categories[category] += 1
                continue
            inner_path = inside['sources'][source[0]]
            if inner_path.startswith('../node_modules/'):
                category = inner_path.removeprefix('../node_modules/').split('/',1)[0]
                packages[category]['mapped_positions'] += 1
                seen_sources[inner_path] += 1
            else:
                categories['cytoscapeOwn'] += 1
                continue
        if line not in encoded_lines:
            encoded_lines[line] = generated[line].encode('utf-16-le')
        gen_byte = original_offsets[line] + len(encoded_lines[line][:2*column].decode('utf-16-le').encode())
        if any(start <= gen_byte < end for start,end in ranges):
            raise ValueError('Compared nested Cytoscape position intersects Mermaid splice')
        categories[category] += 1
    return {
        'cytoscape_esm_sha256':sha(embedded.encode()),
        'companion_map_sha256':sha(companion_map),
        'mermaid_shipped_sha256':sha(shipped),
        'packages':packages,
        'outer_position_categories':dict(categories),
        'positive_nested_scopes':dict(seen_sources)
    }


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    for arg in ('root','archive','build','helper_record','babel_record'):
        parser.add_argument(arg,type=Path)
    args = parser.parse_args()
    print(json.dumps(check(args.root,args.archive,args.build,args.helper_record,args.babel_record),indent=2))


if __name__=='__main__':
    main()
