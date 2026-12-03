"""Compare catalog values with Swift call-site defaults."""
from __future__ import annotations

from pathlib import Path
import re

from .bundles import (
    APP_NATIVE_BUNDLE_TOKENS,
    APP_RESOURCE_BUNDLE_TOKENS,
    MODULE_RESOURCE_BUNDLE_TOKENS,
    NATIVE_STRING_BUNDLE_TOKENS,
    _iter_keyed_localization_call_details,
)
from .paths import ROOT
from .swift_source import (
    INTERPOLATION_MARK,
    NON_LITERAL_MARK,
    _parse_concat_string,
    _parse_swift_string,
    read_swift_source,
)


# --- Code default vs catalog `en` equality gate -----------------------------
#
# Every literal-default lookup resolves a key through its owning catalog, and
# the catalog value always wins over the code's `defaultValue`. If the two drift
# apart, the app ships the catalog copy while reviewers reading the call site see
# something else. This gate covers native `String(localized:)` and deferred
# `LocalizedStringResource` calls, each against the catalog its `bundle:` names.
# An interpolated default is compared with the catalog's `en` text placeholder
# for placeholder (a plural entry through its `other` form, each substitution
# through its `other` form). A default that concatenates a non-literal is
# skipped, since its text is not known, and so is an entry whose substitution
# forms leave the number out (a unit word shown beside a number displayed apart
# from it), since its default carries a number its catalog text does not show.

DEFAULT_VALUE_SOURCE_ROOTS = [ROOT / "Sources"]


def _catalog_en_values(catalog: dict[str, object]) -> dict[str, str]:
    """Plain `en` stringUnit values by key; plural-only entries are omitted."""
    out: dict[str, str] = {}
    strings = catalog.get("strings")
    if not isinstance(strings, dict):
        return out
    for key, entry in strings.items():
        if not isinstance(entry, dict):
            continue
        en = entry.get("localizations", {}).get("en") if isinstance(entry.get("localizations"), dict) else None
        value = en.get("stringUnit", {}).get("value") if isinstance(en, dict) else None
        if isinstance(value, str):
            out[key] = value
    return out


PRINTF_PLACEHOLDER = re.compile(
    r"%(?:\d+\$)?(?:[-+#0 ]*\d*(?:\.\d+)?)?(?:hh|h|ll|l|L|z|t|j)?[@diuoxXfFeEgGaAcCsSp]"
)
SUBSTITUTION_MARKER = re.compile(r"%(?:\d+\$)?#@([A-Za-z0-9_]+)@")


def _marked_template(text: str) -> str:
    """`text` with each printf placeholder as INTERPOLATION_MARK and `%%` as `%`:
    the form an interpolated Swift default value of the same text decodes to."""
    parts = text.split("%%")
    return "%".join(PRINTF_PLACEHOLDER.sub(INTERPOLATION_MARK, part) for part in parts)


def _catalog_en_templates(catalog: dict[str, object]) -> dict[str, str]:
    """The `en` text of each entry as an interpolated default value states it.

    A plural entry reads as its `other` form, and each substitution marker as
    its substitution's `other` form with `%arg` as the argument. An entry whose
    substitution forms leave the number out (a unit word shown beside a number
    displayed apart from it) has no template, since its default value carries
    a number its catalog text does not show.
    """
    out: dict[str, str] = {}
    strings = catalog.get("strings")
    if not isinstance(strings, dict):
        return out
    for key, entry in strings.items():
        localizations = entry.get("localizations") if isinstance(entry, dict) else None
        en = localizations.get("en") if isinstance(localizations, dict) else None
        if not isinstance(en, dict):
            continue
        plural = en.get("variations", {}).get("plural") if isinstance(en.get("variations"), dict) else None
        if isinstance(plural, dict):
            other = plural.get("other", {}).get("stringUnit", {}).get("value")
            if isinstance(other, str):
                out[key] = _marked_template(other)
            continue
        value = en.get("stringUnit", {}).get("value") if isinstance(en.get("stringUnit"), dict) else None
        if not isinstance(value, str):
            continue
        substitutions = en.get("substitutions") if isinstance(en.get("substitutions"), dict) else {}
        countless = False

        def expand(match: re.Match[str]) -> str:
            nonlocal countless
            substitution = substitutions.get(match.group(1)) or {}
            forms = substitution.get("variations", {}).get("plural", {})
            texts = [form.get("stringUnit", {}).get("value", "") for form in forms.values()]
            if any("%arg" not in text for text in texts):
                countless = True
            other = forms.get("other", {}).get("stringUnit", {}).get("value", "")
            return other.replace("%arg", "\0ARG\0")

        expanded = SUBSTITUTION_MARKER.sub(expand, value)
        if countless:
            continue
        out[key] = _marked_template(expanded).replace("\0ARG\0", INTERPOLATION_MARK)
    return out


