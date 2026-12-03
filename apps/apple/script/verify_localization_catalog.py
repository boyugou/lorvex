#!/usr/bin/env python3
"""Verify Apple string catalogs and source key references.

Every catalog must carry every language declared by any Apple string catalog.
The required language set is discovered from the catalogs themselves so adding
another locale only requires catalog + bundle metadata changes, not verifier
code changes. Every catalog is referenced through native, bundle-qualified
`String(localized:)`, `Text`, and `LocalizedStringResource` calls: the
LorvexApple catalog through `LorvexL10n.bundle`, each module catalog through
its `<Module>L10n.bundle`.

App-Intent metadata (titles, `@Parameter` labels, AppEnum case representations,
and the dialog / confirmation prompts returned from `perform()`) uses the
`LocalizedStringResource("key", … table: … bundle: <Module>L10n.bundle)` form.
Those references are checked for existence against the catalog their `bundle:`
argument names, like every other reference — otherwise a string reached only
through an App Intent could name a key the catalog does not carry and still
pass (it renders in English regardless of the request locale).

No catalog may carry English prose copied into a translation slot, except for
the product and technology names in `IDENTICAL_TRANSLATION_ALLOWLIST`. The App
Shortcuts phrase catalog (`LorvexSystemIntents/Resources/AppShortcuts.xcstrings`)
is keyed by English phrase rather than referenced from Swift, so it is checked
on its own: every phrase, source and translation, names the app exactly once,
and every shipped language translates every phrase.
"""
from __future__ import annotations

from pathlib import Path
import argparse
import sys

from catalog_checks.bundles import (
    APP_NATIVE_BUNDLE_TOKENS,
    APP_RESOURCE_BUNDLE_TOKENS,
    DEAD_KEY_SCAN_ROOTS,
    LOCALIZATION_SHAPED_KEY,
    MODULE_RESOURCE_BUNDLE_TOKENS,
    NATIVE_STRING_BUNDLE_TOKENS,
    _iter_keyed_localization_call_details,
    apple_native_bundle_qualification_failures,
    bare_localization_text_failures,
    bundle_owned_resource_keys,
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
    unreferenced_app_key_failures,
    unreferenced_module_key_failures,
)
from catalog_checks.catalog import (
    DuplicateJSONKeyError,
    catalog_keys,
    catalog_languages,
    catalog_source_language,
    catalog_structure_failures,
    format_placeholders,
    load_catalog,
    localization_format_placeholders,
    reject_duplicate_json_keys,
    required_languages,
    required_source_language,
)
from catalog_checks.defaults import (
    DEFAULT_VALUE_SOURCE_ROOTS,
    PRINTF_PLACEHOLDER,
    SUBSTITUTION_MARKER,
    default_value_equality_failures,
)
from catalog_checks.entries import (
    INTEGER_ARGUMENT_TYPES,
    NON_COUNT_INTEGER_ARGUMENTS,
    catalog_entry_failures,
    countless_argument_positions,
    localization_argument_types,
    non_count_allowlist_failures,
    plural_coverage_failures,
    translation_plural_failures,
    varied_argument_positions,
)
from catalog_checks.info_plist import (
    generated_app_info_plist_values,
    generated_info_plist_strings_failures,
    info_plist_strings_coverage_failures,
    info_plist_strings_failures,
    localized_info_plist_keys,
    localized_info_plist_values,
    orphan_info_plist_target_failures,
    parse_info_plist_strings,
    plist_localization_failures,
    shipping_bundle_plists,
    sync_plist_localizations,
)
from catalog_checks.paths import (
    APP_NAME_TOKEN,
    APP_SHORTCUTS_CATALOG_PATH,
    CATALOG_PATH,
    CONFIG_ROOT,
    DEFAULT_SOURCE_LANGUAGE,
    GENERATED_APP_INFO_PLIST_SCRIPT,
    GENERATED_APP_INFO_PLIST_TARGET,
    INFO_PLIST_RESOURCE_TARGETS,
    LOCALIZED_INFO_PLIST_KEYS,
    MODULE_CATALOGS,
    MODULE_REQUIRED_KEYS,
    REQUIRED_KEYS,
    ROOT,
    SOURCE_LANGUAGE,
    SOURCE_ROOTS,
)
from catalog_checks.plurals import (
    BINDS_COUNT_TO_NEXT_WORD,
    COUNT_BEFORE_PLAIN_SPACE,
    COUNT_PLACEHOLDER,
    IDENTICAL_TRANSLATION_ALLOWLIST,
    ONE_ALSO_SELECTS,
    PLURAL_CATEGORIES,
    WORDLESS_COUNT_CATEGORIES,
    count_binding_failures,
    one_form_failures,
    plural_category_failures,
    plural_rules_for,
    undeclared_plural_language_failures,
    wordless_count_categories,
)
from catalog_checks.swift_source import (
    INTERPOLATION_MARK,
    NON_LITERAL_MARK,
    _parse_concat_string,
    read_swift_source,
    swift_source_without_comments,
)
from catalog_checks.translation import (
    CJK_NUMBER_UNIT_SPACE,
    STRAIGHT_APOSTROPHE,
    app_shortcut_phrase_failures,
    cjk_number_unit_spacing_failures,
    copied_source_translation_failures,
    english_typographic_quote_failures,
)


