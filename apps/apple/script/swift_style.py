#!/usr/bin/env python3
"""Check both Swift packages. --fix applies layout changes before checking."""
from __future__ import annotations

import argparse
import hashlib
import subprocess
import sys
import tempfile
import zipfile
from pathlib import Path

from verify_backup_v1_contract import REQUIRED_FROZEN_FILES

ROOT = Path(__file__).resolve().parents[1]
SOURCES = ["Sources", "core/Sources"]
SWIFT_PATHS = [*SOURCES, "Tests", "core/Tests", "Package.swift", "core/Package.swift"]
VERSION = "0.65.1"
URL = f"https://github.com/realm/SwiftLint/releases/download/{VERSION}/portable_swiftlint.zip"
ARCHIVE_SHA = "c1e429b0599cf1b516f369a2d9ec04eaf0e436f3c12b637df8851fa52ff694d0"
BINARY_SHA = "52112ece2dfa99c2442a1367f9a365d43784714cf224c3675bf8bc2f18ebd7c8"


def digest(path: Path) -> str:
    return hashlib.sha256(path.read_bytes()).hexdigest()


def swiftlint(cache: Path) -> Path:
    """Fetch the pinned macOS tool on first use. Never run unverified bytes."""
    binary = cache / VERSION / "swiftlint"
    if binary.is_file() and digest(binary) == BINARY_SHA:
        return binary
    binary.parent.mkdir(parents=True, exist_ok=True)
    print(f"Fetching SwiftLint {VERSION} from GitHub", flush=True)
    with tempfile.TemporaryDirectory(dir=binary.parent) as temp:
        archive = Path(temp) / "swiftlint.zip"
        subprocess.run(["curl", "-fsSL", "--proto", "=https", "--retry", "2",
                        "--max-time", "90", "-o", str(archive), URL], check=True)
        if digest(archive) != ARCHIVE_SHA:
            raise ValueError("SwiftLint archive checksum mismatch")
        tool = Path(temp) / "swiftlint"
        with zipfile.ZipFile(archive) as release:
            tool.write_bytes(release.read("swiftlint"))
        if digest(tool) != BINARY_SHA:
            raise ValueError("SwiftLint executable checksum mismatch")
        tool.chmod(0o755)
        tool.replace(binary)
    return binary


def layout_paths(root: Path) -> list[str]:
    # Published backup sources are byte-locked. Both check and fix use this list.
    paths = []
    for name in SWIFT_PATHS:
        path = root / name
        files = sorted(path.rglob("*.swift")) if path.is_dir() else [path]
        for source in files:
            relative = source.relative_to(root).as_posix()
            if relative not in REQUIRED_FROZEN_FILES and not source.is_symlink():
                paths.append(relative)
    return paths


def check(fix: bool) -> None:
    options = ["--configuration", ".swift-format", "--parallel", *layout_paths(ROOT)]
    if fix:
        subprocess.run(["swift", "format", "--in-place", *options], cwd=ROOT, check=True)
    subprocess.run(["swift", "format", "lint", "--strict", *options], cwd=ROOT, check=True)
    tool = swiftlint(ROOT / ".build" / "tools" / "swiftlint")
    subprocess.run([str(tool), "lint", "--config", ".swiftlint.yml", "--no-cache",
                    "--strict", "--quiet", *SOURCES], cwd=ROOT, check=True)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--fix", action="store_true", help="format both packages in place")
    try:
        check(parser.parse_args().fix)
        print(f"Swift layout and SwiftLint {VERSION} passed")
    except (OSError, ValueError, zipfile.BadZipFile, subprocess.CalledProcessError) as error:
        if isinstance(error, subprocess.CalledProcessError) and error.cmd[0] == "swift":
            print("Swift layout failed. Run script/swift_style.py --fix and review the diff.", file=sys.stderr)
        else:
            print(f"Swift style check failed: {error}", file=sys.stderr)
        sys.exit(1)
