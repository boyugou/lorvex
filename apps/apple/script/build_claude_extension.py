#!/usr/bin/env python3
"""Build the extension the Claude desktop app installs to reach Lorvex.

`Sources/LorvexApple/Resources/Lorvex.mcpb` ships inside the Mac app, and
Settings > Assistant hands it to Claude. It is a zip of the manifest and icon in
`Config/ClaudeExtension/` and the launcher the Claude Code plugin uses
(`plugins/lorvex/scripts/lorvex-mcp`), which finds the installed app by itself.

The file is byte-for-byte reproducible: entries are stored without compression
and carry a fixed date. Raise `version` in the manifest when its content changes,
so Claude offers the new one as an update.

Usage: build_claude_extension.py [--check]
  --check  fail when the committed file differs from its sources
"""

from __future__ import annotations

import io
import json
import sys
import zipfile
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
SOURCES = ROOT / "Config" / "ClaudeExtension"
LAUNCHER = ROOT.parents[1] / "plugins" / "lorvex" / "scripts" / "lorvex-mcp"
OUTPUT = ROOT / "Sources" / "LorvexApple" / "Resources" / "Lorvex.mcpb"


def build() -> bytes:
    manifest = (SOURCES / "manifest.json").read_bytes()
    entry_point = json.loads(manifest)["server"]["entry_point"]
    entries = [
        ("manifest.json", manifest, 0o644),
        ("icon.png", (SOURCES / "icon.png").read_bytes(), 0o644),
        (entry_point, LAUNCHER.read_bytes(), 0o755),
    ]
    buffer = io.BytesIO()
    with zipfile.ZipFile(buffer, "w", zipfile.ZIP_STORED) as archive:
        for name, data, mode in entries:
            info = zipfile.ZipInfo(name, date_time=(1980, 1, 1, 0, 0, 0))
            info.create_system = 3
            info.external_attr = (0o100000 | mode) << 16
            archive.writestr(info, data)
    return buffer.getvalue()


def main() -> int:
    built = build()
    if "--check" in sys.argv[1:]:
        if not OUTPUT.is_file() or OUTPUT.read_bytes() != built:
            print(
                "build_claude_extension: Lorvex.mcpb differs from its sources; "
                "run script/build_claude_extension.py",
                file=sys.stderr,
            )
            return 1
        print("build_claude_extension: Lorvex.mcpb matches its sources")
        return 0
    OUTPUT.write_bytes(built)
    print(f"build_claude_extension: wrote {OUTPUT.relative_to(ROOT)} ({len(built):,} bytes)")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
