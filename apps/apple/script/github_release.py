#!/usr/bin/env python3
"""Cuts the GitHub release for a notarized DMG build, the way docs/release.md describes.

    script/github_release.py notes <build> > notes.md     # a skeleton, to fill in
    script/github_release.py publish <build> notes.md [--dry-run]

`notes` prints release notes in the shape of the existing releases, with the SHA-256 of the
DMG in `dist/` and the packaged source commit filled in, and a marked place for
what changed. `publish` checks the DMG (its checksum file, Apple's notarization verdict, its
staple), refuses notes that still hold the marker or miss the checksum or commit, copies the
DMG and checksum under the two names every release uses, and creates the release
`v<version>+<build>` at the build's commit with `--latest`. It verifies both public asset
digests after creation and on repeat runs. Older release pages remain available.

Run it from anywhere inside the repository after `script/package_dmg.sh` has written the DMG.
`--dry-run` does every check and prints what it would do without touching GitHub.
"""

from __future__ import annotations

import argparse
import hashlib
import json
import re
import shutil
import subprocess
import sys
import tempfile
from pathlib import Path
from urllib.parse import urlsplit

APP_DIR = Path(__file__).resolve().parent.parent
DIST = APP_DIR / "dist"
REPO_ROOT = APP_DIR.parents[1]
PLACEHOLDER = "<!-- WHAT CHANGED: replace this line with the bullets, then delete the marker -->"
DMG_PATTERN = re.compile(r"^Lorvex-macOS-(\d+\.\d+\.\d+)\+(\d+)-arm64\.dmg$")
RELEASE_TAG_PATTERN = re.compile(r"v(\d+\.\d+\.\d+)\+(\d+)")
ASSET_DMG = "Lorvex-macOS-arm64.dmg"
ASSET_SHA = "Lorvex-macOS-arm64.dmg.sha256"

NOTES_TEMPLATE = """\
Lorvex for Mac, built from the same source as the TestFlight build {version} ({build}).

## Install

1. Download `{dmg}` below.
2. Open it and drag Lorvex to Applications.

Requires a Mac with Apple silicon and macOS {minimum_macos} or later. The app is signed with a Developer ID certificate and notarized by Apple.

## What changed{since}

{placeholder}

## Good to know

- **Sync:** this build syncs through your iCloud account with Lorvex on your iPhone, iPad, and other Macs.
- **Updates:** this build does not update itself. New builds are posted on this releases page.
- **AI assistant:** connect Claude or another MCP client from **Settings → Assistant**; see the [MCP setup guide](https://github.com/boyugou/lorvex/blob/main/apps/apple/docs/setup/ASSISTANT_MCP_SETUP.md).

## Verify the download

```
shasum -a 256 {dmg}
```

should print `{sha}`.

Built from commit `{commit}`.
"""


def dmg_for_build(build: int, dist: Path = DIST) -> tuple[Path, str]:
    """The DMG `package_dmg.sh` wrote for `build`, and its marketing version."""
    matches = []
    for path in sorted(dist.glob("Lorvex-macOS-*-arm64.dmg")):
        found = DMG_PATTERN.match(path.name)
        if found and int(found.group(2)) == build:
            matches.append((path, found.group(1)))
    if len(matches) != 1:
        raise SystemExit(
            f"expected exactly one DMG for build {build} in {dist}, found {[p.name for p, _ in matches]}"
        )
    return matches[0]


def sha256_of(path: Path) -> str:
    digest = hashlib.sha256()
    with path.open("rb") as handle:
        for chunk in iter(lambda: handle.read(1 << 20), b""):
            digest.update(chunk)
    return digest.hexdigest()


def notes_problems(notes: str, sha: str, commit: str) -> list[str]:
    """What is wrong with release notes before they are published."""
    problems = []
    if PLACEHOLDER in notes or "WHAT CHANGED" in notes:
        problems.append("the notes still hold the WHAT CHANGED marker")
    if sha not in notes:
        problems.append("the notes do not carry the DMG's SHA-256")
    sources = re.findall(r"^Built from commit `([0-9a-f]{7,40})`\.$", notes, re.MULTILINE)
    if len(sources) != 1 or not commit.startswith(sources[0]):
        problems.append(f"the notes do not name the build commit {commit[:7]}")
    if re.search(r"[\w.+-]+@[\w-]+\.[\w.-]+", re.sub(r"https?://\S+", "", notes)):
        problems.append("the notes contain an email address")
    return problems


def run(command: list[str], *, capture: bool = True, check: bool = True) -> str:
    result = subprocess.run(
        command, cwd=REPO_ROOT, check=check, capture_output=capture, text=True
    )
    return result.stdout.strip() if capture else ""


