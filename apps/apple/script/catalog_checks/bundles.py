"""Resolve localized Swift calls to the bundle that owns each key."""
from __future__ import annotations

from pathlib import Path
import re

from .catalog import catalog_keys
from .paths import MODULE_REQUIRED_KEYS, REQUIRED_KEYS, ROOT, SOURCE_ROOTS
from .swift_source import read_swift_source


def referenced_app_keys(source_roots: list[Path] = SOURCE_ROOTS) -> set[str]:
    keys: set[str] = set()
    native_by_token = native_localized_string_bundle_keys(source_roots)
    for token in APP_NATIVE_BUNDLE_TOKENS:
        keys |= native_by_token.get(token, set())
    native_text_by_token = native_localized_text_bundle_keys(source_roots)
    for token in APP_NATIVE_BUNDLE_TOKENS:
        keys |= native_text_by_token.get(token, set())
    keys |= bundle_owned_resource_keys(APP_RESOURCE_BUNDLE_TOKENS, source_roots)
    return keys


def source_reference_failures(
    catalog: dict[str, object],
    source_roots: list[Path] = SOURCE_ROOTS,
) -> list[str]:
    catalog_key_set = catalog_keys(catalog)
    referenced_keys = referenced_app_keys(source_roots)
    missing = sorted(referenced_keys - catalog_key_set)
    if missing:
        return [f"source references localization key(s) missing from catalog: {missing}"]
    return []


# Reverse of the missing-key check: every catalog key must be referenced
# somewhere in the app (or allowlisted in REQUIRED_KEYS), so dead keys can't
# accumulate undetected. Scans the WHOLE tree — Sources (every module, not just
# the four primary app surfaces) plus Tests — so a key used only
# in a widget, the core, or a test is never falsely flagged.
DEAD_KEY_SCAN_ROOTS = [ROOT / "Sources", ROOT / "Tests"]


def unreferenced_app_key_failures(
    catalog: dict[str, object], source_roots: list[Path] = DEAD_KEY_SCAN_ROOTS
) -> list[str]:
    referenced = referenced_app_keys(source_roots)
    dead = sorted(catalog_keys(catalog) - referenced - REQUIRED_KEYS)
    if dead:
        return [
            "catalog has unreferenced key(s) (not used via an app-owned native lookup "
            f"or resource and not in REQUIRED_KEYS): {dead}"
        ]
    return []


def unreferenced_module_key_failures(
    helper: str,
    catalog: dict[str, object],
    source_roots: list[Path] = DEAD_KEY_SCAN_ROOTS,
) -> list[str]:
    referenced = module_owned_reference_keys(helper, source_roots)
    dead = sorted(catalog_keys(catalog) - referenced - MODULE_REQUIRED_KEYS.get(helper, set()))
    if dead:
        return [
            f"{helper} catalog has unreferenced key(s) "
            f"(not used via a native lookup or bundle-owned resource): {dead}"
        ]
    return []


def referenced_module_keys(helper: str, source_roots: list[Path]) -> set[str]:
    """Literal keys of the `String(localized:)` and `Text` calls under
    `source_roots` whose `bundle:` is one of the module's tokens."""
    keys: set[str] = set()
    native_by_token = native_localized_string_bundle_keys(source_roots)
    for token in NATIVE_STRING_BUNDLE_TOKENS.get(helper, set()):
        keys |= native_by_token.get(token, set())
    native_text_by_token = native_localized_text_bundle_keys(source_roots)
    for token in NATIVE_STRING_BUNDLE_TOKENS.get(helper, set()):
        keys |= native_text_by_token.get(token, set())
    return keys


def module_reference_failures(
    helper: str, catalog: dict[str, object], source_roots: list[Path]
) -> list[str]:
    missing = sorted(referenced_module_keys(helper, source_roots) - catalog_keys(catalog))
    if missing:
        return [f"{helper} references key(s) missing from its catalog: {missing}"]
    return []


