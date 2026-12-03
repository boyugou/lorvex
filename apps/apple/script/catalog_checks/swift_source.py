"""Read Swift comments, strings, escapes and interpolations."""
from __future__ import annotations

from pathlib import Path
import functools
import re


def swift_source_without_comments(text: str) -> str:
    """Mask Swift comments while preserving byte positions and line numbers.

    Localization-call scanners intentionally operate on source text instead of
    a compiler AST so the release gate stays fast and toolchain-independent.
    Masking (rather than deleting) comments prevents examples in documentation
    comments from becoming fake key references without shifting diagnostics.
    Swift block comments nest, so the small lexer tracks their depth. String
    literal contents are left untouched so ``//`` in a URL/default value is not
    mistaken for a comment.
    """
    output = list(text)
    index = 0
    length = len(text)

    def mask(start: int, end: int) -> None:
        for offset in range(start, end):
            if output[offset] not in "\r\n":
                output[offset] = " "

    while index < length:
        if text.startswith("//", index):
            end = text.find("\n", index + 2)
            if end < 0:
                end = length
            mask(index, end)
            index = end
            continue

        if text.startswith("/*", index):
            start = index
            depth = 1
            index += 2
            while index < length and depth:
                if text.startswith("/*", index):
                    depth += 1
                    index += 2
                elif text.startswith("*/", index):
                    depth -= 1
                    index += 2
                else:
                    index += 1
            mask(start, index)
            continue

        if text.startswith('"""', index):
            index += 3
            while index < length:
                if text.startswith('"""', index):
                    index += 3
                    break
                if text[index] == "\\":
                    index = min(length, index + 2)
                else:
                    index += 1
            continue

        if text[index] == '"':
            index += 1
            while index < length:
                if text[index] == "\\":
                    index = min(length, index + 2)
                elif text[index] == '"':
                    index += 1
                    break
                else:
                    index += 1
            continue

        index += 1
    return "".join(output)


def read_swift_source(path: Path) -> str:
    stat = path.stat()
    return _read_swift_source_cached(str(path), stat.st_mtime_ns, stat.st_size)


@functools.lru_cache(maxsize=None)
def _read_swift_source_cached(path: str, _mtime_ns: int, _size: int) -> str:
    return swift_source_without_comments(Path(path).read_text(encoding="utf-8"))
# A decoded literal shows each `\(…)` interpolation as INTERPOLATION_MARK, and a
# `+` operand that is not a literal as NON_LITERAL_MARK, so an interpolated
# default value can be compared with its catalog text placeholder for
# placeholder, and a computed one is recognized as not comparable.
INTERPOLATION_MARK = "\ufffc"
NON_LITERAL_MARK = "\ufffd"


def _parse_swift_string(text: str, pos: int) -> tuple[str, bool, int] | None:
    """Decode the Swift string literal at/after `pos`. Returns
    (value, has_interpolation, end_index) or None when no literal is present;
    each interpolation appears in `value` as INTERPOLATION_MARK. Handles
    single-line and `\"\"\"` multiline literals (indentation strip and
    `\\`-newline line continuation)."""
    n = len(text)
    while pos < n and text[pos] in " \t\r\n":
        pos += 1
    if pos >= n or text[pos] != '"':
        return None
    if text[pos:pos + 3] == '"""':
        pos += 3
        start = pos
        while pos < n and text[pos:pos + 3] != '"""':
            pos += 1
        if pos >= n:
            return None
        raw = text[start:pos]
        end_pos = pos + 3
        lines = raw.split("\n")
        indent = lines[-1]
        body = lines[1:-1] if len(lines) >= 2 else []
        stripped = [
            line[len(indent):] if line.startswith(indent) else line.lstrip()
            for line in body
        ]
        joined = "\n".join(stripped)
        return _decode_escapes(joined, multiline=True) + (end_pos,)
    pos += 1
    buf: list[str] = []
    interp = False
    while pos < n:
        c = text[pos]
        if c == '"':
            return "".join(buf), interp, pos + 1
        if c == "\n":
            return None
        if c == "\\":
            nxt = text[pos + 1] if pos + 1 < n else ""
            if nxt == "(":
                interp = True
                buf.append(INTERPOLATION_MARK)
                depth = 0
                pos += 1
                while pos < n:
                    if text[pos] == "(":
                        depth += 1
                    elif text[pos] == ")":
                        depth -= 1
                        if depth == 0:
                            pos += 1
                            break
                    pos += 1
                continue
            decoded, advance = _decode_escape_char(text, pos)
            buf.append(decoded)
            pos += advance
            continue
        buf.append(c)
        pos += 1
    return None


def _decode_escape_char(text: str, pos: int) -> tuple[str, int]:
    """Decode a single backslash escape at `text[pos]`; returns (char, length)."""
    nxt = text[pos + 1] if pos + 1 < len(text) else ""
    simple = {"n": "\n", "t": "\t", '"': '"', "\\": "\\", "'": "'", "0": "\0"}
    if nxt in simple:
        return simple[nxt], 2
    if nxt == "u" and text[pos + 2:pos + 3] == "{":
        end = text.index("}", pos + 3)
        return chr(int(text[pos + 3:end], 16)), end + 1 - pos
    return nxt, 2


def _decode_escapes(body: str, multiline: bool) -> tuple[str, bool]:
    out: list[str] = []
    interp = False
    i = 0
    m = len(body)
    while i < m:
        c = body[i]
        if c == "\\":
            nxt = body[i + 1] if i + 1 < m else ""
            if nxt == "(":
                interp = True
                out.append(INTERPOLATION_MARK)
                depth = 0
                i += 1
                while i < m:
                    if body[i] == "(":
                        depth += 1
                    elif body[i] == ")":
                        depth -= 1
                        if depth == 0:
                            i += 1
                            break
                    i += 1
                continue
            if multiline and nxt == "\n":
                i += 2
                continue
            decoded, advance = _decode_escape_char(body, i)
            out.append(decoded)
            i += advance
            continue
        out.append(c)
        i += 1
    return "".join(out), interp


def _parse_concat_string(text: str, pos: int) -> tuple[str, bool, int] | None:
    """Parse a possibly `"a" + "b" + …` literal; a non-literal operand sets the
    interpolation flag and ends `value` with NON_LITERAL_MARK, since the text is
    then not known."""
    first = _parse_swift_string(text, pos)
    if first is None:
        return None
    value, interp, end = first
    while True:
        match = re.match(r"\s*\+\s*", text[end:])
        if not match:
            break
        nxt = _parse_swift_string(text, end + match.end())
        if nxt is None:
            return value + NON_LITERAL_MARK, True, end
        v2, i2, e2 = nxt
        value += v2
        interp = interp or i2
        end = e2
    return value, interp, end
