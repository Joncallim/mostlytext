"""Generate source-pinned ordinary and technical fixtures for the installed Finder budget."""
import hashlib
import json
import sys
from pathlib import Path

if len(sys.argv) != 2:
    raise SystemExit("Pass a new fixture directory in a fresh temporary folder")
root = Path(sys.argv[1])
root.mkdir(parents=True)
records = []
ordinary_sizes = [1024, 8192, 25000, 100000, 250000, 512000, 768000, 1000000]
ordinary_blocks = [
    "This paragraph describes an ordinary Markdown file and its local Finder preview. "
    "The paper document compares several types of prose for the same test.\n\n",
    "## Reading\n\n- A short line of notes\n- A second line of notes\n\n"
    "This list and paragraph use ordinary Markdown formatting only.\n\n",
    "The document has **bold words**, *emphasis*, and ordinary line breaks.\n\n"
    "A second paragraph exercises a separate block in the document.\n\n",
]
technical = (
    "Inline equation $x^2$ at the start of the document.\n\n"
    "```mermaid\nflowchart LR\nA[QLMERMAID] --> B[RESULT]\n```\n\n"
    "```d2\na: QLD2\nb: RESULT\na -> b\n```\n\n"
    "```dot\ndigraph G { QLGRAPHVIZ -> RESULT; }\n```\n\n"
)


def write(kind, number, size, leading_text, body):
    name = f"budget-{kind}-{number:02d}.md"
    heading = f"# QL_BUDGET_{kind.upper()}_{number:02d}\n\n"
    prefix = (heading + leading_text).encode("ascii")
    block = body.encode("ascii")
    remaining = size - len(prefix)
    assert remaining > 0
    source = prefix + (block * (1 + remaining // len(block)))[:remaining]
    assert len(source) == size
    (root / name).write_bytes(source)
    records.append({"name": name, "kind": kind, "utf8_bytes": size, "utf16_units": size,
                    "sha256": hashlib.sha256(source).hexdigest()})


for block_number, body in enumerate(ordinary_blocks):
    for size_number, size in enumerate(ordinary_sizes, start=1):
        write("ordinary", block_number * len(ordinary_sizes) + size_number, size, "", body)
for number, size in enumerate([110000, 150000, 195000, 245000], start=1):
    write("technical", number, size, technical, ordinary_blocks[(number - 1) % len(ordinary_blocks)])
with (root.parent / "production-quicklook-budget-fixtures.json").open("x", encoding="utf-8") as inventory:
    inventory.write(json.dumps(records, indent=2) + "\n")
