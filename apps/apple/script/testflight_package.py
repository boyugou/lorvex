#!/usr/bin/env python3
"""Validate or deliver one staged Store package. The calling scripts supply altool authentication."""

import hashlib
import os
import plistlib
import re
import shutil
import subprocess
import sys
import tempfile
import xml.etree.ElementTree as ET
import zipfile
from pathlib import Path

from metadata_env import ROOT, load_metadata
from release_symbols import preserve_symbols


def host_identity(package: Path, platform: str) -> tuple[str, str, str]:
    if platform == "ios":
        with zipfile.ZipFile(package) as archive:
            hosts = [entry for entry in archive.infolist()
                     if re.fullmatch(r"Payload/[^/]+\.app/Info\.plist", entry.filename)]
            if len(hosts) != 1:
                raise ValueError("expected one iOS host Info.plist")
            info = plistlib.loads(archive.read(hosts[0]))
        return info["CFBundleIdentifier"], info["CFBundleShortVersionString"], info["CFBundleVersion"]

    # productbuild writes these host bundle fields into the signed Distribution
    # manifest. Inspecting that one entry does not install or unpack the app.
    with tempfile.TemporaryDirectory() as directory:
        subprocess.run(["xar", "-xf", str(package), "Distribution"], cwd=directory, check=True)
        distribution = ET.parse(Path(directory) / "Distribution")
    hosts = [bundle for bundle in distribution.findall("pkg-ref/bundle-version/bundle")
             if re.fullmatch(r"[^/]+\.app", bundle.get("path", ""))]
    if len(hosts) != 1:
        raise ValueError("expected one Mac host bundle in the installer manifest")
    info = hosts[0].attrib
    return info["id"], info["CFBundleShortVersionString"], info["CFBundleVersion"]


def transfer(platform: str, mode: str, package: Path, auth: list[str]) -> int:
    metadata = load_metadata()
    bundle_id = metadata["MOBILE_BUNDLE_ID" if platform == "ios" else "BUNDLE_ID"]
    version, build = metadata["MARKETING_VERSION"], metadata["BUILD_VERSION"]
    receipt = ROOT / "dist" / "testflight-validation" / f"{platform}-{version}-{build}.sha256"

    with tempfile.TemporaryDirectory(prefix="lorvex-testflight-") as directory:
        staged = Path(directory) / package.name
        shutil.copyfile(package, staged)
        actual = host_identity(staged, platform)
        if actual != (bundle_id, version, build):
            raise ValueError(f"expected {bundle_id} {version} ({build}), package contains {actual}")

        digest = hashlib.sha256()
        with staged.open("rb") as handle:
            for chunk in iter(lambda: handle.read(1024 * 1024), b""):
                digest.update(chunk)
        sha = digest.hexdigest()
        validated = False
        if mode == "deliver" and receipt.exists():
            if receipt.read_text().strip() != sha:
                raise ValueError("package changed after validation; run validate on the intended package")
            validated = True

        if symbols_dir := os.environ.get("LORVEX_RELEASE_SYMBOLS_DIR"):
            preserve_symbols(
                platform, staged, Path(symbols_dir),
                Path(os.environ["LORVEX_RELEASE_SYMBOLS_OUTPUT"]),
            )

        args = ["-f", str(staged), "--type", platform, *auth]
        if platform == "ios":
            args.extend(["--output-format", "json"])
        if not validated:
            print(f"Validating {platform} {version} ({build}), SHA-256 {sha}", flush=True)
            result = subprocess.run(["xcrun", "altool", "--validate-app", *args])
            if result.returncode:
                return result.returncode
            receipt.parent.mkdir(parents=True, exist_ok=True)
            with tempfile.NamedTemporaryFile(mode="w", dir=receipt.parent, delete=False) as output:
                output.write(sha + "\n")
            os.replace(output.name, receipt)
        if mode == "validate":
            return 0
        print(f"Uploading {platform} {version} ({build}), SHA-256 {sha}", flush=True)
        return subprocess.run(["xcrun", "altool", "--upload-app", *args]).returncode


if __name__ == "__main__":
    if len(sys.argv) < 4 or sys.argv[1] not in {"ios", "osx"} or sys.argv[2] not in {"validate", "upload", "deliver"}:
        sys.exit("usage: testflight_package.py <ios|osx> <validate|upload|deliver> <package> [altool auth arguments]")
    try:
        sys.exit(transfer(sys.argv[1], sys.argv[2], Path(sys.argv[3]), sys.argv[4:]))
    except (OSError, ValueError, KeyError, ET.ParseError, zipfile.BadZipFile, plistlib.InvalidFileException,
            subprocess.CalledProcessError) as error:
        sys.exit(f"TestFlight package check failed: {error}")