def parse_args(argv: list[str]) -> argparse.Namespace:
    parser = argparse.ArgumentParser(
        description="Verify Apple localization catalogs and bundle language metadata."
    )
    parser.add_argument(
        "--write-bundle-localizations",
        action="store_true",
        help=(
            "Update every Config/*-Info.plist CFBundleLocalizations from the "
            "languages discovered across all shipped string catalogs."
        ),
    )
    return parser.parse_args(argv)


def main(argv: list[str] | None = None) -> int:
    args = parse_args(argv if argv is not None else sys.argv[1:])
    failures: list[str] = []

    catalog, load_failures = load_catalog(CATALOG_PATH)
    failures.extend(load_failures)

    loaded_module_catalogs: list[tuple[str, dict[str, object], list[Path]]] = []
    module_counts: list[str] = []
    for helper, catalog_path, source_root in MODULE_CATALOGS:
        module_catalog, module_load_failures = load_catalog(catalog_path)
        failures.extend(module_load_failures)
        if module_catalog:
            loaded_module_catalogs.append((helper, module_catalog, source_root))

    all_catalogs = [
        item for item in [catalog, *[entry[1] for entry in loaded_module_catalogs]] if item
    ]
    source_language = required_source_language(all_catalogs)
    languages = required_languages(all_catalogs)
    failures.extend(undeclared_plural_language_failures(languages))
    failures.extend(non_count_allowlist_failures(all_catalogs))

    if catalog:
        failures.extend(catalog_structure_failures(catalog, source_language))
        failures.extend(catalog_entry_failures(catalog, REQUIRED_KEYS, languages))
        failures.extend(source_reference_failures(catalog))
        failures.extend(apple_native_bundle_qualification_failures(catalog))
        failures.extend(unreferenced_app_key_failures(catalog))
        failures.extend(
            copied_source_translation_failures(catalog, languages, IDENTICAL_TRANSLATION_ALLOWLIST)
        )
        failures.extend(cjk_number_unit_spacing_failures(catalog))
        failures.extend(english_typographic_quote_failures(catalog))

    for helper, module_catalog, source_root in loaded_module_catalogs:
        failures.extend(catalog_structure_failures(module_catalog, source_language))
        failures.extend(catalog_entry_failures(module_catalog, languages=languages))
        failures.extend(module_reference_failures(helper, module_catalog, source_root))
        failures.extend(module_resource_reference_failures(helper, module_catalog, source_root))
        failures.extend(module_reference_presence_failures(helper, source_root))
        if helper == "MobileL10n":
            failures.extend(
                mobile_native_bundle_qualification_failures(module_catalog, source_root)
            )
        failures.extend(
            copied_source_translation_failures(
                module_catalog, languages, IDENTICAL_TRANSLATION_ALLOWLIST
            )
        )
        failures.extend(cjk_number_unit_spacing_failures(module_catalog))
        failures.extend(english_typographic_quote_failures(module_catalog))
        failures.extend(unreferenced_module_key_failures(helper, module_catalog))
        module_counts.append(f"{len(catalog_keys(module_catalog))} {helper}")

    if catalog:
        failures.extend(default_value_equality_failures(catalog, loaded_module_catalogs))

    app_shortcuts_catalog, app_shortcuts_load_failures = load_catalog(APP_SHORTCUTS_CATALOG_PATH)
    failures.extend(app_shortcuts_load_failures)
    if app_shortcuts_catalog:
        failures.extend(app_shortcut_phrase_failures(app_shortcuts_catalog, languages))

    if args.write_bundle_localizations:
        updated: list[Path] = []
        for plist_path in shipping_bundle_plists():
            try:
                if sync_plist_localizations(plist_path, languages, source_language):
                    updated.append(plist_path)
            except ValueError as error:
                failures.append(str(error))
        if updated:
            print(
                "Updated bundle localizations: "
                + ", ".join(path.name for path in updated)
            )

    for plist_path in shipping_bundle_plists():
        failures.extend(plist_localization_failures(plist_path, languages, source_language))
        failures.extend(info_plist_strings_failures(
            plist_path, languages, source_language=source_language))
    failures.extend(generated_info_plist_strings_failures(languages, source_language))
    failures.extend(orphan_info_plist_target_failures())

    failures.extend(hardcoded_system_case_display_failures())
    failures.extend(hardcoded_system_intent_metadata_failures(migrated_only=True))
    failures.extend(system_intent_bundle_qualification_failures())
    failures.extend(bare_localization_text_failures())
    failures.extend(implicit_localized_string_resource_failures())

    if failures:
        print("Localization catalog verification failed:", file=sys.stderr)
        for failure in failures:
            print(f"- {failure}", file=sys.stderr)
        return 1

    language_summary = "/".join(languages)
    summary = ", ".join([f"{len(catalog_keys(catalog))} app keys", *module_counts])
    summary = f"{summary}; discovered_languages={language_summary}"
    print(f"Localization catalog verification passed: {summary}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
