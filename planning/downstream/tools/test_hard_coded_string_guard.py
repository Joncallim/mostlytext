"""Negative controls for the hard-coded user-facing string guard."""

import json
from pathlib import Path
import sys
import tempfile
import unittest

sys.path.insert(0, str(Path(__file__).parent))
import hard_coded_string_guard as subject

APP = "MacDown2/MacDown2/View.swift"
PACKAGE = "MacDown2/Packages/MacDownKit/Sources/Preview/View.swift"


class HardCodedStringGuardTests(unittest.TestCase):
    def make_repo(self, files: dict[str, str], exceptions: list[dict] | None = None) -> tuple[Path, Path]:
        temporary = tempfile.TemporaryDirectory()
        self.addCleanup(temporary.cleanup)
        repo = Path(temporary.name)
        for relative, source in files.items():
            path = repo / relative
            path.parent.mkdir(parents=True, exist_ok=True)
            path.write_text(source, encoding="utf-8")
        allow = repo / "exceptions.json"
        allow.write_text(json.dumps({"schema": 1, "exceptions": exceptions or []}), encoding="utf-8")
        return repo, allow

    def rules(self, source: str, relative: str = APP) -> list[str]:
        repo, _ = self.make_repo({relative: source})
        return [row["rule"] for row in subject.scan(repo)[0]]

    def test_appkit_literal_on_any_receiver_is_found(self):
        self.assertEqual(self.rules('button.title = "Open Folder"\n'), ["appkit_literal"])
        self.assertEqual(self.rules('field.placeholderString =\n    "Search files"\n'), ["appkit_literal"])
        self.assertEqual(self.rules('let item = NSMenuItem(title: "Reveal", action: nil, keyEquivalent: "")\n'),
                         ["appkit_literal"])
        self.assertEqual(self.rules('view.setAccessibilityLabel("Close")\n'), ["appkit_literal"])
        self.assertEqual(self.rules('alert.addButton(withTitle: "Cancel")\n'), ["appkit_literal"])
        self.assertEqual(self.rules('let label = NSTextField(labelWithString: "Ready")\n'), ["appkit_literal"])

    def test_localized_symbolic_and_comparison_routes_pass(self):
        self.assertEqual(self.rules('button.title = String(localized: "Open Folder")\n'), [])
        self.assertEqual(self.rules('alert.informativeText = String(\n    localized: "Body")\n'), [])
        self.assertEqual(self.rules('item.title = "…"\nitem.title = "\\(count)"\n'), [])
        self.assertEqual(self.rules('if item.title == "Open" { }\n'), [])
        self.assertEqual(self.rules('// button.title = "Commented"\n'), [])

    def test_verbatim_copy_is_found_but_data_is_not(self):
        self.assertEqual(self.rules('Text(verbatim: "Untitled")\n'), ["verbatim_literal"])
        self.assertEqual(self.rules('Text(verbatim: "\\(size) pt")\n'), ["verbatim_literal"])
        self.assertEqual(self.rules('Text(verbatim: "\\(first)–\\(last)")\nText(verbatim: name)\n'), [])

    def test_package_keys_need_their_own_bundle(self):
        self.assertEqual(self.rules('Text("Preview failed")\n', PACKAGE), ["package_main_bundle_key"])
        self.assertEqual(self.rules('.help("Copy")\n', PACKAGE), ["package_main_bundle_key"])
        self.assertEqual(self.rules('Text("Preview failed", bundle: .module)\n', PACKAGE), [])
        # The app target's own literal keys resolve against its main bundle.
        self.assertEqual(self.rules('Text("Preview failed")\n'), [])

    def test_error_copy_literals_are_found(self):
        self.assertEqual(self.rules('NSError(domain: d, code: 1, userInfo: [NSLocalizedDescriptionKey: "Failed"])\n'),
                         ["error_userinfo_literal"])
        self.assertEqual(self.rules('var errorDescription: String? {\n    "The file could not be read."\n}\n'),
                         ["localized_error_literal"])
        self.assertEqual(self.rules('var errorDescription: String? { return "Failed" }\n'),
                         ["localized_error_literal"])
        self.assertEqual(self.rules('var errorDescription: String? {\n    String(localized: "Failed")\n}\n'), [])

    def test_check_requires_reviewed_exceptions_and_rejects_stale_ones(self):
        row = {"path": APP, "rule": "verbatim_literal", "literal": '"`code`"', "reason": "Sample syntax."}
        repo, allow = self.make_repo({APP: 'Text(verbatim: "`code`")\n'}, [row])
        self.assertEqual(subject.check(repo, allow)["status"], "passed")
        repo, allow = self.make_repo({APP: 'Text(verbatim: "`code`")\n'})
        self.assertEqual(subject.check(repo, allow)["status"], "failed")
        repo, allow = self.make_repo({APP: "Text(verbatim: name)\n"}, [row])
        result = subject.check(repo, allow)
        self.assertEqual(result["status"], "failed")
        self.assertIn("stale_exceptions", result)

    def test_exception_needs_a_reason(self):
        repo, allow = self.make_repo({APP: ""}, [{"path": APP, "rule": "verbatim_literal", "literal": '"x"'}])
        with self.assertRaises(ValueError):
            subject.check(repo, allow)

    def test_repository_passes(self):
        result = subject.check(Path(__file__).resolve().parents[3], subject.EXCEPTIONS)
        self.assertEqual(result["status"], "passed", result)


if __name__ == "__main__":
    unittest.main()
