"""Catalog entry structure, substitutions and plural coverage."""
from __future__ import annotations


from .catalog import catalog_source_language, format_placeholders, localization_format_placeholders
from .paths import DEFAULT_SOURCE_LANGUAGE
from .plurals import (
    count_binding_failures,
    one_form_failures,
    plural_category_failures,
    plural_rules_for,
    wordless_count_categories,
)


INTEGER_ARGUMENT_TYPES = frozenset({
    "d", "i", "u", "hd", "hi", "hu", "hhd", "hhi", "hhu", "ld", "li", "lu",
    "lld", "lli", "llu", "zd", "zi", "zu", "jd", "ji", "ju", "td", "ti",
})

# Integer arguments that count nothing, so no plural form agrees with them. A
# count of something ("3 tasks", "pushed 4 times") varies by plural in the
# source language even where English writes every form alike, so that each
# translator supplies their language's plural categories; these arguments are
# the exceptions. Each key maps the exempt argument positions to the reason.
_RATIO = "a part of an “N of M” ratio with no noun after it"
_NUMERATOR = "the first number of an “N of M …” ratio, whose noun agrees with M"
_DAY_OF_MONTH = "a day of the month"
_SCALE_POINT = "a point on a fixed 1–5 scale"
_LABEL_VALUE = "a value after its label (“Pending: 3”), with no noun after it"
_IDENTIFIER = "an identifier, not a quantity"
NON_COUNT_INTEGER_ARGUMENTS: dict[str, dict[int, str]] = {
    "data_export.categories.some": {1: _RATIO, 2: _RATIO},
    "habit_detail.history.cell.count": {2: _RATIO, 3: _RATIO},
    "habit_detail.repeat.monthly": {1: _DAY_OF_MONTH},
    "habit_detail.status.count.day": {1: _RATIO, 2: _RATIO},
    "habit_detail.status.count.month": {1: _RATIO, 2: _RATIO},
    "habit_detail.status.count.week": {1: _RATIO, 2: _RATIO},
    "habit_detail.weekdays.share": {2: _NUMERATOR},
    "habits.cadence.day_of_month_value": {1: _DAY_OF_MONTH},
    "habits.detail.momentum.a11y": {1: _RATIO, 2: _RATIO, 3: _LABEL_VALUE, 4: _LABEL_VALUE},
    "habits.detail.momentum.skipped.a11y": {1: _LABEL_VALUE, 2: _LABEL_VALUE},
    "habits.detail.rhythm.a11y": {1: _NUMERATOR},
    "habits.header.done.month": {1: _RATIO, 2: _RATIO},
    "habits.header.done.today": {1: _RATIO, 2: _RATIO},
    "habits.header.done.week": {1: _RATIO, 2: _RATIO},
    "habits.period.count.month": {1: _RATIO, 2: _RATIO},
    "habits.period.count.week": {1: _RATIO, 2: _RATIO},
    "habits.progress_today": {1: _RATIO, 2: _RATIO},
    "habits.reminders.hint.monthly": {1: _DAY_OF_MONTH},
    "habits.row.today_progress_a11y": {1: _RATIO, 2: _RATIO},
    "habits.sheet.cadence.month_day_label": {1: _DAY_OF_MONTH},
    "review.calm.energy.dot": {1: _SCALE_POINT},
    "review.calm.feel.dot": {1: _SCALE_POINT},
    "review.calm.habits_some": {1: _NUMERATOR},
    "review.calm.week_shape.day": {2: _LABEL_VALUE},
    "settings.activity.latest_entry_count": {1: _LABEL_VALUE},
    "system.entity.habit.progress.today": {1: _RATIO, 2: _RATIO},
    "system.habit.batch_complete.dialog_result": {1: _LABEL_VALUE, 2: _LABEL_VALUE},
    "system.list.health.read.item": {2: _LABEL_VALUE},
    "task_detail.notes.character_limit": {1: _NUMERATOR},
    "widget.habits.circular.a11y": {1: _NUMERATOR},
    "widget.habits.row.progress.a11y": {2: _RATIO, 3: _RATIO},
    "widget.progress.a11y": {1: _NUMERATOR},
    "widget.progress.inline": {1: _NUMERATOR},
}


