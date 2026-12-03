#!/usr/bin/env python3
"""Bind generated Graphviz tables to shipped Wasm and replay their use."""

import argparse
import hashlib
import json
import re
import runpy
import subprocess
from pathlib import Path

RENDERER_WASM = "0cd231ed9ab2405eed10ba7417fc79d1c5140b7abbf7cffaf21268d51dca496d"
PROBES = {
    293: {0xfb96: ("html_yytranslate", "2c0080b408")},
    718: {0x35c58: ("helper_yy_ec", "2d00f0fb04")},
    902: {
        0x4c102: ("scanner_yy_ec", "2d00f0fb04"),
        0x4d267: ("dot_yytranslate", "2c00d08c05"),
    },
}
NAMES = [name for instructions in PROBES.values() for name, _ in instructions.values()]
FUNCTION_IMPORTS = 25
FUNCTION_HEADER = re.compile(r"([0-9a-f]+) func\[(\d+)\](?: <[^>]+>)?:")
TABLE_OPERAND = re.compile(r" (\w+):.*?\|\s+(i32\.const|i32\.load\w*) (?:\d+ )?(\d+)")
TABLE_OWNERS = {
    293: {"lib/common/htmlparse.c"},
    718: {"lib/cgraph/scan.c"},
    902: {"lib/cgraph/grammar.c", "lib/cgraph/scan.c"},
}
LINK_MAP_SHA256 = "9f62b5a868ba50e1917132dc5046cd85c76234db450f87bd2341dd66217f6260"
WABT_OBJDUMP_SHA256 = "a9e6a2c224afeecd347c7f931b9efc8a817c146bfdeae2598974d5797284d214"
WABT_NPM_INTEGRITY = "sha512-ba+dRL/75VQQY7RkU/CgriGbkoWAfS8TDyUlJfJhJ8KhtXgMl5dhNvoPNUcQ9IWRhW8u41glMSuZeTvsYq2rRg=="
LINK_OBJECTS = {
    "lib/cgraph/grammar.c": ("libcgraph.a(grammar.o)", "aagparse"),
    "lib/cgraph/scan.c": ("libcgraph.a(scan.o)", "aaglex", "yy_get_previous_state"),
    "lib/common/htmlparse.c": ("libgvc.a(libcommon_C_la-htmlparse.o)", "htmlparse"),
}


def uleb(data, offset):
    result = 0
    for shift in range(0, 35, 7):
        byte = data[offset]
        offset += 1
        result |= (byte & 127) << shift
        if byte < 128:
            return result, offset
    raise ValueError("Invalid WebAssembly unsigned integer")


def encode(value):
    result = bytearray()
    while value >= 128:
        result.append((value & 127) | 128)
        value >>= 7
    result.append(value)
    return bytes(result)


def digest(data):
    return hashlib.sha256(data).hexdigest()


def add_counters(wasm):
    assert digest(wasm) == RENDERER_WASM and wasm[:8] == b"\0asm\1\0\0\0"
    result = bytearray(wasm[:8])
    cursor = 8
    proofs = {}
    counter_indices = {}
    while cursor < len(wasm):
        section = wasm[cursor]
        size, start = uleb(wasm, cursor + 1)
        data = wasm[start:start + size]
        if section == 2:
            assert uleb(data, 0)[0] == FUNCTION_IMPORTS
        if section == 6:
            old_count, offset = uleb(data, 0)
            assert old_count == 1 and data[offset:] == b"\x7f\x01\x41\xd0\xf7\x0e\x0b", data.hex()
            counter_indices = {name: old_count + i for i, name in enumerate(NAMES)}
            data = encode(old_count + len(NAMES)) + data[offset:] + b"\x7f\x01\x41\x00\x0b" * len(NAMES)
        if section == 7:
            old_count, offset = uleb(data, 0)
            exports = bytearray()
            for name in NAMES:
                export_name = ("mostlytext_probe_" + name).encode()
                exports += encode(len(export_name)) + export_name + b"\x03" + encode(counter_indices[name])
            data = encode(old_count + len(NAMES)) + data[offset:] + exports
        if section == 10:
            body_count, offset = uleb(data, 0)
            bodies = bytearray(data[:offset])
            for function in range(FUNCTION_IMPORTS, FUNCTION_IMPORTS + body_count):
                body_size, body_start = uleb(data, offset)
                offset = body_start + body_size
                body = data[body_start:offset]
                if function in PROBES:
                    body_offset = start + body_start
                    original_proof = {
                        "function": function,
                        "body_offset": body_offset,
                        "body_bytes": body_size,
                        "body_sha256": digest(body),
                    }
                    for address, (name, opcode) in reversed(PROBES[function].items()):
                        position = address - body_offset
                        original = bytes.fromhex(opcode)
                        assert body[position:position + len(original)] == original
                        proofs[name] = {**original_proof, "instruction_offset": address, "instruction_hex": opcode}
                        slot = encode(counter_indices[name])
                        # Leave the original load and operand stack intact.
                        body = body[:position] + b"\x23" + slot + b"\x41\x01\x6a\x24" + slot + body[position:]
                bodies += encode(len(body)) + body
            assert offset == len(data)
            data = bytes(bodies)
        result += bytes([section]) + encode(len(data)) + data
        cursor = start + size
    assert len(proofs) == len(NAMES)
    return bytes(result), proofs


