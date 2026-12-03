#!/usr/bin/env python3
from __future__ import annotations

import unittest
from unittest import mock
import verify_localization_catalog
from verify_localization_catalog import (
    catalog_entry_failures,
    non_count_allowlist_failures,
    plural_rules_for,
    undeclared_plural_language_failures,
)
from catalog_checks.fixtures import (
    _plural_entry,
    _plural_localization,
    catalog_with_strings,
    entry,
    plural_substitution,
    string_unit,
    substitution_localization,
)


class VerifyLocalizationEntriesTests(unittest.TestCase):
    def test_catalog_entry_failures_requires_every_discovered_language(self) -> None:
        failures = catalog_entry_failures(
            catalog_with_strings({"today": entry(extra_localizations={"ar": "اليوم"})}),
            languages=("ar", "en", "fr"),
        )

        self.assertIn("today missing non-empty fr stringUnit.value", failures)
        self.assertIn("today fr stringUnit.state mismatch: None", failures)

    def test_catalog_entry_failures_requires_localized_format_placeholders_to_match_source(self) -> None:
        failures = catalog_entry_failures(
            catalog_with_strings(
                {
                    "task.result": entry(
                        "%d matching tasks: %@",
                        extra_localizations={
                            "fr": "%@ tâches correspondantes",
                            "ja": "%2$@：%1$d 件",
                        },
                    )
                }
            ),
            languages=("en", "fr", "ja"),
        )

        self.assertIn(
            "task.result fr format placeholder mismatch: [(1, '@')]; "
            "expected [(1, 'd'), (2, '@')]",
            failures,
        )
        self.assertFalse(any("task.result ja" in failure for failure in failures))

    def test_catalog_entry_failures_checks_every_plural_leaf_argument_type(self) -> None:
        def plural(one: str, other: str) -> dict[str, object]:
            return {
                "variations": {
                    "plural": {
                        "one": {
                            "stringUnit": {"state": "translated", "value": one}
                        },
                        "other": {
                            "stringUnit": {"state": "translated", "value": other}
                        },
                    }
                }
            }

        catalog = catalog_with_strings(
            {
                "records": {
                    "extractionState": "manual",
                    "localizations": {
                        # Omitting the rendered count in a singular leaf is
                        # valid; the source union still declares argument 1/lld.
                        "en": plural("1 record", "%lld records"),
                        # `other` matches and was all the old verifier checked;
                        # `one` illegally reinterprets the count as an object.
                        "fr": plural("%@ enregistrement", "%lld enregistrements"),
                    },
                }
            }
        )

        failures = catalog_entry_failures(catalog, languages=("en", "fr"))

        self.assertIn(
            "records fr plural 'one' argument 1 type mismatch: '@'; expected 'lld'",
            failures,
        )

    def test_catalog_entry_failures_requires_each_languages_cldr_plural_categories(self) -> None:
        catalog = catalog_with_strings(
            {
                "tasks.count": _plural_entry(
                    {
                        "en": {"one": "%lld task", "other": "%lld tasks"},
                        # Russian counts select one, few, and many; `other`
                        # alone would render "5 задачи" for every count.
                        "ru": {"one": "%lld задача", "other": "%lld задачи"},
                    }
                )
            }
        )

        self.assertIn(
            "tasks.count ru plural variations missing CLDR categories ['few', 'many']",
            catalog_entry_failures(catalog, languages=("en", "ru")),
        )

    def test_catalog_entry_failures_rejects_plural_categories_a_language_never_selects(self) -> None:
        catalog = catalog_with_strings(
            {
                "tasks.count": _plural_entry(
                    {
                        "en": {"one": "%lld task", "other": "%lld tasks"},
                        "zh-Hans": {"one": "%lld 项任务", "other": "%lld 项任务"},
                    }
                )
            }
        )

        self.assertIn(
            "tasks.count zh-Hans plural variations carry ['one'], which zh-Hans never selects",
            catalog_entry_failures(catalog, languages=("en", "zh-Hans")),
        )

    def test_catalog_entry_failures_accepts_optional_and_zero_plural_categories(self) -> None:
        catalog = catalog_with_strings(
            {
                "tasks.count": _plural_entry(
                    {
                        "en": {"zero": "No tasks", "one": "%lld task", "other": "%lld tasks"},
                        "es": {
                            "one": "%lld tarea",
                            "many": "%lld de tareas",
                            "other": "%lld tareas",
                        },
                    }
                )
            }
        )

        self.assertEqual(catalog_entry_failures(catalog, languages=("en", "es")), [])

    def test_catalog_entry_failures_checks_substitution_plural_categories(self) -> None:
        value = entry("%lld open", extra_localizations={"es": "placeholder replaced below"})
        value["localizations"]["es"] = {
            "stringUnit": {"state": "translated", "value": "%#@open@"},
            "substitutions": {
                "open": {
                    "argNum": 1,
                    "formatSpecifier": "lld",
                    "variations": {
                        "plural": {
                            "other": {
                                "stringUnit": {"state": "translated", "value": "%arg abiertas"}
                            }
                        }
                    },
                }
            },
        }

        self.assertIn(
            "widget.open substitution 'open' es plural variations missing CLDR categories ['one']",
            catalog_entry_failures(
                catalog_with_strings({"widget.open": value}), languages=("en", "es")
            ),
        )

    def test_a_one_form_shows_the_number_where_one_also_counts_other_numbers(self) -> None:
        catalog = catalog_with_strings(
            {
                "weekly": _plural_entry(
                    {
                        # English `one` is 1 alone, so it may read "Once a week".
                        "en": {"one": "Once a week", "other": "%lld times a week"},
                        # French `one` also covers 0; Russian `one` also covers 21.
                        "fr": {"one": "Une fois par semaine", "other": "%lld fois par semaine"},
                        "ru": {
                            "one": "Раз в неделю",
                            "few": "%lld раза в неделю",
                            "many": "%lld раз в неделю",
                            "other": "%lld раза в неделю",
                        },
                    }
                )
            }
        )

        failures = catalog_entry_failures(catalog, languages=("en", "fr", "ru"))

        self.assertIn(
            "weekly fr plural 'one' leaves out the number, but fr also uses 'one' for 0; "
            "show the count",
            failures,
        )
        self.assertIn(
            "weekly ru plural 'one' leaves out the number, but ru also uses 'one' for "
            "21, 31, 101, …; show the count",
            failures,
        )
        self.assertFalse(any(failure.startswith("weekly en") for failure in failures))

    def test_a_count_stays_with_its_word_in_russian_ukrainian_and_polish(self) -> None:
        catalog = catalog_with_strings(
            {
                "added": _plural_entry(
                    {
                        "en": {"one": "%lld task added", "other": "%lld tasks added"},
                        "ru": {
                            "one": "Добавлена %lld\u00a0задача",
                            "few": "Добавлено %lld\u00a0задачи",
                            "many": "Добавлено %lld задач",
                            "other": "Добавлено %lld\u00a0задачи",
                        },
                    }
                )
            }
        )

        failures = catalog_entry_failures(catalog, languages=("en", "ru"))

        self.assertIn(
            "added ru keeps a plain space after a count in 'Добавлено %lld задач'; "
            "use a no-break space (U+00A0) so the number stays with its word",
            failures,
        )
        self.assertFalse(any(failure.startswith("added en") for failure in failures))

    def test_a_zero_form_takes_0_over_from_one(self) -> None:
        catalog = catalog_with_strings(
            {
                "weekly": _plural_entry(
                    {
                        "en": {"one": "Once a week", "other": "%lld times a week"},
                        "fr": {
                            "zero": "Jamais",
                            "one": "Une fois par semaine",
                            "other": "%lld fois par semaine",
                        },
                    }
                )
            }
        )

        self.assertEqual(catalog_entry_failures(catalog, languages=("en", "fr")), [])

    def test_the_one_form_rule_covers_substitutions(self) -> None:
        value = entry("%lld open", extra_localizations={"ru": "placeholder replaced below"})

        def form(text: str) -> dict[str, object]:
            return {"stringUnit": {"state": "translated", "value": text}}

        value["localizations"]["ru"] = {
            "stringUnit": {"state": "translated", "value": "%#@open@"},
            "substitutions": {
                "open": {
                    "argNum": 1,
                    "formatSpecifier": "lld",
                    "variations": {
                        "plural": {
                            "one": form("открыта"),
                            "few": form("%arg открыты"),
                            "many": form("%arg открыто"),
                            "other": form("%arg открыто"),
                        }
                    },
                }
            },
        }

        self.assertIn(
            "widget.open substitution 'open' ru plural 'one' leaves out the number, but ru "
            "also uses 'one' for 21, 31, 101, …; show the count",
            catalog_entry_failures(
                catalog_with_strings({"widget.open": value}), languages=("en", "ru")
            ),
        )

    def test_every_shipped_language_must_declare_its_plural_rules(self) -> None:
        self.assertEqual(undeclared_plural_language_failures(("en", "pt-BR", "zh-Hant")), [])
        self.assertEqual(
            undeclared_plural_language_failures(("en", "xx")),
            [
                "shipped language 'xx' has no CLDR plural categories in PLURAL_CATEGORIES; "
                "declare them before shipping its translations"
            ],
        )
        required, allowed = plural_rules_for("zh-Hans") or (frozenset(), frozenset())
        self.assertEqual(required, {"other"})
        self.assertEqual(allowed, {"zero", "other"})

    def test_an_arabic_substitution_names_one_and_two_without_the_number(self) -> None:
        value = entry("placeholder replaced below", extra_localizations={"ar": "placeholder"})
        value["localizations"]["en"] = substitution_localization(
            "Kept %#@habits@.",
            {"habits": plural_substitution(1, {"one": "%arg habit", "other": "%arg habits"})},
        )
        arabic_forms = {
            "zero": "%arg عادة",
            "one": "عادة واحدة",
            "two": "عادتين",
            "few": "%arg عادات",
            "many": "%arg عادة",
            "other": "%arg عادة",
        }
        value["localizations"]["ar"] = substitution_localization(
            "حافظت على %#@habits@.",
            {"habits": plural_substitution(1, arabic_forms)},
        )
        catalog = catalog_with_strings({"review.kept": value})

        self.assertEqual(catalog_entry_failures(catalog, languages=("en", "ar")), [])

        # The plural after three to ten still shows its number.
        arabic_forms["few"] = "عادات"
        value["localizations"]["ar"] = substitution_localization(
            "حافظت على %#@habits@.",
            {"habits": plural_substitution(1, arabic_forms)},
        )
        self.assertIn(
            "review.kept ar substitution 'habits' plural 'few' must contain %arg",
            catalog_entry_failures(catalog, languages=("en", "ar")),
        )

    def test_catalog_entry_failures_understands_locale_specific_plural_substitutions(self) -> None:
        # Each language names and words its own substitutions; only the
        # arguments they stand for must agree.
        value = entry(
            "placeholder replaced below",
            extra_localizations={"es": "placeholder replaced below"},
        )
        value["localizations"]["en"] = substitution_localization(
            "%#@done@ · %#@open@",
            {
                "done": plural_substitution(1, {"one": "%arg completed", "other": "%arg completed"}),
                "open": plural_substitution(2, {"one": "%arg open", "other": "%arg open"}),
            },
        )
        value["localizations"]["es"] = {
            "stringUnit": {
                "state": "translated",
                "value": "%#@completed@ · %#@open@",
            },
            "substitutions": {
                "completed": {
                    "argNum": 1,
                    "formatSpecifier": "lld",
                    "variations": {
                        "plural": {
                            "one": {
                                "stringUnit": {
                                    "state": "translated",
                                    "value": "%arg completada",
                                }
                            },
                            "other": {
                                "stringUnit": {
                                    "state": "translated",
                                    "value": "%arg completadas",
                                }
                            },
                        }
                    },
                },
                "open": {
                    "argNum": 2,
                    "formatSpecifier": "lld",
                    "variations": {
                        "plural": {
                            "one": {
                                "stringUnit": {
                                    "state": "translated",
                                    "value": "%arg abierta",
                                }
                            },
                            "other": {
                                "stringUnit": {
                                    "state": "translated",
                                    "value": "%arg abiertas",
                                }
                            },
                        }
                    },
                },
            },
        }

        self.assertEqual(
            catalog_entry_failures(
                catalog_with_strings({"widget.footer": value}),
                languages=("en", "es"),
            ),
            [],
        )

    def test_catalog_entry_failures_rejects_duplicate_substitution_argument_numbers(self) -> None:
        value = entry(
            "%1$lld completed · %2$lld open",
            extra_localizations={"es": "placeholder replaced below"},
        )
        value["localizations"]["es"] = {
            "stringUnit": {
                "state": "translated",
                "value": "%#@completed@ · %#@open@",
            },
            "substitutions": {
                name: {
                    "argNum": 1,
                    "formatSpecifier": "lld",
                    "variations": {
                        "plural": {
                            "other": {
                                "stringUnit": {
                                    "state": "translated",
                                    "value": f"%arg {name}",
                                }
                            }
                        }
                    },
                }
                for name in ("completed", "open")
            },
        }

        failures = catalog_entry_failures(
            catalog_with_strings({"widget.footer": value}),
            languages=("en", "es"),
        )
        self.assertTrue(any("duplicate substitution argNum" in failure for failure in failures))

    def test_catalog_entry_failures_rejects_missing_substitution_argument_position(self) -> None:
        value = entry(
            "%1$lld completed · %2$lld open",
            extra_localizations={"es": "placeholder replaced below"},
        )
        value["localizations"]["es"] = {
            "stringUnit": {
                "state": "translated",
                "value": "%#@completed@ · %#@open@",
            },
            "substitutions": {
                name: {
                    "argNum": argument_number,
                    "formatSpecifier": "lld",
                    "variations": {
                        "plural": {
                            "other": {
                                "stringUnit": {
                                    "state": "translated",
                                    "value": f"%arg {name}",
                                }
                            }
                        }
                    },
                }
                for name, argument_number in (("completed", 1), ("open", 3))
            },
        }

        failures = catalog_entry_failures(
            catalog_with_strings({"widget.footer": value}),
            languages=("en", "es"),
        )
        self.assertTrue(any("format placeholder mismatch" in failure for failure in failures))

    def test_catalog_entry_failures_allows_reusing_one_substitution_marker(self) -> None:
        value = _plural_entry(
            {"en": {"one": "%1$lld task, %1$lld total", "other": "%1$lld tasks, %1$lld total"}}
        )
        value["localizations"]["es"] = {
            "stringUnit": {
                "state": "translated",
                "value": "%#@count@ tareas, %#@count@ en total",
            },
            "substitutions": {
                "count": {
                    "argNum": 1,
                    "formatSpecifier": "lld",
                    "variations": {
                        "plural": {
                            "one": {
                                "stringUnit": {
                                    "state": "translated",
                                    "value": "%arg",
                                }
                            },
                            "other": {
                                "stringUnit": {
                                    "state": "translated",
                                    "value": "%arg",
                                }
                            },
                        }
                    },
                }
            },
        }

        self.assertEqual(
            catalog_entry_failures(
                catalog_with_strings({"widget.count": value}),
                languages=("en", "es"),
            ),
            [],
        )

    def test_a_count_in_the_source_text_varies_by_plural(self) -> None:
        # English writes "1 completed" and "5 completed" alike, but the source's
        # plural forms are the ones every translator fills in for their language.
        plain = catalog_with_strings({"tasks.completed": entry("%lld completed")})
        varied = catalog_with_strings(
            {
                "tasks.completed": _plural_entry(
                    {"en": {"one": "%lld completed", "other": "%lld completed"}}
                )
            }
        )

        self.assertEqual(
            catalog_entry_failures(plain),
            [
                "tasks.completed en argument 1 is a count (%lld) with no plural forms; vary it by "
                "plural, or list it in NON_COUNT_INTEGER_ARGUMENTS with the reason it counts nothing"
            ],
        )
        self.assertEqual(catalog_entry_failures(varied), [])

    def test_a_top_level_plural_varies_by_one_count_only(self) -> None:
        catalog = catalog_with_strings(
            {
                "habits.done": _plural_entry(
                    {"en": {"one": "%1$lld of %2$lld habit", "other": "%1$lld of %2$lld habits"}}
                )
            }
        )

        self.assertEqual(
            catalog_entry_failures(catalog),
            [
                "habits.done en varies by plural at the top level but formats the integer "
                "arguments [1, 2]; vary each count with its own substitution"
            ],
        )

    def test_a_listed_non_count_argument_needs_no_plural_forms(self) -> None:
        catalog = catalog_with_strings({"tasks.pending": entry("Pending: %lld")})

        with mock.patch.dict(
            verify_localization_catalog.NON_COUNT_INTEGER_ARGUMENTS,
            {"tasks.pending": {1: "a value after its label"}},
            clear=True,
        ):
            self.assertEqual(catalog_entry_failures(catalog), [])
            self.assertEqual(non_count_allowlist_failures([catalog]), [])
        with mock.patch.dict(
            verify_localization_catalog.NON_COUNT_INTEGER_ARGUMENTS, {}, clear=True
        ):
            self.assertEqual(
                catalog_entry_failures(catalog),
                [
                    "tasks.pending en argument 1 is a count (%lld) with no plural forms; vary it by "
                    "plural, or list it in NON_COUNT_INTEGER_ARGUMENTS with the reason it counts nothing"
                ],
            )

    def test_a_non_count_listing_that_exempts_nothing_fails(self) -> None:
        catalog = catalog_with_strings(
            {
                "greeting": entry("Hello, %@"),
                "tasks.count": _plural_entry({"en": {"one": "%lld task", "other": "%lld tasks"}}),
                "tasks.pending": entry("Pending: %lld"),
            }
        )
        listing = {
            "greeting": {1: "a name"},
            "missing.key": {1: "a ratio"},
            "tasks.count": {1: "a ratio"},
            "tasks.pending": {1: "a value after its label"},
        }

        with mock.patch.dict(
            verify_localization_catalog.NON_COUNT_INTEGER_ARGUMENTS, listing, clear=True
        ):
            failures = non_count_allowlist_failures([catalog])

        self.assertEqual(
            failures,
            [
                "NON_COUNT_INTEGER_ARGUMENTS exempts 'greeting' argument 1, which is not an "
                "integer argument without plural forms",
                "NON_COUNT_INTEGER_ARGUMENTS names 'missing.key', which no catalog has",
                "NON_COUNT_INTEGER_ARGUMENTS exempts 'tasks.count' argument 1, which is not an "
                "integer argument without plural forms",
            ],
        )

    def test_a_translation_varies_every_count_the_source_varies(self) -> None:
        value = _plural_entry({"en": {"one": "%lld task", "other": "%lld tasks"}})
        # Spanish selects `one` and `other`; Chinese writes every count alike.
        value["localizations"]["es"] = string_unit("%lld tareas")
        value["localizations"]["zh-Hans"] = string_unit("%lld\u00a0项任务")

        self.assertEqual(
            catalog_entry_failures(
                catalog_with_strings({"tasks.count": value}), languages=("en", "es", "zh-Hans")
            ),
            [
                "tasks.count es does not vary argument 1 by plural; en does, and es has the "
                "plural categories ['one', 'other']"
            ],
        )

    def test_a_substitution_source_sets_the_arguments_every_translation_reads(self) -> None:
        value = entry("placeholder replaced below")
        value["localizations"]["en"] = substitution_localization(
            "%1$@: %#@count@",
            {"count": plural_substitution(2, {"one": "%arg task", "other": "%arg tasks"})},
        )
        value["localizations"]["es"] = _plural_localization(
            {"one": "%1$@: %2$@ tarea", "other": "%1$@: %2$lld tareas"}
        )

        self.assertEqual(
            catalog_entry_failures(
                catalog_with_strings({"list.count": value}), languages=("en", "es")
            ),
            ["list.count es plural 'one' argument 2 type mismatch: '@'; expected 'lld'"],
        )

    def test_a_translation_may_vary_a_count_the_source_does_not(self) -> None:
        # Russian agrees the verb with the first number of "1 of 3"; English
        # leaves that number alone.
        value = entry("placeholder replaced below")
        value["localizations"]["en"] = substitution_localization(
            "%1$lld of %#@habits@ kept.",
            {"habits": plural_substitution(2, {"one": "%arg habit", "other": "%arg habits"})},
        )
        value["localizations"]["ru"] = substitution_localization(
            "%#@kept@ %#@habits@.",
            {
                "kept": plural_substitution(
                    1,
                    {
                        "one": "Выполнена %arg из",
                        "few": "Выполнены %arg из",
                        "many": "Выполнено %arg из",
                        "other": "Выполнено %arg из",
                    },
                ),
                "habits": plural_substitution(
                    2,
                    {
                        "one": "%arg привычки",
                        "few": "%arg привычек",
                        "many": "%arg привычек",
                        "other": "%arg привычки",
                    },
                ),
            },
        )

        with mock.patch.dict(
            verify_localization_catalog.NON_COUNT_INTEGER_ARGUMENTS,
            {"review.habits_kept": {1: "the first number of an “N of M …” ratio"}},
            clear=True,
        ):
            failures = catalog_entry_failures(
                catalog_with_strings({"review.habits_kept": value}), languages=("en", "ru")
            )

        self.assertEqual(failures, [])

    def test_a_unit_word_beside_a_separate_number_leaves_the_number_out_everywhere(self) -> None:
        # The goal ring shows "30" large with the unit word under it; the number
        # only selects the word's form.
        def unit_word(forms: dict[str, str]) -> dict[str, object]:
            return substitution_localization("%#@unit@", {"unit": plural_substitution(1, forms)})

        value = entry("placeholder replaced below")
        value["localizations"] = {
            "en": unit_word({"one": "day", "other": "days"}),
            "es": unit_word({"one": "día", "other": "días"}),
            # Russian `one` also covers 21, yet the word may still stand alone.
            "ru": unit_word({"one": "день", "few": "дня", "many": "дней", "other": "дня"}),
            "zh-Hans": unit_word({"other": "天"}),
        }
        catalog = catalog_with_strings({"goal.unit": value})
        languages = ("en", "es", "ru", "zh-Hans")

        self.assertEqual(catalog_entry_failures(catalog, languages=languages), [])

        value["localizations"]["es"] = unit_word({"one": "%arg día", "other": "%arg días"})
        self.assertEqual(
            catalog_entry_failures(catalog, languages=languages),
            [
                "goal.unit es substitution 'unit' plural 'one' shows the number, but the "
                "source's forms for this argument leave it out",
                "goal.unit es substitution 'unit' plural 'other' shows the number, but the "
                "source's forms for this argument leave it out",
            ],
        )

    def test_catalog_entry_failures_preserves_integer_width_in_placeholder_signatures(self) -> None:
        failures = catalog_entry_failures(
            catalog_with_strings(
                {
                    "count": entry(
                        "%d items",
                        extra_localizations={"fr": "%lld éléments"},
                    )
                }
            ),
            languages=("en", "fr"),
        )

        self.assertIn(
            "count fr format placeholder mismatch: [(1, 'lld')]; expected [(1, 'd')]",
            failures,
        )


if __name__ == "__main__":
    unittest.main()
