#!/usr/bin/env python3
"""Apple source-shape hygiene gate.

Enforces UI/design invariants by scanning the Apple app's own source files for
required and forbidden literal fragments (typography tokens instead of bare
SwiftUI text styles, calm empty-state panels instead of default chrome, inline
header controls, and so on). These are repository-source-hygiene assertions, so
they live in the verification gate rather than the Swift unit suite: keeping them
out of ``swift test`` means the Apple test run never has to walk source trees.

One rule additionally scans the shared ``schema`` tree and the core sources to
confirm a removed capture feature has not returned in any production source. That
scan skips missing roots with a note so the gate never hard-depends on the
repository layout.

Exit status: 0 when every invariant holds, 1 otherwise (offending file plus the
missing/forbidden fragment are printed to stderr).
"""
from __future__ import annotations

from functools import lru_cache
import re
import sys
from pathlib import Path

from source_hygiene_rules import inspectors, navigation, planning, presentation, settings

ROOT = Path(__file__).resolve().parents[1]   # apps/apple
REPO = ROOT.parents[1]                         # monorepo root

TOKEN_SCAN_ROOTS = [
    "apps/apple/Sources",
    "apps/apple/core/Sources",
    "schema",
]
TOKEN_SCAN_EXTENSIONS = {"swift", "rs", "ts", "tsx", "sql", "json", "ckdb"}
# Assembled from fragments so this gate file does not itself carry the literal.
FORBIDDEN_TOKEN = "".join(["sc", "rat", "ch", "pa", "d"])

# Each rule is a tuple. Scopes:
#   ("file", relpath)            one file, relative to apps/apple
#   ("join", [relpath, ...])     files concatenated with "\n"
#   ("dir", reldir, recursive)   applied to each .swift file under a dir
# Rule kinds:
#   ("contains", scope, literal)      scope must contain literal
#   ("absent", scope, literal)        scope must NOT contain literal
#   ("absent_call", scope, name)      Swift call, excluding comments, strings and longer names
#   ("absent_except", scope, literal, [relpath, ...])
#                                     like absent, but the listed files are exempt
#   ("count_ge", scope, literal, n)   literal occurs at least n times
#   ("paired", scope, literal, partner, {relpath: n})
#                                     each file holds at least as many partner
#                                     fragments as literals, except that the listed
#                                     files hold exactly n more literals; lines that
#                                     hold only a comment are not counted
#   ("view_that_fits_no_foreach", scope)
#                                     no ViewThatFits candidate holds a ForEach, in
#                                     its own block or through a same-file member
#   ("order", ("file", p), a, b)      a appears before b in the file
#   ("file_missing", relpath)         file must NOT exist (relative to apps/apple)
#   ("tree_absent_token",)            the cross-tree FORBIDDEN_TOKEN scan
RULES = [
    *inspectors.RULES,
    *navigation.RULES,
    *planning.RULES,
    *presentation.RULES,
    *settings.RULES,
]

_CACHE: dict[str, str | None] = {}


def _read(relpath: str) -> str | None:
    if relpath not in _CACHE:
        try:
            _CACHE[relpath] = (ROOT / relpath).read_text(encoding="utf-8")
        except (FileNotFoundError, IsADirectoryError):
            _CACHE[relpath] = None
    return _CACHE[relpath]


def _scope_texts(scope) -> list[tuple[str, str]]:
    kind = scope[0]
    if kind == "file":
        text = _read(scope[1])
        if text is None:
            raise FileNotFoundError(scope[1])
        return [(scope[1], text)]
    if kind == "join":
        parts = []
        for rel in scope[1]:
            text = _read(rel)
            if text is None:
                raise FileNotFoundError(rel)
            parts.append(text)
        return [("+".join(scope[1]), "\n".join(parts))]
    if kind == "dir":
        rel, recursive = scope[1], scope[2]
        base = ROOT / rel
        if not base.is_dir():
            raise FileNotFoundError(rel)
        it = base.rglob("*.swift") if recursive else base.glob("*.swift")
        return [(str(f.relative_to(ROOT)), f.read_text(encoding="utf-8")) for f in sorted(it)]
    raise ValueError(f"unknown scope {scope!r}")


def _without_comment_lines(text: str) -> str:
    """`text` without the lines that hold only a `//` or `///` comment."""
    return "\n".join(line for line in text.split("\n") if not line.lstrip().startswith("//"))


