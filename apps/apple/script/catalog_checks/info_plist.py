"""Validate and update localized bundle metadata."""
from __future__ import annotations

from metadata_env import load_metadata
from pathlib import Path
from xml.sax.saxutils import escape as xml_escape
import json
import plistlib
import re

from .paths import (
    CONFIG_ROOT,
    DEFAULT_SOURCE_LANGUAGE,
    GENERATED_APP_INFO_PLIST_SCRIPT,
    GENERATED_APP_INFO_PLIST_TARGET,
    INFO_PLIST_RESOURCE_TARGETS,
    LOCALIZED_INFO_PLIST_KEYS,
)


def shipping_bundle_plists(config_root: Path = CONFIG_ROOT) -> list[Path]:
    return sorted(config_root.glob("*-Info.plist"))


def plist_localization_failures(
    path: Path,
    languages: tuple[str, ...],
    source_language: str = DEFAULT_SOURCE_LANGUAGE,
) -> list[str]:
    if not path.is_file():
        return [f"shipping bundle Info.plist missing: {path}"]
    try:
        value = plistlib.loads(path.read_bytes())
    except Exception as error:
        return [f"shipping bundle Info.plist is not valid plist: {path}: {error}"]
    localizations = value.get("CFBundleLocalizations")
    if not isinstance(localizations, list) or not all(isinstance(item, str) for item in localizations):
        return [f"{path} missing CFBundleLocalizations array"]
    actual = tuple(sorted(localizations))
    development_region = value.get("CFBundleDevelopmentRegion")
    allowed_development_regions = {source_language, "$(DEVELOPMENT_LANGUAGE)"}
    if development_region not in allowed_development_regions:
        return [
            f"{path} CFBundleDevelopmentRegion mismatch: "
            f"{development_region!r}; expected {source_language!r}"
        ]
    if actual != languages:
        return [f"{path} CFBundleLocalizations mismatch: {actual}; expected {languages}"]
    return []


def localized_info_plist_values(value: dict[str, object]) -> dict[str, str]:
    """Map each InfoPlist.strings key a bundle needs to its source-language text.

    A top-level key (the bundle names, the calendar permission prompts) is
    localized under its own name, and its source text is the Info.plist value.
    A Home Screen quick action's title is localized under the title itself.
    """
    values: dict[str, str] = {}
    for key in LOCALIZED_INFO_PLIST_KEYS:
        text = value.get(key)
        if isinstance(text, str):
            values[key] = text

    shortcut_items = value.get("UIApplicationShortcutItems")
    if isinstance(shortcut_items, list):
        for item in shortcut_items:
            if not isinstance(item, dict):
                continue
            for key in ["UIApplicationShortcutItemTitle", "UIApplicationShortcutItemSubtitle"]:
                title = item.get(key)
                if isinstance(title, str) and title:
                    values[title] = title
    return values


def localized_info_plist_keys(value: dict[str, object]) -> set[str]:
    return set(localized_info_plist_values(value))


def parse_info_plist_strings(path: Path) -> tuple[dict[str, str], list[str]]:
    if not path.is_file():
        return {}, [f"InfoPlist.strings missing: {path}"]
    text = path.read_text(encoding="utf-8")
    entries: dict[str, str] = {}
    failures: list[str] = []
    pattern = re.compile(r'^\s*("(?:\\.|[^"\\])*")\s*=\s*("(?:\\.|[^"\\])*")\s*;\s*$')

    for line_number, line in enumerate(text.splitlines(), 1):
        if not line.strip() or line.lstrip().startswith("//"):
            continue
        match = pattern.match(line)
        if not match:
            failures.append(f"{path}:{line_number} malformed InfoPlist.strings entry")
            continue
        try:
            key = json.loads(match.group(1))
            value = json.loads(match.group(2))
        except json.JSONDecodeError as error:
            failures.append(f"{path}:{line_number} invalid string escape: {error}")
            continue
        if not isinstance(key, str) or not isinstance(value, str):
            failures.append(f"{path}:{line_number} key/value must be strings")
            continue
        entries[key] = value
    return entries, failures


