import base64
import hashlib
import io
import json
from pathlib import Path
import subprocess

from fontTools.ttLib import TTFont

NAMING_IDS = {1, 3, 4, 6, 16, 17, 18, 20, 21, 22, 25}


def sha(data):
    return hashlib.sha256(data).hexdigest()


def renamed(data):
    font = TTFont(io.BytesIO(data), lazy=True, recalcBBoxes=False, recalcTimestamp=False)
    original = {key: font.reader[key] for key in font.reader.keys()}
    original_flavor = font.flavor
    if 'DSIG' in font:
        del font['DSIG']
    changed_names = []
    for label in font['name'].names:
        if label.nameID not in NAMING_IDS:
            continue
        text = label.toUnicode()
        if 'Source' in text:
            changed_names.append(label.nameID)
            label.string = text.replace('Source', 'Mostly').encode(label.getEncoding())
    assert set(changed_names) >= {1, 4, 6}
    output = io.BytesIO()
    font.save(output, reorderTables=False)
    replacement = output.getvalue()
    after_font = TTFont(io.BytesIO(replacement), lazy=True)
    assert after_font.flavor == original_flavor
    after = {key: after_font.reader[key] for key in after_font.reader.keys()}
    diff = sorted(key for key in original.keys() | after.keys() if original.get(key) != after.get(key))
    assert set(diff) <= {'name', 'head', 'DSIG'}, diff
    assert original['head'][:8] == after['head'][:8] and original['head'][12:] == after['head'][12:]
    assert all('Source' not in label.toUnicode() for label in after_font['name'].names if label.nameID in NAMING_IDS)
    before_names = [(n.nameID, n.platformID, n.platEncID, n.langID, n.toUnicode())
                    for n in TTFont(io.BytesIO(data))['name'].names if n.nameID in {0, 13, 14}]
    after_names = [(n.nameID, n.platformID, n.platEncID, n.langID, n.toUnicode())
                   for n in after_font['name'].names if n.nameID in {0, 13, 14}]
    assert sorted(before_names) == sorted(after_names)
    return replacement, {'old': sha(data), 'new': sha(replacement), 'format': original_flavor or 'ttf',
                         'tables_changed': diff, 'name_ids': sorted(set(changed_names))}


def rename_subset_inputs(directory):
    # The corresponding original full-font fallbacks remain unchanged.
    for face in ('SourceCodePro-Regular', 'SourceCodePro-Semibold', 'SourceSansPro-Semibold'):
        ttf = directory / 'ttf' / (face + '.ttf')
        updated, proof = renamed(ttf.read_bytes())
        ttf.write_bytes(updated)
        print(face, proof['new'])


def rename_bundled_faces(directory):
    receipt = {}
    reviewed = ('SourceCodePro-Bold', 'SourceCodePro-Italic', 'SourceSansPro-Bold',
                'SourceSansPro-Italic', 'SourceSansPro-Regular')
    for face in reviewed:
        ttf = directory / 'ttf' / (face + '.ttf')
        updated_ttf, ttf_proof = renamed(ttf.read_bytes())
        uri_path = directory / 'encoded' / (ttf.stem + '.txt')
        old_uri = uri_path.read_bytes()
        header, literal = old_uri.split(b',', 1)
        assert header == b'data:application/font-woff;base64'
        old_encoded = base64.b64decode(literal.rstrip(), validate=True)
        if sha(old_encoded) == ttf_proof['old']:
            updated_encoded, encoded_proof = updated_ttf, ttf_proof
        else:
            assert face in ('SourceCodePro-Bold', 'SourceCodePro-Italic')
            official = {
                'SourceCodePro-Bold': '575210677e1cf04dbff5e7b8d955a9845ab088f173ce420df350e2712f440a01',
                'SourceCodePro-Italic': '7f9d7db7a9a6b74b6d5eb5df2299abfb17c3dbae8276a4fe1328bbbf11a79f12',
            }
            assert sha(old_encoded) == official[face] and old_encoded.startswith(b'wOFF')
            ttf.write_bytes(updated_ttf)
            receipt[ttf.name] = {'ttf': ttf_proof, 'official_encoded_woff_unchanged': sha(old_encoded)}
            continue
        uri = header + b',' + base64.b64encode(updated_encoded) + literal[len(literal.rstrip()):]
        packed = subprocess.run(['node', '-e',
            "const z=require('node:zlib');const fs=require('node:fs');const b=fs.readFileSync(0);const c=z.brotliCompressSync(b);if(!z.brotliDecompressSync(c).equals(b))throw Error('round trip');process.stdout.write(c)"],
            input=uri, stdout=subprocess.PIPE, check=True).stdout
        ttf.write_bytes(updated_ttf)
        uri_path.write_bytes(uri)
        uri_path.with_suffix('.txt.br').write_bytes(packed)
        receipt[ttf.name] = {'ttf': ttf_proof, 'encoded': encoded_proof, 'brotli': sha(packed)}
    assert len(receipt) == 5
    print(json.dumps(receipt, indent=2))


if __name__ == '__main__':
    import argparse

    parser = argparse.ArgumentParser()
    parser.add_argument('--subset-inputs', action='store_true')
    args = parser.parse_args()
    directory = Path('d2-source/d2renderers/d2fonts')
    if args.subset_inputs:
        rename_subset_inputs(directory)
    else:
        rename_bundled_faces(directory)