# The `bundle:` argument identifies which module catalog a
# `LocalizedStringResource("key", … bundle: <token>)` reference resolves against.
# App-Intent titles, `@Parameter` labels, AppEnum case representations, and
# dialog / confirmation prompts use this form, so their keys are checked against
# the catalog the token names. Maps a module L10n type -> the explicit `bundle:`
# identifiers whose LocalizedStringResource keys live in its catalog.
# Configuration metadata references WidgetL10n.bundle directly; a resolver alias
# must not become a second, hand-maintained ownership path.
MODULE_RESOURCE_BUNDLE_TOKENS = {
    "MobileL10n": {"MobileL10n.bundle"},
    "WatchL10n": {"WatchL10n.bundle"},
    "SystemL10n": {"SystemL10n.bundle"},
    "WidgetSupportL10n": {"WidgetSupportL10n.bundle"},
    "WidgetL10n": {"WidgetL10n.bundle"},
    "CoreL10n": {"CoreL10n.bundle"},
}
APP_RESOURCE_BUNDLE_TOKENS = {"LorvexL10n.bundle"}

# Native `String(localized:defaultValue:table:bundle:)` and `Text(_:bundle:)`
# calls carry the same catalog ownership in their explicit bundle token.
APP_NATIVE_BUNDLE_TOKENS = {"LorvexL10n.bundle"}
NATIVE_STRING_BUNDLE_TOKENS = {
    "MobileL10n": {"MobileL10n.bundle"},
    "WatchL10n": {"WatchL10n.bundle"},
    "SystemL10n": {"SystemL10n.bundle"},
    "WidgetL10n": {"WidgetL10n.bundle"},
    "WidgetSupportL10n": {"WidgetSupportL10n.bundle"},
    "CoreL10n": {"CoreL10n.bundle"},
}


def _iter_keyed_localization_call_details(
    text: str, opener: re.Pattern[str]
) -> list[tuple[str | None, str | None, str, int]]:
    """Yield `(key, bundle_token, body, start)` for each localization call.

    `opener` must end immediately before the first key expression while already
    inside the outer call's parentheses. The scanner tracks parenthesis depth and
    string state, so `\\(…)` interpolations and escaped quotes inside
    `defaultValue` never break the argument boundary. `key` is the first
    string-literal argument; `bundle_token` is the identifier chain passed to the
    trailing `bundle:` label, or `None` when either value is not literal/explicit.
    """
    calls: list[tuple[str | None, str | None, str, int]] = []
    n = len(text)
    for match in opener.finditer(text):
        cursor = match.end()
        depth = 1
        index = cursor
        while index < n and depth > 0:
            char = text[index]
            if char == '"':
                if text.startswith('"""', index):
                    index += 3
                    while index < n:
                        if text.startswith('"""', index):
                            index += 3
                            break
                        if text[index] == "\\":
                            index += 2
                            continue
                        index += 1
                    continue
                index += 1
                while index < n:
                    if text[index] == "\\":
                        index += 2
                        continue
                    if text[index] == '"':
                        index += 1
                        break
                    if text[index] == "\n":
                        break
                    index += 1
                continue
            if char == "(":
                depth += 1
            elif char == ")":
                depth -= 1
                if depth == 0:
                    break
            index += 1
        body = text[cursor:index]
        key_match = re.match(r'\s*"((?:[^"\\]|\\.)*)"', body)
        key = key_match.group(1) if key_match else None
        bundle_matches = list(re.finditer(
            r"\bbundle:\s*([A-Za-z_][A-Za-z0-9_.]*)(?=\s*(?:,|$))", body
        ))
        bundle_match = bundle_matches[-1] if bundle_matches else None
        bundle_token = bundle_match.group(1) if bundle_match else None
        calls.append((key, bundle_token, body, match.start()))
    return calls


def _iter_keyed_localization_calls(
    text: str, opener: re.Pattern[str]
) -> list[tuple[str | None, str | None]]:
    return [
        (key, bundle_token)
        for key, bundle_token, _body, _start in _iter_keyed_localization_call_details(
            text, opener
        )
    ]


