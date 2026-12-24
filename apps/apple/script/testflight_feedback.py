#!/usr/bin/env -S uv run --quiet --script
# /// script
# requires-python = ">=3.11"
# dependencies = ["pyjwt", "cryptography"]
# ///
"""Lists the feedback TestFlight testers sent for Lorvex and saves its screenshots.

A tester sends feedback by sharing a screenshot with TestFlight or from the app's page
there. The script prints, for each one, the date, device, OS, build and the tester's
words, and writes the screenshots to <out-dir>/feedback-<date>-<id>-<number>.png.
Apple's links to the screenshots expire, so read them while they are there.

    uv run script/testflight_feedback.py <out-dir>

Reads the key as testflight_crashes.py does. Read-only: it does not ask App Store
Connect for a tester's name or address. What testers wrote and photographed is
private: keep <out-dir> outside the repository.
"""

import os
import sys
import urllib.parse
import urllib.request

from testflight_crashes import BUNDLE_ID, get

FIELDS = "createdDate,comment,deviceModel,osVersion,appPlatform,locale,screenshots,build"


def main() -> int:
    if len(sys.argv) != 2:
        print(__doc__)
        return 2
    out_dir = sys.argv[1]
    for name in ("ASC_KEY_ID", "ASC_ISSUER_ID", "ASC_KEY_PATH"):
        if not os.environ.get(name):
            print(f"{name} is not set")
            return 2

    status, body = get(f"/v1/apps?filter[bundleId]={BUNDLE_ID}&fields[apps]=name")
    if status != 200 or not body.get("data"):
        print(f"cannot find the app: HTTP {status}")
        return 1
    app_id = body["data"][0]["id"]

    query = urllib.parse.urlencode(
        {
            "limit": 200,
            "sort": "-createdDate",
            "include": "build",
            "fields[builds]": "version",
            "fields[betaFeedbackScreenshotSubmissions]": FIELDS,
        }
    )
    status, body = get(f"/v1/apps/{app_id}/betaFeedbackScreenshotSubmissions?{query}")
    if status != 200:
        print(f"feedback: HTTP {status}")
        for error in body.get("errors", []):
            print(f"  {error.get('detail')}")
        return 1
    build_numbers = {
        included["id"]: included["attributes"].get("version")
        for included in body.get("included", [])
        if included.get("type") == "builds"
    }
    submissions = body.get("data", [])
    print(f"{len(submissions)} feedback submission(s)")
    os.makedirs(out_dir, exist_ok=True)

    for item in submissions:
        attrs = item["attributes"]
        created = str(attrs.get("createdDate"))[:19]
        build_id = ((item.get("relationships") or {}).get("build") or {}).get("data") or {}
        print(
            f"\n- {created}  build {build_numbers.get(build_id.get('id'), '?')}"
            f"  {attrs.get('deviceModel')}  OS {attrs.get('osVersion')}  {attrs.get('appPlatform')}"
            f"  {attrs.get('locale')}"
        )
        print(f"  {attrs.get('comment') or '(no words)'}")
        for number, shot in enumerate(attrs.get("screenshots") or [], 1):
            name = f"feedback-{created[:10]}-{item['id'][:8]}-{number}.png"
            try:
                with urllib.request.urlopen(shot["url"], timeout=60) as response:
                    data = response.read()
            except (OSError, KeyError) as error:
                print(f"  screenshot {number} is not available: {error}")
                continue
            with open(os.path.join(out_dir, name), "wb") as handle:
                handle.write(data)
            print(f"  {name}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
