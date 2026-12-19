#!/usr/bin/env python3
from __future__ import annotations

import tempfile
import unittest
from unittest.mock import patch
from pathlib import Path

import verify_source_hygiene as vsh


class SourceHygieneVerifierTests(unittest.TestCase):
    def test_wrapping_preserves_required_forbidden_count_and_order_checks(self) -> None:
        scope = ("file", "Sample.swift")
        call = 'Field(title: "Two  spaces", value: value)'
        source = 'Field(\n  title: "Two  spaces",\n  value: value\n)\n  .focused($focus)'
        with patch.object(vsh, "_read", return_value=source):
            self.assertEqual(vsh.source_hygiene_failures([
                ("contains", scope, call + ".focused($focus)"),
                ("order", scope, call, ".focused"),
                ("count_eq", scope, call, 1),
            ]), [])
            self.assertEqual(len(vsh.source_hygiene_failures([
                ("contains", scope, call.replace("  ", " ")),
                ("absent", scope, call),
                ("absent_except", scope, call, []),
                ("count_ge", scope, call, 2),
                ("order", scope, ".focused", call),
            ])), 5)

    def test_wrapped_enum_case_is_an_argument_not_a_chained_modifier(self):
        source = "CommandGroup(\n  replacing:\n    .appSettings\n) {}"
        with patch.object(vsh, "_read", return_value=source):
            rule = ("absent", ("file", "Commands.swift"), "CommandGroup(replacing: .appSettings)")
            self.assertEqual(len(vsh.source_hygiene_failures([rule])), 1)
        self.assertEqual(vsh.fold_swift_lines("let x =\n  .active"), "let x = .active")
        self.assertEqual(vsh.fold_swift_lines("field\n  .focused()"), "field.focused()")

    def test_native_editor_check_distinguishes_wrappers_and_comments(self) -> None:
        rule = ("absent_call", ("file", "View.swift"), "TextEditor")
        with patch.object(vsh, "_read", return_value='PlainTextEditor(\n text: x) // TextEditor(\n"TextEditor("'):
            self.assertFalse(vsh.source_hygiene_failures([rule]))
        with patch.object(vsh, "_read", return_value="/* note\n /* TextEditor(text: x) */ \n */"):
            self.assertFalse(vsh.source_hygiene_failures([rule]))
        with patch.object(vsh, "_read", return_value="SwiftUI.TextEditor(\n text: x)"):
            self.assertTrue(vsh.source_hygiene_failures([rule]))

    def test_real_tree_passes(self) -> None:
        # The gate is green on the committed tree: every extracted source-shape
        # invariant holds against the real Apple sources.
        self.assertEqual(vsh.source_hygiene_failures(), [])

    def test_contains_violation_flagged(self) -> None:
        failures = vsh.source_hygiene_failures(
            [("contains", ("file", "Package.swift"), "NO_SUCH_FRAGMENT_ZZZ")]
        )
        self.assertEqual(len(failures), 1)
        self.assertIn("missing required fragment", failures[0])

    def test_absent_violation_flagged(self) -> None:
        # Package.swift certainly contains "swift".
        failures = vsh.source_hygiene_failures(
            [("absent", ("file", "Package.swift"), "swift")]
        )
        self.assertEqual(len(failures), 1)
        self.assertIn("forbidden fragment present", failures[0])

    def test_file_missing_violation_flagged(self) -> None:
        failures = vsh.source_hygiene_failures([("file_missing", "Package.swift")])
        self.assertEqual(len(failures), 1)
        self.assertIn("must not exist", failures[0])

    def test_count_and_order_violations_flagged(self) -> None:
        self.assertTrue(
            vsh.source_hygiene_failures([("count_ge", ("file", "Package.swift"), "swift", 10**6)])
        )
        self.assertTrue(
            vsh.source_hygiene_failures([("count_eq", ("file", "Package.swift"), "swift", 0)])
        )
        self.assertTrue(
            vsh.source_hygiene_failures([("order", ("file", "Package.swift"), "ZZZ_B", "ZZZ_A")])
        )

    def test_paired_flags_unpaired_literals_and_stale_exemptions(self) -> None:
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            views = root / "Views"
            views.mkdir()
            (views / "Paired.swift").write_text(
                "view.onTapGesture { a() }.keyboard { a() }\n", encoding="utf-8"
            )
            (views / "Bare.swift").write_text("view.onTapGesture { b() }\n", encoding="utf-8")
            (views / "Commented.swift").write_text(
                "// a bare .onTapGesture is out of reach of the keyboard\n", encoding="utf-8"
            )
            (views / "Exempt.swift").write_text("view.onTapGesture { c() }\n", encoding="utf-8")
            (views / "Stale.swift").write_text("let x = 1\n", encoding="utf-8")
            rule = (
                "paired", ("dir", "Views", False), ".onTapGesture", ".keyboard",
                {"Views/Exempt.swift": 1, "Views/Stale.swift": 1},
            )
            original = vsh.ROOT
            try:
                vsh.ROOT = root
                failures = vsh.source_hygiene_failures([rule])
            finally:
                vsh.ROOT = original
        # Paired, Commented and Exempt hold; Bare has a tap with no partner, and
        # Stale carries an exemption its file no longer needs.
        self.assertEqual(len(failures), 2)
        self.assertTrue(any("Bare.swift" in f and "1x more" in f for f in failures))
        self.assertTrue(any("Stale.swift" in f and "no longer needed" in f for f in failures))

    def test_view_that_fits_candidates_with_a_foreach_are_flagged(self) -> None:
        direct = """
        struct A: View {
          var body: some View {
            ViewThatFits(in: .horizontal) {
              HStack { ForEach(items) { Text($0) } }
              Text("short")
            }
          }
        }
        """
        helper = """
        struct B: View {
          var body: some View {
            ViewThatFits(in: .vertical) {
              rows
              ScrollView { rows }
            }
          }
          private var rows: some View {
            VStack { ForEach(items) { Text($0) } }
          }
        }
        """
        helper_function = """
        struct C: View {
          var body: some View {
            ViewThatFits { line(0) }
          }
          private func line(_ index: Int) -> some View {
            HStack { ForEach(items) { Text($0) } }
          }
        }
        """
        failures = vsh.view_that_fits_foreach_failures(
            [("A.swift", direct), ("B.swift", helper), ("C.swift", helper_function)]
        )
        self.assertEqual(len(failures), 3)
        self.assertIn("A.swift:4: a ViewThatFits candidate holds a ForEach", failures[0])
        self.assertIn("B.swift:4", failures[1])
        self.assertIn("through rows", failures[1])
        self.assertIn("through line", failures[2])

    def test_view_that_fits_with_static_candidates_passes(self) -> None:
        static = """
        /// Built from static branches, not a ForEach, which ViewThatFits does not run reliably.
        struct D: View {
          let stored = 3
          var body: some View {
            ViewThatFits(in: .horizontal) {
              Text("a") // a ForEach would trap here
              if stored > 1 { Text("b") }
              Text("https://example.com/ForEach")
            }
          }
          var unrelated: some View {
            VStack { ForEach(items) { Text($0) } }
          }
        }
        """
        self.assertEqual(vsh.view_that_fits_foreach_failures([("D.swift", static)]), [])
        self.assertEqual(vsh.view_that_fits_foreach_failures([("E.swift", "let x = 1\n")]), [])

    def test_missing_required_file_flagged(self) -> None:
        failures = vsh.source_hygiene_failures(
            [("contains", ("file", "Sources/NoSuchFile.swift"), "x")]
        )
        self.assertEqual(len(failures), 1)
        self.assertIn("required source file missing", failures[0])

    def test_token_scan_flags_planted_token_and_tolerates_missing_roots(self) -> None:
        with tempfile.TemporaryDirectory() as directory:
            repo = Path(directory)
            root = repo / "apps/apple/Sources"
            root.mkdir(parents=True)
            (root / "Clean.swift").write_text("let ok = 1\n", encoding="utf-8")
            (root / "Bad.swift").write_text(
                'let v = "' + vsh.FORBIDDEN_TOKEN + '"\n', encoding="utf-8"
            )
            original = vsh.REPO
            try:
                vsh.REPO = repo
                failures = vsh.token_scan_failures()
            finally:
                vsh.REPO = original
        # The other scan roots (schema, core) are absent in this temp repo: they
        # are skipped, not failures. Only the planted token flags.
        self.assertEqual(len(failures), 1)
        self.assertIn("Bad.swift", failures[0])


if __name__ == "__main__":
    unittest.main()
