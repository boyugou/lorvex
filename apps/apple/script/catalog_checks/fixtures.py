"""Small string catalogs for verifier tests."""
from __future__ import annotations


def catalog_with_strings(
    strings: dict[str, object],
    source_language: str = "en",
) -> dict[str, object]:
    return {
        "sourceLanguage": source_language,
        "version": "1.0",
        "strings": strings,
    }


def entry(
    value: str = "Today",
    state: str = "translated",
    extra_localizations: dict[str, str] | None = None,
) -> dict[str, object]:
    localizations: dict[str, object] = {
        "en": {
            "stringUnit": {
                "state": state,
                "value": value,
            }
        }
    }
    for language, localized_value in (extra_localizations or {}).items():
        localizations[language] = {
            "stringUnit": {
                "state": "translated",
                "value": localized_value,
            }
        }
    return {
        "extractionState": "manual",
        "localizations": localizations,
    }


def string_unit(text: str) -> dict[str, object]:
    """A translated text: a plain localization, or one plural form."""
    return {"stringUnit": {"state": "translated", "value": text}}


def plural_substitution(argument: int, forms: dict[str, str]) -> dict[str, object]:
    """A substitution that varies the integer argument `argument` by plural."""
    return {
        "argNum": argument,
        "formatSpecifier": "lld",
        "variations": {"plural": {category: string_unit(text) for category, text in forms.items()}},
    }


def substitution_localization(
    value: str, substitutions: dict[str, dict[str, object]]
) -> dict[str, object]:
    return {**string_unit(value), "substitutions": substitutions}


def bad_entry(value: str = "Today", state: str = "translated") -> dict[str, object]:
    return {
        "extractionState": "manual",
        "localizations": {
            "en": {
                "stringUnit": {
                    "state": state,
                    "value": value,
                }
            }
        },
    }


def _plural_localization(forms: dict[str, str]) -> dict[str, object]:
    return {
        "variations": {
            "plural": {
                category: {"stringUnit": {"state": "translated", "value": value}}
                for category, value in forms.items()
            }
        }
    }

def _plural_entry(forms_by_language: dict[str, dict[str, str]]) -> dict[str, object]:
    return {
        "extractionState": "manual",
        "localizations": {
            language: _plural_localization(forms)
            for language, forms in forms_by_language.items()
        },
    }