def info_plist_strings_coverage_failures(
    resource_target: str,
    source_values: dict[str, str | None],
    languages: tuple[str, ...],
    config_root: Path = CONFIG_ROOT,
    source_language: str = DEFAULT_SOURCE_LANGUAGE,
) -> list[str]:
    """Check one target's `<language>.lproj/InfoPlist.strings` set.

    Every shipped language localizes every key. The source language's text
    equals the Info.plist's own, because the system shows the strings file
    over the plist value: a drifted English file would replace the reviewed
    text and hand translators a different source. A `None` source text is a
    build-setting value only the build resolves, so only its coverage is
    checked. A directory for a language the app does not ship is rejected,
    because packaging stages every directory and an extra one would make the
    bundle claim that language.
    """
    failures: list[str] = []
    target_root = config_root / "InfoPlist" / resource_target
    for language in languages:
        strings_path = target_root / f"{language}.lproj" / "InfoPlist.strings"
        entries, parse_failures = parse_info_plist_strings(strings_path)
        failures.extend(parse_failures)
        for key, source_text in sorted(source_values.items()):
            localized_value = entries.get(key, "").strip()
            if not localized_value:
                failures.append(f"{strings_path} missing non-empty localization for {key}")
            elif (
                language == source_language and source_text is not None
                and entries[key] != source_text
            ):
                failures.append(
                    f"{strings_path} {key} differs from the Info.plist text: "
                    f"{entries[key]!r}; expected {source_text!r}"
                )
    for directory in sorted(target_root.glob("*.lproj")):
        if directory.name.removesuffix(".lproj") not in languages:
            failures.append(f"{directory} is not a shipped language")
    return failures


def info_plist_strings_failures(
    path: Path,
    languages: tuple[str, ...],
    config_root: Path = CONFIG_ROOT,
    source_language: str = DEFAULT_SOURCE_LANGUAGE,
) -> list[str]:
    if not path.is_file():
        return [f"shipping bundle Info.plist missing: {path}"]
    try:
        value = plistlib.loads(path.read_bytes())
    except Exception as error:
        return [f"shipping bundle Info.plist is not valid plist: {path}: {error}"]
    if not isinstance(value, dict):
        return [f"shipping bundle Info.plist is not a dictionary: {path}"]

    # A background-only agent (LSUIElement + LSBackgroundOnly) never presents its
    # bundle name in any user-visible surface (no Dock tile, menu bar, or window
    # title), so its CFBundleName/DisplayName are technical identifiers, not
    # localized user-facing strings, and need no per-language InfoPlist.strings.
    if value.get("LSUIElement") is True and value.get("LSBackgroundOnly") is True:
        return []

    plist_values = localized_info_plist_values(value)
    if not plist_values:
        return []

    resource_target = INFO_PLIST_RESOURCE_TARGETS.get(path.name)
    if resource_target is None:
        return [f"{path} has localized system-facing strings but no InfoPlist resource target mapping"]

    # XcodeGen names each product after its target, so `$(PRODUCT_NAME)` is
    # the target name; any other build setting is left to the build.
    source_values: dict[str, str | None] = {}
    for key, text in plist_values.items():
        text = re.sub(r"\$[({]PRODUCT_NAME[)}]", resource_target, text)
        source_values[key] = None if re.search(r"\$[({]", text) else text
    return info_plist_strings_coverage_failures(
        resource_target, source_values, languages, config_root, source_language)


def generated_app_info_plist_values(
    script_path: Path = GENERATED_APP_INFO_PLIST_SCRIPT,
    metadata: dict[str, str] | None = None,
) -> tuple[dict[str, str], list[str]]:
    """The localized keys of the macOS app's Info.plist and their English text.

    The macOS app's Info.plist is not checked in: `build_and_run.sh` writes it
    from a heredoc whose values name `app_metadata.sh` variables. This reads
    the heredoc's keys and resolves each `$NAME` against that metadata.
    """
    try:
        text = script_path.read_text(encoding="utf-8")
    except OSError as error:
        return {}, [f"generated Info.plist script unreadable: {script_path}: {error}"]
    heredoc = re.search(r'cat\s*>\s*"\$INFO_PLIST"\s*<<PLIST\n(.*?)\nPLIST\n', text, re.S)
    if heredoc is None:
        return {}, [f"{script_path} has no Info.plist heredoc"]
    resolved_metadata = load_metadata() if metadata is None else metadata

    values: dict[str, str] = {}
    failures: list[str] = []
    for key, raw in re.findall(r"<key>([A-Za-z0-9]+)</key>\s*<string>([^<]*)</string>", heredoc.group(1)):
        if key not in LOCALIZED_INFO_PLIST_KEYS:
            continue
        unknown = [
            name for name in re.findall(r"\$\{?([A-Z_][A-Z0-9_]*)\}?", raw)
            if name not in resolved_metadata
        ]
        if unknown:
            failures.append(f"{script_path} Info.plist {key} names unknown metadata {unknown}")
            continue
        values[key] = re.sub(
            r"\$\{?([A-Z_][A-Z0-9_]*)\}?", lambda match: resolved_metadata[match.group(1)], raw)
    if not values and not failures:
        failures.append(f"{script_path} Info.plist heredoc has no localized keys")
    return values, failures