def _bundle_call_site_defaults(
    source_roots: list[Path],
    opener: re.Pattern[str],
    bundle_tokens: set[str],
) -> list[tuple[str, str, Path, int]]:
    """Extract key/default pairs from calls owned by `bundle_tokens`; an
    interpolated default carries its INTERPOLATION_MARKs."""
    results: list[tuple[str, str, Path, int]] = []
    for root in source_roots:
        if not root.exists():
            continue
        for path in sorted(root.rglob("*.swift")):
            text = read_swift_source(path)
            for _key, token, body, start in _iter_keyed_localization_call_details(
                text, opener
            ):
                if token not in bundle_tokens:
                    continue
                key_parsed = _parse_swift_string(body, 0)
                if key_parsed is None:
                    continue
                key, key_interp, key_end = key_parsed
                if key_interp:
                    continue
                separator = re.match(
                    r"\s*,\s*defaultValue\s*:\s*", body[key_end:]
                )
                if separator is None:
                    continue
                default_parsed = _parse_concat_string(
                    body, key_end + separator.end()
                )
                if default_parsed is None:
                    continue
                default, _, _ = default_parsed
                line = text.count("\n", 0, start) + 1
                results.append((key, default, path, line))
    return results


def default_value_equality_failures(
    app_catalog: dict[str, object],
    module_catalogs: list[tuple[str, dict[str, object], list[Path]]],
    source_roots: list[Path] = DEFAULT_VALUE_SOURCE_ROOTS,
) -> list[str]:
    failures: list[str] = []
    checks: list[
        tuple[str, dict[str, object], list[tuple[str, str, Path, int]]]
    ] = [
        (
            "LorvexApple",
            app_catalog,
            _bundle_call_site_defaults(
                source_roots,
                re.compile(r"String\s*\(\s*localized:\s*"),
                APP_NATIVE_BUNDLE_TOKENS,
            )
            + _bundle_call_site_defaults(
                source_roots,
                re.compile(r"LocalizedStringResource\s*\("),
                APP_RESOURCE_BUNDLE_TOKENS,
            ),
        )
    ]
    for helper, catalog, roots in module_catalogs:
        checks.append(
            (
                helper,
                catalog,
                _bundle_call_site_defaults(
                    roots,
                    re.compile(r"String\s*\(\s*localized:\s*"),
                    NATIVE_STRING_BUNDLE_TOKENS.get(helper, set()),
                )
                + _bundle_call_site_defaults(
                    roots,
                    re.compile(r"LocalizedStringResource\s*\("),
                    MODULE_RESOURCE_BUNDLE_TOKENS.get(helper, set()),
                ),
            )
        )

    for _module, catalog, sites in checks:
        en_values = _catalog_en_values(catalog)
        en_templates = _catalog_en_templates(catalog)
        seen: set[tuple[str, str, Path, int]] = set()
        for key, default, path, line in sites:
            site = (key, default, path, line)
            if site in seen or NON_LITERAL_MARK in default:
                continue
            seen.add(site)
            try:
                location = path.relative_to(ROOT)
            except ValueError:
                location = path
            if INTERPOLATION_MARK in default:
                template = en_templates.get(key)
                if template is None or template == default:
                    continue  # missing key or count-less forms: covered by other checks
                failures.append(
                    f"{location}:{line} catalog `en` text != interpolated code defaultValue "
                    f"for '{key}' (each placeholder and interpolation shown as \u25c6): "
                    f"catalog={template.replace(INTERPOLATION_MARK, chr(0x25C6))!r} "
                    f"default={default.replace(INTERPOLATION_MARK, chr(0x25C6))!r}"
                )
                continue
            catalog_value = en_values.get(key)
            if catalog_value is None:
                continue  # missing key / plural entry — covered by other checks
            if catalog_value != default:
                failures.append(
                    f"{location}:{line} catalog `en` value != code defaultValue "
                    f"for '{key}': catalog={catalog_value!r} default={default!r}"
                )
    return failures
