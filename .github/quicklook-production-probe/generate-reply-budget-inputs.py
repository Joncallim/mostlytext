"""Generate source-pinned ordinary and technical fixtures for the hosted Finder budget."""
import hashlib
import json
import sys
from pathlib import Path

root = Path(sys.argv[1])
root.mkdir(parents=True)
records = []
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
    records.append({"name":name, "kind":kind, "utf8_bytes":size, "utf16_units":size,
                    "sha256":hashlib.sha256(source).hexdigest()})


sizes = [110000, 150000, 195000, 245000]
for number, size in enumerate(sizes, start=1):
    write("technical", number, size, technical, ordinary_blocks[(number - 1) % len(ordinary_blocks)])
for number, size in enumerate(sizes, start=1):
    # Identical bytes outside the two fence info strings and the unique heading.
    no_other_engines = technical.replace("```d2\n", "```xx\n").replace("```dot\n", "```txt\n")
    write("technical", number + 4, size, no_other_engines, ordinary_blocks[(number - 1) % len(ordinary_blocks)])
(root.parent / "production-quicklook-budget-fixtures.json").write_text(json.dumps(records, indent=2) + "\n")