def function_table_operands(disassembly, tables):
    by_offset = {
        row["memory_offset"]: (source, name)
        for source, definitions in tables.items()
        for name, row in definitions.items()
    }
    assert len(by_offset) == sum(len(rows) for rows in tables.values())
    functions = {}
    current = None
    for line in disassembly.splitlines():
        header = FUNCTION_HEADER.fullmatch(line)
        if header:
            current = int(header[2])
            continue
        match = TABLE_OPERAND.fullmatch(line)
        if match and (memory_offset := int(match[3])) in by_offset:
            source, table = by_offset[memory_offset]
            functions.setdefault(current, {}).setdefault(source, []).append({
                "instruction_offset": int(match[1], 16),
                "opcode": match[2],
                "table": table,
                "memory_offset": memory_offset,
            })
    assert {index: set(sources) for index, sources in functions.items()} == TABLE_OWNERS
    for sources in functions.values():
        for source, references in sources.items():
            assert {ref["table"] for ref in references} == set(tables[source])
    return functions


def link_symbols(link_map):
    assert digest(link_map) == LINK_MAP_SHA256
    text = link_map.decode()
    routes = {}
    for source, (member, *names) in LINK_OBJECTS.items():
        for name in names:
            assert text.count(f"/prefix/lib/{member}:({name})") == 1, (member, name)
        routes[source] = {"archive_member": member, "link_symbols": names}
    return routes


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--graphviz-source", type=Path, required=True)
    parser.add_argument("--link-map", type=Path, required=True)
    parser.add_argument("--wasm-objdump", type=Path, required=True, help="wabt 1.0.39 npm bin/wasm-objdump")
    parser.add_argument("--output", type=Path, required=True, help="new directory for replay files")
    args = parser.parse_args()

    evidence = Path(__file__).resolve().parent
    root = evidence.parents[2]
    prior = runpy.run_path(str(evidence / "verify-generated-parsers.py"))
    replay = prior["verify_current"](root, args.graphviz_source)
    pinned = root / "compliance/evidence/graphviz-label-remedy/current-parser-tables.json"
    assert replay == json.loads(pinned.read_bytes())
    wrapper = root / prior["ROOT_PATH"]
    wasm = prior["wasm_payload"](wrapper.read_bytes())

    assert digest(args.wasm_objdump.read_bytes()) == WABT_OBJDUMP_SHA256
    args.output.mkdir()
    wasm_path = args.output / "current.wasm"
    wasm_path.write_bytes(wasm)
    instrumented, bodies = add_counters(wasm)
    instrumented_path = args.output / "instrumented.wasm"
    instrumented_path.write_bytes(instrumented)
    disassembly = subprocess.check_output(
        ("node", str(args.wasm_objdump), "-d", str(wasm_path)), text=True
    )
    tables = function_table_operands(disassembly, replay["tables"])
    controls = json.loads(subprocess.check_output(
        ("node", str(evidence / "replay-parser-functions.cjs"), str(wrapper), str(instrumented_path)),
        text=True,
    ))
    receipt = {
        "schema": 1,
        "tool": {
            "wabt_npm_version": "1.0.39",
            "npm_archive_integrity": WABT_NPM_INTEGRITY,
            "wasm_objdump_sha256": WABT_OBJDUMP_SHA256,
        },
        "source_archive_sha256": replay["graphviz_generated_source_archive_sha256"],
        "link_map_sha256": LINK_MAP_SHA256,
        "pre_optimization_symbols": link_symbols(args.link_map.read_bytes()),
        "renderer_sha256": replay["renderer_sha256"],
        "wasm_sha256": replay["wasm_sha256"],
        "instrumented_wasm_sha256": digest(instrumented),
        "table_operands": tables,
        "probes": bodies,
        "replay": controls["results"],
    }
    recorded = evidence / "current-parser-functions.json"
    serialized = json.dumps(receipt, indent=2, sort_keys=True) + "\n"
    if serialized.encode("utf-8") != recorded.read_bytes():
        raise ValueError("Graphviz parser function receipt differs")
    print(serialized, end="")


if __name__ == "__main__":
    main()
