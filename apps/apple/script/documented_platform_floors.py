"""Compare current installation guidance to the platforms the app declares."""

from pathlib import Path
import re

from verify_apple_platform_manifest import swiftpm_platform_floors


DEVICES = {"Mac with Apple silicon": "macOS", "iPhone": "iOS", "iPad": "iPadOS", "Apple Watch": "watchOS"}
# Match installation claims, leaving dated release records, SDK availability and
# hypothetical examples free to discuss other OS versions.
PLATFORM = r"macOS|iOS/iPadOS|iOS/macOS|iOS|iPadOS|watchOS"
NUMBER = r"\d+(?:\.\d+)*"
OS_VERSION = rf"(?:{PLATFORM}) {NUMBER}"
CLAIM = re.compile(
    r"(?:\bLorvex (?:requires|declares)|\bfloor (?:in force )?is|"
    rf"\bplatform declarations are|\brepository declares) {OS_VERSION}"
    rf"(?:(?:,? and |, ){OS_VERSION})*|{OS_VERSION} deployment floor\b|"
    rf"\bMac running {OS_VERSION} or later with Lorvex",
    re.IGNORECASE,
)
VERSION = re.compile(rf"({PLATFORM}) ({NUMBER})", re.IGNORECASE)


def normalized(version: str) -> tuple[int, ...]:
    parts = [int(p) for p in version.split(".")]
    while len(parts) > 1 and parts[-1] == 0:
        parts.pop()
    return tuple(parts)


def installation_claim_errors(text: str, floors: dict[str, str]) -> list[str]:
    expected = {name.lower(): value for name, value in floors.items()}
    errors = []
    for match in CLAIM.finditer(" ".join(text.split())):
        for names, version in VERSION.findall(match.group()):
            for name in names.lower().split("/"):
                if normalized(version) != normalized(expected[name]):
                    errors.append(f"{names} {version} installation claim conflicts with {name} {expected[name]}")
    return errors


def supported_system_errors(root: Path) -> list[str]:
    floors = swiftpm_platform_floors((root / "apps/apple/Package.swift").read_text())
    if set(floors) != {"macOS", "iOS", "watchOS"}:
        return ["Could not read the three platform minimums from apps/apple/Package.swift"]
    floors["iPadOS"] = floors["iOS"]
    readme = (root / "README.md").read_text()
    section = readme.partition("## Supported systems\n")[2].split("\n## ", 1)[0]
    errors = []
    for device, platform in DEVICES.items():
        versions = re.findall(rf"^\| {device} \| {platform} (\d+(?:\.\d+)*) \|$", section, re.MULTILINE)
        if len(versions) != 1 or normalized(versions[0]) != normalized(floors[platform]):
            errors.append(f"README.md should list {device} with minimum {platform} {floors[platform]}")

    files = [*root.glob("*.md"), *(root / "apps/apple").glob("*.md")]
    for directory in ("plugins", "docs", "apps/apple/docs"):
        files.extend((root / directory).rglob("*.md"))
    for path in files:
        if path.is_relative_to(root / "docs/releases"):
            continue
        for message in installation_claim_errors(path.read_text(), floors):
            errors.append(f"{path.relative_to(root)}: {message}")
    return errors
