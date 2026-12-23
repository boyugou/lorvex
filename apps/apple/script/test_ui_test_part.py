#!/usr/bin/env python3
"""Tests of ui_test_part.py."""

import unittest

import ui_test_part


class UITestPartTests(unittest.TestCase):
    def test_every_class_is_in_one_share(self):
        counts = ui_test_part.classes(ui_test_part.TESTS)
        self.assertIn("TaskPlanningTests", counts)
        for number in (1, 3, 5):
            parts = ui_test_part.shares(counts, number)
            names = [name for part in parts for name in part]
            self.assertEqual(sorted(names), sorted(counts))

    def test_shares_are_about_equal(self):
        counts = {"A": 10, "B": 6, "C": 5, "D": 4, "E": 1}
        self.assertEqual(ui_test_part.shares(counts, 2), [["A", "D"], ["B", "C", "E"]])


if __name__ == "__main__":
    unittest.main()
