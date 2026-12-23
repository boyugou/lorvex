#!/usr/bin/env python3
"""Name the tests that a change can break, as one pattern for `swift test --filter`.

`script/verify_swift.sh --changed` runs them. A test file belongs to the change when it
was edited itself, or when it names a type that an edited source file declares, a
function whose lines changed, or the edited file. It is a quick answer while working: a
test can depend on code it does not name, so the whole suite still runs on every push
(docs/development/WORKFLOW.md at the repository root).

Usage: script/changed_suites.py [base]      (default base: origin/next)
"""

from __future__ import annotations

import re
import subprocess
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
TYPE = re.compile(
    r"^(\s*)(?:\w+(?:\(\w+\))?\s+)*(struct|class|enum|actor|protocol|extension)\s+([A-Z]\w+)", re.MULTILINE)
CHANGED_FUNCTION = re.compile(r"^[+-].*?\bfunc\s+(\w+)|^@@.*?\bfunc\s+(\w+)", re.MULTILINE)
SUITE = re.compile(r"^(?:@\w+(?:\([^)\n]*\))?\s+)*(?:\w+\s+)*(?:struct|class|enum|actor)\s+(\w+)", re.MULTILINE)
LOOSE_TEST = re.compile(r"^(?:@\w+(?:\([^)\n]*\))?\s+)*func\s+(\w+)", re.MULTILINE)
# Functions that many types have say nothing about which test to run.
COMMON_FUNCTIONS = {"body", "makeBody", "init", "encode", "hash", "perform", "load", "refresh"}


def names_in(source: str, diff: str, stem: str) -> set[str]:
    """What a test would call to reach the changed code of one source file.

    A type inside another one goes by both names: `Item` alone is a word that many tests have.
    """
    types: set[str] = set()
    outer = ""
    for indent, kind, name in TYPE.findall(source):
        if indent.strip("\n"):
            types.add(f"{outer}.{name}" if outer else name)
        else:
            outer = name
            if kind != "extension":
                types.add(name)
    callable_lines = "\n".join(line for line in diff.split("\n") if "private func" not in line)
    functions = {first or second for first, second in CHANGED_FUNCTION.findall(callable_lines)}
    return types | {stem} | {name for name in functions - COMMON_FUNCTIONS if len(name) > 5}


def words_in(source: str) -> set[str]:
    return set(re.findall(r"\w+", source)) | set(re.findall(r"(?=\b(\w+\.\w+))", source))


def tests_in(source: str) -> set[str]:
    """The suites of a test file, and the tests outside any suite."""
    return set(SUITE.findall(source)) | set(LOOSE_TEST.findall(source))


def files_to_test(changed: dict[str, tuple[str, str]], tests: dict[str, str]) -> list[str]:
    """`changed` maps a source path to its text and diff; `tests` a test path to its text."""
    names: set[str] = set()
    for path, (source, diff) in changed.items():
        if path not in tests:
            names |= names_in(source, diff, Path(path).stem)
    return [path for path, source in tests.items() if path in changed or words_in(source) & names]


def pattern(changed: dict[str, tuple[str, str]], tests: dict[str, str]) -> str:
    """The suites of the tests that belong to the change, as one pattern."""
    selected: set[str] = set()
    for path in files_to_test(changed, tests):
        selected |= tests_in(tests[path])
    return rf"\.({'|'.join(sorted(selected))})\b" if selected else ""


def git(*arguments: str) -> str:
    return subprocess.run(["git", *arguments], cwd=ROOT, check=True, capture_output=True, text=True).stdout


def change(
    base: str = "origin/next", with_core: bool = False
) -> tuple[dict[str, tuple[str, str]], dict[str, str]]:
    """What differs from `base`, and every test file of the package (`with_core`: also of the core package)."""
    left_out = ("Tests/LorvexMobileUITests/",) if with_core else ("core/", "Tests/LorvexMobileUITests/")
    base = git("merge-base", base, "HEAD").strip()
    paths = git("diff", "--name-only", "--relative", base, "--", "*.swift").split("\n")
    paths += git("ls-files", "--others", "--exclude-standard", "--", "*.swift").split("\n")
    changed = {
        path: ((ROOT / path).read_text(encoding="utf-8"), git("diff", "--unified=0", base, "--", path))
        for path in paths
        if path and (ROOT / path).is_file() and not path.startswith(left_out)
    }
    tests = {
        str(path.relative_to(ROOT)): path.read_text(encoding="utf-8")
        for folder in ([ROOT / "Tests", ROOT / "core/Tests"] if with_core else [ROOT / "Tests"])
        for path in folder.rglob("*.swift")
        if "LorvexMobileUITests" not in path.parts
    }
    return changed, tests


def main() -> int:
    print(pattern(*change(*sys.argv[1:2])))
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