def _plural_forms(localization: object) -> dict[str, object] | None:
    """The top-level plural variations of a localization, or None."""
    if not isinstance(localization, dict):
        return None
    variations = localization.get("variations")
    plural = variations.get("plural") if isinstance(variations, dict) else None
    return plural if isinstance(plural, dict) and plural else None


def _substitutions(localization: object) -> dict[str, dict[str, object]]:
    if not isinstance(localization, dict):
        return {}
    substitutions = localization.get("substitutions")
    if not isinstance(substitutions, dict):
        return {}
    return {name: value for name, value in substitutions.items() if isinstance(value, dict)}


def _substitution_forms(substitution: dict[str, object]) -> dict[str, object]:
    variations = substitution.get("variations")
    plural = variations.get("plural") if isinstance(variations, dict) else None
    return plural if isinstance(plural, dict) else {}


def _form_text(variant: object) -> str | None:
    unit = variant.get("stringUnit") if isinstance(variant, dict) else None
    text = unit.get("value") if isinstance(unit, dict) else None
    return text if isinstance(text, str) else None


def countless_argument_positions(localization: object) -> frozenset[int]:
    """The arguments whose plural substitution forms all leave the number out.

    Such an argument is a unit word set beside a number the surface shows apart
    from it ("days" under a large "30"); its number only selects the form.
    """
    positions: set[int] = set()
    for substitution in _substitutions(localization).values():
        texts = [_form_text(variant) for variant in _substitution_forms(substitution).values()]
        argument = substitution.get("argNum")
        if texts and isinstance(argument, int) and all(
            isinstance(text, str) and "%arg" not in text for text in texts
        ):
            positions.add(argument)
    return frozenset(positions)


def localization_argument_types(
    localization: object,
) -> tuple[dict[int, str], list[tuple[str, int, str, str]]]:
    """Every argument a localization formats, by position, across all its forms.

    The second value lists each top-level plural form that reads an argument
    with another type than an earlier form: `(category, position, token,
    expected)`.
    """
    arguments: dict[int, str] = {}
    conflicts: list[tuple[str, int, str, str]] = []
    plural = _plural_forms(localization)
    if plural is not None:
        for category, variant in plural.items():
            text = _form_text(variant)
            if text is None:
                continue
            for position, token in format_placeholders(text):
                previous = arguments.get(position)
                if previous is not None and previous != token:
                    conflicts.append((category, position, token, previous))
                else:
                    arguments[position] = token
        return arguments, conflicts
    if isinstance(localization, dict):
        placeholders, _failures = localization_format_placeholders(
            localization, countless_argument_positions(localization))
        for position, token in placeholders:
            arguments.setdefault(position, token)
    return arguments, conflicts


def varied_argument_positions(localization: object) -> set[int]:
    """The arguments whose plural form the localization selects.

    A top-level plural varies by its integer argument; a substitution varies by
    its `argNum`.
    """
    plural = _plural_forms(localization)
    if plural is not None:
        return {
            position
            for variant in plural.values()
            for position, token in format_placeholders(_form_text(variant) or "")
            if token in INTEGER_ARGUMENT_TYPES
        }
    return {
        substitution["argNum"]
        for substitution in _substitutions(localization).values()
        if isinstance(substitution.get("argNum"), int) and _substitution_forms(substitution)
    }


