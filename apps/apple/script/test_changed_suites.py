#!/usr/bin/env python3
from __future__ import annotations

import re
import unittest

from changed_suites import files_to_test, names_in, pattern, tests_in

ROW = "public struct TaskRow: View {\n  private enum Kind { case plain }\n  func spokenFacts() -> String { \"\" }\n}\n"
ROW_DIFF = "@@ -3 +3 @@ public struct TaskRow: View {\n-  func spokenFacts() -> Text {\n+  func spokenFacts() -> String {\n"
TESTS = {
    "Tests/App/RowTests.swift": '@Suite("Rows") @MainActor struct RowTests {\n  @Test func speaks() { TaskRow() }\n}\n',
    "Tests/App/LooseTests.swift": "@MainActor\n@Test func looseRow() { _ = value.spokenFacts() }\n",
    "Tests/App/OtherTests.swift": "final class OtherTests: XCTestCase {\n  func testDay() { Day() }\n}\n",
}


class ChangedSuitesTests(unittest.TestCase):
    def test_a_source_file_is_known_by_its_types_its_name_and_its_changed_functions(self) -> None:
        self.assertEqual(names_in(ROW, ROW_DIFF, "TaskRow+Facts"), {"TaskRow", "TaskRow.Kind", "TaskRow+Facts", "spokenFacts"})

    def test_a_private_function_names_no_test(self) -> None:
        self.assertEqual(names_in("", "+  private func restore() {\n", "Row"), {"Row"})

    def test_suites_and_loose_tests_are_found_but_not_the_tests_inside_a_suite(self) -> None:
        self.assertEqual(tests_in(TESTS["Tests/App/RowTests.swift"]), {"RowTests"})
        self.assertEqual(tests_in(TESTS["Tests/App/LooseTests.swift"]), {"looseRow"})
        self.assertEqual(tests_in(TESTS["Tests/App/OtherTests.swift"]), {"OtherTests"})

    def test_a_change_selects_what_names_it(self) -> None:
        found = pattern({"Sources/App/TaskRow.swift": (ROW, ROW_DIFF)}, TESTS)

        self.assertTrue(re.search(found, "AppTests.RowTests/speaks()"))
        self.assertTrue(re.search(found, "AppTests.looseRow()"))
        self.assertFalse(re.search(found, "AppTests.OtherTests/testDay"))

    def test_a_type_inside_another_is_found_by_both_names(self) -> None:
        source = "extension TaskRow {\n  enum Item { case one }\n}\n"
        tests = {
            "Tests/App/Named.swift": "@Test func named() { TaskRow.Item.one }\n",
            "Tests/App/Other.swift": "@Test func other() { Menu.Item.one }\n",
        }

        self.assertEqual(files_to_test({"Sources/App/Row.swift": (source, "")}, tests), ["Tests/App/Named.swift"])

    def test_an_edited_test_file_selects_itself_only(self) -> None:
        edited = "Tests/App/OtherTests.swift"

        self.assertEqual(pattern({edited: (TESTS[edited], "")}, TESTS), r"\.(OtherTests)\b")

    def test_no_change_selects_nothing(self) -> None:
        self.assertEqual(pattern({}, TESTS), "")


if __name__ == "__main__":
    unittest.main()
