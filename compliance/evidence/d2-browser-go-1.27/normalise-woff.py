"""Compare D2 SVG pairs after decoding embedded WOFF fonts to their uncompressed sfnt tables.
Usage: normalise_woff.py OUT_DIR [OUT_DIR...]  (expects NAME.browser.0.svg / NAME.browser.1.svg pairs)
Prints per-pair: raw identical, identical after WOFF decoding, and font table summary."""
import base64, hashlib, re, struct, sys, zlib
from pathlib import Path
URL = re.compile(r'data:application/font-woff;base64,([A-Za-z0-9+/=]+)')
def decode(b64):
    w = base64.b64decode(b64)
    assert w[:4] == b'wOFF', w[:4]
    flavor, length, n = struct.unpack('>4sIH', w[4:14])
    tables = []
    for i in range(n):
        tag, off, comp, orig, csum = struct.unpack('>4sIIII', w[44 + 20*i: 64 + 20*i])
        data = w[off:off+comp]
        if comp < orig:
            data = zlib.decompress(data)
        assert len(data) == orig
        tables.append((tag, csum, data))
    return flavor, tables
def canon(b64):
    flavor, tables = decode(b64)
    h = hashlib.sha256(flavor)
    for tag, csum, data in sorted(tables):
        h.update(tag + struct.pack('>I', csum) + struct.pack('>I', len(data)) + data)
    return 'woff-sfnt-' + h.hexdigest()
def norm(text):
    return URL.sub(lambda m: canon(m.group(1)), text)
total = raw = fonts = 0
for d in map(Path, sys.argv[1:]):
    for a in sorted(d.glob('*.browser.0.svg')):
        b = a.with_name(a.name.replace('.browser.0.', '.browser.1.'))
        x, y = a.read_text(), b.read_text()
        total += 1; raw += x == y
        same = norm(x) == norm(y); fonts += same
        print(d.name, a.name.split('.')[0], 'raw', x == y, 'decoded', same, 'woffs', len(URL.findall(x)))
print(f'pairs {total}  raw-identical {raw}  identical-after-WOFF-decoding {fonts}')
