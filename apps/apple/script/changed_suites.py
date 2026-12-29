#!/usr/bin/env python3
"""Name the tests that a change can break, as one pattern for `swift test --filter`.

`script/verify_swift.sh --changed` runs them. A test file belongs to the change when it
was edited itself, or when it names a type that an edited source file declares, a
function whose lines changed, or the edited file. It is a quick answer while working: a
test can depend on code it does not name, so the whole suite still runs on every push
(docs/development/WORKFLOW.md at the repository root).

Usage: script/changed_suites.py [base]      (default base: origin/main)
"""

from __future__ import annotations

import re
import subprocess
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
DEFAULT_BASE = "origin/main"
TYPE = re.compile(
    r"^(\s*)(?:\w+(?:\(\w+\))?\s+)*(struct|class|enum|actor|protocol|extension)\s+([A-Z]\w+)", re.MULTILINE)
HUNK = re.compile(r"^@@ -\S+ \+(\d+)(,0)?\S* @@.*$", re.MULTILINE)
DECLARATION = re.compile(
    r"^([+-])(\s*)(?:@\w+(?:\([^)]*\))?\s+)*((?:\w+(?:\(\w+\))?\s+)*?)"
    r"(func|let|var|case|struct|class|enum|actor|protocol|typealias|associatedtype|init)\b\s*(\w*)(.*)$", re.MULTILINE)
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


def declared_in(source: str, diff: str) -> set[tuple[str, str]]:
    """What the changed lines of one source file can stop a test from compiling with, as a name and
    the type it belongs to (empty for a type or a loose function).

    That is a declaration that is no longer there as it was, and a type that has to be made or
    adopted differently: with another stored property, initializer, case or requirement. Something
    new beside them breaks nothing, and neither does what is private or local.
    """
    lines = source.split("\n")
    names: set[tuple[str, str]] = set()
    starts = list(HUNK.finditer(diff))
    for hunk, following in zip(starts, [*starts[1:], None]):
        # Where lines were only taken away, the number is that of the line above.
        before = lines[:max(int(hunk.group(1)) - (0 if hunk.group(2) else 1), 0)]
        for sign, indent, modifiers, kind, name, rest in DECLARATION.findall(
            diff[hunk.end():following.start() if following else len(diff)]
        ):
            around = next(
                (line for line in reversed(before)
                 if line.rstrip().endswith("{") and len(line) - len(line.lstrip()) < len(indent)), "")
            owner = TYPE.match(around)
            if "private" in modifiers.split() or (indent and not owner):
                continue
            owner_kind, owner_name = (owner.group(2), owner.group(3)) if owner else ("", "")
            if sign == "-" and name:
                names.add((name, owner_name))
            is_stored = kind in ("let", "var") and "static" not in modifiers.split() and not rest.rstrip().endswith("{")
            if owner and (kind in ("init", "case") or is_stored or owner_kind == "protocol"):
                names.add((owner_name, ""))
        # A changed line inside a function can be one of its parameters.
        if (function := re.search(r"\bfunc\s+(\w+)", hunk.group())) and "private func" not in hunk.group():
            names.add((function.group(1), ""))
    return names


def files_to_check(changed: dict[str, tuple[str, str]], tests: dict[str, str]) -> list[str]:
    """The tests that may no longer compile. They are far fewer than those whose result can differ:
    another body behind the same declaration changes nothing for the compiler.

    A name that many tests have (`items`, `load`) says nothing alone. Such a test must also name the
    type it belongs to. The few it misses are found by the next build.
    """
    words = {path: set(re.findall(r"\w+", source)) for path, source in tests.items()}
    found = {path for path in tests if path in changed}
    for path, (source, diff) in changed.items():
        if path in tests:
            continue
        for name, owner in declared_in(source, diff):
            naming = {test for test, known in words.items() if name in known}
            if owner and len(naming) > len(tests) / 50:
                naming = {test for test in naming if owner in words[test]}
            found |= naming
    return [path for path in tests if path in found]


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
    base: str = DEFAULT_BASE, with_core: bool = False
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
