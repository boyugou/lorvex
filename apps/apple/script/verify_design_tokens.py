#!/usr/bin/env python3
"""Verify that Apple UI code composes from the design tokens.

The design contract lives in ``docs/design/DESIGN_SYSTEM.md``: color is semantic
(``LorvexDesign.Palette``), spacing and radii come from ``LorvexDesign.Spacing`` /
``Radius``, and type comes from ``LorvexDesign.Typography``. This gate scans the
UI targets and fails when a view

- names a raw system hue in a color position (``Color.orange``, ``tint: .red``,
  ``.foregroundStyle(.green)``, ``.tint(.blue)``, ``.fill(.pink)``, …) or builds
  a color from components (``Color(red:``);
- uses a fixed point size (``.font(.system(size:``) instead of a typography
  token;
- writes a nonzero literal spacing or padding value, including conditional branches;
- passes a numeric corner radius (``cornerRadius: 12``) instead of a radius
  token;
- names a fixed-direction glyph (``chevron.left``, ``arrow.right.to.line``,
  ``arrow.turn.up.right``, …) instead of its ``forward`` / ``backward`` form,
  which mirrors in a right-to-left layout. Fold chevrons come from
  ``LorvexDisclosureChevron``; glyphs that name both directions
  (``arrow.left.and.right``) are symmetric and pass;
- trims a circle into a progress arc (``.trim(from:``) instead of drawing it
  with ``LorvexProgressArc``, which starts at twelve o'clock and fills with
  the reading direction;
- passes a literal animation curve (``.snappy``, ``.spring(``,
  ``.easeOut(``, ``.default``, …) to ``lorvexAnimated``,
  ``reduceMotionAnimation``, or ``lorvexAnimation``, directly or as a branch
  of a ``?:``, declares an ``Animation`` with one, or builds one with
  ``Animation.``, instead of naming a ``LorvexDesign.Motion`` token. The check
  reads one line at a time, so a curve on the line after the helper's ``(``
  passes it.

``ALLOWED`` lists whole files that legitimately hold color, size, glyph, or arc
literals: the token definitions themselves, the hex-color helpers, the
user-facing color picker, and the DEBUG snapshot renderers and debug seeds. The
animation rule has its own list, ``MOTION_ALLOWED``, holding only the file that
defines the motion tokens. A single line may opt out with the
trailing comment ``// lorvex-design-token: allow`` when a glyph scales with its
container or a hue is purely decorative; both lists are the complete inventory
of intentional literals.

Exit status: 0 when every UI file is token-clean, 1 otherwise (each offending
line is printed to stderr).
"""
from __future__ import annotations

import re
from collections.abc import Iterator
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]  # apps/apple

SCAN_ROOTS = [
    "Sources/LorvexApple",
    "Sources/LorvexMobile",
    "Sources/LorvexWatch",
    "Sources/LorvexWidgetViews",
    "Sources/LorvexWidgetKitSupport",
    "Sources/LorvexCore/Models",
    "Sources/LorvexCore/Support",
]

# Files that legitimately hold literals. Keep the reason with each entry.
ALLOWED = {
    # The token definitions: this is where the hues are assigned a meaning.
    "Sources/LorvexCore/Support/LorvexDesignSystem.swift",
    "Sources/LorvexCore/Support/LorvexDesign.swift",
    # Hex parsing for user-chosen entity colors and the fixed preset swatches.
    "Sources/LorvexCore/Support/Color+LorvexHex.swift",
    # The user-facing color picker names the system hues it offers.
    "Sources/LorvexMobile/MobileIconColorPicker.swift",
    # DEBUG-only design renderers and seeds; not shipped UI.
    "Sources/LorvexApple/App/LorvexAppleSnapshotDump.swift",
    "Sources/LorvexApple/App/LorvexMilestoneSnapshotDump.swift",
    "Sources/LorvexMobile/MobileStoreDebugSeed.swift",
    # Icon tiles size their symbol relative to the tile, not to a text style.
    "Sources/LorvexMobile/MobileIconTile.swift",
    "Sources/LorvexApple/Views/LorvexListIconView.swift",
    # The direction-following primitives: the fold chevron draws `chevron.right`
    # and the progress arc trims a circle, and each mirrors itself.
    "Sources/LorvexCore/Support/LorvexLayoutDirection.swift",
}

