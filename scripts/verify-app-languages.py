"""Compare the site with the installable app's CFBundleLocalizations on main."""
import json
from pathlib import Path
import plistlib
import subprocess
import sys

url = "https://raw.githubusercontent.com/boyugou/lorvex/main/apps/apple/Config/LorvexMobileApp-Info.plist"
manifest = subprocess.check_output(["curl", "--fail", "--silent", "--show-error",
                                    "--max-time", "20", "--retry", "2", url])
app = set(plistlib.loads(manifest)["CFBundleLocalizations"])
registry = json.loads(Path("src/_data/languages.json").read_text())
site = {entry["code"] for entry in registry}
if app != site or len(site) != len(registry):
    sys.exit(f"Locale mismatch: missing {sorted(app - site)}, extra {sorted(site - app)}, "
             f"{len(registry) - len(site)} duplicate entries")
print(f"App and site agree on {len(site)} locales.")
