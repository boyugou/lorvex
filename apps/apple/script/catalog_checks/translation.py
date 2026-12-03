"""Check translation text and App Shortcut phrases."""
from __future__ import annotations

import re

from .catalog import catalog_source_language
from .paths import APP_NAME_TOKEN


CJK_NUMBER_UNIT_SPACE = re.compile(r"(?:%(?:\d+\$)?(?:lld|ld|lu|d|u)|%arg|\d) (?=[\u4e00-\u9fff])")


def cjk_number_unit_spacing_failures(catalog: dict[str, object]) -> list[str]:
    """Reject a breaking space between a number and the unit after it in
    Chinese and Japanese localizations, plural and substitution forms included
    (`%arg` is a substitution's number).

    These scripts wrap between any two characters, so the ordinary space that
    sets a number off from its unit or counter ("3 小时", "%lld 项") is also a
    line break opportunity: a line can end on the number and the next start
    with its unit. A no-break space (U+00A0) keeps the gap and binds the pair.
    """
    strings = catalog.get("strings")
    if not isinstance(strings, dict):
        return []

    failures: list[str] = []
    for key, value in strings.items():
        localizations = value.get("localizations") if isinstance(value, dict) else None
        if not isinstance(localizations, dict):
            continue
        for language, localization in localizations.items():
            if not language.startswith(("zh", "ja")) or not isinstance(localization, dict):
                continue
            units = [localization.get("stringUnit")]
            variation_sets = [localization.get("variations") or {}] + [
                substitution.get("variations") or {}
                for substitution in (localization.get("substitutions") or {}).values()
                if isinstance(substitution, dict)
            ]
            for variations in variation_sets:
                for variation in variations.values():
                    if isinstance(variation, dict):
                        units.extend(
                            case.get("stringUnit") for case in variation.values()
                            if isinstance(case, dict)
                        )
            for unit in units:
                text = unit.get("value") if isinstance(unit, dict) else None
                match = CJK_NUMBER_UNIT_SPACE.search(text) if isinstance(text, str) else None
                if match:
                    failures.append(
                        f"{key} {language} breaks between a number and its unit at "
                        f"{match.group(0)!r}; use a no-break space (U+00A0)"
                    )
                    break
    return failures


STRAIGHT_APOSTROPHE = re.compile(r"[A-Za-z]'[A-Za-z]")


def english_typographic_quote_failures(catalog: dict[str, object]) -> list[str]:
    """Reject straight apostrophes and straight double quotes in English values.

    English copy uses the typographic marks Apple's own interface text uses: an
    apostrophe is ’ ("can’t", "today’s") and a quotation is “…” ("Delete
    habit “%@”?"). A straight mark beside a curly one in the same list reads
    as a typo.
    """
    strings = catalog.get("strings")
    if not isinstance(strings, dict):
        return []

    failures: list[str] = []
    for key, value in strings.items():
        localizations = value.get("localizations") if isinstance(value, dict) else None
        localization = localizations.get("en") if isinstance(localizations, dict) else None
        if not isinstance(localization, dict):
            continue
        units = [localization.get("stringUnit")]
        for variation in (localization.get("variations") or {}).values():
            if isinstance(variation, dict):
                units.extend(
                    case.get("stringUnit") for case in variation.values() if isinstance(case, dict)
                )
        for unit in units:
            text = unit.get("value") if isinstance(unit, dict) else None
            if isinstance(text, str) and (STRAIGHT_APOSTROPHE.search(text) or '"' in text):
                failures.append(
                    f"{key} en uses a straight quote mark in {text!r}; use ’ or “…”"
                )
                break
    return failures