def plural_coverage_failures(key: str, source_language: str, source: object) -> list[str]:
    """Counts in the source text that no plural form agrees with.

    Every integer argument of the source text varies by plural unless
    ``NON_COUNT_INTEGER_ARGUMENTS`` exempts it. A top-level plural covers a text
    with exactly one integer argument; a text with more counts varies each with
    its own substitution.
    """
    arguments, _conflicts = localization_argument_types(source)
    integers = sorted(position for position, token in arguments.items() if token in INTEGER_ARGUMENT_TYPES)
    failures: list[str] = []
    if _plural_forms(source) is not None and len(integers) > 1:
        failures.append(
            f"{key} {source_language} varies by plural at the top level but formats the integer "
            f"arguments {integers}; vary each count with its own substitution"
        )
        return failures
    varied = varied_argument_positions(source)
    exempt = NON_COUNT_INTEGER_ARGUMENTS.get(key, {})
    for position in integers:
        if position not in varied and position not in exempt:
            failures.append(
                f"{key} {source_language} argument {position} is a count (%{arguments[position]}) "
                "with no plural forms; vary it by plural, or list it in "
                "NON_COUNT_INTEGER_ARGUMENTS with the reason it counts nothing"
            )
    return failures


def translation_plural_failures(
    key: str, source_language: str, source: object, language: str, localization: object
) -> list[str]:
    """Arguments the source varies by plural that the translation does not.

    A language with a single plural category writes every count alike, so it
    may use plain text; any other language varies the same arguments.
    """
    rules = plural_rules_for(language)
    if rules is None or rules[0] == frozenset({"other"}):
        return []
    missing = sorted(varied_argument_positions(source) - varied_argument_positions(localization))
    return [
        f"{key} {language} does not vary argument {position} by plural; {source_language} "
        f"does, and {language} has the plural categories {sorted(rules[0])}"
        for position in missing
    ]


def non_count_allowlist_failures(catalogs: list[dict[str, object]]) -> list[str]:
    """Entries of ``NON_COUNT_INTEGER_ARGUMENTS`` that no longer exempt anything."""
    failures: list[str] = []
    for key, exempt in sorted(NON_COUNT_INTEGER_ARGUMENTS.items()):
        sources = []
        for catalog in catalogs:
            strings = catalog.get("strings")
            entry = strings.get(key) if isinstance(strings, dict) else None
            localizations = entry.get("localizations") if isinstance(entry, dict) else None
            if isinstance(localizations, dict) and isinstance(
                localizations.get(catalog_source_language(catalog)), dict
            ):
                sources.append(localizations[catalog_source_language(catalog)])
        if not sources:
            failures.append(f"NON_COUNT_INTEGER_ARGUMENTS names {key!r}, which no catalog has")
            continue
        for source in sources:
            arguments, _conflicts = localization_argument_types(source)
            varied = varied_argument_positions(source)
            for position in sorted(exempt):
                if arguments.get(position) not in INTEGER_ARGUMENT_TYPES or position in varied:
                    failures.append(
                        f"NON_COUNT_INTEGER_ARGUMENTS exempts {key!r} argument {position}, which "
                        "is not an integer argument without plural forms"
                    )
    return failures


