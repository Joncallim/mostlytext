#!/usr/bin/env python3
"""Apply the pinned D2 curve replacement and Adobe subset input names."""
import argparse
import io
import json
from pathlib import Path
import zipfile

from audit_d2_go_runtime import digest
from apply_d2_font_remedy import verify_retained_fonts

EVIDENCE = Path('compliance/evidence/d2-geometry-and-subsets')
GEOMETRY = ('lib/geo/bezier.go', 'lib/svg/path.go')
FONTS = {
    'd2renderers/d2fonts/ttf/SourceCodePro-Regular.ttf',
    'd2renderers/d2fonts/ttf/SourceCodePro-Semibold.ttf',
    'd2renderers/d2fonts/ttf/SourceSansPro-Semibold.ttf',
}


def replacements(evidence, read_original):
    manifest = json.loads((evidence / 'patch.json').read_text())
    body = (evidence / 'fonts.zip').read_bytes()
    files = manifest['files']
    if (manifest['schema'] != 1 or manifest['upstream'] != '581c91096b62d644fb5168313142c836b7e68e74'
            or set(files) != FONTS | set(GEOMETRY) or digest(body) != manifest['font_zip_sha256']):
        raise ValueError('Unexpected D2 curve or subset patch manifest')
    result = {name: (evidence / Path(name).name).read_bytes() for name in GEOMETRY}
    with zipfile.ZipFile(io.BytesIO(body)) as archive:
        if set(archive.namelist()) != FONTS or len(archive.infolist()) != len(FONTS):
            raise ValueError('Unexpected Adobe subset patch files')
        for member in archive.infolist():
            if not 0 < member.file_size < 1024 * 1024:
                raise ValueError('Unexpected subset font file length')
            result[member.filename] = archive.read(member)
    for name, patched in result.items():
        if digest(patched) != files[name]['replacement'] or digest(read_original(name)) != files[name]['original']:
            raise ValueError('Unexpected curve or font source: ' + name)
    return result


def verify_fonts(changes, wasm, native, read_original):
    verify_retained_fonts({name: changes[name] for name in FONTS}, wasm, native, read_original)


def apply(source, evidence):
    source = source.resolve(strict=True)

    def read_original(name):
        path = source / name
        if path.resolve(strict=True) != path or not path.is_file():
            raise ValueError('D2 input is not an ordinary source member: ' + name)
        return path.read_bytes()

    for name, body in replacements(evidence, read_original).items():
        (source / name).write_bytes(body)


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('source', type=Path)
    parser.add_argument('--evidence', type=Path, default=Path(__file__).resolve().parents[2] / EVIDENCE)
    args = parser.parse_args()
    apply(args.source, args.evidence)
