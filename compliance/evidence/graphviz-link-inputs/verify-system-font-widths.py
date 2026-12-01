#!/usr/bin/env python3
"""Measure the remaining Graphviz text widths from existing macOS fonts."""
import argparse
import importlib.util
import json
from pathlib import Path
import subprocess

HERE = Path(__file__).resolve().parent
spec = importlib.util.spec_from_file_location('spacing', HERE / 'verify-spacing-tables.py')
spacing = importlib.util.module_from_spec(spec)
spec.loader.exec_module(spacing)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('graphviz_textspan', type=Path)
    parser.add_argument('--fonts', type=Path, default=Path('/System/Library/Fonts/Supplemental'))
    args = parser.parse_args()
    source = args.graphviz_textspan.read_bytes()
    if spacing.sha(source) != spacing.RELEASE:
        raise ValueError('Unexpected Graphviz source')
    families = ('Georgia', 'Trebuchet MS', 'Verdana')
    tables = {alias: (units, faces)
              for names, units, faces in spacing.arrays(source, current=True)
              for alias in (names.split('"')[1],) if alias in families}
    result = []
    for family in families:
        units, faces = tables[family]
        for style, widths in zip(('', ' Bold', ' Italic', ' Bold Italic'), faces, strict=True):
            name = family + style + '.ttf'
            font = args.fonts / name
            row = subprocess.check_output(['swift', str(HERE / 'measure-font-widths.swift'), str(font)], text=True)
            measured_name, font_units, data = row.strip().rsplit(' ', 2)
            font_units = int(font_units)
            if measured_name != name or len(widths) != 128 or widths[:32] != (-1,) * 32 or widths[-1] != -1:
                raise ValueError(f'Unexpected font or control character values in {name}')
            differences = [{'ascii': index + 32, 'coretext': actual, 'graphviz': expected}
                           for index, (actual, expected) in
                           enumerate(zip(map(int, data.split(',')), widths[32:127], strict=True))
                           if actual * units != expected * font_units]
            result.append({'file': name, 'font_sha256': spacing.sha(font.read_bytes()),
                           'units_per_em': font_units, 'match': 95 - len(differences),
                           'differences': differences})
    print(json.dumps(sorted(result, key=lambda row: row['file']), indent=2))


if __name__ == '__main__':
    main()