def _code_only(text: str) -> str:
    """Skip comments and ordinary string bodies, preserving line numbers."""
    lines = []
    depth = 0
    for line in text.split("\n"):
        kept = []
        in_string = False
        index = 0
        while index < len(line):
            char = line[index]
            if in_string and char == "\\":
                index += 2
                continue
            if not in_string and line.startswith("/*", index):
                kept.append(" ")
                depth += 1
                index += 2
                continue
            if depth:
                if line.startswith("*/", index):
                    depth -= 1
                    index += 2
                else:
                    index += 1
                continue
            if char == '"':
                in_string = not in_string
                kept.append(char)
            elif not in_string:
                if line.startswith("//", index):
                    break
                kept.append(char)
            index += 1
        lines.append("".join(kept))
    return "\n".join(lines)


def _braced_block(text: str, start: int) -> str | None:
    """The `{ ... }` block whose opening brace is the first one at or after `start`."""
    open_index = text.find("{", start)
    if open_index < 0:
        return None
    depth = 0
    for index in range(open_index, len(text)):
        if text[index] == "{":
            depth += 1
        elif text[index] == "}":
            depth -= 1
            if depth == 0:
                return text[open_index:index + 1]
    return None


def _member_body(code: str, declaration: re.Match[str]) -> str | None:
    """The body of the `func` or `var` that `declaration` matched, or None when it has none."""
    if declaration.group(1) == "var":
        # A computed property opens its body on its own line, before any `=`.
        opening = re.compile(r"[^\n=]*\{").match(code, declaration.end())
        return _braced_block(code, declaration.end()) if opening else None
    paren = code.find("(", declaration.end())
    if paren < 0 or paren - declaration.end() > 80:
        return None
    depth = 0
    close = -1
    for index in range(paren, len(code)):
        if code[index] == "(":
            depth += 1
        elif code[index] == ")":
            depth -= 1
            if depth == 0:
                close = index
                break
    if close < 0:
        return None
    brace = code.find("{", close)
    if brace < 0:
        return None
    gap = code[close + 1:brace]
    if len(gap) > 160 or "\n\n" in gap or ";" in gap:
        return None
    return _braced_block(code, close)


def view_that_fits_foreach_failures(files: list[tuple[str, str]]) -> list[str]:
    """Each ViewThatFits candidate that reaches a ForEach.

    A candidate reaches one when its block holds a `ForEach`, or names a `func` or
    `var` of the same file whose body holds one. A helper view defined in another
    file is out of reach of this scan, so a candidate keeps its dynamic content
    out of such views too.
    """
    failures: list[str] = []
    for label, text in files:
        if "ViewThatFits" not in text:
            continue
        code = _code_only(text)
        foreach_members = set()
        for declaration in re.finditer(r"\b(func|var)\s+([A-Za-z_]\w*)", code):
            body = _member_body(code, declaration)
            if body is not None and re.search(r"\bForEach\b", body):
                foreach_members.add(declaration.group(2))
        for match in re.finditer(r"\bViewThatFits\b", code):
            block = _braced_block(code, match.end())
            if block is None:
                continue
            line = code.count("\n", 0, match.start()) + 1
            if re.search(r"\bForEach\b", block):
                failures.append(f"{label}:{line}: a ViewThatFits candidate holds a ForEach")
                continue
            reached = sorted(
                name for name in foreach_members if re.search(rf"\b{re.escape(name)}\b", block))
            if reached:
                failures.append(
                    f"{label}:{line}: a ViewThatFits candidate reaches a ForEach through "
                    + ", ".join(reached))
    return failures


def form_control_failures(files: list[tuple[str, str]]) -> list[str]:
    failures = []
    for path, source in files:
        if "DatePicker" not in source and "ContentUnavailableView" not in source:
            continue
        code = _code_only(source)
        lines = source.splitlines()
        for match in re.finditer(r"\b(?:Multi)?DatePicker\s*\(|\bContentUnavailableView\s*[.({]", code):
            line = code.count("\n", 0, match.start())
            if match.group().startswith("ContentUnavailableView"):
                failures.append(f"{path}:{line + 1}: use the platform empty-state component")
            elif not line or not re.match(r"\s*// native-picker-editor: \S", lines[line - 1]):
                failures.append(f"{path}:{line + 1}: use a date/time field or document the native picker inside its editor")
    return failures


