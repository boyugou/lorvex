"""Refresh or verify the facts used in localized release and download pages."""
from html import unescape
import argparse
import json
import plistlib
import re
import subprocess
from time import time_ns
from pathlib import Path
from urllib.parse import quote

DATA = Path("src/_data/releaseFacts.json")
REPO = "boyugou/lorvex"


def fetch(url):
    return subprocess.check_output(["curl", "-fsSL", "--max-time", "30", "--retry", "2", url])


def released_facts():
    api = f"https://api.github.com/repos/{REPO}"
    latest = json.loads(fetch(f"{api}/releases/latest"))
    tag = latest["tag_name"]
    revision = json.loads(fetch(f"{api}/commits/{quote(tag, safe='')}"))["sha"]
    root = f"https://raw.githubusercontent.com/{REPO}/{revision}/apps/apple"

    def source(path):
        return fetch(f"{root}/{path}").decode()

    project = source("Config/XcodeGen/project.yml")
    version = re.search(r'^    MARKETING_VERSION: "(.*?)"$', project, re.M)[1]
    build = re.search(r'^    CURRENT_PROJECT_VERSION: "(\d+)"$', project, re.M)[1]
    if tag != f"v{version}+{build}":
        raise ValueError(f"{tag} disagrees with version {version} and build {build}")
    locales = plistlib.loads(fetch(f"{root}/Config/LorvexMobileApp-Info.plist"))["CFBundleLocalizations"]
    # During a rollout Apple's cached lookup URL can alternate between two versions.
    # Get a fresh US storefront response before comparing or persisting its metadata.
    lookup = f"https://itunes.apple.com/lookup?id=6794125930&country=us&entity=software&v={time_ns()}"
    listing = json.loads(fetch(lookup))
    app, = (item for item in listing["results"] if item["trackId"] == 6794125930)
    return {
        "version": version, "build": build, "commit": revision,
        "date": latest["published_at"][:10], "url": latest["html_url"],
        "toolCount": len(json.loads(source("script/mcp_tool_manifest.json"))),
        "languageCount": len(set(locales)),
        "macOS": re.search(r"\.macOS\(\.v(\d+(?:_\d+)*)\)", source("Package.swift"))[1].replace("_", "."),
        "iOS": re.search(r'^    iOS: "([\d.]+)"$', project, re.M)[1],
        "watchOS": re.search(r'^    watchOS: "([\d.]+)"$', project, re.M)[1],
        "usStoreVersion": app["version"], "usStoreMinimumOS": app["minimumOsVersion"],
        "usStoreDate": app["currentVersionReleaseDate"][:10],
    }


def verify_pages(facts):
    languages = json.loads(Path("src/_data/languages.json").read_text())
    if len(languages) != facts["languageCount"]:
        raise SystemExit("The number of website languages differs from the released app.")
    for language in languages:
        code = language["code"]
        copy = json.loads(Path(f"src/_data/i18n/{code}.json").read_text())
        pages = Path("_site") / code
        expected = {
            "vision": [copy["vision"]["workflow_1"].replace("{toolCount}", str(facts["toolCount"]))],
            "download": [f'macOS · {facts["version"]} ({facts["build"]})',
                         f'iOS / iPadOS {facts["usStoreMinimumOS"]}+'],
            "changelog": [],
        }
        if "{toolCount}" not in copy["vision"]["workflow_1"] or "{macOS}" not in copy["download"]["direct_note"]:
            raise SystemExit(f"{code}: release numbers must come from releaseFacts.json")
        for release in [facts, *facts["previousReleases"]]:
            key = "v" + release["version"].replace(".", "_") + "_summary"
            expected["changelog"].extend([copy["changelog"][key], release["url"],
                                          f'{release["version"]} ({release["build"]})'])
        for page, strings in expected.items():
            # Translation text may legitimately contain escaped quotation marks.
            html = unescape((pages / page / "index.html").read_text())
            if any(text not in html for text in strings) or "{macOS}" in html or "{toolCount}" in html:
                raise SystemExit(f"{code}/{page}: release facts or translation missing from built page")


if __name__ == "__main__":
    args = argparse.ArgumentParser(description=__doc__)
    args.add_argument("--write", action="store_true")
    options = args.parse_args()
    stored = json.loads(DATA.read_text())
    facts = released_facts()
    previous = stored["previousReleases"]
    if stored["version"] != facts["version"]:
        previous = [{key: stored[key] for key in ("version", "build", "date", "url")}, *previous]
    facts["previousReleases"] = previous
    if options.write:
        DATA.write_text(json.dumps(facts, indent=2) + "\n")
    elif stored != facts:
        changed = ", ".join(key for key in facts if facts[key] != stored.get(key))
        raise SystemExit(f"Website facts changed ({changed}). Run python3 scripts/release-facts.py --write and review the changelog.")
    else:
        verify_pages(facts)
    print(f"Verified release {facts['version']} ({facts['build']}), {facts['toolCount']} MCP tools, "
          f"{facts['languageCount']} locales and US App Store {facts['usStoreVersion']}.")
