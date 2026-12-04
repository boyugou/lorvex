from __future__ import annotations

import hashlib
import json
import os
import subprocess
import tempfile
import unittest
from pathlib import Path
from unittest.mock import patch

import github_release as release

REPO = "github.com/example/lorvex"


def published_record(tag: str, sha: str) -> dict:
    checksum_sha = hashlib.sha256(f"{sha}  {release.ASSET_DMG}\n".encode()).hexdigest()
    return {
        "tagName": tag, "isDraft": False, "isPrerelease": False,
        "url": "https://example.com/release",
        "assets": [
            {"name": release.ASSET_DMG, "digest": f"sha256:{sha}", "state": "uploaded"},
            {"name": release.ASSET_SHA, "digest": f"sha256:{checksum_sha}", "state": "uploaded"},
        ],
    }


class GitHubReleaseTests(unittest.TestCase):
    def test_receipt_keeps_the_packaged_commit_after_another_same_build_commit(self) -> None:
        with tempfile.TemporaryDirectory() as name:
            repo = Path(name)
            def git(*args: str) -> str:
                return subprocess.check_output(["git", "-c", "user.name=Fixture", "-c", "user.email=fixture",
                    "-c", "commit.gpgsign=false", "-c", "core.hooksPath=/dev/null", *args],
                    cwd=repo, text=True).strip()
            git("init", "--quiet")
            metadata = repo / "apps/apple/script/app_metadata.sh"
            metadata.parent.mkdir(parents=True)
            metadata.write_text('MARKETING_VERSION="1.0.0"\nBUILD_VERSION="145"\nMIN_SYSTEM_VERSION="15.0"\n')
            git("add", ".")
            git("commit", "-qm", "Build 145")
            git("commit", "-q", "--allow-empty", "-m", "Fix the shipped build")
            shipped = git("rev-parse", "HEAD")
            git("commit", "-q", "--allow-empty", "-m", "Next change on main")
            dmg = repo / "Lorvex-macOS-1.0.0+145-arm64.dmg"
            dmg.write_bytes(b"packaged bytes")
            sha = release.sha256_of(dmg)
            folder = repo / "release-evidence" / dmg.stem
            folder.mkdir(parents=True)
            with patch.object(release, "REPO_ROOT", repo):
                with self.assertRaisesRegex(SystemExit, "no packaging receipt"):
                    release.build_commit(dmg, sha, None)
                self.assertEqual(release.build_commit(dmg, sha, shipped), shipped)
                self.assertEqual(release.source_minimum_macos(shipped, "1.0.0", 145), "15.0")
                with self.assertRaisesRegex(SystemExit, "does not declare"):
                    release.source_minimum_macos(shipped, "1.0.0", 146)
                for receipt in ("build-source.json", "release-evidence.json"):
                    path = folder / receipt
                    path.write_text(json.dumps({"gitCommit": shipped, "artifact": {"sha256": sha}}))
                    self.assertEqual(release.build_commit(dmg, sha, None), shipped)
                    with self.assertRaisesRegex(SystemExit, "different DMG checksum"):
                        release.build_commit(dmg, "0" * 64, None)
                    with self.assertRaisesRegex(SystemExit, "source commit disagrees"):
                        release.build_commit(dmg, sha, git("rev-parse", "HEAD"))
                    path.unlink()

    def test_publish_reuses_only_tags_that_point_to_the_packaged_source(self) -> None:
        source = "a" * 40
        other = "b" * 40
        ref = "refs/tags/v1.0.0+145"
        with tempfile.TemporaryDirectory() as name:
            root = Path(name)
            dmg = root / "fixture.dmg"
            dmg.write_bytes(b"test image")
            notes = root / "notes.md"
            notes.write_text(f"{release.sha256_of(dmg)}\nBuilt from commit `{source[:8]}`.\n")
            for tags, latest, should_publish, should_push in (
                ("", None, True, True),
                ("", "v1.0.0+144", True, True),
                ("", "v1.0.0+146", False, False),
                (f"{source}\t{ref}", None, True, False),
                (f"{other}\t{ref}\n{source}\t{ref}^{{}}", None, True, False),
                (f"{other}\t{ref}", None, False, False),
            ):
                with self.subTest(tags=tags, latest=latest):
                    calls = []
                    def record(command: list[str], **kwargs: object) -> str:
                        calls.append(command)
                        if command[:3] == ["gh", "release", "list"]:
                            return "v1.0.0+144"
                        if command[:3] == ["gh", "release", "view"]:
                            if command[3] == "--repo" and latest is not None:
                                return json.dumps(published_record(latest, release.sha256_of(dmg)))
                            if any(call[:3] == ["gh", "release", "create"] for call in calls):
                                return json.dumps(published_record("v1.0.0+145", release.sha256_of(dmg)))
                            raise subprocess.CalledProcessError(1, command, stderr="release not found\n")
                        return tags if command[:2] == ["git", "ls-remote"] else ""
                    with (
                        patch.object(release, "run", side_effect=record),
                        patch.object(release, "dmg_for_build", return_value=(dmg, "1.0.0")),
                        patch.object(release, "build_commit", return_value=source),
                        patch.object(release, "source_minimum_macos", return_value="15.0"),
                        patch.object(release, "verify_dmg"),
                        patch.object(release, "release_repository", return_value=REPO),
                    ):
                        if should_publish:
                            self.assertEqual(release.command_publish(145, notes, False), 0)
                        else:
                            with self.assertRaisesRegex(SystemExit, "existing tag|is latest"):
                                release.command_publish(145, notes, False)
                    self.assertEqual(["git", "push", "origin", f"{source}:{ref}"] in calls, should_push)
                    self.assertEqual(any(cmd[:3] == ["gh", "release", "create"] for cmd in calls), should_publish)
                    self.assertFalse(any(cmd[:3] == ["gh", "release", "delete"] for cmd in calls))
                    for cmd in calls:
                        if cmd[0] == "gh":
                            self.assertEqual(cmd[cmd.index("--repo") + 1], REPO)

    def test_retry_verifies_the_published_assets_without_mutation(self) -> None:
        source = "a" * 40
        tag = "v1.0.0+145"
        with tempfile.TemporaryDirectory() as name:
            root = Path(name)
            dmg = root / "fixture.dmg"
            dmg.write_bytes(b"test image")
            sha = release.sha256_of(dmg)
            notes = root / "notes.md"
            notes.write_text(f"{sha}\nBuilt from commit `{source[:8]}`.\n")
            for damaged_checksum in (False, True):
                with self.subTest(damaged_checksum=damaged_checksum):
                    remote = published_record(tag, sha)
                    if damaged_checksum:
                        remote["assets"][1]["digest"] = f"sha256:{sha}"

                    def read_remote(command: list[str], **kwargs: object) -> str:
                        match command[:3]:
                            case ["git", "ls-remote", "origin"]:
                                return f"{source}\trefs/tags/{tag}"
                            case ["gh", "release", "view"]:
                                return json.dumps(remote)
                            case _:
                                self.fail(f"unexpected command: {command}")

                    with (
                        patch.object(release, "run", side_effect=read_remote),
                        patch.object(release, "dmg_for_build", return_value=(dmg, "1.0.0")),
                        patch.object(release, "build_commit", return_value=source),
                        patch.object(release, "source_minimum_macos", return_value="15.0"),
                        patch.object(release, "verify_dmg"),
                        patch.object(release, "release_repository", return_value=REPO),
                    ):
                        if damaged_checksum:
                            with self.assertRaisesRegex(SystemExit, "checksum|SHA-256"):
                                release.command_publish(145, notes, False)
                        else:
                            self.assertEqual(release.command_publish(145, notes, False), 0)

    def test_dmg_for_build_finds_the_one_dmg_of_that_build(self) -> None:
        with tempfile.TemporaryDirectory() as name:
            dist = Path(name)
            for file in [
                "Lorvex-macOS-1.0.0+132-arm64.dmg",
                "Lorvex-macOS-1.0.0+133-arm64.dmg",
                "Lorvex-macOS-1.0.0+133-arm64.dmg.sha256",
                "Lorvex-macOS-MAS-1.0.0+133.pkg",
            ]:
                (dist / file).write_bytes(b"x")
            path, version = release.dmg_for_build(133, dist)
            self.assertEqual(path.name, "Lorvex-macOS-1.0.0+133-arm64.dmg")
            self.assertEqual(version, "1.0.0")
            with self.assertRaises(SystemExit):
                release.dmg_for_build(134, dist)

    def test_publish_passes_an_absolute_notes_path_to_github(self) -> None:
        with tempfile.TemporaryDirectory() as name:
            root = Path(name)
            dmg = root / "fixture.dmg"
            dmg.write_bytes(b"fixture")
            notes = root / "notes.md"
            source_commit = "a" * 40
            notes.write_text(f"Changes\n{release.sha256_of(dmg)}\nBuilt from commit `{source_commit[:7]}`.\n")
            relative_notes = Path(os.path.relpath(notes))
            created = []

            def github(command: list[str], **kwargs: object) -> str:
                if command[:3] == ["gh", "release", "view"]:
                    if created:
                        return json.dumps(published_record("v1.0.0+145", release.sha256_of(dmg)))
                    raise subprocess.CalledProcessError(1, command, stderr="release not found\n")
                if command[:3] == ["gh", "release", "create"]:
                    passed_notes = Path(command[command.index("--notes-file") + 1])
                    self.assertTrue(passed_notes.is_absolute())
                    self.assertEqual(passed_notes, notes.resolve())
                    self.assertIn("--verify-tag", command)
                    created.append(command)
                return ""

            with (
                patch.object(release, "dmg_for_build", return_value=(dmg, "1.0.0")),
                patch.object(release, "build_commit", return_value=source_commit),
                patch.object(release, "verify_dmg"),
                patch.object(release, "source_minimum_macos", return_value="15.0"),
                patch.object(release, "run", side_effect=github),
                patch.object(release, "release_repository", return_value=REPO),
            ):
                self.assertEqual(release.command_publish(145, relative_notes, False), 0)
            self.assertEqual(len(created), 1)

    def test_dmg_for_build_refuses_two_dmgs_of_one_build(self) -> None:
        with tempfile.TemporaryDirectory() as name:
            dist = Path(name)
            (dist / "Lorvex-macOS-1.0.0+133-arm64.dmg").write_bytes(b"x")
            (dist / "Lorvex-macOS-1.1.0+133-arm64.dmg").write_bytes(b"y")
            with self.assertRaises(SystemExit):
                release.dmg_for_build(133, dist)

    def test_notes_problems_names_what_is_missing(self) -> None:
        sha = "a" * 64
        good = f"changes\nshould print `{sha}`.\nBuilt from commit `abc1234`.\n"
        self.assertEqual(release.notes_problems(good, sha, "abc1234"), [])
        self.assertEqual(
            len(release.notes_problems(f"{release.PLACEHOLDER}\n{good}", sha, "abc1234")), 1
        )
        self.assertEqual(len(release.notes_problems("changes only", sha, "abc1234")), 2)
        self.assertEqual(len(release.notes_problems(good + "ask a@b.c\n", sha, "abc1234")), 1)
        # A lone @ (the character a CSV note names) and a link are not addresses.
        self.assertEqual(release.notes_problems(good + "starts with `@`\n", sha, "abc1234"), [])
        self.assertEqual(
            release.notes_problems(good + "https://example.com/a@b\n", sha, "abc1234"), []
        )

    def test_release_lookup_distinguishes_absence_from_a_failed_query(self) -> None:
        missing = subprocess.CalledProcessError(1, "gh", stderr="release not found\n")
        with patch.object(release, "run", side_effect=missing):
            self.assertIsNone(release.release_record(REPO, "v1.0.0+133"))
        denied = subprocess.CalledProcessError(1, "gh", stderr="HTTP 403: rate limit exceeded")
        with patch.object(release, "run", side_effect=denied):
            with self.assertRaises(subprocess.CalledProcessError) as raised:
                release.release_record(REPO, "v1.0.0+133")
            self.assertIs(raised.exception, denied)

    def test_release_repository_requires_fetch_and_push_to_match(self) -> None:
        fetch = "https://github.com/Example/Lorvex.git"
        with patch.object(release, "run", side_effect=[fetch, "github.com:example/lorvex.git"]):
            self.assertEqual(release.release_repository(), REPO)
        with patch.object(release, "run", side_effect=[fetch, "github.com:someone/lorvex.git"]):
            with self.assertRaisesRegex(SystemExit, "fetch and push"):
                release.release_repository()

    def test_notes_name_the_previous_tag_even_across_version_trains(self) -> None:
        tags = ["v1.0.1+196", "v1.0.1+197", "v1.0.2+198", "v1.0.2+notes", "latest+197"]
        self.assertEqual(release.changes_since(198, tags), " since 1.0.1 (197)")
        self.assertEqual(release.changes_since(199, tags), " since 1.0.2 (198)")
        self.assertEqual(release.changes_since(196, tags), "")

    def test_the_notes_skeleton_is_complete_but_marked_unfinished(self) -> None:
        sha = "b" * 64
        skeleton = release.NOTES_TEMPLATE.format(
            version="1.0.0",
            build=133,
            since=" since 1.0.0 (132)",
            placeholder=release.PLACEHOLDER,
            minimum_macos="15.0",
            dmg=release.ASSET_DMG,
            sha=sha,
            commit="abc1234",
        )
        self.assertIn("(132)", skeleton)
        self.assertIn("macOS 15.0 or later", skeleton)
        self.assertIn(sha, skeleton)
        self.assertEqual(
            release.notes_problems(skeleton, sha, "abc1234"), ["the notes still hold the WHAT CHANGED marker"]
        )


if __name__ == "__main__":
    unittest.main()
