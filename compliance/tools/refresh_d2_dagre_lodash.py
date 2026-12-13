#!/usr/bin/env python3
"""Refresh the Lodash modules inside D2's embedded Dagre script.

D2's `dagre.js` is the `dagre@0.8.5` publisher `dist/dagre.min.js` with D2's
reviewed edits (`trim_d2_dagre.py` and eight comment corrections). Its 238
Lodash module bodies are Lodash 4.17.15. This tool replaces the bodies of the
Lodash modules that changed in the pinned successor release and appends the
modules those bodies newly require, keeping every existing Browserify module
number, so that every other byte of the reviewed script is unchanged.

Each replacement is made in the publisher's readable `dist/dagre.js`, then the
whole readable bundle is minified with the publisher's pinned `uglify-js`
3.6.0 and `--comments '@license'`, exactly as Dagre's Makefile builds
`dagre.min.js`. The tool first proves that this recipe reproduces the
publisher `dagre.min.js` byte for byte, and that every module segment it
replaces is identical in the publisher file and in D2's script.
"""

import argparse
import base64
import hashlib
import json
import re
import subprocess
import sys
import tarfile
import tempfile
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
from apply_d2_script_replacements import brotli, checked_file, record  # noqa: E402


D2_SCRIPT = {'bytes': 277242, 'sha256': '4508e073151b9626ef813a4d4c94fe009ee19567cb00c3259a493e01f632bb3e'}
D2_BROTLI = 'edd88807a636858e5cc8dcd4b6fb53e51170275713695bfa7667979ee28a3e72'
DAGRE_PACKAGE = 'sha512-/aTqmnRta7x7MCCpExk7HQL2O4owCT2h8NT//9I1OQ9vt29Pa0BzSAkR5lwFUcQ7491yVi/3CXU9jQ5o0Mn2Sw=='
PUBLISHER_READABLE = '4ba4ce2b70f129af8afb5937db5766f62247c74d7e958dad4e075520cfe3d06d'
PUBLISHER_MIN = '62eb9787ccfdbdf4148d4d99d31dbf9ee4770eafee81e637d759b52aac22cd51'
UGLIFY_PACKAGE = 'sha512-W+jrUHJr3DXKhrsS7NUVxn3zqMOFn0hL/Ei6v0anCIMoKC93TjcflTagwIHLW7SfMFfiQuktQyFVCFHGUE0+yg=='
LODASH_PREDECESSOR = 'sha512-8xOcRHvCjnocdS5cpwXQXVzmmh5e5+saE2QGoeQmbKmRS6J3VQppPOIt0MnmE+4xlZoumy0GPG0D0MVIQbNA1A=='
READABLE_MODULE = re.compile(rb'(\d+):\[function\(require,module,exports\)\{\n(.*?)\n\},(\{[^\n]*?\})\]', re.S)
MIN_HEADER = re.compile(rb'(\d+):\[function\(require,module,exports\)\{')
LAST_LODASH = 288
REQUIRE = re.compile(rb"require\('(\./[^']+)'\)")


def sri(data):
    return 'sha512-' + base64.b64encode(hashlib.sha512(data).digest()).decode()


def require(condition, detail):
    if not condition:
        raise ValueError(detail)


def package_files(archive_bytes):
    with tempfile.TemporaryDirectory() as stage:
        path = Path(stage) / 'p.tgz'
        path.write_bytes(archive_bytes)
        with tarfile.open(path) as archive:
            return {member.name.removeprefix('package/'): archive.extractfile(member).read()
                    for member in archive if member.isfile()}


def readable_modules(raw):
    modules = {}
    for match in READABLE_MODULE.finditer(raw):
        modules[int(match[1])] = {'span': match.span(), 'body_span': match.span(2),
                                  'body': match[2], 'deps': json.loads(match[3])}
    require(sorted(modules) == list(range(1, LAST_LODASH + 1)), 'Readable Dagre module set differs')
    return modules