# A line-level exception for a glyph that scales with its container or for
# purely decorative hues (the Settings traffic-light dots). Every use is a
# documented literal; grep for it to audit the inventory.
ALLOW_MARKER = "lorvex-design-token: allow"

HUES = "red|orange|yellow|green|mint|teal|cyan|blue|indigo|purple|pink|brown|gray"

RULES = [
    (
        "raw system hue",
        re.compile(
            rf"(?:\bColor\.(?:{HUES})\b"
            rf"|(?:tint|color|fill|foreground|background|stroke|iconTint|accent)\s*:\s*\.(?:{HUES})\b"
            rf"|\.(?:tint|foregroundStyle|foregroundColor|fill|background|stroke|strokeBorder|listRowBackground)\(\s*\.(?:{HUES})\b"
            rf"|AnyShapeStyle\(\s*\.(?:{HUES})\b"
            rf"|\?\s*\.(?:{HUES})\b\s*:"
            rf"|:\s*\.(?:{HUES})\s*\)"
            rf"|\bColor\(\s*red:)"
        ),
    ),
    ("fixed point size", re.compile(r"\.font\(\s*\.system\(\s*size\s*:")),
    ("numeric corner radius", re.compile(r"cornerRadius\s*:\s*\d")),
    (
        "fixed-direction glyph",
        re.compile(
            r'"(?![^"]*left[^"]*right)(?![^"]*right[^"]*left)'
            r'(?:chevron|arrow|arrowtriangle|arrowshape)(?:\.[a-z0-9]+)*\.(?:left|right)(?:\.[a-z0-9]+)*"'
        ),
    ),
    ("hand-drawn progress arc", re.compile(r"\.trim\(\s*from\s*:")),
]

# The animation rule applies to every scanned file except where the motion
# tokens are defined; the color and glyph exemptions above do not carry over.
MOTION_ALLOWED = {"Sources/LorvexCore/Support/LorvexDesign.swift"}

CURVES = (
    "snappy|smooth|bouncy|spring|interactiveSpring|interpolatingSpring"
    "|easeIn|easeOut|easeInOut|linear|default|timingCurve"
)
HELPERS = "lorvexAnimated|reduceMotionAnimation|lorvexAnimation"

MOTION_RULE = (
    "literal animation curve (name a LorvexDesign.Motion token, DESIGN_SYSTEM.md section 9)",
    re.compile(
        rf"\b(?:{HELPERS})\(\s*\."
        rf"|\b(?:{HELPERS})\([^{{]*[?:]\s*\.(?:{CURVES})\b"
        rf"|:\s*Animation\??\s*=\s*\."
        rf"|\bAnimation\s*\.\s*(?:{CURVES})\b"
    ),
)


# Field menus show their current value in the row. The settings form and
# deliberately compact pickers can keep the system pop-up treatment.
POPUP_PICKER = ("default pop-up field (use a value menu)", re.compile(r"\.pickerStyle\(\s*\.menu\s*\)"))
BARE_STEPPER = re.compile(
    r"\bStepper\s*\([^{};]*?\)\s*\{\s*Text\(\s*"
    r'(?:[\w.]+\s*,\s*format:\s*\.number|"\\\([\w.]+\)")\s*\)'
)

# A section's footer has its small gray, leading look only from macOS 26 on;
# `FormFooter` brings it to macOS 15. A sheet's footer is its row of buttons.
BARE_FORM_FOOTER = re.compile(r"\bfooter:\s*\{\s*(?!FormFooter\b|DraftSheetFooter\b)\w")


