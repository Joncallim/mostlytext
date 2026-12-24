"""Guard the CI selector against dropping dependent or unknown test suites."""

import importlib.util
import pathlib
import subprocess
import tempfile
import unittest
from unittest import mock


SCRIPT = pathlib.Path(__file__).with_name("select-ci-tests.py")
SPEC = importlib.util.spec_from_file_location("select_ci_tests", SCRIPT)
SELECTOR = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(SELECTOR)
THEME_PROBE = pathlib.Path(__file__).with_name("run-current-line-theme-probe.py")
THEME_SPEC = importlib.util.spec_from_file_location("current_line_theme_probe", THEME_PROBE)
THEME_SELECTOR = importlib.util.module_from_spec(THEME_SPEC)
THEME_SPEC.loader.exec_module(THEME_SELECTOR)


class SelectionTests(unittest.TestCase):
    manifest = {"targets": [
        {"name": "D2Rendering", "type": "regular", "dependencies": []},
        {"name": "D2RenderingTests", "type": "test", "dependencies": [{"byName": ["D2Rendering", None]}]},
        {"name": "ExportDiagramIntegrationTests", "type": "test", "dependencies": [{"byName": ["D2Rendering", None]}]},
        {"name": "GraphvizRendering", "type": "regular", "dependencies": []},
        {"name": "GraphvizRenderingTests", "type": "test", "dependencies": [{"byName": ["GraphvizRendering", None]}]},
        {"name": "DiagramRendering", "type": "regular", "dependencies": []},
        {"name": "DiagramRenderingTests", "type": "test", "dependencies": [{"byName": ["DiagramRendering", None]}]},
        {"name": "TextSearch", "type": "regular", "dependencies": []},
        {"name": "TextSearchTests", "type": "test", "dependencies": [{"byName": ["TextSearch", None]}]},
        {"name": "Themes", "type": "regular", "dependencies": []},
        {"name": "ThemesTests", "type": "test", "dependencies": [{"byName": ["Themes", None]}]},
        {"name": "ThemeConsumerTests", "type": "test", "dependencies": [{"byName": ["Themes", None]}]},
    ]}

    def test_d2_source_selects_dependent_tests_and_app_integrations(self):
        mode, selected, app_mode, app = SELECTOR.select(
            ["MacDown2/Packages/MacDownKit/Sources/D2Rendering/Resources/render.js"], self.manifest
        )
        self.assertEqual(mode, "selected")
        self.assertEqual(selected, "D2RenderingTests|ExportDiagramIntegrationTests")
        self.assertEqual(app_mode, "selected")
        self.assertIn("D2PreviewIntegrationTests", app)
        self.assertIn("MermaidExportRegistryTests", app)

    def test_package_test_only_change_does_not_run_app_tests(self):
        mode, selected, app_mode, app = SELECTOR.select(
            ["MacDown2/Packages/MacDownKit/Tests/D2RenderingTests/D2WebRendererTests.swift"], self.manifest
        )
        self.assertEqual((mode, selected, app_mode, app), ("selected", "D2RenderingTests", "none", ()))

    def test_graphviz_and_mermaid_use_reviewed_app_suites(self):
        for target, expected in (
            ("GraphvizRendering", "GraphvizPreviewIntegrationTests"),
            ("DiagramRendering", "MermaidPreviewIntegrationTests"),
        ):
            with self.subTest(target=target):
                mode, selected, app_mode, app = SELECTOR.select(
                    [f"MacDown2/Packages/MacDownKit/Sources/{target}/Renderer.swift"], self.manifest
                )
                self.assertEqual((mode, app_mode), ("selected", "selected"))
                self.assertIn(target + "Tests", selected)
                self.assertIn(expected, app)

    def test_combined_renderer_changes_union_app_suites(self):
        mode, selected, app_mode, app = SELECTOR.select([
            "MacDown2/Packages/MacDownKit/Sources/GraphvizRendering/GraphvizWebRenderer.swift",
            "MacDown2/Packages/MacDownKit/Sources/DiagramRendering/MermaidWebRenderer.swift",
        ], self.manifest)
        self.assertEqual((mode, app_mode), ("selected", "selected"))
        self.assertIn("GraphvizRenderingTests", selected)
        self.assertIn("DiagramRenderingTests", selected)
        self.assertIn("GraphvizPreviewIntegrationTests", app)
        self.assertIn("MermaidPreviewIntegrationTests", app)

    def test_text_search_and_its_independently_checked_ledgers_select_related_suites(self):
        paths = [
            "MacDown2/Packages/MacDownKit/Sources/TextSearch/WorkspaceReplaceEngine.swift",
            "MacDown2/Packages/MacDownKit/Sources/TextSearch/Resources/Localizable.xcstrings",
            "MacDown2/Packages/MacDownKit/Tests/TextSearchTests/WorkspaceReplaceSafetyTests.swift",
            "planning/downstream/mostlytext-localization-inventory.json",
            "planning/downstream/plain-string-sink-ledger-2026-11-09.json",
        ]
        mode, selected, app_mode, app = SELECTOR.select(paths, self.manifest)
        self.assertEqual((mode, selected, app_mode), ("selected", "TextSearchTests", "selected"))
        self.assertEqual(set(app), {
            "DocumentEditorFindNavigationTests",
            "FolderReplaceModelTests",
            "FolderSearchCancellationTests",
            "FolderSearchCountCopyTests",
            "FolderSearchModelTests",
            "FolderSearchNavigationTests",
            "NavigationOriginTests",
            "QuickOpenModelTests",
            "QuickOpenStaleOriginTests",
            "WorkspaceIndexFreshnessTests",
            "WorkspaceIndexRefreshBehaviorTests",
            "WorkspaceIndexRootPublicationTests",
        })
        self.assertEqual(SELECTOR.select(paths[-2:], self.manifest), ("none", "", "none", ()))

    def test_theme_only_product_and_probe_changes_select_theme_package_and_app_suites(self):
        paths = [
            "MacDown2/Packages/MacDownKit/Sources/Themes/ThemeController.swift",
            "MacDown2/MacDown2/ThemeCatalogModel+Actions.swift",
            "MacDown2/MacDown2Tests/ThemeCatalogModelTests.swift",
            ".github/scripts/run-current-line-theme-probe.py",
            ".github/workflows/current-line-theme-probe.yml",
            ".github/scripts/select-ci-tests.py",
            ".github/scripts/test_select_ci_tests.py",
            "planning/downstream/issue17-theme-catalog-mutation-authority-2026-11-20.md",
        ]
        self.assertTrue(THEME_SELECTOR.is_theme_only_paths(paths))
        self.assertEqual(SELECTOR.select(paths, self.manifest),
                         ("selected", "ThemesTests", "selected", tuple(sorted(SELECTOR.THEME_APP_SUITES))))
        self.assertEqual(SELECTOR.select(paths[1:3], self.manifest), ("full", "", "full", ()))
        self.assertFalse(THEME_SELECTOR.is_theme_only_paths(paths + [
            "MacDown2/Packages/MacDownKit/Sources/EditorCore/Document.swift",
        ]))

    def test_theme_app_change_with_unrelated_package_source_falls_back_to_full(self):
        paths = [
            "MacDown2/Packages/MacDownKit/Sources/TextSearch/WorkspaceReplaceEngine.swift",
            "MacDown2/MacDown2/ThemeCatalogModel+Actions.swift",
        ]
        self.assertEqual(SELECTOR.select(paths, self.manifest), ("full", "", "full", ()))

    def test_other_theme_source_keeps_dependency_graph_consumers(self):
        paths = [
            "MacDown2/Packages/MacDownKit/Sources/Themes/ThemeFile.swift",
            "MacDown2/MacDown2/ThemeCatalogModel+Actions.swift",
        ]
        mode, selected, app_mode, app = SELECTOR.select(paths, self.manifest)
        self.assertEqual((mode, selected, app_mode),
                         ("selected", "ThemeConsumerTests|ThemesTests", "selected"))
        self.assertEqual(app, tuple(sorted(SELECTOR.THEME_APP_SUITES)))

    def test_unknown_or_shared_input_falls_back_to_full(self):
        for path in (
            "MacDown2/Packages/MacDownKit/Package.swift",
            "MacDown2/Packages/MacDownKit/Sources/NewTarget/Feature.swift",
            ".github/workflows/ci.yml",
        ):
            with self.subTest(path=path):
                self.assertEqual(SELECTOR.select([path], self.manifest)[0], "full")

    def test_app_only_change_keeps_all_app_tests_without_package_tests(self):
        paths = [
            "MacDown2/MacDown2/WindowController.swift",
            "MacDown2/MacDown2Tests/StatusBarEncodingOriginTests.swift",
            "planning/downstream/issue17-encoding-action-lifetime-2026-11-21.md",
        ]
        self.assertEqual(SELECTOR.select(paths, self.manifest), ("app-only", "", "full", ()))

    def test_mixed_app_and_package_change_keeps_package_dependents_and_all_app_tests(self):
        paths = [
            "MacDown2/Packages/MacDownKit/Sources/D2Rendering/Renderer.swift",
            "MacDown2/MacDown2/WindowController.swift",
        ]
        self.assertEqual(
            SELECTOR.select(paths, self.manifest),
            ("selected", "D2RenderingTests|ExportDiagramIntegrationTests", "full", ()),
        )

    def test_package_documentation_runs_no_product_tests(self):
        self.assertEqual(SELECTOR.select(["MacDown2/Packages/MacDownKit/README.md"], self.manifest)[0], "none")

    def test_missing_or_empty_diff_runs_full_suites(self):
        self.assertEqual(SELECTOR.select([], self.manifest), ("full", "", "full", ()))

    def test_product_change_with_planning_note_keeps_target_selection(self):
        mode, selected, app_mode, _ = SELECTOR.select([
            "MacDown2/Packages/MacDownKit/Sources/D2Rendering/Resources/render.js",
            "planning/downstream/issue7-d2-layout-failure-2026-11-18.md",
        ], self.manifest)
        self.assertEqual((mode, selected, app_mode),
                         ("selected", "D2RenderingTests|ExportDiagramIntegrationTests", "selected"))

    def test_release_sampler_uses_its_own_workflow(self):
        sampler = ".github/scripts/sample-diagram-budget-memory.py"
        self.assertEqual(SELECTOR.select([sampler], self.manifest)[0], "none")
        self.assertEqual(SELECTOR.select([".github/scripts/select-ci-tests.py"], self.manifest)[0], "none")
        mode, selected, app_mode, _ = SELECTOR.select([
            sampler, "MacDown2/Packages/MacDownKit/Sources/GraphvizRendering/GraphvizWebRenderer.swift",
        ], self.manifest)
        self.assertEqual((mode, selected, app_mode), ("selected", "GraphvizRenderingTests", "selected"))