def copied_source_translation_failures(
    catalog: dict[str, object],
    languages: tuple[str, ...],
    allowlist: set[str] | frozenset[str] = frozenset(),
) -> list[str]:
    """Reject prose copied verbatim into every non-source localization.

    A single translation may legitimately match English (proper names and
    shared technical vocabulary are common). Requiring *every* shipped locale
    to match the English prose, however, is a reliable signal that a batch
    catalog migration stamped source text into the translation slots. Pure
    placeholder/punctuation templates are excluded because there is no prose
    to translate; intentional product names must be explicitly allowlisted.
    """
    strings = catalog.get("strings")
    if not isinstance(strings, dict):
        return []

    source_language = catalog_source_language(catalog)
    target_languages = tuple(language for language in languages if language != source_language)
    if not target_languages:
        return []

    failures: list[str] = []

    def contains_prose(texts: list[str]) -> bool:
        text = " ".join(texts)
        text = re.sub(r"%(?:(?:\d+)\$)?#@[A-Za-z0-9_]+@", "", text)
        text = text.replace("%arg", "")
        text = re.sub(
            r"%(?:(?:\d+)\$)?(?:[-+#0 ]*\d*(?:\.\d+)?)?"
            r"(?:hh|h|ll|l|L|z|t|j)?[@diuoxXfFeEgGaAcCsSp]",
            "",
            text,
        )
        return re.search(r"[A-Za-z]", text) is not None

    for key, entry_value in strings.items():
        if key in allowlist or not isinstance(entry_value, dict):
            continue
        localizations = entry_value.get("localizations")
        if not isinstance(localizations, dict):
            continue
        source = localizations.get(source_language)
        source_plural = (
            source.get("variations", {}).get("plural")
            if isinstance(source, dict)
            else None
        )
        if isinstance(source_plural, dict) and source_plural:
            source_forms = {
                category: variant.get("stringUnit", {}).get("value")
                for category, variant in source_plural.items()
                if isinstance(variant, dict)
            }
            if not all(isinstance(text, str) for text in source_forms.values()):
                continue
            source_other = source_forms.get("other")
            if not isinstance(source_other, str) or not contains_prose(list(source_forms.values())):
                continue

            copied = True
            for language in target_languages:
                target = localizations.get(language)
                target_plural = (
                    target.get("variations", {}).get("plural")
                    if isinstance(target, dict)
                    else None
                )
                if not isinstance(target_plural, dict) or not target_plural:
                    # A language without plural forms may carry one plain
                    # string; copying any English form into it is still a copy.
                    target_unit = target.get("stringUnit") if isinstance(target, dict) else None
                    target_text = target_unit.get("value") if isinstance(target_unit, dict) else None
                    if target_text not in source_forms.values():
                        copied = False
                        break
                    continue
                for category, variant in target_plural.items():
                    unit = variant.get("stringUnit") if isinstance(variant, dict) else None
                    target_text = unit.get("value") if isinstance(unit, dict) else None
                    expected = source_forms.get(category, source_other)
                    if not isinstance(target_text, str) or target_text != expected:
                        copied = False
                        break
                if not copied:
                    break
            if copied:
                failures.append(
                    f"{key} copies source-language prose into every non-source localization"
                )
            continue

        source_substitutions = (
            source.get("substitutions") if isinstance(source, dict) else None
        )
        if isinstance(source_substitutions, dict) and source_substitutions:
            source_unit = source.get("stringUnit")
            source_outer = (
                source_unit.get("value") if isinstance(source_unit, dict) else None
            )
            source_substitution_forms: dict[str, dict[str, str]] = {}
            for name, substitution in source_substitutions.items():
                plural = (
                    substitution.get("variations", {}).get("plural")
                    if isinstance(substitution, dict)
                    else None
                )
                if not isinstance(plural, dict) or not plural:
                    source_substitution_forms = {}
                    break
                forms: dict[str, str] = {}
                for category, variant in plural.items():
                    unit = variant.get("stringUnit") if isinstance(variant, dict) else None
                    text = unit.get("value") if isinstance(unit, dict) else None
                    if not isinstance(text, str):
                        forms = {}
                        break
                    forms[category] = text
                if not forms or "other" not in forms:
                    source_substitution_forms = {}
                    break
                source_substitution_forms[name] = forms

            source_leaf_texts = [
                text
                for forms in source_substitution_forms.values()
                for text in forms.values()
            ]
            if (
                isinstance(source_outer, str)
                and source_substitution_forms
                and contains_prose([source_outer, *source_leaf_texts])
            ):
                copied = True
                for language in target_languages:
                    target = localizations.get(language)
                    target_unit = target.get("stringUnit") if isinstance(target, dict) else None
                    target_outer = (
                        target_unit.get("value") if isinstance(target_unit, dict) else None
                    )
                    target_substitutions = (
                        target.get("substitutions") if isinstance(target, dict) else None
                    )
                    if target_outer != source_outer or not isinstance(
                        target_substitutions, dict
                    ):
                        copied = False
                        break
                    for name, source_forms in source_substitution_forms.items():
                        target_substitution = target_substitutions.get(name)
                        target_plural = (
                            target_substitution.get("variations", {}).get("plural")
                            if isinstance(target_substitution, dict)
                            else None
                        )
                        if not isinstance(target_plural, dict) or not target_plural:
                            copied = False
                            break
                        for category, variant in target_plural.items():
                            unit = (
                                variant.get("stringUnit")
                                if isinstance(variant, dict)
                                else None
                            )
                            target_text = unit.get("value") if isinstance(unit, dict) else None
                            expected = source_forms.get(category, source_forms["other"])
                            if not isinstance(target_text, str) or target_text != expected:
                                copied = False
                                break
                        if not copied:
                            break
                    if not copied:
                        break
                if copied:
                    failures.append(
                        f"{key} copies source-language prose into every non-source localization"
                    )
                continue

        source_unit = source.get("stringUnit") if isinstance(source, dict) else None
        source_text = source_unit.get("value") if isinstance(source_unit, dict) else None
        if not isinstance(source_text, str) or not contains_prose([source_text]):
            continue

        target_values: list[str] = []
        for language in target_languages:
            localization = localizations.get(language)
            string_unit = (
                localization.get("stringUnit") if isinstance(localization, dict) else None
            )
            value = string_unit.get("value") if isinstance(string_unit, dict) else None
            if not isinstance(value, str):
                target_values = []
                break
            target_values.append(value)
        if target_values and all(value == source_text for value in target_values):
            failures.append(
                f"{key} copies source-language prose into every non-source localization"
            )
    return failures