def build_commit(dmg: Path, sha: str, legacy_commit: str | None) -> str:
    """Resolve the packaging receipt against both the image and its Git tree."""
    evidence = dmg.parent / "release-evidence" / dmg.stem
    commit = legacy_commit
    for name in ("release-evidence.json", "build-source.json"):
        path = evidence / name
        if not path.exists():
            continue
        try:
            receipt = json.loads(path.read_text())
            recorded_commit = receipt["gitCommit"]
            recorded_sha = receipt["artifact"]["sha256"]
        except (OSError, ValueError, KeyError, TypeError) as error:
            raise SystemExit(f"invalid packaging receipt {path}: {error}") from error
        if recorded_sha != sha:
            raise SystemExit(f"{path} describes a different DMG checksum")
        if commit is not None and recorded_commit != commit:
            raise SystemExit(f"source commit disagrees with {path}")
        commit = recorded_commit
        if not isinstance(commit, str):
            raise SystemExit(f"invalid source commit in {path}")
    if commit is None:
        raise SystemExit(f"no packaging receipt for {dmg.name}; for a legacy DMG supply its verified --source-commit")
    if not re.fullmatch(r"[0-9a-f]{40}", commit) or run(["git", "cat-file", "-t", commit], check=False) != "commit":
        raise SystemExit("the packaged source must be a full Git commit ID in this checkout")
    return commit


def source_minimum_macos(commit: str, version: str, build: int) -> str:
    source = run(["git", "show", f"{commit}:apps/apple/script/app_metadata.sh"])
    values = dict(re.findall(r'^([A-Z_]+)="([^"]+)"$', source, re.MULTILINE))
    if (values.get("MARKETING_VERSION"), values.get("BUILD_VERSION")) != (version, str(build)):
        raise SystemExit(f"commit {commit} does not declare version {version} build {build}")
    if not re.fullmatch(r"[0-9.]+", values.get("MIN_SYSTEM_VERSION", "")):
        raise SystemExit(f"could not read the minimum macOS version for build {build}")
    return values["MIN_SYSTEM_VERSION"]


def previous_release_suffix(build: int) -> str:
    """Use the release's actual version when build numbers cross version trains."""
    local = run(["git", "tag", "--list", "v*+*"]).splitlines()
    remote = run(["git", "ls-remote", "--tags", "--refs", "origin", "v*+*"], check=False).splitlines()
    return changes_since(build, local + [line.split("refs/tags/")[-1] for line in remote])


def changes_since(build: int, tags: list[str]) -> str:
    earlier = []
    for tag in tags:
        match = RELEASE_TAG_PATTERN.fullmatch(tag)
        if match and int(match[2]) < build:
            earlier.append((int(match[2]), match[1]))
    if not earlier:
        return ""
    number, version = max(earlier)
    return f" since {version} ({number})"


def command_notes(build: int, legacy_commit: str | None = None) -> int:
    dmg, version = dmg_for_build(build)
    sha = sha256_of(dmg)
    commit = build_commit(dmg, sha, legacy_commit)
    minimum_macos = source_minimum_macos(commit, version, build)
    sys.stdout.write(
        NOTES_TEMPLATE.format(
            version=version,
            build=build,
            since=previous_release_suffix(build),
            placeholder=PLACEHOLDER,
            minimum_macos=minimum_macos,
            dmg=ASSET_DMG,
            sha=sha,
            commit=commit[:7],
        )
    )
    return 0


def verify_dmg(dmg: Path, sha: str) -> None:
    recorded = dmg.with_name(dmg.name + ".sha256")
    if recorded.exists() and recorded.read_text().split()[0] != sha:
        raise SystemExit(f"{recorded.name} does not match the DMG it sits beside")
    verdict = subprocess.run(
        ["spctl", "-a", "-t", "open", "--context", "context:primary-signature", "-v", str(dmg)],
        capture_output=True,
        text=True,
    )
    if verdict.returncode != 0 or "Notarized Developer ID" not in verdict.stderr + verdict.stdout:
        raise SystemExit(f"Gatekeeper does not accept {dmg.name} as a notarized Developer ID image")
    stapled = subprocess.run(["xcrun", "stapler", "validate", str(dmg)], capture_output=True, text=True)
    if stapled.returncode != 0:
        raise SystemExit(f"{dmg.name} has no valid notarization ticket stapled to it")


def github_repository(url: str) -> str:
    if "://" not in url:
        host, _, path = url.partition(":")
        url = f"ssh://{host}/{path}"
    parts = urlsplit(url)
    repo = parts.path.strip("/").removesuffix(".git")
    host = parts.hostname
    if parts.scheme == "ssh" and host == "ssh.github.com":
        host = "github.com"
    if (
        parts.scheme not in {"https", "http", "ssh", "git"}
        or host != "github.com"
        or not re.fullmatch(r"[\w.-]+/[\w.-]+", repo, flags=re.ASCII)
    ):
        raise SystemExit("origin must identify a GitHub repository")
    return f"{host}/{repo.lower()}"


def release_repository() -> str:
    fetch = run(["git", "remote", "get-url", "--all", "origin"]).splitlines()
    push = run(["git", "remote", "get-url", "--push", "--all", "origin"]).splitlines()
    targets = {github_repository(url) for url in fetch + push}
    if len(targets) != 1:
        raise SystemExit("origin fetch and push must identify the same GitHub repository")
    return targets.pop()


