import hashlib
import os
import plistlib
import shutil
import subprocess
import tempfile
import unittest
import zipfile
from pathlib import Path
from unittest.mock import patch
from xml.etree import ElementTree as ET

import testflight_package as transfer

METADATA = {"BUNDLE_ID": "com.example.planner", "MOBILE_BUNDLE_ID": "com.example.planner",
            "MARKETING_VERSION": "1.2", "BUILD_VERSION": "193"}


def ipa(package, build="193", version="1.2", bundle="com.example.planner", body=b"", watch_first=False):
    def plist(identifier, number):
        return plistlib.dumps({"CFBundleIdentifier": identifier, "CFBundleShortVersionString": version,
                               "CFBundleVersion": number}, fmt=plistlib.FMT_BINARY)

    with zipfile.ZipFile(package, "w") as archive:
        watch = "Payload/Phone.app/Watch/W.app/Info.plist"
        if watch_first:
            archive.writestr(watch, plist("com.example.watch", "7"))
        archive.writestr("Payload/Phone.app/Info.plist", plist(bundle, build))
        archive.writestr("Payload/Phone.app/Phone", body)
        if not watch_first:
            archive.writestr(watch, plist("com.example.watch", "7"))


def installer(package, build="193"):
    with tempfile.TemporaryDirectory() as scratch:
        root = ET.Element("installer-gui-script")
        ref = ET.SubElement(root, "pkg-ref", id="com.example.planner")
        bundles = ET.SubElement(ref, "bundle-version")
        ET.SubElement(bundles, "bundle", id="com.example.planner", path="Planner.app",
                      CFBundleShortVersionString="1.2", CFBundleVersion=build)
        ET.ElementTree(root).write(Path(scratch) / "Distribution")
        subprocess.run(["xar", "-cf", package, "Distribution"], cwd=scratch, check=True)