def _iter_localized_string_resource_calls(text: str) -> list[tuple[str | None, str | None]]:
    return _iter_keyed_localization_calls(
        text, re.compile(r"LocalizedStringResource\s*\(")
    )


def _iter_native_localized_string_calls(text: str) -> list[tuple[str | None, str | None]]:
    return _iter_keyed_localization_calls(
        text, re.compile(r"String\s*\(\s*localized:\s*")
    )


def _iter_native_localized_text_calls(text: str) -> list[tuple[str | None, str | None]]:
    return _iter_keyed_localization_calls(text, re.compile(r"\bText\s*\("))


def localized_string_resource_bundle_keys(source_roots: list[Path]) -> dict[str, set[str]]:
    """Map each `bundle:` argument token to the set of keys referenced by a raw
    `LocalizedStringResource("key", … bundle: <token>)` literal under `source_roots`."""
    by_token: dict[str, set[str]] = {}
    for root in source_roots:
        if not root.exists():
            continue
        for path in root.rglob("*.swift"):
            for key, token in _iter_localized_string_resource_calls(
                read_swift_source(path)
            ):
                if key is None or token is None:
                    continue
                by_token.setdefault(token, set()).add(key)
    return by_token


def native_localized_string_bundle_keys(source_roots: list[Path]) -> dict[str, set[str]]:
    """Map explicit bundle tokens to native `String(localized:)` literal keys."""
    by_token: dict[str, set[str]] = {}
    for root in source_roots:
        if not root.exists():
            continue
        for path in root.rglob("*.swift"):
            for key, token in _iter_native_localized_string_calls(
                read_swift_source(path)
            ):
                if key is None or token is None:
                    continue
                by_token.setdefault(token, set()).add(key)
    return by_token


def native_localized_text_bundle_keys(source_roots: list[Path]) -> dict[str, set[str]]:
    """Map explicit bundle tokens to native `Text("key", bundle:)` literal keys."""
    by_token: dict[str, set[str]] = {}
    for root in source_roots:
        if not root.exists():
            continue
        for path in root.rglob("*.swift"):
            for key, token in _iter_native_localized_text_calls(
                read_swift_source(path)
            ):
                if key is None or token is None:
                    continue
                by_token.setdefault(token, set()).add(key)
    return by_token


LOCALIZATION_SHAPED_KEY = re.compile(
    r"^[a-z][A-Za-z0-9_]*(?:\.[A-Za-z0-9_]+)+$"
)


def bare_localization_text_failures(
    source_roots: list[Path] | None = None,
) -> list[str]:
    """Reject dotted catalog-shaped `Text` literals without a bundle.

    A missing catalog key cannot be looked up in ``owned_keys``, which is why a
    typo such as ``Text("settings.typo")`` used to evade both the missing-key
    and wrong-bundle checks. Verbatim/interpolated labels do not match the
    conservative dotted-key grammar and remain valid.
    """
    roots = source_roots or [ROOT / "Sources"]
    failures: list[str] = []
    opener = re.compile(r"\bText\s*\(")
    for root in roots:
        if not root.exists():
            continue
        for path in sorted(root.rglob("*.swift")):
            text = read_swift_source(path)
            for key, bundle_token, _body, start in _iter_keyed_localization_call_details(
                text, opener
            ):
                if (
                    key is None
                    or bundle_token is not None
                    or LOCALIZATION_SHAPED_KEY.fullmatch(key) is None
                ):
                    continue
                line = text.count("\n", 0, start) + 1
                failures.append(
                    f"{path}:{line} localization-shaped Text key {key!r} must use "
                    "an explicit owning bundle"
                )
    return failures


