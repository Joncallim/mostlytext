"""Hosted probe for the dependencies used to compile the active SDK archives."""

import argparse
import gzip
import hashlib
import json
from pathlib import Path


SYSTEM_LIBS_SHA256 = "9fb182d4f5aa9d74a321e1ba9697178aeaf8d7f642717b67ed566bcb05a48f0b"
COMPILER = Path("/emsdk/upstream")
CACHE = Path("/sdk-capture-cache")
OBJECT_COMMAND = "      object_basename = utils.unsuffixed_basename(src)\n"
OUTPUT_PATH = "      o = os.path.join(build_dir, object_basename + '.o')\n"


def instrument():
    path = COMPILER / "emscripten/tools/system_libs.py"
    data = path.read_bytes()
    if hashlib.sha256(data).hexdigest() != SYSTEM_LIBS_SHA256:
        raise ValueError("Unexpected Emscripten system library builder")
    source = data.decode()
    if source.count(OBJECT_COMMAND + OUTPUT_PATH) != 1:
        raise ValueError("Missing or ambiguous object build site")
    # The default batched command omits -o. The probe enables one command per object.
    # Compute the depfile name after duplicate object basenames have been resolved.
    branches = "        commands.append(cmd + [src, '-o', o])\n"
    if source.count(branches) != 2:
        raise ValueError("Unexpected split command branches")
    flags = "        if ext != '.s':\n          cmd += ['-MD', '-MF', o + '.d']\n"
    cleanup = "      if not shared.DEBUG:\n        utils.delete_dir(build_dir)\n"
    if source.count(cleanup) != 1:
        raise ValueError("Unexpected system archive build cleanup")
    source = source.replace(cleanup, "      # Keep objects and depfiles for the SDK capture.\n")
    path.write_text(source.replace(branches, flags + branches))


def dependencies(path):
    rule = path.read_text().replace("\\\n", "")
    target, separator, rhs = rule.partition(":")
    expected_target = path.with_suffix("")
    if not separator or (path.parent / target.strip()).resolve() != expected_target:
        raise ValueError(f"Unexpected dependency target for {path}")
    tokens = rhs.split()
    if not tokens:
        raise ValueError(f"Missing dependencies for {path}")
    # A compiler search path can name one header through multiple symlinks.
    # Keep the compiler's exact rule in the receipt and hash each resolved file once.
    return list(dict.fromkeys((path.parent / token).resolve() for token in tokens))


def capture(output):
    build = CACHE / "build"
    records = {}
    file_hashes = {}
    objects = sorted(build.rglob("*.o"))
    if not objects:
        raise ValueError("No SDK object files were built")
    for obj in objects:
        depfile = obj.with_suffix(".o.d")
        inputs = dependencies(depfile) if depfile.is_file() else []
        for path in inputs:
            if not (path.is_relative_to(COMPILER) or path.is_relative_to(CACHE)):
                raise ValueError(f"Unexpected SDK input outside the pinned toolchain: {path}")
            if path.as_posix() not in file_hashes:
                file_hashes[path.as_posix()] = hashlib.sha256(path.read_bytes()).hexdigest()
        records[obj.relative_to(build).as_posix()] = {
            "object_sha256": hashlib.sha256(obj.read_bytes()).hexdigest(),
            "dependencies": [path.as_posix() for path in inputs],
            "compiler_rule": depfile.read_text() if depfile.is_file() else None,
        }
    if not file_hashes:
        raise ValueError("No compiler dependencies were captured")
    with gzip.open(output, "wt", encoding="utf-8") as receipt:
        json.dump({"objects": records, "file_sha256": file_hashes}, receipt, sort_keys=True)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--capture", type=Path)
    args = parser.parse_args()
    if args.capture:
        capture(args.capture)
    else:
        instrument()
