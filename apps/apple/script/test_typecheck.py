#!/usr/bin/env python3
from __future__ import annotations

import os
import subprocess
import tempfile
import unittest
from pathlib import Path
from unittest import mock

import typecheck
from typecheck import modules_built_from_other_code, used_by, with_users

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

    def test_a_module_built_from_other_code_is_found(self) -> None:
        with tempfile.TemporaryDirectory() as folder:
            here, there = Path(folder) / "here", Path(folder) / "there"
            root = here / "apps/apple"
            for name in ("Store", "Core"):
                (root / name).mkdir(parents=True)
                (root / name / "File.swift").write_text("let a = 1\n")

            def git(*command: str, tree: Path = here) -> None:
                subprocess.run(
                    ("git", "-C", str(tree), "-c", "user.name=t", "-c", "user.email=t", "-c", "commit.gpgsign=false",
                     *command), check=True, capture_output=True)

            git("init", "-q")
            git("add", ".")
            git("commit", "-qm", "First")
            git("worktree", "add", "-q", str(there))
            known = {name: (root / name, set()) for name in ("Store", "Core")}

            def built(tree: Path) -> Path:
                products = tree / "apps/apple/.build/Debug"
                for name in known:
                    (products / f"{name}.swiftmodule").mkdir(parents=True, exist_ok=True)
                return products

            with mock.patch.object(typecheck, "ROOT", root):
                self.assertEqual(modules_built_from_other_code(known, built(here)), set())
                self.assertEqual(modules_built_from_other_code(known, built(there)), set())
                # The other worktree goes on to other code and builds it.
                (there / "apps/apple/Store/File.swift").write_text("let a = 2\n")
                git("commit", "-qam", "Second", tree=there)
                future = (there / "apps/apple/Store/File.swift").stat().st_mtime + 60
                os.utime(built(there) / "Store.swiftmodule", (future, future))
                self.assertEqual(modules_built_from_other_code(known, built(there)), {"Store"})
                # This checkout changes a file after its build.
                os.utime(root / "Core/File.swift", (future, future))
                self.assertEqual(modules_built_from_other_code(known, built(here)), {"Core"})


if __name__ == "__main__":
    unittest.main()