def implicit_localized_string_resource_failures(
    source_roots: list[Path] | None = None,
) -> list[str]:
    """Reject implicit string-literal initialization of localization resources.

    `let title: LocalizedStringResource = "…"` silently resolves through the
    executable's main bundle. Framework-owned catalogs require the explicit
    initializer with table and bundle, so this form is never safe in shipping
    Lorvex source.
    """
    roots = source_roots or [ROOT / "Sources"]
    failures: list[str] = []
    pattern = re.compile(
        r"\bLocalizedStringResource\s*(?:\?)?\s*=\s*\""
    )
    for root in roots:
        if not root.exists():
            continue
        for path in sorted(root.rglob("*.swift")):
            text = read_swift_source(path)
            for match in pattern.finditer(text):
                line = text.count("\n", 0, match.start()) + 1
                failures.append(
                    f"{path}:{line} implicit LocalizedStringResource literal must use "
                    "an explicit table and owning bundle"
                )
    return failures


def bundle_owned_resource_keys(tokens: set[str], source_roots: list[Path]) -> set[str]:
    by_token = localized_string_resource_bundle_keys(source_roots)
    referenced: set[str] = set()
    for token in tokens:
        referenced |= by_token.get(token, set())
    return referenced


def module_owned_reference_keys(helper: str, source_roots: list[Path]) -> set[str]:
    return referenced_module_keys(helper, source_roots) | bundle_owned_resource_keys(
        MODULE_RESOURCE_BUNDLE_TOKENS.get(helper, set()), source_roots
    )


def module_reference_presence_failures(helper: str, source_roots: list[Path]) -> list[str]:
    if module_owned_reference_keys(helper, source_roots):
        return []
    return [
        f"{helper} reference scan returned zero keys; update the native/resource "
        "scanner before accepting this catalog"
    ]


def module_resource_reference_failures(
    helper: str, catalog: dict[str, object], source_roots: list[Path]
) -> list[str]:
    """Assert every raw `LocalizedStringResource("key", … bundle: <token>)` whose
    `bundle:` token maps to this catalog names a key the catalog carries. Same
    treatment as `module_reference_failures`; once the key exists,
    `catalog_entry_failures` guarantees it is complete across every language."""
    referenced = bundle_owned_resource_keys(
        MODULE_RESOURCE_BUNDLE_TOKENS.get(helper, set()), source_roots
    )
    missing = sorted(referenced - catalog_keys(catalog))
    if missing:
        return [
            f"{helper} references LocalizedStringResource key(s) missing from its "
            f"catalog: {missing}"
        ]
    return []


def system_intent_bundle_qualification_failures(
    source_roots: list[Path] | None = None,
) -> list[str]:
    """Require every literal `system.*` native/resource lookup to name its catalog.

    Missing or wrong bundle/table arguments otherwise disappear from the ownership
    scanners and can silently fall back to the host app's English resources. The
    dynamic `LocalizedStringResource(stringLiteral:)` fallback used for unknown
    wire values has no catalog key and is deliberately outside this invariant.
    """
    roots = source_roots or [ROOT / "Sources" / "LorvexSystemIntents"]
    failures: list[str] = []
    openers = [
        re.compile(r"LocalizedStringResource\s*\("),
        re.compile(r"String\s*\(\s*localized:\s*"),
    ]
    for root in roots:
        if not root.exists():
            continue
        for path in sorted(root.rglob("*.swift")):
            text = read_swift_source(path)
            for opener in openers:
                for key, bundle_token, body, start in _iter_keyed_localization_call_details(
                    text, opener
                ):
                    if key is None or not key.startswith("system."):
                        continue
                    line = text.count("\n", 0, start) + 1
                    table_match = re.search(r'\btable:\s*"([^"]+)"', body)
                    table = table_match.group(1) if table_match else None
                    if table != "Localizable":
                        failures.append(
                            f"{path}:{line} system localization key {key!r} must use "
                            f"table: \"Localizable\"; found {table!r}"
                        )
                    if bundle_token != "SystemL10n.bundle":
                        failures.append(
                            f"{path}:{line} system localization key {key!r} must use "
                            f"bundle: SystemL10n.bundle; found {bundle_token!r}"
                        )
    return failures


