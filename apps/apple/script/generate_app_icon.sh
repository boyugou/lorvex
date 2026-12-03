#!/usr/bin/env bash
# Export the README preview and the full-resolution legacy Finder icon.
set -euo pipefail
cd "$(dirname "$0")/../Resources/AppIcon"
manifest=exports.sha256
fingerprint() {
  LC_ALL=C shasum -a 256 AppIcon.icon/icon.json AppIcon.icon/Assets/*.svg preview.png LorvexAppIcon.icns
}
if [[ "${1:-}" == --check ]]; then
  if ! fingerprint | cmp -s - "$manifest"; then
    echo "Icon artwork or exports changed. Run apps/apple/script/generate_app_icon.sh." >&2
    exit 1
  fi
  exit 0
fi
[[ $# == 0 ]] || { echo "usage: generate_app_icon.sh [--check]" >&2; exit 2; }
scratch=$(mktemp -d)
trap 'rm -rf "$scratch"' EXIT
ictool="$(dirname "$(xcode-select -p)")/Applications/Icon Composer.app/Contents/Executables/ictool"
"$ictool" AppIcon.icon --export-image --output-file "$scratch/body.png" \
  --platform macOS --rendition Default --width 824 --height 824 --scale 1
# Icon Composer exports edge to edge. Finder's legacy bitmap uses a centered
# 824-point body on a 1024-point transparent canvas, matching the system icons.
uv run --no-project --with pillow python - "$scratch" <<'PY'
from pathlib import Path
from sys import argv
from PIL import Image

scratch = Path(argv[1])
canvas = Image.new("RGBA", (1024, 1024))
with Image.open(scratch / "body.png") as body:
    canvas.alpha_composite(body.convert("RGBA"), (100, 100))
canvas.save(scratch / "preview.png")
iconset = scratch / "Lorvex.iconset"
iconset.mkdir()
for points in (16, 32, 128, 256, 512):
    for scale in (1, 2):
        pixels = points * scale
        suffix = "@2x" if scale == 2 else ""
        canvas.resize((pixels, pixels), Image.Resampling.LANCZOS).save(iconset / f"icon_{points}x{points}{suffix}.png")
PY
iconutil -c icns "$scratch/Lorvex.iconset" -o "$scratch/LorvexAppIcon.icns"
mv "$scratch/preview.png" preview.png
mv "$scratch/LorvexAppIcon.icns" LorvexAppIcon.icns
fingerprint > "$manifest"
