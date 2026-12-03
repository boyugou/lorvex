#!/usr/bin/env python3
from __future__ import annotations

import tempfile
import unittest
from pathlib import Path
from verify_localization_catalog import (
    CATALOG_PATH,
    INTERPOLATION_MARK,
    MODULE_CATALOGS,
    NON_LITERAL_MARK,
    _parse_concat_string,
    default_value_equality_failures,
    load_catalog,
)
from catalog_checks.fixtures import (
    _plural_entry,
    catalog_with_strings,
    entry,
    plural_substitution,
    substitution_localization,
)


class VerifyLocalizationDefaultsTests(unittest.TestCase):
    def test_parse_concat_string_decodes_multiline_concat_and_interpolation(self) -> None:
        multiline = 'x(key: "k", defaultValue: """\n      Hello \\\n      world.\n      """)'
        value, interp, _ = _parse_concat_string(
            multiline, multiline.index("defaultValue:") + len("defaultValue:")
        )
        self.assertEqual(value, "Hello world.")
        self.assertFalse(interp)

        concat = 'x(key: "k", defaultValue: "A " + "B.")'
        value, interp, _ = _parse_concat_string(
            concat, concat.index("defaultValue:") + len("defaultValue:")
        )
        self.assertEqual(value, "A B.")
        self.assertFalse(interp)

        interpolated = 'x(key: "k", defaultValue: "N=\\(n)")'
        _, interp, _ = _parse_concat_string(
            interpolated, interpolated.index("defaultValue:") + len("defaultValue:")
        )
        self.assertTrue(interp)

    def test_decoded_literals_mark_interpolations_and_computed_operands(self) -> None:
        def default_of(call: str) -> tuple[str, bool]:
            value, interp, _ = _parse_concat_string(
                call, call.index("defaultValue:") + len("defaultValue:")
            )
            return value, interp

        self.assertEqual(
            default_of('x(key: "k", defaultValue: "\\(done) of \\(total(in: list)) done")'),
            (f"{INTERPOLATION_MARK} of {INTERPOLATION_MARK} done", True),
        )
        self.assertEqual(
            default_of('x(key: "k", defaultValue: """\n      \\(count) left\n      """)'),
            (f"{INTERPOLATION_MARK} left", True),
        )
        self.assertEqual(
            default_of('x(key: "k", defaultValue: "Total: " + label)'),
            (f"Total: {NON_LITERAL_MARK}", True),
        )

    def test_default_value_equality_gate_flags_drift(self) -> None:
        app = catalog_with_strings({"settings.tab.general": entry("General")})

        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            (root / "View.swift").write_text(
                'String(localized: "settings.tab.general", defaultValue: "Drifted", '
                'table: "Localizable", bundle: LorvexL10n.bundle)',
                encoding="utf-8",
            )
            failures = default_value_equality_failures(app, [], source_roots=[root])

        self.assertEqual(len(failures), 1)
        self.assertIn("settings.tab.general", failures[0])
        self.assertIn("'Drifted'", failures[0])

    def test_default_value_equality_gate_routes_native_defaults_by_bundle(self) -> None:
        app = catalog_with_strings({})
        mobile = catalog_with_strings(
            {"mobile.title": entry("Mobile title")}
        )
        widget_support = catalog_with_strings(
            {"widget.support.title": entry("Support title")}
        )
        widget_views = catalog_with_strings(
            {"widget.config.title": entry("Widget title")}
        )

        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            (root / "Widget.swift").write_text(
                'String(localized: "widget.support.title", '
                'defaultValue: "Drifted support title", table: "Localizable", '
                'bundle: WidgetSupportL10n.bundle)\n'
                'LocalizedStringResource("widget.config.title", '
                'defaultValue: "Drifted widget title", table: "Localizable", '
                'bundle: WidgetL10n.bundle)\n'
                # This deleted resolver token must not be assigned to WidgetL10n.
                'LocalizedStringResource("widget.config.legacy", '
                'defaultValue: "Ignored legacy alias", table: "Localizable", '
                'bundle: WidgetConfigL10n.viewsBundle)\n'
                # Text has no code default; its key existence is checked elsewhere.
                'Text("widget.config.subtitle", bundle: WidgetL10n.bundle)',
                encoding="utf-8",
            )
            (root / "Mobile.swift").write_text(
                'String(localized: "mobile.title", '
                'defaultValue: "Drifted mobile title", table: "Localizable", '
                'bundle: MobileL10n.bundle)',
                encoding="utf-8",
            )
            failures = default_value_equality_failures(
                app,
                [
                    ("MobileL10n", mobile, [root]),
                    ("WidgetSupportL10n", widget_support, [root]),
                    ("WidgetL10n", widget_views, [root]),
                ],
                source_roots=[root],
            )

        self.assertEqual(len(failures), 3)
        self.assertTrue(any("mobile.title" in failure for failure in failures))
        self.assertTrue(
            any("widget.support.title" in failure for failure in failures)
        )
        self.assertTrue(
            any("widget.config.title" in failure for failure in failures)
        )
        self.assertFalse(any("widget.config.legacy" in failure for failure in failures))
        self.assertFalse(any("widget.config.subtitle" in failure for failure in failures))

    def test_default_value_equality_gate_compares_interpolated_defaults(self) -> None:
        app = catalog_with_strings(
            {
                "tasks.count": _plural_entry({"en": {"one": "%lld task", "other": "%lld tasks"}}),
                "list.count": {
                    "extractionState": "manual",
                    "localizations": {
                        "en": substitution_localization(
                            "%1$@: %#@count@",
                            {"count": plural_substitution(2, {"one": "%arg task", "other": "%arg tasks"})},
                        )
                    },
                },
                "goal.unit": {
                    "extractionState": "manual",
                    "localizations": {
                        "en": substitution_localization(
                            "%#@unit@", {"unit": plural_substitution(1, {"one": "day", "other": "days"})}
                        )
                    },
                },
                "tasks.share": entry("%@ (100%%)"),
                "tasks.label": entry("Total: %@"),
            }
        )
        # Each entry shape is called once with its catalog text and once drifted.
        calls = (
            ("tasks.count", '"\\(count) tasks"'),
            ("tasks.count", '"\\(count) items"'),
            ("list.count", '"\\(list): \\(count) tasks"'),
            ("list.count", '"\\(list): \\(count) items"'),
            ("tasks.share", '"\\(label) (100%)"'),
            ("tasks.share", '"\\(label) (50%)"'),
            # The ring shows the number apart; the catalog's forms leave it out.
            ("goal.unit", '"\\(value) days"'),
            # A computed operand makes the text unknown, so it is not compared.
            ("tasks.label", '"Total " + label'),
        )
        source = "\n".join(
            f'String(localized: "{key}", defaultValue: {default}, table: "Localizable", '
            "bundle: LorvexL10n.bundle)"
            for key, default in calls
        )

        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            (root / "View.swift").write_text(source, encoding="utf-8")
            failures = default_value_equality_failures(app, [], source_roots=[root])

        drifts = [failure.split(" for ", 1)[1] for failure in failures]
        self.assertEqual(
            drifts,
            [
                "'tasks.count' (each placeholder and interpolation shown as \u25c6): "
                "catalog='\u25c6 tasks' default='\u25c6 items'",
                "'list.count' (each placeholder and interpolation shown as \u25c6): "
                "catalog='\u25c6: \u25c6 tasks' default='\u25c6: \u25c6 items'",
                "'tasks.share' (each placeholder and interpolation shown as \u25c6): "
                "catalog='\u25c6 (100%)' default='\u25c6 (50%)'",
            ],
        )

    def test_default_value_equality_gate_passes_on_shipped_catalogs(self) -> None:
        app, app_failures = load_catalog(CATALOG_PATH)
        self.assertEqual(app_failures, [])
        modules: list[tuple[str, dict[str, object], list[Path]]] = []
        for helper, catalog_path, roots in MODULE_CATALOGS:
            catalog, failures = load_catalog(catalog_path)
            self.assertEqual(failures, [])
            modules.append((helper, catalog, roots))
        self.assertEqual(default_value_equality_failures(app, modules), [])


if __name__ == "__main__":
    unittest.main()