def min_segments(raw):
    """Map each module number to the byte range of `N:[function...}]`."""
    heads = [(int(m[1]), m.start()) for m in MIN_HEADER.finditer(raw)]
    numbers = [number for number, _ in heads]
    require(numbers == sorted(numbers), 'Minified Dagre modules are out of order')
    tail = raw.rindex(b'},{},[1])')
    spans = {}
    for index, (number, start) in enumerate(heads):
        if index + 1 < len(heads):
            end = heads[index + 1][1] - 1
            require(raw[end:end + 1] == b',', f'Unexpected separator after module {number}')
        else:
            end = tail
        spans[number] = (start, end)
    return spans


def uglify(node, uglify_bin, readable):
    with tempfile.TemporaryDirectory() as stage:
        source = Path(stage) / 'dagre.js'
        source.write_bytes(readable)
        return subprocess.run([node, str(uglify_bin), str(source), '--comments', '@license'],
                              capture_output=True, check=True).stdout


def refresh(d2_script, dagre_tgz, uglify_tgz, uglify_bin, old_tgz, new_tgz, new_version, node='node'):
    d2 = checked_file(d2_script, D2_SCRIPT)
    require(sri(uglify_tgz.read_bytes()) == UGLIFY_PACKAGE, 'uglify-js 3.6.0 package integrity differs')
    require(sri(old_tgz.read_bytes()) == LODASH_PREDECESSOR, 'Lodash 4.17.15 package integrity differs')
    require(sri(dagre_tgz.read_bytes()) == DAGRE_PACKAGE, 'dagre 0.8.5 package integrity differs')
    dagre = package_files(dagre_tgz.read_bytes())
    readable, publisher_min = dagre['dist/dagre.js'], dagre['dist/dagre.min.js']
    require(hashlib.sha256(readable).hexdigest() == PUBLISHER_READABLE, 'Publisher dagre.js differs')
    require(hashlib.sha256(publisher_min).hexdigest() == PUBLISHER_MIN, 'Publisher dagre.min.js differs')
    require(uglify(node, uglify_bin, readable) == publisher_min, 'uglify-js does not reproduce dagre.min.js')

    old = package_files(old_tgz.read_bytes())
    new = package_files(new_tgz.read_bytes())
    modules = readable_modules(readable)
    by_body = {}
    for name, body in old.items():
        if name.endswith('.js'):
            by_body.setdefault(body.strip(), []).append(name)
    path_of, number_of = {}, {}
    for number in range(51, LAST_LODASH + 1):
        body = modules[number]['body'].strip()
        if number == 158:  # Browserify's global shim around _freeGlobal; unchanged in both releases.
            require(old['_freeGlobal.js'] == new['_freeGlobal.js'], '_freeGlobal changed')
            path_of[number] = '_freeGlobal.js'
        else:
            names = sorted(by_body.get(body, []))
            require(names, f'Lodash module {number} has no exact 4.17.15 source')
            # Identical files (such as an alias) must stay identical in the successor.
            require(len({new.get(name) for name in names}) == 1, f'Lodash module {number} sources diverge')
            path_of[number] = names[0]
        for name in sorted(by_body.get(body, [path_of[number]])):
            number_of[name] = number

    changed = [n for n in range(51, LAST_LODASH + 1) if old[path_of[n]] != new.get(path_of[n])]
    require(all(path_of[n] in new for n in changed), 'A bundled Lodash module was removed')

    # Resolve requires of the changed bodies, appending any module they newly need.
    added, queue, next_number = [], list(changed), LAST_LODASH + 1
    deps = {}
    while queue:
        number = queue.pop(0)
        body = new[path_of[number]]
        entry = {}
        for spec in sorted(set(REQUIRE.findall(body))):
            name = spec.decode()[2:] + '.js'
            if name not in number_of:
                require(name in new, f'Lodash {new_version} lacks {name}')
                number_of[name], path_of[next_number] = next_number, name
                added.append(next_number)
                queue.append(next_number)
                next_number += 1
            entry[spec.decode()] = number_of[name]
        deps[number] = dict(sorted(entry.items()))

    # Rebuild the readable bundle with the changed bodies and appended modules.
    edits = []
    for number in changed:
        start, end = modules[number]['span']
        text = (f'{number}:[function(require,module,exports){{\n'.encode() + new[path_of[number]].strip()
                + b'\n},' + json.dumps(deps[number], separators=(',', ':')).encode() + b']')
        edits.append((start, end, text))
    appended = b''.join(
        b',' + f'{number}:[function(require,module,exports){{\n'.encode() + new[path_of[number]].strip()
        + b'\n},' + json.dumps(deps[number], separators=(',', ':')).encode() + b']' for number in added)
    last_end = modules[LAST_LODASH]['span'][1]
    edits.append((last_end, last_end, appended))
    successor_readable = readable
    for start, end, text in sorted(edits, reverse=True):
        successor_readable = successor_readable[:start] + text + successor_readable[end:]
    successor_min = uglify(node, uglify_bin, successor_readable)

    publisher_spans, successor_spans, d2_spans = (min_segments(x) for x in (publisher_min, successor_min, d2))
    for number in range(51, LAST_LODASH + 1):
        a, b = publisher_spans[number], successor_spans[number]
        if number not in changed:
            require(publisher_min[a[0]:a[1]] == successor_min[b[0]:b[1]], f'Unchanged module {number} moved')
    for number in changed:
        a, c = publisher_spans[number], d2_spans[number]
        require(publisher_min[a[0]:a[1]] == d2[c[0]:c[1]], f'D2 edited Lodash module {number}')

    result = d2
    insert_at = d2_spans[LAST_LODASH][1]
    splices = [(d2_spans[n][0], d2_spans[n][1], successor_min[slice(*successor_spans[n])]) for n in changed]
    splices.append((insert_at, insert_at, b''.join(b',' + successor_min[slice(*successor_spans[n])] for n in added)))
    for start, end, text in sorted(splices, reverse=True):
        result = result[:start] + text + result[end:]
    compressed = brotli(result)
    receipt = {
        'schema': 1,
        'lodash': {'from': '4.17.15', 'to': new_version, 'integrity': sri(new_tgz.read_bytes())},
        'predecessor': {**D2_SCRIPT, 'brotli_sha256': D2_BROTLI},
        'publisher': {'dagre.js': PUBLISHER_READABLE, 'dagre.min.js': PUBLISHER_MIN,
                      'uglify-js': '3.6.0', 'uglify_integrity': UGLIFY_PACKAGE,
                      'recipe': "uglifyjs dist/dagre.js --comments '@license' reproduces dagre.min.js"},
        'changed_modules': {str(n): {'path': path_of[n], 'from': record(old[path_of[n]]),
                                     'to': record(new[path_of[n]]), 'deps': deps[n]} for n in changed},
        'added_modules': {str(n): {'path': path_of[n], 'source': record(new[path_of[n]]), 'deps': deps[n]}
                          for n in added},
        'successor': {**record(result), 'brotli': record(compressed)},
    }
    return result, compressed, receipt


