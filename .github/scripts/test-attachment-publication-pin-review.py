#!/usr/bin/env python3
"""Pure controls for exact reviewed dependency updates; never execute native code."""
import copy
import importlib.util
from pathlib import Path
import unittest

spec = importlib.util.spec_from_file_location("model_probe", Path(__file__).with_name("run-attachment-publication-probe.py"))
module = importlib.util.module_from_spec(spec)
spec.loader.exec_module(module)


def pin(identity, owner, revision):
    return {"identity": identity, "location": owner, "state": {"revision": revision}}


class ExactPinReviewTests(unittest.TestCase):
    def setUp(self):
        self.before = [pin("textual", "https://github.com/Joncallim/textual", "c52cb5834c4695109aad2cb66294eafbc8f264c8")]
        for name, (owner, previous, _) in module.REVIEWED_INDEPENDENT_PIN_UPDATES.items():
            if previous is not None:
                self.before.append(pin(name, owner, previous))
        self.after = copy.deepcopy(self.before)
        self.after[0]["state"]["revision"] = "dd123d4f7052d84032cafb22c62cd467916518dd"

    def apply_reviewed_updates(self, pins):
        names = {value["identity"] for value in pins}
        for value in pins:
            if value["identity"] in module.REVIEWED_INDEPENDENT_PIN_UPDATES:
                value["state"]["revision"] = module.REVIEWED_INDEPENDENT_PIN_UPDATES[value["identity"]][2]
        for name, (owner, previous, candidate) in module.REVIEWED_INDEPENDENT_PIN_UPDATES.items():
            if previous is None and name not in names:
                pins.append(pin(name, owner, candidate))

    def test_original_model_only_change_keeps_the_original_constraint(self):
        self.assertEqual(module.reviewed_model_pin_delta(self.before, self.after), (True, {}))

    def test_exact_reviewed_updates_are_recorded_with_both_immutable_versions(self):
        self.apply_reviewed_updates(self.after)
        model_changed, recorded = module.reviewed_model_pin_delta(self.before, self.after)
        self.assertTrue(model_changed)
        self.assertEqual(set(recorded), {"neon", "sparkle", "swift-markdown", "swifttreesitter", "swiftui-math", "tree-sitter"})
        for name, (owner, previous, candidate) in module.REVIEWED_INDEPENDENT_PIN_UPDATES.items():
            expected_before = None if previous is None else (owner, previous)
            self.assertEqual(recorded[name], {"original": expected_before, "candidate": (owner, candidate)})

    def test_reviewed_addition_refuses_different_owner_or_revision(self):
        for owner, revision in (
            ("https://github.com/other/Sparkle", "ab7d71291238df6e0492143b120c9b696a35f603"),
            ("https://github.com/sparkle-project/Sparkle", "f" * 40),
        ):
            with self.subTest(owner=owner, revision=revision), self.assertRaisesRegex(SystemExit, "sparkle"):
                module.reviewed_model_pin_delta(self.before, self.after + [pin("sparkle", owner, revision)])

    def test_unreviewed_revisions_owners_removals_and_new_pins_are_rejected(self):
        cases = []
        changed = copy.deepcopy(self.after)
        changed[1]["state"]["revision"] = "0" * 40
        cases.append(changed)
        changed = copy.deepcopy(self.after)
        changed[1]["location"] = "https://github.com/other/Neon"
        cases.append(changed)
        changed = copy.deepcopy(self.after)
        changed[0]["location"] = "https://github.com/other/textual"
        cases.append(changed)
        cases.append(self.after[1:])
        cases.append(self.after[:-1])
        cases.append(self.after + [pin("new-library", "https://github.com/other/new", "1" * 40)])
        cases.append(self.after + [copy.deepcopy(self.after[-1])])
        with self.assertRaises(SystemExit):
            module.reviewed_model_pin_delta(self.before + [copy.deepcopy(self.before[-1])], self.after)
        for changed in cases:
            with self.subTest(changed=changed), self.assertRaises(SystemExit):
                module.reviewed_model_pin_delta(self.before, changed)

    def test_parser_update_alone_does_not_qualify_a_model_repair(self):
        current = copy.deepcopy(self.before)
        parser = next(item for item in current if item["identity"] == "swift-markdown")
        parser["state"]["revision"] = "e3599775e30927d82e83bf1b309ef81ebac2fbf3"
        changed, independent = module.reviewed_model_pin_delta(self.before, current)
        self.assertFalse(changed)
        self.assertEqual(set(independent), {"swift-markdown"})
        parser["state"]["revision"] = "d" * 40
        with self.assertRaisesRegex(SystemExit, "swift-markdown"):
            module.reviewed_model_pin_delta(self.before, current)

    def test_previous_query_checkpoint_is_not_the_current_reviewed_graph(self):
        previous = copy.deepcopy(self.after)
        for value in previous:
            if value["identity"] == "neon":
                value["state"]["revision"] = "72174c8de8f28c957fd48850b90de99899b709ee"
            elif value["identity"] == "swifttreesitter":
                value["state"]["revision"] = "f2163a8bc5d0f1ce76b4cead48ce0f3ade4aa9f3"
        with self.assertRaises(SystemExit):
            module.reviewed_model_pin_delta(self.before, previous)

    def test_previous_shared_subtree_checkpoint_is_not_the_current_compilation_graph(self):
        previous = copy.deepcopy(self.after)
        revisions = {
            "neon": "f97aca5b3c8060323dd98e020fa4cadf8f0fa21f",
            "swifttreesitter": "8a7e21004d4964df8d427b9c8ed1043b63f43ae3",
            "tree-sitter": "cd96b385c813b5e5ae38cbc6e67bd659db327138",
        }
        for row in previous:
            if row["identity"] in revisions:
                row["state"]["revision"] = revisions[row["identity"]]
        with self.assertRaises(SystemExit):
            module.reviewed_model_pin_delta(self.before, previous)

    def test_previous_neon_without_retired_writer_guard_is_not_the_current_graph(self):
        previous = copy.deepcopy(self.after)
        self.apply_reviewed_updates(previous)
        for value in previous:
            if value["identity"] == "neon":
                value["state"]["revision"] = "f702323168da9c6f0fb8120b844e81fd025f2124"
        with self.assertRaises(SystemExit):
            module.reviewed_model_pin_delta(self.before, previous)

    def test_previous_included_range_builder_is_not_the_reviewed_pin(self):
        previous = copy.deepcopy(self.after)
        self.apply_reviewed_updates(previous)
        wrapper = next(pin for pin in previous if pin["identity"] == "swifttreesitter")
        wrapper["state"]["revision"] = "7cf83c59f1d7b6fdbd6ae3b0e212c9824fbf103d"
        with self.assertRaises(SystemExit):
            module.reviewed_model_pin_delta(self.before, previous)

    def test_independent_updates_cannot_qualify_an_unchanged_original_model(self):
        current = copy.deepcopy(self.before)
        self.apply_reviewed_updates(current)
        model_changed, independent = module.reviewed_model_pin_delta(self.before, current)
        self.assertFalse(model_changed)
        self.assertEqual(set(independent), {"neon", "sparkle", "swift-markdown", "swifttreesitter", "swiftui-math", "tree-sitter"})


if __name__ == "__main__":
    unittest.main()
