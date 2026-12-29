#!/usr/bin/env python3
"""Apple source-shape hygiene gate.

Scans the Apple app's own sources for calls it must not make and modifiers that
must come in pairs: animation outside the Reduce Motion helpers, a tap without a
keyboard path, a control a widget cannot draw. `source_hygiene_rules.py` holds
the rules and their reasons. They live in this gate rather than the Swift unit
suite so ``swift test`` never has to walk source trees.

Exit status: 0 when every invariant holds, 1 otherwise (offending file plus the
fragment are printed to stderr).
"""
from __future__ import annotations

from functools import lru_cache
import re
import sys
from pathlib import Path

from source_hygiene_rules import RULES

ROOT = Path(__file__).resolve().parents[1]   # apps/apple

# Each rule is a tuple. Scopes:
#   ("file", relpath)            one file, relative to apps/apple
#   ("dir", reldir, recursive)   applied to each .swift file under a dir
# Rule kinds:
#   ("absent", scope, literal)        scope must NOT contain literal
#   ("absent_call", scope, name)      Swift call, excluding comments, strings and longer names
#   ("absent_except", scope, literal, [relpath, ...])
#                                     like absent, but the listed files are exempt
#   ("paired", scope, literal, partner, {relpath: n})
#                                     each file holds at least as many partner
#                                     fragments as literals, except that the listed
#                                     files hold exactly n more literals; lines that
#                                     hold only a comment are not counted
#   ("needs", scope, regex, word, [relpath, ...])
#                                     the code of each file that matches regex also
#                                     holds word, in any case; the listed files are
#                                     exempt
#   ("view_that_fits_no_foreach", scope)
#                                     no ViewThatFits candidate holds a ForEach, in
#                                     its own block or through a same-file member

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


def _braced_block(text: str, start: int, delimiters: str = "{}") -> str | None:
    """The balanced block starting at the first opening delimiter at or after start."""
    opening, closing = delimiters
    open_index = text.find(opening, start)
    if open_index < 0:
        return None
    depth = 0
    for index in range(open_index, len(text)):
        if text[index] == opening:
            depth += 1
        elif text[index] == closing:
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
            elif path.startswith("Sources/LorvexApple/"):
                # A Mac field picker also opens its own calendar over the editor.
                arguments = _braced_block(code, match.end() - 1, "()") or ""
                if not re.search(r"displayedComponents:\s*\.hourAndMinute\s*(?:,|\))", arguments):
                    failures.append(f"{path}:{line + 1}: use a shared Mac day picker instead of a native date field")
    return failures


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
            if kind == "absent_call":
                pattern = re.compile(rf"\b{re.escape(rule[2])}\s*\(")
                for label, text in _scope_texts(rule[1]):
                    if pattern.search(_code_only(text)):
                        failures.append(f"{label}: forbidden call to {rule[2]}")
            elif kind in {"absent", "absent_except"}:
                for label, text in _scope_texts(rule[1]):
                    if kind == "absent_except" and label in rule[3]:
                        continue
                    if fold_swift_lines(rule[2]) in fold_swift_lines(text):
                        failures.append(f"{label}: forbidden fragment present {rule[2]!r}")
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
            elif kind == "needs":
                pattern = re.compile(rule[2])
                for label, text in _scope_texts(rule[1]):
                    code = _code_only(text)
                    if label in rule[4] or not pattern.search(code) or rule[3] in code.lower():
                        continue
                    line = code.count("\n", 0, pattern.search(code).start()) + 1
                    failures.append(f"{label}:{line}: {pattern.search(code).group()!r} without {rule[3]!r}")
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
