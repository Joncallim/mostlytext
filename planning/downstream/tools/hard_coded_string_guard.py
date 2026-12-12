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
   recoverySuggestion, helpAnchor) that returns a bare literal on its next line.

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
    "MacDown2/Packages/MacDownKit/Sources",
)
PACKAGE_ROOT = "MacDown2/Packages/MacDownKit/Sources/"
EXCEPTIONS = Path(__file__).resolve().parent / "hard-coded-string-exceptions.json"

# A literal containing at least two consecutive letters after interpolations
# are removed. Punctuation, numbers and symbols alone are not copy.
WORDS = re.compile(r"[^\W\d_]{2}")
LITERAL = re.compile(r'"(?:\\.|[^"\\])*"')
INTERPOLATION = re.compile(r"\\\((?:[^()]|\([^()]*\))*\)")

APPKIT = re.compile(
    r"(?:\.(?:title|subtitle|stringValue|toolTip|placeholderString|messageText|informativeText|prompt|message"
    r"|nameFieldLabel|label|paletteLabel|alternateTitle|accessibilityLabel|accessibilityHelp|accessibilityTitle)"
    r"\s*=(?!=)\s*"
    r"|\b(?:NSMenuItem|NSMenu|NSButton)\s*\(\s*title\s*:\s*"
    r"|\bNSTextField\s*\(\s*(?:labelWithString|wrappingLabelWithString|string)\s*:\s*"
    r"|\baddButton\s*\(\s*withTitle\s*:\s*"
    r"|\bsetAccessibility(?:Label|Help|Value|Title|Placeholder\w*)\s*\(\s*)"
)
VERBATIM = re.compile(r"\bText\s*\(\s*verbatim\s*:\s*")
SWIFTUI_KEY = re.compile(
    r"(?:\b(?:Text|Button|Label|Toggle|Picker|Menu|Section|LabeledContent|TextField|SecureField|Link"
    r"|ContentUnavailableView|GroupBox|DisclosureGroup|Stepper)\s*\(\s*"
    r"|\.(?:help|accessibilityLabel|accessibilityHint|accessibilityValue|navigationTitle"
    r"|confirmationDialog|alert|badge)\s*\(\s*)"
)
ERROR_KEY = re.compile(
    r"\b(?:NSLocalizedDescriptionKey|NSLocalizedFailureReasonErrorKey|NSLocalizedRecoverySuggestionErrorKey)"
    r"\s*:\s*"
)
ERROR_REQUIREMENT = re.compile(
    r"\bvar\s+(?:errorDescription|failureReason|recoverySuggestion|helpAnchor)\s*:\s*String\?")


def sources(repo: Path) -> list[Path]:
    return sorted(path for root in ROOTS for path in (repo / root).rglob("*.swift")
                  if "Resources" not in path.relative_to(repo / root).parts)


def is_copy(literal: str) -> bool:
    return WORDS.search(INTERPOLATION.sub("", literal[1:-1])) is not None


def leading_literal(text: str) -> str | None:
    match = LITERAL.match(text)
    return match.group() if match else None


def code_lines(text: str) -> list[str]:
    """Blank out comments so they never match, keeping line numbers."""
    lines = []
    for line in text.splitlines():
        stripped = line.lstrip()
        lines.append("" if stripped.startswith(("//", "*", "/*")) else line)
    return lines


def scan(repo: Path) -> tuple[list[dict], int]:
    found: list[dict] = []
    files = sources(repo)
    for source in files:
        relative = source.relative_to(repo).as_posix()
        in_package = relative.startswith(PACKAGE_ROOT)
        lines = code_lines(source.read_text(encoding="utf-8"))
        for index, line in enumerate(lines):
            def record(rule: str, literal: str) -> None:
                if is_copy(literal):
                    found.append({"path": relative, "line": index + 1, "rule": rule, "literal": literal})

            for match in APPKIT.finditer(line):
                literal = leading_literal(line[match.end():])
                if literal is None and not line[match.end():].strip() and index + 1 < len(lines):
                    literal = leading_literal(lines[index + 1].lstrip())
                if literal:
                    record("appkit_literal", literal)
            for match in VERBATIM.finditer(line):
                literal = leading_literal(line[match.end():])
                if literal:
                    record("verbatim_literal", literal)
            if in_package:
                for match in SWIFTUI_KEY.finditer(line):
                    tail = line[match.end():]
                    literal = leading_literal(tail)
                    if literal and "bundle:" not in tail[len(literal):]:
                        record("package_main_bundle_key", literal)
            for match in ERROR_KEY.finditer(line):
                literal = leading_literal(line[match.end():])
                if literal:
                    record("error_userinfo_literal", literal)
            if ERROR_REQUIREMENT.search(line):
                for offset in (0, 1):
                    if index + offset >= len(lines):
                        break
                    candidate = lines[index + offset]
                    body = candidate.split("{", 1)[1] if offset == 0 and "{" in candidate else candidate
                    stripped = body.strip()
                    if stripped.startswith("return "):
                        stripped = stripped[len("return "):]
                    literal = leading_literal(stripped)
                    if literal:
                        record("localized_error_literal", literal)
                        break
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