def release_record(repo: str, tag: str | None = None) -> dict | None:
    """Distinguish an absent release from a failed lookup."""
    command = ["gh", "release", "view"]
    if tag is not None:
        command.append(tag)
    command.extend(["--repo", repo, "--json", "tagName,isDraft,isPrerelease,assets,url"])
    try:
        result = run(command)
    except subprocess.CalledProcessError as error:
        if error.returncode == 1 and error.stderr.strip() in {"release not found", "no releases found"}:
            return None
        raise
    return json.loads(result)


def verify_published_release(tag: str, release: dict, sha: str, checksum: bytes) -> str:
    if release["tagName"] != tag or release["isDraft"] or release["isPrerelease"]:
        raise SystemExit(f"{tag} is not a published stable release")
    uploaded = {asset["name"]: asset.get("digest") for asset in release["assets"] if asset["state"] == "uploaded"}
    expected = {ASSET_DMG: sha, ASSET_SHA: hashlib.sha256(checksum).hexdigest()}
    for name, digest in expected.items():
        if uploaded.get(name) != f"sha256:{digest}":
            raise SystemExit(f"{tag} has a missing or different SHA-256 for {name}; review its assets before retrying")
    return release["url"]


def command_publish(build: int, notes_path: Path, dry_run: bool, legacy_commit: str | None = None) -> int:
    # gh runs from the repository root, while callers may invoke this script
    # from apps/apple. Preserve the notes file the caller actually selected.
    notes_path = notes_path.resolve(strict=True)
    dmg, version = dmg_for_build(build)
    sha = sha256_of(dmg)
    commit = build_commit(dmg, sha, legacy_commit)
    source_minimum_macos(commit, version, build)
    notes = notes_path.read_text(encoding="utf-8")
    problems = notes_problems(notes, sha, commit)
    if problems:
        raise SystemExit("not publishing: " + "; ".join(problems))
    verify_dmg(dmg, sha)

    repo = release_repository()
    tag = f"v{version}+{build}"
    # An annotated tag resolves to its peeled commit on the second line of ls-remote.
    ref = f"refs/tags/{tag}"
    remote_tags = {}
    for line in run(["git", "ls-remote", "origin", ref, ref + "^{}"]).splitlines():
        oid, name = line.split()
        remote_tags[name] = oid
    tagged = remote_tags.get(ref + "^{}", remote_tags.get(ref))
    if tagged is not None and tagged != commit:
        raise SystemExit(f"existing tag {tag} points to {tagged}, expected {commit}")

    checksum = f"{sha}  {ASSET_DMG}\n".encode("ascii")
    existing = release_record(repo, tag)
    if existing is not None:
        if tagged is None:
            raise SystemExit(f"{tag} already has a release but its Git tag is missing")
        url = verify_published_release(tag, existing, sha, checksum)
        print(f"verified existing release {url}")
        return 0

    latest = release_record(repo)
    if latest is not None:
        latest_tag = latest["tagName"]
        latest_build = RELEASE_TAG_PATTERN.fullmatch(latest_tag)
        if latest_build is None or int(latest_build[2]) >= build:
            raise SystemExit(f"cannot publish {tag} as latest while {latest_tag} is latest")

    with tempfile.TemporaryDirectory() as staging_name:
        staging = Path(staging_name)
        shutil.copyfile(dmg, staging / ASSET_DMG)
        if sha256_of(staging / ASSET_DMG) != sha:
            raise SystemExit("the DMG changed during release staging")
        (staging / ASSET_SHA).write_bytes(checksum)
        create = [
            "gh", "release", "create", tag, "--repo", repo,
            "--verify-tag",
            "--title", f"Lorvex {version} ({build})",
            "--notes-file", str(notes_path),
            "--latest",
            str(staging / ASSET_DMG), str(staging / ASSET_SHA),
        ]
        print(f"release {tag} at {commit[:7]}; sha256 {sha[:12]}...")
        if tagged is None:
            push_tag = ["git", "push", "origin", f"{commit}:{ref}"]
            if dry_run:
                print("dry run: " + " ".join(push_tag))
            else:
                run(push_tag, capture=False)
        if dry_run:
            print("dry run: " + " ".join(create))
            return 0
        run(create, capture=False)
    published = release_record(repo, tag)
    if published is None:
        raise SystemExit(f"could not read back GitHub release {tag}")
    print(verify_published_release(tag, published, sha, checksum))
    return 0


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    commands = parser.add_subparsers(dest="command", required=True)
    notes = commands.add_parser("notes", help="print a skeleton of the release notes")
    notes.add_argument("build", type=int)
    publish = commands.add_parser("publish", help="publish a release or verify an existing one")
    publish.add_argument("build", type=int)
    publish.add_argument("notes", type=Path)
    publish.add_argument("--dry-run", action="store_true")
    for command in (notes, publish):
        command.add_argument("--source-commit", help="verified full source SHA for a legacy DMG without a receipt")
    arguments = parser.parse_args()
    if arguments.command == "notes":
        return command_notes(arguments.build, arguments.source_commit)
    return command_publish(arguments.build, arguments.notes, arguments.dry_run, arguments.source_commit)


if __name__ == "__main__":
    sys.exit(main())
