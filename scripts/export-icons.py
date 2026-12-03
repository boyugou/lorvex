#!/usr/bin/env python3
"""Export the site's tab, sharing and touch icons from Lorvex's AppIcon.icon."""
# /// script
# requires-python = ">=3.10"
# dependencies = ["pillow"]
# ///
import argparse
import json
from pathlib import Path
import subprocess
import tempfile
from xml.etree import ElementTree as ET

from PIL import Image

parser = argparse.ArgumentParser(description=__doc__)
parser.add_argument("document", type=Path, help="AppIcon.icon in the app source checkout")
doc = parser.parse_args().document.resolve()
public = Path(__file__).resolve().parents[1] / "public"
spec = json.loads((doc / "icon.json").read_text())
color = spec["fill"]["solid"].removeprefix("extended-srgb:").split(",")
background = "".join(f"{round(float(component) * 255):02x}" for component in color[:3])
ns = "http://www.w3.org/2000/svg"
ET.register_namespace("", ns)
svg = ET.Element(f"{{{ns}}}svg", {"viewBox": "0 0 1024 1024"})
ET.SubElement(svg, f"{{{ns}}}rect", width="1024", height="1024", rx="224", fill=f"#{background}")
# The document lists its frontmost layer first. The browser paints it last.
for group in reversed(spec["groups"]):
    for layer in reversed(group["layers"]):
        artwork = ET.parse(doc / "Assets" / layer["image-name"]).getroot()
        svg.extend(artwork)
developer = Path(subprocess.check_output(["xcode-select", "-p"], text=True).strip())
ictool = developer.parent / "Applications/Icon Composer.app/Contents/Executables/ictool"
with tempfile.TemporaryDirectory() as scratch:
    out = Path(scratch)
    for size, name in [(32, "favicon-32.png"), (150, "icon-150.png"), (180, "apple-touch-icon.png"),
                       (192, "icon-192.png"), (512, "icon-512.png")]:
        subprocess.run([ictool, doc, "--export-image", "--output-file", out / name, "--platform", "iOS",
                        "--rendition", "Default", "--width", str(size), "--height", str(size), "--scale", "1"],
                       check=True, stdout=subprocess.DEVNULL)
    # Apple touch icons are masked by the device. Flatten any transparent
    # pixels onto the document's background before iOS applies that mask.
    touch = out / "apple-touch-icon.png"
    with Image.open(touch) as image:
        opaque = Image.new("RGB", image.size, "#" + background)
        rgba = image.convert("RGBA")
        opaque.paste(rgba, mask=rgba.getchannel("A"))
    opaque.save(touch)
    ET.indent(svg)
    (out / "favicon.svg").write_text(ET.tostring(svg, encoding="unicode") + "\n")
    for file in out.iterdir():
        (public / file.name).write_bytes(file.read_bytes())