def app_shortcut_phrase_failures(
    catalog: dict[str, object],
    languages: tuple[str, ...],
) -> list[str]:
    """Check the App Shortcuts phrase catalog, which Swift never references by key.

    App Intents requires every phrase to name the app exactly once, through the
    literal `${applicationName}` token, in the source phrase (the catalog key)
    and in each translation. Every shipped language must translate every
    phrase: an English phrase left in a translation slot is a voice trigger no
    speaker of that language says.
    """
    strings = catalog.get("strings")
    if not isinstance(strings, dict):
        return ["AppShortcuts.xcstrings has no strings table"]
    source_language = catalog_source_language(catalog)
    failures: list[str] = []
    for phrase, entry in strings.items():
        if phrase.count(APP_NAME_TOKEN) != 1:
            failures.append(f"App Shortcut phrase {phrase!r} must contain {APP_NAME_TOKEN} exactly once")
        localizations = entry.get("localizations") if isinstance(entry, dict) else None
        if not isinstance(localizations, dict):
            localizations = {}
        for language in languages:
            if language == source_language:
                continue
            localization = localizations.get(language)
            unit = localization.get("stringUnit") if isinstance(localization, dict) else None
            value = unit.get("value") if isinstance(unit, dict) else None
            if not isinstance(value, str) or not value.strip():
                failures.append(f"App Shortcut phrase {phrase!r} has no {language} translation")
            elif value == phrase:
                failures.append(f"App Shortcut phrase {phrase!r} copies English into {language}")
            elif value.count(APP_NAME_TOKEN) != 1:
                failures.append(
                    f"App Shortcut phrase {phrase!r} ({language}) must contain {APP_NAME_TOKEN} exactly once"
                )
    return failures
