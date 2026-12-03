#!/usr/bin/env python3
from __future__ import annotations

import tempfile
import unittest
from pathlib import Path
from verify_localization_catalog import (
    generated_app_info_plist_values,
    generated_info_plist_strings_failures,
    info_plist_strings_failures,
    localized_info_plist_keys,
    orphan_info_plist_target_failures,
    parse_info_plist_strings,
    plist_localization_failures,
    shipping_bundle_plists,
    sync_plist_localizations,
)


class VerifyLocalizationPlistsTests(unittest.TestCase):
    def test_info_plist_strings_failures_exempts_background_only_agent(self) -> None:
        import plistlib
        with tempfile.TemporaryDirectory() as tmp:
            plist_path = Path(tmp) / "LorvexMCPHost-Info.plist"
            plist_path.write_bytes(plistlib.dumps({
                "CFBundleName": "LorvexMCPHost",
                "CFBundleDisplayName": "Lorvex MCP Host",
                "LSUIElement": True,
                "LSBackgroundOnly": True,
            }))
            # A headless helper needs no per-language InfoPlist.strings mapping.
            self.assertEqual(
                info_plist_strings_failures(plist_path, ("en", "de"), config_root=Path(tmp)),
                [],
            )

    def test_info_plist_strings_failures_still_requires_mapping_for_ui_bundle(self) -> None:
        import plistlib
        with tempfile.TemporaryDirectory() as tmp:
            plist_path = Path(tmp) / "SomeUiApp-Info.plist"
            plist_path.write_bytes(plistlib.dumps({
                "CFBundleName": "SomeUiApp",
                "CFBundleDisplayName": "Some UI App",
            }))
            failures = info_plist_strings_failures(plist_path, ("en",), config_root=Path(tmp))
            self.assertTrue(any("no InfoPlist resource target mapping" in f for f in failures))

    def test_plist_localization_failures_require_discovered_languages(self) -> None:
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
  </array>
</dict>
</plist>
""",
                encoding="utf-8",
            )

            self.assertEqual(plist_localization_failures(plist, ("ar", "en")), [])
            self.assertEqual(
                plist_localization_failures(plist, ("ar", "en", "fr")),
                [f"{plist} CFBundleLocalizations mismatch: ('ar', 'en'); expected ('ar', 'en', 'fr')"],
            )

    def test_plist_localization_failures_require_source_language_development_region(self) -> None:
        with tempfile.TemporaryDirectory() as directory:
            plist = Path(directory) / "Info.plist"
            plist.write_text(
                """<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN"
  "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleDevelopmentRegion</key>
  <string>fr</string>
  <key>CFBundleLocalizations</key>
  <array>
    <string>en</string>
    <string>fr</string>
  </array>
</dict>
</plist>
""",
                encoding="utf-8",
            )

            self.assertEqual(
                plist_localization_failures(plist, ("en", "fr")),
                [f"{plist} CFBundleDevelopmentRegion mismatch: 'fr'; expected 'en'"],
            )

    def test_plist_localization_failures_accept_declared_non_english_source_language(self) -> None:
        with tempfile.TemporaryDirectory() as directory:
            plist = Path(directory) / "Info.plist"
            plist.write_text(
                """<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN"
  "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleDevelopmentRegion</key>
  <string>fr</string>
  <key>CFBundleLocalizations</key>
  <array>
    <string>en</string>
    <string>fr</string>
  </array>
</dict>
</plist>
""",
                encoding="utf-8",
            )

            self.assertEqual(plist_localization_failures(plist, ("en", "fr"), "fr"), [])

    def test_sync_plist_localizations_writes_discovered_languages(self) -> None:
        with tempfile.TemporaryDirectory() as directory:
            plist = Path(directory) / "Info.plist"
            plist.write_text(
                """<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN"
  "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleDevelopmentRegion</key>
  <string>de</string>
  <key>CFBundleLocalizations</key>
  <array>
    <string>de</string>
    <string>en</string>
  </array>
