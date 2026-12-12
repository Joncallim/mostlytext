#!/usr/bin/env python3
"""Reject new hard-coded user-facing copy in production Swift.

This complements plain_string_sink_audit.py, which binds a selected set of
reviewed routes to exact source bytes. This guard has no hashes: it scans every
first-party production Swift input for five patterns that bypass String
Catalogs, and fails on any match that is not a reviewed exception.

1. A string literal with words assigned to an AppKit-style UI property on any
   receiver (title, stringValue, toolTip, placeholderString, messageText,
   informativeText, prompt, message, label, ...), passed to NSMenuItem /
   NSMenu / NSButton / NSTextField constructors, addButton(withTitle:) or a
   setAccessibility*(...) setter, without String(localized:).
2. Text(verbatim:) with a literal containing words.
3. In package sources, a SwiftUI view or modifier given a literal key without
   a bundle: argument. Such a key resolves against the app's main bundle, not
   the package catalog that owns the copy.
4. NSLocalizedDescriptionKey (or failure-reason / recovery-suggestion keys)
   given a bare literal.
5. A LocalizedError requirement (errorDescription, failureReason,
   recoverySuggestion, helpAnchor) whose body returns a bare literal, directly,
   after return, or from a switch case or if branch.

Comments are ignored and literals may be raw (#"..."#), multi-line or split
from their call onto the next line. An AppKit assignment is also checked for a
ternary of literals.

It is a regex review aid, not a Swift parser. Values computed elsewhere and
SwiftUI literal keys in the app target (which the compiled-string coverage
check already proves) are out of its scope.
"""

from __future__ import annotations

import argparse
import json
from pathlib import Path
import re


ROOTS = (
    "MacDown2/MacDown2",
    "MacDown2/MacDown2CLI",
    "MacDown2/MacDown2QuickLook",
    "MacDown2/MacDown2QuickLookWorker",
    "MacDown2/Packages/MacDownKit/Sources",
    "MacDown2/Packages/MathSyntax/Sources",
)
PACKAGE_PREFIX = "MacDown2/Packages/"
EXCEPTIONS = Path(__file__).resolve().parent / "hard-coded-string-exceptions.json"

# A literal containing at least two consecutive letters after interpolations
# are removed. Punctuation, numbers and symbols alone are not copy.
WORDS = re.compile(r"[^\W\d_]{2}")

APPKIT = re.compile(
    r"(?:\.(?:title|subtitle|stringValue|toolTip|placeholderString|messageText|informativeText|prompt|message"
    r"|nameFieldLabel|label|paletteLabel|alternateTitle|accessibilityLabel|accessibilityHelp|accessibilityTitle)"
    r"\s*\+?=(?!=)"
    r"|\b(?:NSMenuItem|NSMenu)\s*\(\s*title\s*:"
    r"|\bNSButton\s*\(\s*(?:title|checkboxWithTitle|radioButtonWithTitle)\s*:"
    r"|\bNSTextField\s*\(\s*(?:labelWithString|wrappingLabelWithString|string)\s*:"
    r"|\baddButton\s*\(\s*withTitle\s*:"
    r"|\bsetAccessibility(?:Label|Help|Value|Title|Placeholder\w*)\s*\()"
)
VERBATIM = re.compile(r"\bText\s*\(\s*verbatim\s*:")
SWIFTUI_KEY = re.compile(
    r"(?:\b(?:Text|Button|Label|Toggle|Picker|Menu|Section|LabeledContent|TextField|SecureField|Link"
    r"|ContentUnavailableView|GroupBox|DisclosureGroup|Stepper)\s*\("
    r"|\.(?:help|accessibilityLabel|accessibilityHint|accessibilityValue|navigationTitle"
    r"|confirmationDialog|alert|badge)\s*\()"
)
ERROR_KEY = re.compile(
    r"\b(?:NSLocalizedDescriptionKey|NSLocalizedFailureReasonErrorKey|NSLocalizedRecoverySuggestionErrorKey)"
    r"\s*:"
)
ERROR_REQUIREMENT = re.compile(
    r"\bvar\s+(?:errorDescription|failureReason|recoverySuggestion|helpAnchor)\s*:\s*String\?")
STATEMENT_KEYWORD = re.compile(r"\b(?:return|else|in)\s*$")
ARGUMENT_LABEL = re.compile(r"[(,]\s*\w+\s*:$")
CASE_LABEL = re.compile(r"(?:^|[\s;{])(?:case\b[^\n]*|default\s*)$")