def mobile_native_bundle_qualification_failures(
    catalog: dict[str, object],
    source_roots: list[Path] | None = None,
) -> list[str]:
    """Require Mobile native lookups to name the framework-owned catalog.

    Every literal native String/resource lookup in LorvexMobile belongs to that
    framework. Literal Text keys are checked when the key exists in the Mobile
    catalog; verbatim punctuation and runtime Text values are deliberately
    outside the catalog-ownership invariant.
    """
    roots = source_roots or [ROOT / "Sources" / "LorvexMobile"]
    failures: list[str] = []
    owned_keys = catalog_keys(catalog)
    openers = [
        re.compile(r"LocalizedStringResource\s*\("),
        re.compile(r"String\s*\(\s*localized:\s*"),
    ]
    for root in roots:
        if not root.exists():
            continue
        for path in sorted(root.rglob("*.swift")):
            text = read_swift_source(path)
            for opener in openers:
                for key, bundle_token, body, start in _iter_keyed_localization_call_details(
                    text, opener
                ):
                    if key is None:
                        continue
                    line = text.count("\n", 0, start) + 1
                    table_match = re.search(r'\btable:\s*"([^"]+)"', body)
                    table = table_match.group(1) if table_match else None
                    if table != "Localizable":
                        failures.append(
                            f"{path}:{line} Mobile localization key {key!r} must use "
                            f'table: "Localizable"; found {table!r}'
                        )
                    if bundle_token != "MobileL10n.bundle":
                        failures.append(
                            f"{path}:{line} Mobile localization key {key!r} must use "
                            f"bundle: MobileL10n.bundle; found {bundle_token!r}"
                        )

            for key, bundle_token, _body, start in _iter_keyed_localization_call_details(
                text, re.compile(r"\bText\s*\(")
            ):
                if key is None or key not in owned_keys:
                    continue
                if bundle_token == "MobileL10n.bundle":
                    continue
                line = text.count("\n", 0, start) + 1
                failures.append(
                    f"{path}:{line} Mobile Text key {key!r} must use "
                    f"bundle: MobileL10n.bundle; found {bundle_token!r}"
                )
    return failures


def apple_native_bundle_qualification_failures(
    catalog: dict[str, object],
    source_roots: list[Path] | None = None,
) -> list[str]:
    """Require Apple native lookups to name the app-owned catalog.

    Every literal native String/resource lookup in LorvexApple belongs to the
    app catalog. Literal Text keys are checked when the key exists in that
    catalog; verbatim punctuation and runtime Text values are deliberately
    outside the catalog-ownership invariant.
    """
    roots = source_roots or [ROOT / "Sources" / "LorvexApple"]
    failures: list[str] = []
    owned_keys = catalog_keys(catalog)
    openers = [
        re.compile(r"LocalizedStringResource\s*\("),
        re.compile(r"String\s*\(\s*localized:\s*"),
    ]
    for root in roots:
        if not root.exists():
            continue
        for path in sorted(root.rglob("*.swift")):
            text = read_swift_source(path)
            for opener in openers:
                for key, bundle_token, body, start in _iter_keyed_localization_call_details(
                    text, opener
                ):
                    if key is None:
                        continue
                    line = text.count("\n", 0, start) + 1
                    table_match = re.search(r'\btable:\s*"([^"]+)"', body)
                    table = table_match.group(1) if table_match else None
                    if table != "Localizable":
                        failures.append(
                            f"{path}:{line} Apple localization key {key!r} must use "
                            f'table: "Localizable"; found {table!r}'
                        )
                    if bundle_token != "LorvexL10n.bundle":
                        failures.append(
                            f"{path}:{line} Apple localization key {key!r} must use "
                            f"bundle: LorvexL10n.bundle; found {bundle_token!r}"
                        )

            for key, bundle_token, _body, start in _iter_keyed_localization_call_details(
                text, re.compile(r"\bText\s*\(")
            ):
                if key is None or key not in owned_keys:
                    continue
                if bundle_token == "LorvexL10n.bundle":
                    continue
                line = text.count("\n", 0, start) + 1
                failures.append(
                    f"{path}:{line} Apple Text key {key!r} must use "
                    f"bundle: LorvexL10n.bundle; found {bundle_token!r}"
                )
    return failures


