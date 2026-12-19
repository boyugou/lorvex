"""Exercise the style gate without fetching dependencies or changing the checkout."""
from pathlib import Path
import subprocess
import tempfile
import unittest
from unittest.mock import patch

import swift_style as style


class SwiftStyleTests(unittest.TestCase):
    def test_format_covers_both_packages_but_excludes_released_backup_sources(self):
        paths = set(style.layout_paths(style.ROOT))
        self.assertFalse(paths & style.REQUIRED_FROZEN_FILES)
        for package in ("", "core/"):
            self.assertIn(package + "Package.swift", paths)
            for tree in ("Sources/", "Tests/"):
                self.assertTrue(any(p.startswith(package + tree) for p in paths))
        self.assertTrue(all(path.endswith(".swift") for path in paths))

    def test_check_is_read_only_and_uses_the_same_files_as_fix(self):
        with patch.object(style, "swiftlint", return_value=Path("swiftlint")), \
                patch.object(style.subprocess, "run") as run:
            style.check(fix=False)
            lint, swiftlint = [call.args[0] for call in run.call_args_list]
            self.assertEqual(lint[:4], ["swift", "format", "lint", "--strict"])
            self.assertEqual(swiftlint[-2:], ["Sources", "core/Sources"])
            self.assertIn("--strict", swiftlint)
            run.reset_mock()
            style.check(fix=True)
            fix, recheck, relint = [call.args[0] for call in run.call_args_list]
            self.assertEqual(fix, ["swift", "format", "--in-place", *lint[4:]])
            self.assertEqual((lint, swiftlint), (recheck, relint))

    def test_rejects_corrupt_cache_and_download_before_running_either(self):
        def bad_download(command, **kwargs):
            Path(command[command.index("-o") + 1]).write_bytes(b"broken release")

        with tempfile.TemporaryDirectory() as directory:
            cache = Path(directory)
            binary = cache / style.VERSION / "swiftlint"
            binary.parent.mkdir()
            binary.write_bytes(b"bad cache")
            with patch.object(style.subprocess, "run", side_effect=bad_download) as run:
                with self.assertRaisesRegex(ValueError, "archive checksum"):
                    style.swiftlint(cache)
                self.assertEqual(run.call_count, 1)
                self.assertEqual(binary.read_bytes(), b"bad cache")

    def test_format_fixes_spacing_without_rewriting_the_api_or_literals(self):
        example = "private extension Sample { func read(){let total=1000000} }\n"
        command = ["swift", "format", "--configuration", ".swift-format", "-"]
        formatted = subprocess.run(command, cwd=style.ROOT, input=example, text=True,
                                   stdout=subprocess.PIPE, check=True).stdout
        self.assertIn("private extension Sample", formatted)
        self.assertIn("let total = 1000000", formatted)
