"""Catalog loading, language discovery and printf placeholders."""
from __future__ import annotations

from pathlib import Path
import json
import re

from .paths import DEFAULT_SOURCE_LANGUAGE


class DuplicateJSONKeyError(ValueError):
    pass


def reject_duplicate_json_keys(pairs: list[tuple[str, object]]) -> dict[str, object]:
    """Build one JSON object while rejecting keys the ordinary decoder hides.

    ``json.loads`` otherwise keeps only the last occurrence of a duplicate key.
    In a String Catalog that can silently discard a localization, a variation,
    or even an entire key entry before the rest of this verifier sees it.
    """
    value: dict[str, object] = {}
    for key, item in pairs:
        if key in value:
            raise DuplicateJSONKeyError(f"duplicate JSON object key {key!r}")
        value[key] = item
    return value


def load_catalog(path: Path) -> tuple[dict[str, object], list[str]]:
    if not path.is_file():
        return {}, [f"string catalog missing: {path}"]
    try:
        value = json.loads(
            path.read_text(encoding="utf-8"),
            object_pairs_hook=reject_duplicate_json_keys,
        )
    except (json.JSONDecodeError, DuplicateJSONKeyError) as error:
        return {}, [f"string catalog is not valid JSON: {error}"]
    if not isinstance(value, dict):
        return {}, [f"string catalog root is not an object: {type(value).__name__}"]
    return value, []


def catalog_source_language(catalog: dict[str, object]) -> str:
    source_language = catalog.get("sourceLanguage")
    return source_language if isinstance(source_language, str) and source_language else DEFAULT_SOURCE_LANGUAGE


def required_source_language(catalogs: list[dict[str, object]]) -> str:
    for catalog in catalogs:
        source_language = catalog.get("sourceLanguage")
        if isinstance(source_language, str) and source_language:
            return source_language
    return DEFAULT_SOURCE_LANGUAGE


def catalog_structure_failures(
    catalog: dict[str, object],
    source_language: str = DEFAULT_SOURCE_LANGUAGE,
) -> list[str]:
    failures: list[str] = []
    if catalog.get("sourceLanguage") != source_language:
        failures.append(f"sourceLanguage mismatch: {catalog.get('sourceLanguage')!r}")
    if catalog.get("version") != "1.0":
        failures.append(f"version mismatch: {catalog.get('version')!r}")
    if not isinstance(catalog.get("strings"), dict):
        failures.append(f"strings mismatch: {catalog.get('strings')!r}")
    return failures


def catalog_keys(catalog: dict[str, object]) -> set[str]:
    strings = catalog.get("strings")
    return set(strings) if isinstance(strings, dict) else set()


def catalog_languages(catalog: dict[str, object]) -> set[str]:
    strings = catalog.get("strings")
    if not isinstance(strings, dict):
        return {catalog_source_language(catalog)}

    languages = {catalog_source_language(catalog)}
    for value in strings.values():
        if not isinstance(value, dict):
            continue
        localizations = value.get("localizations")
        if isinstance(localizations, dict):
            languages.update(str(language) for language in localizations)
    return languages


def format_placeholders(text: str) -> list[tuple[int, str]]:
    placeholders: list[tuple[int | None, str]] = []
    index = 0
    length = len(text)
    pattern = re.compile(
        r"%(?:(\d+)\$)?"
        r"(?:[-+#0 ]*\d*(?:\.\d+)?)?"
        r"((?:hh|h|ll|l|L|z|t|j)?[@diuoxXfFeEgGaAcCsSp])"
    )

    while index < length:
        if text[index] != "%":
            index += 1
            continue
        if index + 1 < length and text[index + 1] == "%":
            index += 2
            continue
        match = pattern.match(text, index)
        if not match:
            index += 1
            continue
        position = int(match.group(1)) if match.group(1) else None
        placeholders.append((position, match.group(2)))
        index = match.end()

    explicit_positions = {position for position, _ in placeholders if position is not None}
    assigned_positions = set(explicit_positions)
    next_implicit_position = 1
    normalized: list[tuple[int, str]] = []
    for position, token in placeholders:
        if position is None:
            while next_implicit_position in assigned_positions:
                next_implicit_position += 1
            position = next_implicit_position
            assigned_positions.add(position)
            next_implicit_position += 1
        normalized.append((position, token))
    return sorted(normalized, key=lambda item: item[0])