def hardcoded_system_case_display_failures(
    source_roots: list[Path] | None = None,
) -> list[str]:
    roots = source_roots or [ROOT / "Sources" / "LorvexSystemIntents"]
    failures: list[str] = []
    bare_literal_pattern = re.compile(r"^\s*\.\w+\s*:\s*\"[^\"]+\"")
    display_title_pattern = re.compile(r"DisplayRepresentation\s*\(\s*title:\s*\"[^\"]+\"")

    for root in roots:
        if not root.exists():
            continue
        for path in root.rglob("*.swift"):
            in_case_display_block = False
            for line_number, line in enumerate(read_swift_source(path).splitlines(), 1):
                if "caseDisplayRepresentations" in line:
                    in_case_display_block = True
                if in_case_display_block and bare_literal_pattern.search(line):
                    failures.append(
                        f"{path}:{line_number} hardcoded AppEnum case display literal; "
                        "use a bundle-qualified LocalizedStringResource"
                    )
                if in_case_display_block and display_title_pattern.search(line):
                    failures.append(
                        f"{path}:{line_number} hardcoded AppEnum DisplayRepresentation title; "
                        "use a bundle-qualified LocalizedStringResource"
                    )
                if in_case_display_block and line.strip() == "]":
                    in_case_display_block = False
    return failures


def hardcoded_system_intent_metadata_failures(
    source_roots: list[Path] | None = None,
    migrated_only: bool = False,
) -> list[str]:
    roots = source_roots or [
        ROOT / "Sources" / "LorvexSystemIntents",
        ROOT / "Sources" / "LorvexWidgetIntents",
    ]
    failures: list[str] = []
    title_pattern = re.compile(r"^\s*(?:public\s+)?static\s+let\s+title:\s*LocalizedStringResource\s*=\s*\"[^\"]+\"")
    description_pattern = re.compile(r"IntentDescription\s*\(\s*\"[^\"]+\"")
    description_start_pattern = re.compile(r"IntentDescription\s*\(\s*$")
    string_literal_line_pattern = re.compile(r"^\s*\"[^\"]+\"")
    parameter_title_pattern = re.compile(r"@Parameter\s*\(\s*title:\s*\"[^\"]+\"")

    for root in roots:
        if not root.exists():
            continue
        for path in root.rglob("*.swift"):
            text = read_swift_source(path)
            if migrated_only and "SystemL10n" not in text and "WidgetSupportL10n" not in text:
                continue
            in_multiline_description = False
            for line_number, line in enumerate(text.splitlines(), 1):
                if title_pattern.search(line):
                    failures.append(
                        f"{path}:{line_number} hardcoded AppIntent title; "
                        "use a bundle-qualified LocalizedStringResource"
                    )
                if description_pattern.search(line):
                    failures.append(
                        f"{path}:{line_number} hardcoded AppIntent description; "
                        "use a bundle-qualified LocalizedStringResource"
                    )
                elif in_multiline_description and string_literal_line_pattern.search(line):
                    failures.append(
                        f"{path}:{line_number} hardcoded AppIntent description; "
                        "use a bundle-qualified LocalizedStringResource"
                    )
                    in_multiline_description = False
                elif in_multiline_description and line.strip():
                    in_multiline_description = False
                if description_start_pattern.search(line):
                    in_multiline_description = True
                if parameter_title_pattern.search(line):
                    failures.append(
                        f"{path}:{line_number} hardcoded AppIntent parameter title; "
                        "use a bundle-qualified LocalizedStringResource"
                    )
    return failures
