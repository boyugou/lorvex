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
TYPE = re.compile(r"^\s*(?:\w+(?:\(\w+\))?\s+)*(?:struct|class|enum|actor|protocol)\s+([A-Z]\w+)", re.MULTILINE)
CHANGED_FUNCTION = re.compile(r"^[+-].*?\bfunc\s+(\w+)|^@@.*?\bfunc\s+(\w+)", re.MULTILINE)
SUITE = re.compile(r"^(?:@\w+(?:\([^)\n]*\))?\s+)*(?:\w+\s+)*(?:struct|class|enum|actor)\s+(\w+)", re.MULTILINE)
LOOSE_TEST = re.compile(r"^(?:@\w+(?:\([^)\n]*\))?\s+)*func\s+(\w+)", re.MULTILINE)
# Functions that many types have say nothing about which test to run.
COMMON_FUNCTIONS = {"body", "makeBody", "init", "encode", "hash", "perform", "load", "refresh"}


def names_in(source: str, diff: str, stem: str) -> set[str]:
    """What a test would call to reach the changed code of one source file."""
    functions = {first or second for first, second in CHANGED_FUNCTION.findall(diff)}
    return set(TYPE.findall(source)) | {stem} | {name for name in functions - COMMON_FUNCTIONS if len(name) > 5}


def tests_in(source: str) -> set[str]:
    """The suites of a test file, and the tests outside any suite."""
    return set(SUITE.findall(source)) | set(LOOSE_TEST.findall(source))


def pattern(changed: dict[str, tuple[str, str]], tests: dict[str, str]) -> str:
    """`changed` maps a source path to its text and diff; `tests` a test path to its text."""
    names: set[str] = set()
    for path, (source, diff) in changed.items():
        if path not in tests:
            names |= names_in(source, diff, Path(path).stem)
    selected: set[str] = set()
    for path, source in tests.items():
        words = set(re.findall(r"\w+", source))
        if path in changed or words & names:
            selected |= tests_in(source)
    return rf"\.({'|'.join(sorted(selected))})\b" if selected else ""


def git(*arguments: str) -> str:
    return subprocess.run(["git", *arguments], cwd=ROOT, check=True, capture_output=True, text=True).stdout


def main() -> int:
    base = git("merge-base", sys.argv[1] if len(sys.argv) > 1 else "origin/next", "HEAD").strip()
    paths = git("diff", "--name-only", "--relative", base, "--", "*.swift").split("\n")
    paths += git("ls-files", "--others", "--exclude-standard", "--", "*.swift").split("\n")
    changed = {
        path: ((ROOT / path).read_text(encoding="utf-8"), git("diff", "--unified=0", base, "--", path))
        for path in paths
        if path and (ROOT / path).is_file() and not path.startswith(("core/", "Tests/LorvexMobileUITests/"))
    }
    tests = {
        str(path.relative_to(ROOT)): path.read_text(encoding="utf-8")
        for path in (ROOT / "Tests").rglob("*.swift")
        if "LorvexMobileUITests" not in path.parts
    }
    print(pattern(changed, tests))
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