def sources(repo: Path) -> list[Path]:
    return sorted(path for root in ROOTS for path in (repo / root).rglob("*.swift")
                  if "Resources" not in path.relative_to(repo / root).parts)


class Source:
    """Swift text with comments blanked and literal interiors masked.

    `code` keeps literals and blanks comments; `shape` also masks every
    literal's contents with underscores, so pattern, bracket and keyword
    matching never sees text inside a string. Offsets and newlines are kept,
    so a position means the same character in all three views.
    """

    def __init__(self, text: str):
        self.text = text
        self.literals: dict[int, int] = {}
        code = list(text)
        shape = list(text)
        i = 0
        while i < len(text):
            if text.startswith("//", i):
                end = text.find("\n", i)
                end = len(text) if end < 0 else end
                self._blank(code, shape, i, end)
                i = end
            elif text.startswith("/*", i):
                end = self._block_comment_end(i)
                self._blank(code, shape, i, end)
                i = end
            elif (end := self._literal_end(i)) is not None:
                self.literals[i] = end
                for j in range(i, end):
                    if shape[j] not in '"#\n':
                        shape[j] = "_"
                i = end
            else:
                i += 1
        self.code = "".join(code)
        self.shape = "".join(shape)

    @staticmethod
    def _blank(code: list[str], shape: list[str], start: int, end: int) -> None:
        for j in range(start, end):
            if code[j] != "\n":
                code[j] = " "
                shape[j] = " "

    def _block_comment_end(self, i: int) -> int:
        depth, i = 0, i
        while i < len(self.text):
            if self.text.startswith("/*", i):
                depth, i = depth + 1, i + 2
            elif self.text.startswith("*/", i):
                depth, i = depth - 1, i + 2
                if depth == 0:
                    return i
            else:
                i += 1
        return len(self.text)

    def _literal_end(self, i: int) -> int | None:
        text = self.text
        hashes = 0
        while i + hashes < len(text) and text[i + hashes] == "#":
            hashes += 1
        start = i + hashes
        if not text.startswith('"', start) or (hashes and i > 0 and (text[i - 1].isalnum() or text[i - 1] == "_")):
            return None
        multiline = text.startswith('"""', start)
        close = ('"""' if multiline else '"') + "#" * hashes
        escape = "\\" + "#" * hashes
        j = start + (3 if multiline else 1)
        while j < len(text):
            if text.startswith(escape + "(", j):
                j = self._interpolation_end(j + len(escape) + 1)
            elif text.startswith(escape, j):
                j += len(escape) + 1
            elif text.startswith(close, j):
                return j + len(close)
            elif text[j] == "\n" and not multiline:
                return j
            else:
                j += 1
        return len(text)

    def _interpolation_end(self, j: int) -> int:
        depth = 1
        while j < len(self.text) and depth:
            end = self._literal_end(j)
            if end is not None:
                j = end
                continue
            depth += {"(": 1, ")": -1}.get(self.text[j], 0)
            j += 1
        return j

    def literal_at(self, position: int) -> tuple[int, str] | None:
        """The literal starting at the first non-space character from position."""
        while position < len(self.shape) and self.shape[position] in " \t\r\n":
            position += 1
        end = self.literals.get(position)
        return (position, self.text[position:end]) if end is not None else None

    def closing(self, opening: int, pair: str = "()") -> int:
        depth = 0
        for j in range(opening, len(self.shape)):
            depth += {pair[0]: 1, pair[1]: -1}.get(self.shape[j], 0)
            if depth == 0:
                return j
        return len(self.shape)

    def line(self, position: int) -> int:
        return self.text.count("\n", 0, position) + 1


def is_copy(literal: str) -> bool:
    body = literal.strip("#")
    body = body[3:-3] if body.startswith('"""') and len(body) >= 6 else body[1:-1]
    hashes = len(literal) - len(literal.lstrip("#"))
    body = re.sub(r"\\" + "#" * hashes + r"\((?:[^()]|\([^()]*\))*\)", "", body)
    return WORDS.search(body) is not None


