#!/usr/bin/env python3
"""Verify D2's document-specific WOFF font metadata across renderer outputs."""

import argparse
import base64
import hashlib
import io
import json
import re
from pathlib import Path

from fontTools import __version__ as fonttools_version
from fontTools.ttLib import TTFont

CSS_FONT = re.compile(
    r'@font-face\s*\{\s*font-family:\s*([\w-]+);'
    r'\s*src:\s*url\("data:application/font-woff;base64,([^"]+)"\);\s*\}'
)
FACES = {
    "regular": ("SourceSansPro-Regular", "MostlySansPro-Regular"),
    "semibold": ("SourceSansPro-Semibold", "MostlySansPro-Semibold"),
    "bold": ("SourceSansPro-Bold", "MostlySansPro-Bold"),
    "italic": ("SourceSansPro-Italic", "MostlySansPro-Italic"),
    "mono": ("SourceCodePro-Regular", "MostlyCodePro-Regular"),
    "mono-bold": ("SourceCodePro-Bold", "MostlyCodePro-Bold"),
    "mono-italic": ("SourceCodePro-Italic", "MostlyCodePro-Italic"),
}
FIXTURES = {
    "historical": ("bold", "mono", "mono-bold", "mono-italic"),
    "markdown-and-code": tuple(FACES),
    "mono-variants": ("bold", "mono", "mono-bold"),
    "sketch": ("regular", "bold", "italic"),
}
PLATFORMS = ("browser", "arm64", "x86_64")


def sha256(data):
    return hashlib.sha256(data).hexdigest()


def names(font):
    return {
        (n.nameID, n.platformID, n.platEncID, n.langID): n.toUnicode()
        for n in font["name"].names
    }


def read_svg(svg, source_faces, fixture):
    matches = CSS_FONT.findall(svg.decode("utf-8"))
    assert len(matches) == svg.count(b"data:application/font-woff;base64,")
    fonts = {}
    for scoped_name, encoded in matches:
        component, alias = scoped_name.split("-font-", 1)
        assert component.startswith("d2-") and alias not in fonts
        if fixture == "sketch":
            face = "FuzzyBubbles-Bold" if alias == "bold" else "FuzzyBubbles-Regular"
            source_name, expected_name = face, face
        else:
            source_name, expected_name = FACES[alias]
        raw = base64.b64decode(encoded, validate=True)
        source_path = source_faces / (source_name + ".ttf")
        source_bytes = source_path.read_bytes()
        with TTFont(io.BytesIO(raw)) as subset, TTFont(io.BytesIO(source_bytes)) as source:
            assert subset.flavor == "woff"
            assert subset["name"].getDebugName(6) == expected_name, expected_name
            name_table = names(subset)
            assert name_table == names(source), expected_name
            for required in (0, 13, 14):
                assert any(key[0] == required and value for key, value in name_table.items())
            cmap = subset.getBestCmap()
            original_cmap = source.getBestCmap()
            assert cmap and cmap.keys() < original_cmap.keys()
            fonts[alias] = {
                "postscript_name": expected_name,
                "source_ttf": source_path.name,
                "source_sha256": sha256(source_bytes),
                "woff_sha256": sha256(raw),
                "codepoints": len(cmap),
                "original_codepoints": len(original_cmap),
                "name_records": len(name_table),
            }
    assert set(fonts) == set(FIXTURES[fixture]), (fixture, tuple(fonts))
    return fonts


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("source_faces", type=Path, help="final overlaid D2 d2fonts/ttf directory")
    parser.add_argument("outputs", type=Path, help="fixture .d2 and rendered .PLATFORM.svg files")
    args = parser.parse_args()
    results = {}
    for fixture in FIXTURES:
        svgs = {}
        shared_fonts = None
        for platform in PLATFORMS:
            svg = (args.outputs / f"{fixture}.{platform}.svg").read_bytes()
            fonts = read_svg(svg, args.source_faces, fixture)
            if shared_fonts is None:
                shared_fonts = fonts
            assert fonts == shared_fonts, (fixture, platform)
            svgs[platform] = sha256(svg)
        assert svgs["arm64"] == svgs["x86_64"], fixture
        results[fixture] = {
            "fixture_sha256": sha256((args.outputs / f"{fixture}.d2").read_bytes()),
            "svg_sha256": svgs,
            "embedded_subsets": shared_fonts,
        }
    print(json.dumps({"fonttools_version": fonttools_version, "fixtures": results}, indent=2))


if __name__ == "__main__":
    main()