def localization_format_placeholders(
    localization: dict[str, object],
    countless_positions: frozenset[int] = frozenset(),
    wordless_categories: frozenset[str] = frozenset(),
) -> tuple[list[tuple[int, str]], list[str]]:
    """Return a localization's wire-format argument signature.

    String Catalog plural substitutions use `%#@name@` markers in the outer
    string and carry the real argument position/type in `substitutions`. Treat
    those exactly like the equivalent positional printf placeholder so a locale
    may correctly use `.stringsdict` while the source locale uses `.strings`.

    Every plural form of a substitution shows its number (`%arg`), except for
    an argument in `countless_positions`: a unit word set beside a number the
    surface shows apart from it ("days" under a large "30"), whose forms all
    leave the number out; and except for a form of a category in
    `wordless_categories`, which the language names in the noun itself (the
    Arabic dual, "عادتان"), so it may leave the number out.
    """
    string_unit = localization.get("stringUnit")
    text = string_unit.get("value") if isinstance(string_unit, dict) else None
    if not isinstance(text, str):
        return [], []

    substitutions = localization.get("substitutions")
    if not isinstance(substitutions, dict) or not substitutions:
        return format_placeholders(text), []

    marker_pattern = re.compile(r"%(?:(\d+)\$)?#@([A-Za-z0-9_]+)@")
    referenced_names: set[str] = set()
    argument_numbers: dict[str, int] = {}
    failures: list[str] = []

    def replace_marker(match: re.Match[str]) -> str:
        explicit_position = int(match.group(1)) if match.group(1) else None
        name = match.group(2)
        first_reference = name not in referenced_names
        referenced_names.add(name)
        substitution = substitutions.get(name)
        if not isinstance(substitution, dict):
            failures.append(f"substitution marker {name!r} has no definition")
            return match.group(0)

        argument_number = substitution.get("argNum")
        specifier = substitution.get("formatSpecifier")
        if not isinstance(argument_number, int) or argument_number < 1:
            failures.append(f"substitution {name!r} has invalid argNum {argument_number!r}")
            return match.group(0)
        if explicit_position is not None and explicit_position != argument_number:
            failures.append(
                f"substitution {name!r} marker position {explicit_position} "
                f"does not match argNum {argument_number}"
            )
        valid_specifier = (
            re.fullmatch(
                r"(?:hh|h|ll|l|L|z|t|j)?[@diuoxXfFeEgGaAcCsSp]",
                specifier,
            )
            if isinstance(specifier, str)
            else None
        )
        if valid_specifier is None:
            failures.append(
                f"substitution {name!r} has invalid formatSpecifier {specifier!r}"
            )
            return match.group(0)

        if first_reference:
            argument_numbers[name] = argument_number
            variations = substitution.get("variations")
            plural = variations.get("plural") if isinstance(variations, dict) else None
            if not isinstance(plural, dict) or not plural:
                failures.append(f"substitution {name!r} is missing plural variations")
            else:
                if "other" not in plural:
                    failures.append(f"substitution {name!r} plural variations missing 'other'")
                for category, variant in plural.items():
                    unit = variant.get("stringUnit") if isinstance(variant, dict) else None
                    value = unit.get("value") if isinstance(unit, dict) else None
                    state = unit.get("state") if isinstance(unit, dict) else None
                    if not isinstance(value, str) or not value.strip():
                        failures.append(
                            f"substitution {name!r} plural {category!r} missing stringUnit.value"
                        )
                    elif argument_number in countless_positions:
                        if "%arg" in value:
                            failures.append(
                                f"substitution {name!r} plural {category!r} shows the number, "
                                "but the source's forms for this argument leave it out"
                            )
                    elif "%arg" not in value and category not in wordless_categories:
                        failures.append(
                            f"substitution {name!r} plural {category!r} must contain %arg"
                        )
                    if state != "translated":
                        failures.append(
                            f"substitution {name!r} plural {category!r} state mismatch: {state!r}"
                        )
        return f"%{argument_number}${specifier}"

    normalized = marker_pattern.sub(replace_marker, text)
    unreferenced = sorted(set(substitutions) - referenced_names)
    if unreferenced:
        failures.append(f"unreferenced substitution definition(s): {unreferenced}")
    numbers = list(argument_numbers.values())
    if len(numbers) != len(set(numbers)):
        failures.append(f"duplicate substitution argNum values: {numbers}")
    return format_placeholders(normalized), failures


def required_languages(catalogs: list[dict[str, object]]) -> tuple[str, ...]:
    languages: set[str] = set()
    for catalog in catalogs:
        languages.update(catalog_languages(catalog))
    if not languages:
        languages.add(DEFAULT_SOURCE_LANGUAGE)
    return tuple(sorted(languages))
