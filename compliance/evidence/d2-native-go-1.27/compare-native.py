"""Compare both installed library slices directly, independently of the Finder host."""
import base64
import hashlib
import re
import struct
import zlib
import json
from pathlib import Path
import subprocess
import sys
import tempfile
import time
import xml.etree.ElementTree as ET

HERE = Path(__file__).resolve().parent
FIXTURES = HERE.parent / "d2-script-correspondence/fixtures.json"


def digest(data):
    return hashlib.sha256(data).hexdigest()


def svg_content(svg):
    """Compare every byte except the compression and offsets of embedded font tables."""
    def font(match):
        w = base64.b64decode(match[1], validate=True)
        magic, flavor, size, count, reserved, sfnt, major, minor, *extensions = struct.unpack_from(
            ">4s4sIHHIHHIIIII", w)
        if magic != b"wOFF" or size != len(w) or reserved or any(extensions):
            raise ValueError("unexpected WOFF metadata")
        identity = hashlib.sha256(struct.pack(">4sHIHH", flavor, count, sfnt, major, minor))
        for i in range(count):
            tag, off, comp, raw, checksum = struct.unpack_from(">4sIIII", w, 44 + 20 * i)
            if not 44 + 20 * count <= off <= size - comp or comp > raw:
                raise ValueError("invalid WOFF range")
            data = w[off:off + comp]
            if comp < raw:
                data = zlib.decompress(data)
            if len(data) != raw:
                raise ValueError("invalid WOFF size")
            identity.update(struct.pack(">4sII", tag, raw, checksum) + data)
        return b"font:" + identity.hexdigest().encode()
    return re.subn(rb"data:application/font-woff;base64,([A-Za-z0-9+/=]+)", font, svg)


def compare(old, new, results):
    fixtures = json.loads(FIXTURES.read_bytes())
    cases = {key: (value, 0 if value else 2) for key, value in fixtures.items()}
    cases.update({"oversized": ("x" * 65537, 2),
                  "invalid": ("a: {\n", 5), "basic": ("a -> b", 0),
                  "code": ("code: |go\n  fmt.Println(123)\n|\n", 0)})
    report = {"fixture_sha256": digest(FIXTURES.read_bytes()), "runs": {}}
    with tempfile.TemporaryDirectory() as temp:
        for arch in ("arm64", "x86_64"):
            for name, folder in (("before", old), ("after", new)):
                root = Path(folder) / "macos-arm64_x86_64"
                lib = root / "libd2.a"
                exe = Path(temp) / f"render-{arch}-{name}"
                subprocess.run(["clang", "-arch", arch, "-mmacosx-version-min=26.0",
                                "-I", root / "Headers", HERE / "render.c", lib,
                                "-framework", "CoreFoundation", "-framework", "Security",
                                "-o", exe], check=True)
                rows = {}
                report["runs"][f"{arch}-{name}"] = {"library_sha256": digest(lib.read_bytes()), "cases": rows}
                for key, (text, expected) in cases.items():
                    start = time.monotonic()
                    run = subprocess.run([exe], input=text.encode(), capture_output=True, timeout=10)
                    ms = round(1000 * (time.monotonic() - start), 2)
                    if run.returncode != expected or (expected and run.stdout):
                        raise ValueError((arch, name, key, run.returncode, run.stderr[:256]))
                    if expected == 0 and ET.fromstring(run.stdout).tag.split("}")[-1] != "svg":
                        raise ValueError(f"Missing SVG for {key}")
                    content, fonts = svg_content(run.stdout)
                    rows[key] = {"decoded_sha256": digest(content), "fonts": fonts, "exit": run.returncode, "bytes": len(run.stdout),
                                 "sha256": digest(run.stdout), "elapsed_ms": ms}
                print(arch, name, len(rows), "max ms", max(row['elapsed_ms'] for row in rows.values()), flush=True)
    Path(results).write_text(json.dumps(report, sort_keys=True, indent=2) + "\n")
    for key in cases:
        for build in ("before", "after"):
            if report["runs"]["arm64-" + build]["cases"][key]["sha256"] != report["runs"]["x86_64-" + build]["cases"][key]["sha256"]:
                raise ValueError(f"Architectures differ for {key} on {build}")
        if len({r["cases"][key]["decoded_sha256"] for r in report["runs"].values()}) != 1:
            raise ValueError(f"Output differs for {key}")


if __name__ == "__main__":
    compare(*sys.argv[1:])
