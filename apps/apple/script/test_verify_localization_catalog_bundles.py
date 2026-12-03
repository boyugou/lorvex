#!/usr/bin/env python3
from __future__ import annotations

import tempfile
import unittest
from pathlib import Path
from verify_localization_catalog import (
    MODULE_RESOURCE_BUNDLE_TOKENS,
    apple_native_bundle_qualification_failures,
    bare_localization_text_failures,
    hardcoded_system_case_display_failures,
    hardcoded_system_intent_metadata_failures,
    implicit_localized_string_resource_failures,
    localized_string_resource_bundle_keys,
    mobile_native_bundle_qualification_failures,
    module_owned_reference_keys,
    module_reference_failures,
    module_reference_presence_failures,
    module_resource_reference_failures,
    native_localized_string_bundle_keys,
    native_localized_text_bundle_keys,
    referenced_app_keys,
    referenced_module_keys,
    source_reference_failures,
    system_intent_bundle_qualification_failures,
    unreferenced_module_key_failures,
)
from catalog_checks.fixtures import (
    catalog_with_strings,
    entry,
)


class VerifyLocalizationBundlesTests(unittest.TestCase):
    def test_referenced_app_keys_scans_native_bundle_qualified_calls(self) -> None:
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            (root / "View.swift").write_text(
                'String(localized: "sidebar.list_scope.open_count", '
                'defaultValue: "\\(count) open tasks", table: "Localizable", '
                'bundle: LorvexL10n.bundle)\n'
                'Text("sidebar.item.today", bundle: LorvexL10n.bundle)\n'
                'LocalizedStringResource("app.command.refresh", '
                'defaultValue: "Refresh", table: "Localizable", '
                'bundle: LorvexL10n.bundle)',
                encoding="utf-8",
            )

            self.assertEqual(
                referenced_app_keys([root]),
                {
                    "app.command.refresh",
                    "sidebar.list_scope.open_count",
                    "sidebar.item.today",
                },
            )

    def test_localized_string_resource_bundle_keys_maps_tokens_to_keys(self) -> None:
        # The App-Intent form: a raw LocalizedStringResource with a trailing
        # bundle: token, including an interpolated defaultValue whose `\\(…)`
        # must not break argument-boundary scanning.
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            (root / "Intent.swift").write_text(
                "\n".join(
                    [
                        'static let title = LocalizedStringResource(',
                        '  "system.task.complete.title", defaultValue: "Complete",',
                        '  table: "Localizable", bundle: SystemL10n.bundle)',
                        'IntentDialog(LocalizedStringResource(',
                        '  "system.task.capture.dialog", defaultValue: "Captured \\(title).",',
                        '  table: "Localizable", bundle: SystemL10n.bundle))',
                        'LocalizedStringResource("widget.intent.parameter.task",',
                        '  defaultValue: "Task", table: "Localizable", bundle: WidgetSupportL10n.bundle)',
                        # stringLiteral form carries no literal key nor bundle token.
                        'LocalizedStringResource(stringLiteral: title)',
                    ]
                ),
                encoding="utf-8",
            )

            by_token = localized_string_resource_bundle_keys([root])
            self.assertEqual(
                by_token.get("SystemL10n.bundle"),
                {"system.task.complete.title", "system.task.capture.dialog"},
            )
            self.assertEqual(
                by_token.get("WidgetSupportL10n.bundle"), {"widget.intent.parameter.task"}
            )

    def test_native_localized_string_bundle_keys_maps_interpolated_calls(self) -> None:
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            (root / "Widget.swift").write_text(
                "\n".join(
                    [
                        'String(localized: "widget.progress.a11y",',
                        '  defaultValue: "\\(completed) of \\(total) tasks completed",',
                        '  table: "Localizable", bundle: WidgetL10n.bundle)',
                        'String(localized: dynamicKey, defaultValue: "Ignored",',
                        '  table: "Localizable", bundle: WidgetL10n.bundle)',
                    ]
                ),
                encoding="utf-8",
            )

            self.assertEqual(
                native_localized_string_bundle_keys([root]).get("WidgetL10n.bundle"),
                {"widget.progress.a11y"},
            )

    def test_referenced_module_keys_includes_native_bundle_qualified_calls(self) -> None:
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            (root / "Widget.swift").write_text(
                'String(localized: "widget.remaining", '
                'defaultValue: "\\(remaining) remaining", table: "Localizable", '
                'bundle: WidgetL10n.bundle)',
                encoding="utf-8",
            )

            self.assertEqual(
                referenced_module_keys("WidgetL10n", [root]), {"widget.remaining"}
            )

    def test_watch_native_reference_ownership_covers_string_text_and_resource(self) -> None:
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            (root / "WatchView.swift").write_text(
                "\n".join(
                    [
                        'String(localized: "watch.status.live", '
                        'defaultValue: "Live from Lorvex", table: "Localizable", '
                        'bundle: WatchL10n.bundle)',
                        'Text("watch.section.current", bundle: WatchL10n.bundle)',
                        'LocalizedStringResource("watch.complication.name", '
                        'defaultValue: "Lorvex Focus", table: "Localizable", '
                        'bundle: WatchL10n.bundle)',
                        'Text("widget.title.today", bundle: WidgetL10n.bundle)',
                    ]
                ),
                encoding="utf-8",
            )

            self.assertEqual(
                module_owned_reference_keys("WatchL10n", [root]),
                {
                    "watch.complication.name",
                    "watch.section.current",
                    "watch.status.live",
                },
            )

    def test_watch_native_widget_support_key_is_found_and_missing_is_rejected(self) -> None:
        with tempfile.TemporaryDirectory() as directory:
            watch_root = Path(directory)
            (watch_root / "LorvexWatchComplicationView.swift").write_text(
                'String(localized: "widget.task.priority.p1", '
                'defaultValue: "Priority 1", table: "Localizable", '
                'bundle: WidgetSupportL10n.bundle)',
                encoding="utf-8",
            )
            present = catalog_with_strings(
                {"widget.task.priority.p1": entry(value="Priority 1")}
            )

            self.assertEqual(
                referenced_module_keys("WidgetSupportL10n", [watch_root]),
                {"widget.task.priority.p1"},
            )
            self.assertEqual(
                module_reference_failures(
                    "WidgetSupportL10n", present, [watch_root]
                ),
                [],
            )
            self.assertEqual(
                module_reference_failures(
                    "WidgetSupportL10n", catalog_with_strings({}), [watch_root]
                ),
                [
                    "WidgetSupportL10n references key(s) missing from its catalog: "
                    "['widget.task.priority.p1']"
                ],
            )

    def test_native_text_bundle_keys_map_only_literal_bundle_owned_keys(self) -> None:
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            (root / "View.swift").write_text(
                "\n".join(
                    [
                        'Text("widget.title.today", bundle: WidgetL10n.bundle)',
                        'Text("widget.subtitle", tableName: "Localizable",',
                        '  bundle: WidgetL10n.bundle, comment: "Subtitle")',
                        'Text(verbatim: "Not a key")',
                    ]
                ),
                encoding="utf-8",
            )

            self.assertEqual(
                native_localized_text_bundle_keys([root]).get("WidgetL10n.bundle"),
                {"widget.title.today", "widget.subtitle"},
            )
            self.assertEqual(
                referenced_module_keys("WidgetL10n", [root]),
                {"widget.title.today", "widget.subtitle"},
            )

    def test_dead_key_scan_counts_only_resources_owned_by_the_catalog_bundle(self) -> None:
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            (root / "Intent.swift").write_text(
                'LocalizedStringResource("shared.name", defaultValue: "Shared", '
                'table: "Localizable", bundle: SystemL10n.bundle)',
                encoding="utf-8",
            )
            catalog = catalog_with_strings({"shared.name": entry(value="Shared")})

            self.assertEqual(
                unreferenced_module_key_failures("SystemL10n", catalog, [root]), []
            )
            self.assertEqual(
                unreferenced_module_key_failures("WidgetL10n", catalog, [root]),
                [
                    "WidgetL10n catalog has unreferenced key(s) (not used via a "
                    "native lookup or bundle-owned resource): ['shared.name']"
                ],
            )

    def test_widget_l10n_resource_ownership_requires_direct_bundle_token(self) -> None:
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            self.assertEqual(
                MODULE_RESOURCE_BUNDLE_TOKENS["WidgetL10n"],
                {"WidgetL10n.bundle"},
            )
            self.assertEqual(
                module_reference_presence_failures("WidgetL10n", [root]),
                [
                    "WidgetL10n reference scan returned zero keys; update the "
                    "native/resource scanner before accepting this catalog"
                ],
            )
            (root / "Intent.swift").write_text(
                'LocalizedStringResource("widget.config.legacy", defaultValue: "Legacy", '
                'table: "Localizable", bundle: WidgetConfigL10n.viewsBundle)',
                encoding="utf-8",
            )
            self.assertEqual(
                module_reference_presence_failures("WidgetL10n", [root]),
                [
                    "WidgetL10n reference scan returned zero keys; update the "
                    "native/resource scanner before accepting this catalog"
                ],
            )
            (root / "Intent.swift").write_text(
                'LocalizedStringResource("widget.config.title", defaultValue: "Widget", '
                'table: "Localizable", bundle: WidgetL10n.bundle)\n'
                'Text("widget.config.subtitle", bundle: WidgetL10n.bundle)',
                encoding="utf-8",
            )
            self.assertEqual(module_reference_presence_failures("WidgetL10n", [root]), [])
            self.assertEqual(
                module_resource_reference_failures(
                    "WidgetL10n",
                    catalog_with_strings(
                        {"widget.config.subtitle": entry(value="Subtitle")}
                    ),
                    [root],
                ),
                [
                    "WidgetL10n references LocalizedStringResource key(s) missing "
                    "from its catalog: ['widget.config.title']"
                ],
            )
            self.assertEqual(
                module_reference_failures(
                    "WidgetL10n",
                    catalog_with_strings(
                        {"widget.config.title": entry(value="Widget")}
                    ),
                    [root],
                ),
                [
                    "WidgetL10n references key(s) missing from its catalog: "
                    "['widget.config.subtitle']"
                ],
            )

    def test_module_resource_reference_failures_flags_missing_bundle_key(self) -> None:
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            (root / "Intent.swift").write_text(
                'LocalizedStringResource("system.present.title", defaultValue: "P", '
                'table: "Localizable", bundle: SystemL10n.bundle)\n'
                'LocalizedStringResource("system.absent.title", defaultValue: "A", '
                'table: "Localizable", bundle: SystemL10n.bundle)\n',
                encoding="utf-8",
            )
            catalog = catalog_with_strings({"system.present.title": entry(value="P")})

            self.assertEqual(
                module_resource_reference_failures("SystemL10n", catalog, [root]),
                [
                    "SystemL10n references LocalizedStringResource key(s) missing from "
                    "its catalog: ['system.absent.title']"
                ],
            )
            # A helper with no bundle-token mapping never reports a failure.
            self.assertEqual(
                module_resource_reference_failures("MobileL10n", catalog, [root]), []
            )

    def test_system_intent_bundle_qualification_requires_exact_table_and_bundle(self) -> None:
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            source = root / "Intent.swift"
            source.write_text(
                "\n".join(
                    [
                        'LocalizedStringResource("system.valid.title", defaultValue: "Valid", table: "Localizable", bundle: SystemL10n.bundle)',
                        'LocalizedStringResource("system.missing.title", defaultValue: "Missing")',
                        'String(localized: "system.wrong.title", defaultValue: "Wrong", table: "Other", bundle: MobileL10n.bundle)',
                        'LocalizedStringResource(stringLiteral: raw)',
                    ]
                ),
                encoding="utf-8",
            )

            self.assertEqual(
                system_intent_bundle_qualification_failures([root]),
                [
                    f"{source}:2 system localization key 'system.missing.title' must use table: \"Localizable\"; found None",
                    f"{source}:2 system localization key 'system.missing.title' must use bundle: SystemL10n.bundle; found None",
                    f"{source}:3 system localization key 'system.wrong.title' must use table: \"Localizable\"; found 'Other'",
                    f"{source}:3 system localization key 'system.wrong.title' must use bundle: SystemL10n.bundle; found 'MobileL10n.bundle'",
                ],
            )

    def test_mobile_bundle_qualification_requires_exact_table_and_bundle(self) -> None:
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            source = root / "MobileView.swift"
            source.write_text(
                "\n".join(
                    [
                        'String(localized: "mobile.valid", defaultValue: "Valid", table: "Localizable", bundle: MobileL10n.bundle)',
                        'LocalizedStringResource("mobile.missing", defaultValue: "Missing")',
                        'String(localized: "mobile.wrong", defaultValue: "Wrong", table: "Other", bundle: SystemL10n.bundle)',
                        'Text("mobile.text.valid", bundle: MobileL10n.bundle)',
                        'Text("mobile.text.missing")',
                        'Text("•")',
                        'Text(verbatim: runtimeValue)',
                        'String(localized: "mobile.multiline", defaultValue: """\nLong value.\n""", table: "Localizable", bundle: MobileL10n.bundle)',
                    ]
                ),
                encoding="utf-8",
            )
            catalog = catalog_with_strings(
                {
                    "mobile.valid": entry("Valid"),
                    "mobile.missing": entry("Missing"),
                    "mobile.wrong": entry("Wrong"),
                    "mobile.text.valid": entry("Valid text"),
                    "mobile.text.missing": entry("Missing text"),
                    "mobile.multiline": entry("Long value."),
                }
            )

            self.assertEqual(
                mobile_native_bundle_qualification_failures(catalog, [root]),
                [
                    f"{source}:2 Mobile localization key 'mobile.missing' must use table: \"Localizable\"; found None",
                    f"{source}:2 Mobile localization key 'mobile.missing' must use bundle: MobileL10n.bundle; found None",
                    f"{source}:3 Mobile localization key 'mobile.wrong' must use table: \"Localizable\"; found 'Other'",
                    f"{source}:3 Mobile localization key 'mobile.wrong' must use bundle: MobileL10n.bundle; found 'SystemL10n.bundle'",
                    f"{source}:5 Mobile Text key 'mobile.text.missing' must use bundle: MobileL10n.bundle; found None",
                ],
            )

    def test_apple_bundle_qualification_requires_exact_table_and_bundle(self) -> None:
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            source = root / "AppleView.swift"
            source.write_text(
                "\n".join(
                    [
                        'String(localized: "apple.valid", defaultValue: "Valid", table: "Localizable", bundle: LorvexL10n.bundle)',
                        'LocalizedStringResource("apple.missing", defaultValue: "Missing")',
                        'String(localized: "apple.wrong", defaultValue: "Wrong", table: "Other", bundle: MobileL10n.bundle)',
                        'Text("apple.text.valid", bundle: LorvexL10n.bundle)',
                        'Text("apple.text.missing")',
                        'Text("•")',
                        'Text(verbatim: runtimeValue)',
                    ]
                ),
                encoding="utf-8",
            )
            catalog = catalog_with_strings(
                {
                    "apple.valid": entry("Valid"),
                    "apple.missing": entry("Missing"),
                    "apple.wrong": entry("Wrong"),
                    "apple.text.valid": entry("Valid text"),
                    "apple.text.missing": entry("Missing text"),
                }
            )

            self.assertEqual(
                apple_native_bundle_qualification_failures(catalog, [root]),
                [
                    f"{source}:2 Apple localization key 'apple.missing' must use table: \"Localizable\"; found None",
                    f"{source}:2 Apple localization key 'apple.missing' must use bundle: LorvexL10n.bundle; found None",
                    f"{source}:3 Apple localization key 'apple.wrong' must use table: \"Localizable\"; found 'Other'",
                    f"{source}:3 Apple localization key 'apple.wrong' must use bundle: LorvexL10n.bundle; found 'MobileL10n.bundle'",
                    f"{source}:5 Apple Text key 'apple.text.missing' must use bundle: LorvexL10n.bundle; found None",
                ],
            )

    def test_bare_localization_text_failure_catches_unknown_key_but_ignores_comments(self) -> None:
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            source = root / "View.swift"
            source.write_text(
                '\n'.join(
                    [
                        '// Text("commented.typo")',
                        'Text("settings.real_typo")',
                        'Text("Human-facing sentence")',
                        'Text("settings.valid", bundle: MobileL10n.bundle)',
                    ]
                ),
                encoding="utf-8",
            )

            self.assertEqual(
                bare_localization_text_failures([root]),
                [
                    f"{source}:2 localization-shaped Text key 'settings.real_typo' "
                    "must use an explicit owning bundle"
                ],
            )

    def test_implicit_localized_string_resource_failure_ignores_comments(self) -> None:
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            source = root / "Metadata.swift"
            source.write_text(
                '\n'.join(
                    [
                        '// let ignored: LocalizedStringResource = "ignored.key"',
                        'let bad: LocalizedStringResource = "system.bad.title"',
                        'let good = LocalizedStringResource("system.good.title", table: "Localizable", bundle: SystemL10n.bundle)',
                    ]
                ),
                encoding="utf-8",
            )

            self.assertEqual(
                implicit_localized_string_resource_failures([root]),
                [
                    f"{source}:2 implicit LocalizedStringResource literal must use "
                    "an explicit table and owning bundle"
                ],
            )

    def test_hardcoded_system_case_display_failures_rejects_case_literals(self) -> None:
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            source = root / "Options.swift"
            source.write_text(
                """
enum ExampleOption: String, AppEnum {
  static let caseDisplayRepresentations: [Self: DisplayRepresentation] = [
    .daily: "Daily",
    .weekly: DisplayRepresentation(title: "Weekly"),
    .localized: DisplayRepresentation(title: SystemL10n.resource("system.option.localized", "Localized")),
  ]
}
""",
                encoding="utf-8",
            )

            self.assertEqual(
                hardcoded_system_case_display_failures([root]),
                [
                    f"{source}:4 hardcoded AppEnum case display literal; use a bundle-qualified LocalizedStringResource",
                    f"{source}:5 hardcoded AppEnum DisplayRepresentation title; use a bundle-qualified LocalizedStringResource",
                ],
            )

    def test_hardcoded_system_intent_metadata_failures_rejects_user_visible_literals(self) -> None:
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            source = root / "CompleteIntent.swift"
            source.write_text(
                """
struct CompleteIntent: AppIntent {
  static let title: LocalizedStringResource = "Complete Lorvex Task"
  static let description = IntentDescription("Complete a Lorvex task.")
  static let multilineDescription = IntentDescription(
    "Complete a Lorvex task from another system surface."
  )

  @Parameter(title: "Task")
  var task: LorvexTaskEntity
}
""",
                encoding="utf-8",
            )

            self.assertEqual(
                hardcoded_system_intent_metadata_failures([root]),
                [
                    f"{source}:3 hardcoded AppIntent title; use a bundle-qualified LocalizedStringResource",
                    f"{source}:4 hardcoded AppIntent description; use a bundle-qualified LocalizedStringResource",
                    f"{source}:6 hardcoded AppIntent description; use a bundle-qualified LocalizedStringResource",
                    f"{source}:9 hardcoded AppIntent parameter title; use a bundle-qualified LocalizedStringResource",
                ],
            )

    def test_source_reference_failures_rejects_missing_catalog_keys(self) -> None:
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            (root / "View.swift").write_text(
                'String(localized: "missing.key", defaultValue: "Missing", '
                'table: "Localizable", bundle: LorvexL10n.bundle)',
                encoding="utf-8",
            )

            self.assertEqual(
                source_reference_failures(catalog_with_strings({}), [root]),
                ["source references localization key(s) missing from catalog: ['missing.key']"],
            )


if __name__ == "__main__":
    unittest.main()