def catalog_entry_failures(
    catalog: dict[str, object],
    required_keys: set[str] | None = None,
    languages: tuple[str, ...] = (DEFAULT_SOURCE_LANGUAGE,),
) -> list[str]:
    strings = catalog.get("strings")
    if not isinstance(strings, dict):
        return []

    failures: list[str] = []
    missing_required = sorted((required_keys or set()) - set(strings))
    if missing_required:
        failures.append(f"required localization key(s) missing: {missing_required}")

    for key, value in strings.items():
        if not isinstance(value, dict):
            failures.append(f"{key} entry is not an object")
            continue
        if value.get("extractionState") != "manual":
            failures.append(f"{key} extractionState mismatch: {value.get('extractionState')!r}")
        localizations = value.get("localizations")
        source_language = catalog_source_language(catalog)
        source_localization = (
            localizations.get(source_language) if isinstance(localizations, dict) else None
        )
        # The source text's arguments, across every plural form and
        # substitution, are the entry's ABI: a translation's forms may leave an
        # argument out ("1 record" against "%lld rekord") and may vary by plural
        # where the source text is plain, but never read an argument the source
        # does not pass or read one with another type.
        source_argument_types, source_conflicts = localization_argument_types(source_localization)
        if _plural_forms(source_localization) is not None:
            failures.extend(
                f"{key} {source_language} plural '{category}' changes argument "
                f"{position} type to {token!r}; expected {expected!r}"
                for category, position, token, expected in source_conflicts
            )
        countless = countless_argument_positions(source_localization)
        placeholders_by_language: dict[str, list[tuple[int, str]]] = {}
        for language in languages:
            unit = localizations.get(language) if isinstance(localizations, dict) else None
            plural = _plural_forms(unit)
            failures.extend(count_binding_failures(key, language, unit))
            if plural is not None:
                # Plural-variation entry: every category carries its own
                # stringUnit, and the language must provide CLDR's "other"
                # plus every category its integer counts select. The
                # representative text for placeholder comparison is the
                # "other" form.
                if "other" not in plural:
                    failures.append(f"{key} {language} plural variations missing 'other'")
                failures.extend(plural_category_failures(key, language, plural))
                failures.extend(one_form_failures(key, language, plural))
                for category, variant in plural.items():
                    v_unit = variant.get("stringUnit") if isinstance(variant, dict) else None
                    v_text = v_unit.get("value") if isinstance(v_unit, dict) else None
                    if not isinstance(v_text, str) or not v_text.strip():
                        failures.append(
                            f"{key} {language} plural '{category}' missing stringUnit.value")
                    v_state = v_unit.get("state") if isinstance(v_unit, dict) else None
                    if v_state != "translated":
                        failures.append(
                            f"{key} {language} plural '{category}' state mismatch: {v_state!r}")
                    if isinstance(v_text, str):
                        for position, token in format_placeholders(v_text):
                            expected = source_argument_types.get(position)
                            if expected is None:
                                failures.append(
                                    f"{key} {language} plural '{category}' introduces "
                                    f"unknown argument {position} ({token})"
                                )
                            elif expected != token:
                                failures.append(
                                    f"{key} {language} plural '{category}' argument "
                                    f"{position} type mismatch: {token!r}; expected {expected!r}"
                                )
                other_text = _form_text(plural.get("other"))
                if other_text is not None:
                    placeholders_by_language[language] = format_placeholders(other_text)
            else:
                for name, substitution in _substitutions(unit).items():
                    sub_plural = _substitution_forms(substitution)
                    if sub_plural:
                        failures.extend(
                            plural_category_failures(
                                f"{key} substitution {name!r}", language, sub_plural))
                        if substitution.get("argNum") not in countless:
                            failures.extend(
                                one_form_failures(
                                    f"{key} substitution {name!r}", language, sub_plural))
                string_unit = unit.get("stringUnit") if isinstance(unit, dict) else None
                text = string_unit.get("value") if isinstance(string_unit, dict) else None
                if not isinstance(text, str) or not text.strip():
                    failures.append(f"{key} missing non-empty {language} stringUnit.value")
                else:
                    placeholders, substitution_failures = localization_format_placeholders(
                        unit, countless, wordless_count_categories(language))
                    placeholders_by_language[language] = placeholders
                    failures.extend(
                        f"{key} {language} {failure}" for failure in substitution_failures
                    )
                state = string_unit.get("state") if isinstance(string_unit, dict) else None
                if state != "translated":
                    failures.append(f"{key} {language} stringUnit.state mismatch: {state!r}")
            if language != source_language and isinstance(source_localization, dict) and unit is not None:
                failures.extend(translation_plural_failures(
                    key, source_language, source_localization, language, unit))
        if isinstance(source_localization, dict):
            failures.extend(plural_coverage_failures(key, source_language, source_localization))
        source_placeholders = placeholders_by_language.get(source_language)
        if source_placeholders is not None:
            for language, placeholders in placeholders_by_language.items():
                if language == source_language:
                    continue
                if placeholders != source_placeholders:
                    failures.append(
                        f"{key} {language} format placeholder mismatch: {placeholders}; "
                        f"expected {source_placeholders}"
                    )
    return failures
