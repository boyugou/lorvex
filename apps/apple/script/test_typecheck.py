#!/usr/bin/env python3
from __future__ import annotations

import unittest
from pathlib import Path

from typecheck import used_by, with_users

KNOWN = {
    "Store": (Path("Store"), set()),
    "Core": (Path("Core"), {"Store"}),
    "Phone": (Path("Phone"), {"Core"}),
    "Watch": (Path("Watch"), {"Core"}),
    "PhoneTests": (Path("PhoneTests"), {"Phone"}),
}


class TypecheckTests(unittest.TestCase):
    def test_a_change_checks_the_module_and_every_module_that_uses_it(self) -> None:
        self.assertEqual(with_users({"Phone"}, KNOWN), ["Phone", "PhoneTests"])
        self.assertEqual(with_users({"Store"}, KNOWN), list(KNOWN))

    def test_a_module_needs_everything_below_it(self) -> None:
        self.assertEqual(used_by(["PhoneTests"], KNOWN), {"Phone", "Core", "Store"})

    def test_no_change_checks_nothing(self) -> None:
        self.assertEqual(with_users(set(), KNOWN), [])


if __name__ == "__main__":
    unittest.main()