class DebugProbeTests(unittest.TestCase):
    def exercise(self, runs):
        with tempfile.TemporaryDirectory() as temporary:
            output = pathlib.Path(temporary)

            def complete(command, **options):
                self.assertEqual(options["timeout"], 600)
                status, contents = next(runs)
                options["stdout"].write(contents)
                if status is None:
                    raise subprocess.TimeoutExpired(command, 600)
                return subprocess.CompletedProcess(command, status)

            with mock.patch.object(THEME_SELECTOR.subprocess, "run", side_effect=complete) as invoked:
                result = THEME_SELECTOR.run_debug_groups(
                    ["owned", "--no-parallel", "--filter", "EditorCoreTests|HighlightingTests|ThemesTests"],
                    output, {}, output)
                return result, [call.args[0] for call in invoked.call_args_list], (output / "probe.log").read_text()

    probes = (
        "✔ Test preEditPlainParagraphWindowRefusesStructuralEdits() passed\n"
        "✔ Test consecutiveEditsAndViewportMoveKeepExactVisibleCaptures() passed\n"
        "✔ Test inWordInsertionKeepsOneMegabyteVisibleCapturesExact() passed\n"
        "✔ Test realSectionCapturesPaintThroughPublicStylerAcrossEditsAndViewportMoves() passed\n"
        "✔ Test oracleRootWindowsAndInlineCapturesAfterEdits() passed\n"
        "✔ Test run with 5 tests in 3 suites passed after 258 seconds.\n"
    )
    rest = "✔ Test run with 1286 tests in 182 suites passed after 285 seconds.\n"

    def test_nested_filter_and_its_complement_share_the_binary(self):
        counts, commands, log = self.exercise(iter([(0, self.probes), (0, self.rest)]))
        self.assertEqual(counts, (1291, 185))
        self.assertEqual(len(commands), 2)
        selector = "MarkdownPreEditWindowProbeTests|MarkdownSectionCacheSequentialProbeTests|MarkdownViewportWindowProbeTests"
        self.assertEqual(commands[0], ["owned", "--no-parallel", "--filter", selector])
        self.assertEqual(commands[1], ["owned", "--no-parallel", "--filter",
                                       "EditorCoreTests|HighlightingTests|ThemesTests", "--skip", selector])
        self.assertIn(self.probes, log)
        self.assertIn(self.rest, log)

    def test_empty_duplicated_missing_or_failed_executions_are_rejected(self):
        for first, second in [
            ((1, self.probes), (0, self.rest)), ((0, self.probes), (1, self.rest)),
            ((0, self.rest), (0, self.probes)), ((0, self.probes), (0, self.probes)),
            ((0, self.probes), (0, "")), ((0, self.probes), (0, self.rest * 2)),
            ((0, self.probes), (0, "Test run with 0 tests in 0 suites passed")),
            ((0, self.probes.replace("consecutiveEdits", "absent")), (0, self.rest)),
            ((0, self.probes.replace("inWordInsertion", "absent")), (0, self.rest)),
            ((0, self.probes.replace("realSectionCaptures", "absent")), (0, self.rest))
        ]:
            with self.subTest(first=first, second=second), self.assertRaises(SystemExit):
                self.exercise(iter([first, second]))

    def test_a_timeout_cannot_use_the_other_result(self):
        with self.assertRaises(subprocess.TimeoutExpired):
            self.exercise(iter([(0, self.probes), (None, self.rest)]))


if __name__ == "__main__":
    unittest.main()