</dict>
</plist>
""",
                encoding="utf-8",
            )

            self.assertTrue(sync_plist_localizations(plist, ("ar", "de", "en", "fr", "ja")))
            self.assertEqual(
                plist_localization_failures(plist, ("ar", "de", "en", "fr", "ja")),
                [],
            )
            self.assertFalse(sync_plist_localizations(plist, ("ar", "de", "en", "fr", "ja")))

    def test_sync_plist_localizations_writes_declared_source_language(self) -> None:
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
    <string>en</string>
  </array>
</dict>
</plist>
""",
                encoding="utf-8",
            )

            self.assertTrue(sync_plist_localizations(plist, ("en", "fr"), "fr"))
            self.assertEqual(plist_localization_failures(plist, ("en", "fr"), "fr"), [])

    def test_sync_plist_localizations_preserves_xcode_development_language(self) -> None:
        with tempfile.TemporaryDirectory() as directory:
            plist = Path(directory) / "Info.plist"
            plist.write_text(
                """<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN"
  "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleDevelopmentRegion</key>
  <string>$(DEVELOPMENT_LANGUAGE)</string>
  <key>CFBundleLocalizations</key>
  <array>
    <string>en</string>
  </array>
</dict>
</plist>
""",
                encoding="utf-8",
            )

            self.assertTrue(sync_plist_localizations(plist, ("en", "fr")))
            text = plist.read_text(encoding="utf-8")
            self.assertIn("<string>$(DEVELOPMENT_LANGUAGE)</string>", text)
            self.assertEqual(plist_localization_failures(plist, ("en", "fr")), [])

    def test_sync_plist_localizations_keeps_comments_and_layout(self) -> None:
        original = """<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<!--
  Why this bundle declares what it declares.
-->
<plist version="1.0">
<dict>
\t<key>CFBundleIdentifier</key>
\t<string>com.example.app</string>
\t<key>CFBundleDevelopmentRegion</key>
\t<string>en</string>
\t<key>CFBundleLocalizations</key>
\t<array>
\t\t<string>en</string>
\t\t<string>zh-Hans</string>
\t</array>
\t<!-- A note on the next key. -->
\t<key>CFBundleName</key>
\t<string>App</string>
</dict>
</plist>
"""
        with tempfile.TemporaryDirectory() as directory:
            plist = Path(directory) / "Info.plist"
            plist.write_text(original, encoding="utf-8")

            self.assertTrue(sync_plist_localizations(plist, ("en", "es", "zh-Hans")))
            self.assertEqual(
                plist.read_text(encoding="utf-8"),
                original.replace(
                    "\t\t<string>en</string>\n",
                    "\t\t<string>en</string>\n\t\t<string>es</string>\n",
                ),
            )

    def test_sync_plist_localizations_adds_a_missing_array_after_the_development_region(
        self,
    ) -> None:
        original = """<?xml version="1.0" encoding="UTF-8"?>
<plist version="1.0">
<dict>
\t<key>CFBundleDevelopmentRegion</key>
\t<string>en</string>
\t<key>CFBundleName</key>
\t<string>App</string>
</dict>
</plist>
"""
        with tempfile.TemporaryDirectory() as directory:
            plist = Path(directory) / "Info.plist"
            plist.write_text(original, encoding="utf-8")

            self.assertTrue(sync_plist_localizations(plist, ("en", "es")))
            self.assertEqual(
                plist.read_text(encoding="utf-8"),
                original.replace(
                    "\t<string>en</string>\n",
                    "\t<string>en</string>\n\t<key>CFBundleLocalizations</key>\n"
                    "\t<array>\n\t\t<string>en</string>\n\t\t<string>es</string>\n\t</array>\n",
                ),
            )

    def test_sync_plist_localizations_writes_nothing_when_the_edit_misses(self) -> None:
        # A nested dict names the key first, so a text edit would land there;
        # parsing the edit back catches it before anything is written.
        original = """<?xml version="1.0" encoding="UTF-8"?>
<plist version="1.0">
<dict>
\t<key>Nested</key>
\t<dict>
\t\t<key>CFBundleLocalizations</key>
\t\t<array>
\t\t\t<string>en</string>
\t\t</array>
\t</dict>
\t<key>CFBundleDevelopmentRegion</key>
\t<string>en</string>
\t<key>CFBundleLocalizations</key>
\t<array>
\t\t<string>en</string>
\t</array>
</dict>
</plist>
"""
        with tempfile.TemporaryDirectory() as directory:
            plist = Path(directory) / "Info.plist"
            plist.write_text(original, encoding="utf-8")

            with self.assertRaises(ValueError):
                sync_plist_localizations(plist, ("en", "es"))
            self.assertEqual(plist.read_text(encoding="utf-8"), original)

    def test_shipping_bundle_plists_are_discovered_from_config_directory(self) -> None:
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            (root / "B-Info.plist").touch()
            (root / "A-Info.plist").touch()
            (root / "Ignored.plist").touch()

            self.assertEqual(
                shipping_bundle_plists(root),
                [root / "A-Info.plist", root / "B-Info.plist"],
            )

    def test_localized_info_plist_keys_include_permission_and_shortcut_titles(self) -> None:
        self.assertEqual(
            localized_info_plist_keys(
                {
                    "CFBundleDisplayName": "Lorvex",
                    "CFBundleName": "LorvexMobileApp",
                    "NSCalendarsFullAccessUsageDescription": "Read event details.",
                    "UIApplicationShortcutItems": [
                        {"UIApplicationShortcutItemTitle": "Quick Capture"},
                        {"UIApplicationShortcutItemSubtitle": "Ignored only if absent"},
                    ],
                }
            ),
            {
                "CFBundleDisplayName",
                "CFBundleName",
                "NSCalendarsFullAccessUsageDescription",
                "Quick Capture",
                "Ignored only if absent",
            },
        )

    def test_parse_info_plist_strings_reads_quoted_entries(self) -> None:
        with tempfile.TemporaryDirectory() as directory:
            strings = Path(directory) / "InfoPlist.strings"
            strings.write_text(
                '"CFBundleDisplayName" = "Lorvex";\n'
                '"NSCalendarsFullAccessUsageDescription" = "Lire la disponibilité du calendrier";\n',
                encoding="utf-8",
            )

            entries, failures = parse_info_plist_strings(strings)

        self.assertEqual(failures, [])
        self.assertEqual(entries["CFBundleDisplayName"], "Lorvex")
        self.assertEqual(
            entries["NSCalendarsFullAccessUsageDescription"],
            "Lire la disponibilité du calendrier",
        )

    def test_info_plist_strings_failures_require_every_discovered_language(self) -> None:
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            plist = root / "LorvexMobileApp-Info.plist"
            plist.write_text(
                """<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN"
  "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleDisplayName</key>
  <string>Lorvex</string>
  <key>NSCalendarsFullAccessUsageDescription</key>
  <string>Read event details.</string>
</dict>
</plist>
""",
                encoding="utf-8",
            )
            en = root / "InfoPlist" / "LorvexMobileApp" / "en.lproj"
            fr = root / "InfoPlist" / "LorvexMobileApp" / "fr.lproj"
            en.mkdir(parents=True)
            fr.mkdir(parents=True)
            en.joinpath("InfoPlist.strings").write_text(
                '"CFBundleDisplayName" = "Lorvex";\n'
                '"NSCalendarsFullAccessUsageDescription" = "Read event details.";\n',
                encoding="utf-8",
            )
            fr.joinpath("InfoPlist.strings").write_text(
                '"CFBundleDisplayName" = "Lorvex";\n',
                encoding="utf-8",
            )

            self.assertEqual(
                info_plist_strings_failures(plist, ("en", "fr"), root),
                [
                    f"{fr / 'InfoPlist.strings'} missing non-empty localization for "
                    "NSCalendarsFullAccessUsageDescription"
                ],
            )

    def test_generated_app_info_plist_values_resolve_metadata_variables(self) -> None:
        with tempfile.TemporaryDirectory() as directory:
            script = Path(directory) / "build_and_run.sh"
            script.write_text(
                'echo staging\n'
                'cat >"$INFO_PLIST" <<PLIST\n'
                "<dict>\n"
                "  <key>CFBundleName</key>\n"
                "  <string>$APP_DISPLAY_NAME</string>\n"
                "  <key>CFBundleVersion</key>\n"
                "  <string>$BUILD_VERSION</string>\n"
                "  <key>NSCalendarsFullAccessUsageDescription</key>\n"
                "  <string>${READ_TEXT}</string>\n"
                "</dict>\n"
                "PLIST\n",
                encoding="utf-8",
            )
            values, failures = generated_app_info_plist_values(
                script, {"APP_DISPLAY_NAME": "Lorvex", "BUILD_VERSION": "7", "READ_TEXT": "Read events."})

        self.assertEqual(failures, [])
        self.assertEqual(
            values,
            {"CFBundleName": "Lorvex", "NSCalendarsFullAccessUsageDescription": "Read events."},
        )

    def test_generated_app_info_plist_values_reject_unknown_metadata_and_missing_heredoc(self) -> None:
        with tempfile.TemporaryDirectory() as directory:
            script = Path(directory) / "build_and_run.sh"
            script.write_text(
                'cat >"$INFO_PLIST" <<PLIST\n'
                "  <key>CFBundleName</key>\n  <string>$MISSING_NAME</string>\n"
                "PLIST\n",
                encoding="utf-8",
            )
            values, failures = generated_app_info_plist_values(script, {})
            self.assertEqual(values, {})
            self.assertTrue(any("unknown metadata ['MISSING_NAME']" in f for f in failures))

            script.write_text("echo no plist here\n", encoding="utf-8")
            values, failures = generated_app_info_plist_values(script, {})
            self.assertEqual(values, {})
            self.assertTrue(any("has no Info.plist heredoc" in f for f in failures))

    def test_generated_info_plist_strings_failures_check_every_language_and_the_english_text(self) -> None:
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            script = root / "build_and_run.sh"
            script.write_text(
                'cat >"$INFO_PLIST" <<PLIST\n'
                "  <key>NSCalendarsFullAccessUsageDescription</key>\n"
                "  <string>$READ_TEXT</string>\n"
                "PLIST\n",
                encoding="utf-8",
            )
            en = root / "InfoPlist" / "LorvexApple" / "en.lproj"
            fr = root / "InfoPlist" / "LorvexApple" / "fr.lproj"
            en.mkdir(parents=True)
            fr.mkdir(parents=True)
            en.joinpath("InfoPlist.strings").write_text(
                '"NSCalendarsFullAccessUsageDescription" = "Reads events.";\n', encoding="utf-8")
            fr.joinpath("InfoPlist.strings").write_text('"CFBundleName" = "Lorvex";\n', encoding="utf-8")

            failures = generated_info_plist_strings_failures(
                ("en", "fr"), "en", script_path=script, config_root=root,
                metadata={"READ_TEXT": "Read events."})

        self.assertEqual(
            failures,
            [
                f"{en / 'InfoPlist.strings'} NSCalendarsFullAccessUsageDescription differs from "
                "the Info.plist text: 'Reads events.'; expected 'Read events.'",
                f"{fr / 'InfoPlist.strings'} missing non-empty localization for "
                "NSCalendarsFullAccessUsageDescription",
            ],
        )

    def test_info_plist_strings_failures_resolve_product_name_and_reject_unshipped_language(self) -> None:
        import plistlib
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            plist = root / "LorvexWatchApp-Info.plist"
            plist.write_bytes(plistlib.dumps({
                "CFBundleName": "$(PRODUCT_NAME)",
                "CFBundleDisplayName": "$(LORVEX_DISPLAY_NAME)",
            }))
            target = root / "InfoPlist" / "LorvexWatchApp"
            for language, name in [("en", "LorvexWatchApp"), ("de", "LorvexWatchApp"), ("fr", "x")]:
                (target / f"{language}.lproj").mkdir(parents=True)
                (target / f"{language}.lproj" / "InfoPlist.strings").write_text(
                    f'"CFBundleName" = "{name}";\n"CFBundleDisplayName" = "Lorvex";\n',
                    encoding="utf-8",
                )

            # The display name is a build setting only the build resolves, so
            # its English text is not compared; fr is not a shipped language.
            self.assertEqual(
                info_plist_strings_failures(plist, ("de", "en"), root),
                [f"{target / 'fr.lproj'} is not a shipped language"],
            )

            (target / "en.lproj" / "InfoPlist.strings").write_text(
                '"CFBundleName" = "Watch";\n"CFBundleDisplayName" = "Lorvex";\n', encoding="utf-8")
            self.assertIn(
                f"{target / 'en.lproj' / 'InfoPlist.strings'} CFBundleName differs from the "
                "Info.plist text: 'Watch'; expected 'LorvexWatchApp'",
                info_plist_strings_failures(plist, ("de", "en", "fr"), root),
            )

    def test_orphan_info_plist_target_failures_flag_a_directory_no_bundle_stages(self) -> None:
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            (root / "InfoPlist" / "LorvexApple").mkdir(parents=True)
            (root / "InfoPlist" / "LorvexMobileApp").mkdir(parents=True)
            (root / "InfoPlist" / "RetiredTarget").mkdir(parents=True)

            self.assertEqual(
                orphan_info_plist_target_failures(root),
                [f"{root / 'InfoPlist' / 'RetiredTarget'} belongs to no shipping bundle"],
            )


if __name__ == "__main__":
    unittest.main()