def main():
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument('d2_script', type=Path, help='D2 d2layouts/d2dagrelayout/dagre.js (pinned predecessor)')
    parser.add_argument('dagre_tgz', type=Path, help='npm dagre-0.8.5.tgz')
    parser.add_argument('uglify_tgz', type=Path, help='npm uglify-js-3.6.0.tgz')
    parser.add_argument('uglify_bin', type=Path, help='bin/uglifyjs of that package, with its dependencies installed')
    parser.add_argument('lodash_old', type=Path, help='npm lodash-4.17.15.tgz')
    parser.add_argument('lodash_new', type=Path, help='npm lodash tarball of the successor release')
    parser.add_argument('lodash_integrity', help="npm registry 'dist.integrity' of the successor tarball")
    parser.add_argument('lodash_version')
    parser.add_argument('output', type=Path, help='New directory for dagre.js, dagre.js.br and receipt.json')
    args = parser.parse_args()
    require(sri(args.lodash_new.read_bytes()) == args.lodash_integrity, 'Successor Lodash integrity differs')
    script, compressed, receipt = refresh(args.d2_script, args.dagre_tgz, args.uglify_tgz, args.uglify_bin,
                                          args.lodash_old, args.lodash_new, args.lodash_version)
    args.output.mkdir()
    (args.output / 'dagre.js').write_bytes(script)
    (args.output / 'dagre.js.br').write_bytes(compressed)
    (args.output / 'receipt.json').write_text(json.dumps(receipt, indent=2) + '\n')
    print(json.dumps(receipt['successor']))


if __name__ == '__main__':
    main()