def generated_info_plist_strings_failures(
    languages: tuple[str, ...],
    source_language: str = DEFAULT_SOURCE_LANGUAGE,
    script_path: Path = GENERATED_APP_INFO_PLIST_SCRIPT,
    config_root: Path = CONFIG_ROOT,
    metadata: dict[str, str] | None = None,
) -> list[str]:
    """Check the macOS app's InfoPlist.strings against its generated Info.plist."""
    source_values, failures = generated_app_info_plist_values(script_path, metadata)
    if source_values:
        failures.extend(info_plist_strings_coverage_failures(
            GENERATED_APP_INFO_PLIST_TARGET, source_values, languages, config_root,
            source_language))
    return failures


def orphan_info_plist_target_failures(config_root: Path = CONFIG_ROOT) -> list[str]:
    """Reject a Config/InfoPlist directory that no shipping bundle stages."""
    known = set(INFO_PLIST_RESOURCE_TARGETS.values()) | {GENERATED_APP_INFO_PLIST_TARGET}
    return [
        f"{directory} belongs to no shipping bundle"
        for directory in sorted((config_root / "InfoPlist").iterdir())
        if directory.is_dir() and directory.name not in known
    ]


def _plist_entry_pattern(key: str) -> re.Pattern[str]:
    """A `<key>` line and the string or string-array value that follows it."""
    return re.compile(
        rf"^(?P<indent>[ \t]*)<key>{re.escape(key)}</key>\s*"
        r"(?:<string>[^<]*</string>|<string/>|<array/>|<array>.*?</array>)",
        re.MULTILINE | re.DOTALL,
    )


def _plist_entry_text(key: str, value: str | list[str], indent: str) -> str:
    """`key` and its string or string-array value as plist XML lines at `indent`."""
    if isinstance(value, str):
        return f"{indent}<key>{key}</key>\n{indent}<string>{xml_escape(value)}</string>"
    item_indent = indent + (indent or "\t")
    items = "".join(f"{item_indent}<string>{xml_escape(item)}</string>\n" for item in value)
    return f"{indent}<key>{key}</key>\n{indent}<array>\n{items}{indent}</array>"


def _with_plist_entry(text: str, key: str, value: str | list[str], after: str | None = None) -> str:
    """Plist XML `text` with the top-level `key` set to `value`.

    An existing entry is rewritten where it stands, in its own indentation. A
    missing one is added right after the entry for `after` when the file has
    one, and otherwise at the end of the top-level dict. Every other character
    of `text` is kept.
    """
    existing = _plist_entry_pattern(key).search(text)
    if existing:
        entry = _plist_entry_text(key, value, existing["indent"])
        return text[: existing.start()] + entry + text[existing.end() :]
    anchor = _plist_entry_pattern(after).search(text) if after else None
    if anchor:
        entry = _plist_entry_text(key, value, anchor["indent"])
        return text[: anchor.end()] + "\n" + entry + text[anchor.end() :]
    closing = re.search(r"^[ \t]*</dict>\s*</plist>", text, re.MULTILINE)
    if closing is None:
        raise ValueError("the plist has no top-level dict")
    first_key = re.search(r"^([ \t]*)<key>", text, re.MULTILINE)
    entry = _plist_entry_text(key, value, first_key.group(1) if first_key else "\t")
    return text[: closing.start()] + entry + "\n" + text[closing.start() :]


def sync_plist_localizations(
    path: Path,
    languages: tuple[str, ...],
    source_language: str = DEFAULT_SOURCE_LANGUAGE,
) -> bool:
    """Bring a bundle plist's language metadata in line with the shipped languages.

    Sets `CFBundleLocalizations` to `languages`, and `CFBundleDevelopmentRegion`
    to `source_language` unless it already names it or Xcode's
    `$(DEVELOPMENT_LANGUAGE)`. The file is edited as text, so its comments, key
    order, and formatting stay as written; the edit is parsed back and must
    change exactly those two values, or `ValueError` is raised and nothing is
    written. Returns whether the file changed.
    """
    if not path.is_file():
        return False
    text = path.read_bytes().decode("utf-8")
    value = plistlib.loads(text.encode("utf-8"))
    if not isinstance(value, dict):
        return False

    expected = dict(value)
    allowed_development_regions = {source_language, "$(DEVELOPMENT_LANGUAGE)"}
    if value.get("CFBundleDevelopmentRegion") not in allowed_development_regions:
        expected["CFBundleDevelopmentRegion"] = source_language
        text = _with_plist_entry(text, "CFBundleDevelopmentRegion", source_language)
    if value.get("CFBundleLocalizations") != list(languages):
        expected["CFBundleLocalizations"] = list(languages)
        text = _with_plist_entry(
            text, "CFBundleLocalizations", list(languages), after="CFBundleDevelopmentRegion"
        )
    if expected == value:
        return False

    if plistlib.loads(text.encode("utf-8")) != expected:
        raise ValueError(
            f"{path}: could not update its language keys in place; set "
            f"CFBundleLocalizations to {list(languages)} by hand"
        )
    path.write_bytes(text.encode("utf-8"))
    return True