def token_scan_failures() -> list[str]:
    failures: list[str] = []
    for rel in TOKEN_SCAN_ROOTS:
        base = REPO / rel
        if not base.is_dir():
            print(f"note: source-hygiene token scan skips missing root {rel}", file=sys.stderr)
            continue
        for path in sorted(base.rglob("*")):
            if path.is_dir():
                continue
            if path.suffix.lstrip(".").lower() not in TOKEN_SCAN_EXTENSIONS:
                continue
            relpath = path.relative_to(REPO).as_posix()
            if FORBIDDEN_TOKEN in relpath.lower():
                failures.append(f"removed capture feature returned (path): {relpath}")
                continue
            try:
                body = path.read_text(encoding="utf-8")
            except (UnicodeDecodeError, OSError):
                continue
            if FORBIDDEN_TOKEN in body.lower():
                failures.append(f"removed capture feature returned (content): {relpath}")
    return failures


@lru_cache(maxsize=512)
def fold_swift_lines(text: str) -> str:
    """Match wrapped calls and expressions without erasing spaces within a line.

    This is for source fragments only. Keep line numbers, comment boundaries
    and the original text intact for the structural checks.
    """
    def join(match: re.Match) -> str:
        before = text[match.start() - 1:match.start()]
        after = text[match.end():match.end() + 1]
        if before in ("(", "[") or after in (")", "]"):
            return ""
        if after == "." and (before.isalnum() or before in (")", "]", "}", "_")):
            return ""
        return " "

    return re.sub(r"\n[ \t]*", join, text)


def source_hygiene_failures(rules=RULES) -> list[str]:
    failures: list[str] = []
    for rule in rules:
        kind = rule[0]
        try:
            if kind == "tree_absent_token":
                failures.extend(token_scan_failures())
            elif kind == "file_missing":
                if (ROOT / rule[1]).exists():
                    failures.append(f"file must not exist: {rule[1]}")
            elif kind == "absent_call":
                pattern = re.compile(rf"\b{re.escape(rule[2])}\s*\(")
                for label, text in _scope_texts(rule[1]):
                    if pattern.search(_code_only(text)):
                        failures.append(f"{label}: forbidden call to {rule[2]}")
            elif kind in {"contains", "absent", "absent_except", "count_ge", "count_eq", "order"}:
                for label, text in _scope_texts(rule[1]):
                    if kind == "absent_except" and label in rule[3]:
                        continue
                    fragment = rule[2]
                    if label.endswith(".swift"):
                        text = fold_swift_lines(text)
                        fragment = fold_swift_lines(fragment)
                    if kind == "contains" and fragment not in text:
                        failures.append(f"{label}: missing required fragment {rule[2]!r}")
                    elif kind in {"absent", "absent_except"} and fragment in text:
                        failures.append(f"{label}: forbidden fragment present {rule[2]!r}")
                    elif kind in {"count_eq", "count_ge"}:
                        got = text.count(fragment)
                        if got < rule[3] or (kind == "count_eq" and got != rule[3]):
                            op = "==" if kind == "count_eq" else ">="
                            failures.append(f"{label}: fragment {rule[2]!r} occurs {got}x, need {op} {rule[3]}")
                    elif kind == "order":
                        after = fold_swift_lines(rule[3]) if label.endswith(".swift") else rule[3]
                        bi, ai = text.find(fragment), text.find(after)
                        if bi < 0:
                            failures.append(f"{label}: missing {rule[2]!r}")
                        elif ai < 0:
                            failures.append(f"{label}: missing {rule[3]!r}")
                        elif bi >= ai:
                            failures.append(f"{label}: {rule[2]!r} must appear before {rule[3]!r}")
            elif kind == "paired":
                exempt = rule[4]
                for label, text in _scope_texts(rule[1]):
                    code = _without_comment_lines(text)
                    unpaired = code.count(rule[2]) - code.count(rule[3])
                    allowed = exempt.get(label, 0)
                    if unpaired > allowed:
                        failures.append(
                            f"{label}: {rule[2]!r} occurs {unpaired - allowed}x more than {rule[3]!r}")
                    elif label in exempt and unpaired < allowed:
                        failures.append(
                            f"{label}: the exemption for {rule[2]!r} without {rule[3]!r} is no longer needed")
            elif kind == "form_controls":
                failures.extend(form_control_failures(_scope_texts(rule[1])))
            elif kind == "view_that_fits_no_foreach":
                failures.extend(view_that_fits_foreach_failures(_scope_texts(rule[1])))
            else:
                raise ValueError(f"unknown rule kind {kind!r}")
        except FileNotFoundError as exc:
            failures.append(f"required source file missing: {exc}")
    return failures


def main() -> int:
    failures = source_hygiene_failures()
    if failures:
        print("Apple source hygiene verification failed:", file=sys.stderr)
        for failure in failures:
            print(f"- {failure}", file=sys.stderr)
        return 1
    print("Apple source hygiene verification passed")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
