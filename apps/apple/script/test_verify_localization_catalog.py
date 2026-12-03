#!/usr/bin/env python3
from __future__ import annotations

import tempfile
import unittest
from pathlib import Path
from verify_localization_catalog import (
    MODULE_CATALOGS,
    ROOT,
    catalog_entry_failures,
    catalog_languages,
    catalog_source_language,
    catalog_structure_failures,
    load_catalog,
    plist_localization_failures,
    required_languages,
    required_source_language,
    swift_source_without_comments,
)
from catalog_checks.fixtures import (
    bad_entry,
    catalog_with_strings,
    entry,
)


class VerifyLocalizationCatalogTests(unittest.TestCase):
    def test_module_catalogs_include_system_intents(self) -> None:
        helpers = {helper for helper, _, _ in MODULE_CATALOGS}

        self.assertIn("SystemL10n", helpers)

    def test_widget_support_catalog_scans_watch_consumers(self) -> None:
        roots = next(
            roots
            for helper, _catalog_path, roots in MODULE_CATALOGS
            if helper == "WidgetSupportL10n"
        )

        self.assertIn(ROOT / "Sources" / "LorvexWatch", roots)

    def test_catalog_structure_accepts_expected_metadata(self) -> None:
        self.assertEqual(catalog_structure_failures(catalog_with_strings({})), [])

    def test_load_catalog_rejects_duplicate_json_keys_at_any_depth(self) -> None:
        with tempfile.TemporaryDirectory() as directory:
            path = Path(directory) / "Localizable.xcstrings"
            path.write_text(
                '{"sourceLanguage":"en","version":"1.0","strings":'
                '{"today":{"localizations":{"en":{},"en":{}}}}}',
                encoding="utf-8",
            )

            catalog, failures = load_catalog(path)

            self.assertEqual(catalog, {})
            self.assertEqual(len(failures), 1)
            self.assertIn("duplicate JSON object key 'en'", failures[0])

    def test_swift_comment_mask_preserves_strings_positions_and_nested_comments(self) -> None:
        source = (
            'Text("live.key", bundle: Bundle.module) // Text("comment.key")\n'
            '/* outer\n  /* Text("nested.key") */\n*/\n'
            'let url = "https://lorvex.app/privacy/"\n'
        )

        masked = swift_source_without_comments(source)

        self.assertEqual(len(masked), len(source))
        self.assertEqual(masked.count("\n"), source.count("\n"))
        self.assertIn('Text("live.key", bundle: Bundle.module)', masked)
        self.assertIn('"https://lorvex.app/privacy/"', masked)
        self.assertNotIn("comment.key", masked)
        self.assertNotIn("nested.key", masked)

    def test_catalog_structure_rejects_wrong_source_language_and_version(self) -> None:
        self.assertEqual(
            catalog_structure_failures(
                {"sourceLanguage": "fr", "version": "2.0", "strings": []}
            ),
            [
                "sourceLanguage mismatch: 'fr'",
                "version mismatch: '2.0'",
                "strings mismatch: []",
            ],
        )

    def test_catalog_structure_accepts_declared_non_english_source_language(self) -> None:
        catalog = catalog_with_strings({}, source_language="fr")

        self.assertEqual(catalog_source_language(catalog), "fr")
        self.assertEqual(required_source_language([catalog]), "fr")
        self.assertEqual(catalog_structure_failures(catalog, source_language="fr"), [])

    def test_catalog_structure_requires_all_catalogs_to_share_source_language(self) -> None:
        primary = catalog_with_strings({}, source_language="fr")
        module = catalog_with_strings({}, source_language="en")
        source_language = required_source_language([primary, module])

        self.assertEqual(source_language, "fr")
        self.assertEqual(
            catalog_structure_failures(module, source_language=source_language),
            ["sourceLanguage mismatch: 'en'"],
        )

    def test_catalog_entry_failures_rejects_missing_required_key_and_empty_source_value(self) -> None:
        failures = catalog_entry_failures(
            catalog_with_strings(
                {
                    "sidebar.section.plan": bad_entry(""),
                    "sidebar.item.memory": bad_entry("Memory", state="new"),
                }
            ),
            required_keys={"missing.key"},
        )

        self.assertIn("sidebar.section.plan missing non-empty en stringUnit.value", failures)
        self.assertIn("sidebar.item.memory en stringUnit.state mismatch: 'new'", failures)
        self.assertTrue(any("required localization key(s) missing" in failure for failure in failures))

    def test_required_languages_are_discovered_from_all_catalogs(self) -> None:
        first = catalog_with_strings({"today": entry(extra_localizations={"ar": "اليوم"})})
        second = catalog_with_strings({"today": entry(extra_localizations={"fr": "Aujourd’hui"})})

        self.assertEqual(catalog_languages(first), {"ar", "en"})
        self.assertEqual(required_languages([first, second]), ("ar", "en", "fr"))

    def test_required_languages_include_each_catalog_source_language(self) -> None:
        first = catalog_with_strings({"today": entry(extra_localizations={"ar": "اليوم"})})
        second = catalog_with_strings({}, source_language="fr")

        self.assertEqual(catalog_languages(second), {"fr"})
        self.assertEqual(required_languages([first, second]), ("ar", "en", "fr"))

    def test_discovered_language_set_drives_catalog_and_bundle_requirements(self) -> None:
        app = catalog_with_strings(
            {"today": entry(extra_localizations={"ar": "اليوم", "fr": "Aujourd’hui"})}
        )
        watch = catalog_with_strings(
            {"today": entry(extra_localizations={"ar": "اليوم", "fr": "Aujourd’hui"})}
        )
        languages = required_languages([app, watch])

        self.assertEqual(languages, ("ar", "en", "fr"))
        self.assertEqual(catalog_entry_failures(app, languages=languages), [])
        self.assertEqual(catalog_entry_failures(watch, languages=languages), [])

        with tempfile.TemporaryDirectory() as directory:
            plist = Path(directory) / "Info.plist"
            plist.write_text(
                """<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN"
  "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleDevelopmentRegion</key>
  <string>en</string>
  <key>CFBundleLocalizations</key>
  <array>
    <string>ar</string>
    <string>en</string>
    <string>fr</string>
  </array>
</dict>
</plist>
""",
                encoding="utf-8",
            )

            self.assertEqual(plist_localization_failures(plist, languages), [])

    def test_locale_added_to_one_catalog_must_exist_in_every_catalog(self) -> None:
        app = catalog_with_strings(
            {"today": entry(extra_localizations={"ar": "اليوم", "fr": "Aujourd’hui"})}
        )
        watch = catalog_with_strings({"today": entry(extra_localizations={"ar": "اليوم"})})
        languages = required_languages([app, watch])

        self.assertEqual(languages, ("ar", "en", "fr"))
        self.assertEqual(catalog_entry_failures(app, languages=languages), [])
        self.assertIn(
            "today missing non-empty fr stringUnit.value",
            catalog_entry_failures(watch, languages=languages),
        )


if __name__ == "__main__":
    suite = unittest.defaultTestLoader.discover(str(Path(__file__).parent), "test_verify_localization_catalog*.py")
    raise SystemExit(not unittest.TextTestRunner().run(suite).wasSuccessful())