class TestFlightPackageTests(unittest.TestCase):
    def setUp(self):
        temp = tempfile.TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        self.root = Path(temp.name)
        self.package = self.root / "current release.ipa"
        self.events = self.root / "events"
        # Exercise the real transfer subprocess boundary. Record exactly which
        # bytes the fake Apple tool received, including a change during validation.
        fake = self.root / "xcrun"
        fake.write_text("""#!/usr/bin/env python3
import hashlib, os, sys
from pathlib import Path
action = sys.argv[2]
staged = Path(sys.argv[sys.argv.index('-f')+1])
with Path(os.environ['EVENTS']).open('a') as log:
    print(action, hashlib.sha256(staged.read_bytes()).hexdigest(), file=log)
if action == '--validate-app' and os.environ.get('REPLACE'):
    Path(os.environ['REPLACE']).write_bytes(b'replacement')
sys.exit(1 if os.environ.get('FAIL_ACTION') == action else 0)
""")
        fake.chmod(0o755)
        for mock in (patch.object(transfer, "ROOT", self.root), patch.object(transfer, "load_metadata", return_value=METADATA),
                     patch.dict(os.environ, {"PATH": str(self.root) + os.pathsep + os.environ["PATH"],
                                             "EVENTS": str(self.events), "FAIL_ACTION": "", "REPLACE": ""})):
            mock.start()
            self.addCleanup(mock.stop)

    def run_transfer(self, mode, platform="ios"):
        return transfer.transfer(platform, mode, self.package, [])

    def actions(self):
        return [line.split()[0] for line in self.events.read_text().splitlines()] if self.events.exists() else []

    def test_symbol_mismatch_blocks_validation_and_upload(self):
        ipa(self.package, body=b"the staged executable")
        expected = self.package.read_bytes()
        symbols = self.root / "dSYMs"
        output = self.root / "ios-symbols.tar.gz"

        def reject_symbols(platform, staged, source, destination):
            self.assertEqual(platform, "ios")
            self.assertEqual(staged.read_bytes(), expected)
            self.assertNotEqual(staged, self.package)
            self.assertEqual((source, destination), (symbols, output))
            raise ValueError("missing dSYM UUID")

        with patch.dict(os.environ, {"LORVEX_RELEASE_SYMBOLS_DIR": str(symbols),
                                     "LORVEX_RELEASE_SYMBOLS_OUTPUT": str(output)}):
            with patch.object(transfer, "preserve_symbols", side_effect=reject_symbols):
                with self.assertRaisesRegex(ValueError, "missing dSYM UUID"):
                    self.run_transfer("upload")
        self.assertEqual(self.actions(), [])

    def test_ios_host_identity_in_either_zip_order(self):
        for watch_first in (True, False):
            ipa(self.package, watch_first=watch_first)
            self.assertEqual(transfer.host_identity(self.package, "ios"), ("com.example.planner", "1.2", "193"))

    def test_missing_package_or_missing_or_ambiguous_ios_host_never_reaches_apple(self):
        with self.assertRaises(FileNotFoundError):
            self.run_transfer("deliver")
        for names in (["Payload/Watch.app/Watch/A.app/Info.plist"],
                      ["Payload/A.app/Info.plist", "Payload/B.app/Info.plist"]):
            with zipfile.ZipFile(self.package, "w") as archive:
                for name in names:
                    archive.writestr(name, b"")
            with self.assertRaisesRegex(ValueError, "one iOS host"):
                self.run_transfer("deliver")
        self.assertEqual(self.actions(), [])

    def test_file_name_cannot_override_identity(self):
        for wrong in ({"build": "192"}, {"version": "1.1"}, {"bundle": "com.example.other"}):
            ipa(self.package, **wrong)
            with self.assertRaisesRegex(ValueError, "expected com.example.planner"):
                self.run_transfer("deliver")
        self.assertEqual(self.actions(), [])

    @unittest.skipUnless(shutil.which("xar"), "Mac installer requires xar")
    def test_renamed_old_mac_installer_is_refused_and_current_one_delivers(self):
        self.package = self.root / "Planner-1.2+193.pkg"
        installer(self.package, "192")
        with self.assertRaisesRegex(ValueError, "192"):
            self.run_transfer("deliver", "osx")
        self.assertEqual(self.actions(), [])
        self.package.unlink()
        installer(self.package)
        self.assertEqual(self.run_transfer("validate", "osx"), 0)
        self.assertEqual(self.run_transfer("deliver", "osx"), 0)
        self.assertEqual(self.actions(), ["--validate-app", "--upload-app"])

    def test_same_build_replacement_requires_successful_revalidation(self):
        ipa(self.package, body=b"first")
        self.assertEqual(self.run_transfer("validate"), 0)
        ipa(self.package, body=b"second")
        with self.assertRaisesRegex(ValueError, "changed after validation"):
            self.run_transfer("deliver")
        with patch.dict(os.environ, {"FAIL_ACTION": "--validate-app"}):
            self.assertNotEqual(self.run_transfer("validate"), 0)
        with self.assertRaisesRegex(ValueError, "changed after validation"):
            self.run_transfer("deliver")
        self.assertEqual(self.run_transfer("validate"), 0)
        self.assertEqual(self.run_transfer("deliver"), 0)
        self.assertEqual(self.actions(), ["--validate-app"] * 3 + ["--upload-app"])

    def test_combined_upload_and_receiptless_delivery_use_one_private_copy(self):
        for mode in ("upload", "deliver"):
            with self.subTest(mode=mode):
                if (self.root / "dist").exists():
                    shutil.rmtree(self.root / "dist")
                self.events.unlink(missing_ok=True)
                ipa(self.package)
                original = hashlib.sha256(self.package.read_bytes()).hexdigest()
                with patch.dict(os.environ, {"REPLACE": str(self.package)}):
                    self.assertEqual(self.run_transfer(mode), 0)
                self.assertEqual(self.events.read_text().splitlines(),
                                 ["--validate-app " + original, "--upload-app " + original])
                self.assertEqual(self.package.read_bytes(), b"replacement")

    def test_retry_after_an_upload_failure_reuses_only_the_validated_artifact(self):
        ipa(self.package)
        with patch.dict(os.environ, {"FAIL_ACTION": "--validate-app"}):
            self.assertNotEqual(self.run_transfer("deliver"), 0)
        with patch.dict(os.environ, {"FAIL_ACTION": "--upload-app"}):
            self.assertNotEqual(self.run_transfer("deliver"), 0)
        self.assertEqual(self.run_transfer("deliver"), 0)
        self.assertEqual(self.actions(), ["--validate-app", "--validate-app", "--upload-app", "--upload-app"])


if __name__ == "__main__":
    unittest.main()