# Match the layout argument rather than every number on its line. In
# ".padding(.top, lines > 1 ? 4 : 0)" the threshold is geometry, only 4 is
# a nonzero inset. Preserve character offsets for multiline diagnostics.
SPACING_ARGUMENT = re.compile(
    r"\b(?:spacing|lineSpacing)\s*:\s*(?P<gap>[^(){};,]*?)(?=[,){])"
    r"|\.(?:padding|lineSpacing)\s*\((?P<inset>[^(){};]*)\)"
)
SPACING_VALUE = re.compile(r"(?:^|[?:])\s*(?P<amount>-?\d+(?:\.\d+)?)(?=\s*(?:$|:))")


def spacing_literals(source: str) -> Iterator[tuple[int, str]]:
    masked = re.sub(r'"""[\s\S]*?"""|"(?:\\.|[^"\\\n])*"|//[^\n]*|/\*[\s\S]*?\*/',
                    lambda m: " " * len(m[0]), source)
    lines = source.splitlines()
    for argument in SPACING_ARGUMENT.finditer(masked):
        value = argument[argument.lastgroup]
        start = argument.start(argument.lastgroup)
        if argument.lastgroup == "inset" and "," in value:
            # Skip the edge argument, which can itself be an array or a conditional.
            offset = value.rfind(",") + 1
            start += offset
            value = value[offset:]
        for literal in SPACING_VALUE.finditer(value):
            position = start + literal.start("amount")
            number = source.count("\n", 0, position)
            if float(literal["amount"]) != 0 and ALLOW_MARKER not in lines[number]:
                yield number + 1, literal["amount"]


def scan_file(path: Path, root: Path = ROOT, rules: list | None = None) -> list[str]:
    """Returns a failure line for each line of `path` that a rule matches;
    `rules` defaults to every rule."""
    if rules is None:
        rules = RULES + [MOTION_RULE]
    failures: list[str] = []
    rel = path.relative_to(root).as_posix()
    source = path.read_text(encoding="utf-8")
    if "Settings" not in rel:
        rules = [*rules, POPUP_PICKER]
    code = "\n".join(
        "" if line.lstrip().startswith("//") or ALLOW_MARKER in line else line
        for line in source.splitlines()
    )
    for match in BARE_STEPPER.finditer(code):
        number = code.count("\n", 0, match.start()) + 1
        failures.append(f"{rel}:{number}: bare stepper value (show the count with its unit)")
    if rel.startswith("Sources/LorvexApple/"):
        for match in BARE_FORM_FOOTER.finditer(code):
            number = code.count("\n", 0, match.start()) + 1
            failures.append(f"{rel}:{number}: bare section footer (wrap it in FormFooter)")
    for number, line in enumerate(source.splitlines(), start=1):
        stripped = line.strip()
        if stripped.startswith("//") or stripped.startswith("///"):
            continue
        if ALLOW_MARKER in line:
            continue
        for name, rule in rules:
            if rule.search(line):
                failures.append(f"{rel}:{number}: {name}: {stripped}")
    return failures


def token_failures(root: Path = ROOT) -> list[str]:
    failures: list[str] = []
    for scan_root in SCAN_ROOTS:
        base = root / scan_root
        if not base.is_dir():
            continue
        for path in sorted(base.rglob("*.swift")):
            rel = path.relative_to(root).as_posix()
            rules = ([] if rel in ALLOWED else RULES) + (
                [] if rel in MOTION_ALLOWED else [MOTION_RULE])
            if rules:
                failures.extend(scan_file(path, root, rules))
    # App extensions and the Markdown renderer also draw views. Check spacing
    # throughout Sources without changing the scope of unrelated token rules.
    for path in sorted((root / "Sources").rglob("*.swift")):
        rel = path.relative_to(root).as_posix()
        if rel in ALLOWED:
            continue
        source = path.read_text(encoding="utf-8")
        if "import SwiftUI" in source:
            for line, amount in spacing_literals(source):
                failures.append(f"{rel}:{line}: numeric layout spacing {amount} (use LorvexDesign.Spacing)")
    return failures


def main() -> int:
    failures = token_failures()
    if failures:
        print("Design token verification failed:", file=sys.stderr)
        for failure in failures:
            print(f"- {failure}", file=sys.stderr)
        return 1
    print("Design token verification passed: UI targets compose from LorvexDesign tokens")
    return 0


if __name__ == "__main__":
    sys.exit(main())
