"""Verify and preserve the dSYMs for a staged Store package."""

from __future__ import annotations

import os
import plistlib
import re
import subprocess
import tarfile
import tempfile
import zipfile
from pathlib import Path


def binary_uuids(binary: Path) -> set[tuple[str, str]]:
    report = subprocess.check_output(["xcrun", "dwarfdump", "--uuid", str(binary)], text=True)
    uuids = set(re.findall(r"^UUID: ([0-9A-Fa-f-]{36}) \(([^)]+)\)", report, re.MULTILINE))
    if not uuids:
        raise ValueError(f"{binary.name} has no Mach-O UUID")
    return uuids


def app_bundles(app: Path) -> list[Path]:
    return [app] + sorted(
        bundle for bundle in app.rglob("*")
        if bundle.suffix in {".app", ".appex"} and bundle.is_dir()
    )


def bundle_executable(bundle: Path) -> Path:
    contents = bundle / "Contents"
    info_dir, executable_dir = (contents, contents / "MacOS") if contents.is_dir() else (bundle, bundle)
    name = plistlib.loads((info_dir / "Info.plist").read_bytes())["CFBundleExecutable"]
    return executable_dir / name


def preserve_symbols(
    platform: str, package: Path, symbols_dir: Path, destination: Path,
) -> None:
    # macOS SwiftPM emits dSYMs beside the release products. The iOS Xcode
    # archive has a dedicated directory, including symbols for linked frameworks.
    symbols = sorted(symbols_dir.glob("*.dSYM"))
    if not symbols:
        raise ValueError(f"no dSYMs found in {symbols_dir}")
    available: set[tuple[str, str]] = set()
    for symbol in symbols:
        for binary in (symbol / "Contents/Resources/DWARF").iterdir():
            if binary.is_file():
                available.update(binary_uuids(binary))

    with tempfile.TemporaryDirectory(prefix="lorvex-release-symbols-") as scratch:
        expanded = Path(scratch) / "payload"
        if platform == "ios":
            with zipfile.ZipFile(package) as ipa:
                ipa.extractall(expanded)
            apps = list(expanded.glob("Payload/*.app"))
        else:
            subprocess.run(["pkgutil", "--expand-full", str(package.resolve()), str(expanded)], check=True)
            apps = list(expanded.glob("**/Payload/*.app"))
        if len(apps) != 1:
            raise ValueError("expected one host app in the Store package")
        bundles = app_bundles(apps[0])
        for bundle in bundles:
            missing = binary_uuids(bundle_executable(bundle)) - available
            if missing:
                raise ValueError(f"missing dSYM UUIDs for {bundle.name}: {sorted(missing)}")

    destination.parent.mkdir(parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory(prefix=".symbols-", dir=destination.parent) as scratch:
        output = Path(scratch) / destination.name
        with tarfile.open(output, "w:gz") as archive:
            for symbol in symbols:
                archive.add(symbol, arcname=symbol.name)
        os.replace(output, destination)
    print(f"Saved dSYMs matching {len(bundles)} app and extension executables in {destination}", flush=True)