def ternary_literals(source: Source, start: int) -> list[tuple[int, str]]:
    """Copy literals in a `cond ? "a" : "b"` value on the rest of the line."""
    end = source.shape.find("\n", start)
    end = len(source.shape) if end < 0 else end
    found = []
    for position, close in source.literals.items():
        if start <= position < end:
            before = source.shape[start:position].rstrip()
            if before.endswith("?") or before.endswith(" :"):
                found.append((position, source.text[position:close]))
    return found


def statement_literals(source: Source, start: int, end: int) -> list[tuple[int, str]]:
    """Literals in a body that are a returned value rather than an argument."""
    found = []
    for position, close in source.literals.items():
        if not start < position < end:
            continue
        before = source.shape[start:position].rstrip()
        line = before[before.rfind("\n") + 1:]
        if (before.endswith(("{", ";")) or STATEMENT_KEYWORD.search(before)
                or (before.endswith(":") and not ARGUMENT_LABEL.search(before)
                    and CASE_LABEL.search(line[:-1]))):
            found.append((position, source.text[position:close]))
    return found


def scan(repo: Path) -> tuple[list[dict], int]:
    found: list[dict] = []
    files = sources(repo)
    for path in files:
        relative = path.relative_to(repo).as_posix()
        source = Source(path.read_text(encoding="utf-8"))

        def record(rule: str, hit: tuple[int, str] | None) -> None:
            if hit and is_copy(hit[1]):
                found.append({"path": relative, "line": source.line(hit[0]), "rule": rule, "literal": hit[1]})

        for match in APPKIT.finditer(source.shape):
            hit = source.literal_at(match.end())
            if hit:
                record("appkit_literal", hit)
            elif match.group().rstrip().endswith("="):
                for ternary in ternary_literals(source, match.end()):
                    record("appkit_literal", ternary)
        for match in VERBATIM.finditer(source.shape):
            record("verbatim_literal", source.literal_at(match.end()))
        if relative.startswith(PACKAGE_PREFIX):
            for match in SWIFTUI_KEY.finditer(source.shape):
                hit = source.literal_at(match.end())
                arguments = source.shape[match.end():source.closing(match.end() - 1)]
                if hit and not re.search(r"\bbundle\s*:", arguments):
                    record("package_main_bundle_key", hit)
        for match in ERROR_KEY.finditer(source.shape):
            record("error_userinfo_literal", source.literal_at(match.end()))
        for match in ERROR_REQUIREMENT.finditer(source.shape):
            opening = source.shape.find("{", match.end())
            if opening >= 0:
                for hit in statement_literals(source, opening, source.closing(opening, "{}")):
                    record("localized_error_literal", hit)
    found.sort(key=lambda row: (row["path"], row["line"]))
    return found, len(files)


def load_exceptions(path: Path) -> list[dict]:
    data = json.loads(path.read_text(encoding="utf-8"))
    if data.get("schema") != 1 or type(data.get("exceptions")) is not list:
        raise ValueError("unsupported exceptions file")
    for row in data["exceptions"]:
        if not all(type(row.get(key)) is str and row.get(key) for key in ("path", "rule", "literal", "reason")):
            raise ValueError(f"malformed exception: {row}")
    return data["exceptions"]


def check(repo: Path, exceptions_path: Path) -> dict:
    found, count = scan(repo)
    exceptions = load_exceptions(exceptions_path)
    key = lambda row: (row["path"], row["rule"], row["literal"])  # noqa: E731
    allowed = {key(row) for row in exceptions}
    unreviewed = [row for row in found if key(row) not in allowed]
    seen = {key(row) for row in found}
    stale = [row for row in exceptions if key(row) not in seen]
    result = {"status": "passed" if not unreviewed and not stale else "failed",
              "production_swift_inputs": count, "matches": len(found),
              "reviewed_exceptions": len(exceptions)}
    if unreviewed:
        result["unreviewed"] = unreviewed
    if stale:
        result["stale_exceptions"] = stale
    return result


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("--repo", type=Path, default=Path(__file__).resolve().parents[3])
    parser.add_argument("--exceptions", type=Path, default=EXCEPTIONS)
    args = parser.parse_args()
    try:
        result = check(args.repo.resolve(), args.exceptions)
    except (OSError, ValueError, TypeError, KeyError) as error:
        print(json.dumps({"status": "invalid", "error": str(error)}))
        return 2
    print(json.dumps(result, ensure_ascii=False, indent=2 if result["status"] != "passed" else None))
    return 0 if result["status"] == "passed" else 1


if __name__ == "__main__":
    raise SystemExit(main())
