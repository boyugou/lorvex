"""Check Swift's runtime conformances alongside Apple's source-derived action catalog."""

from __future__ import annotations

import re
import subprocess
from pathlib import Path

# The Swift ABI name of the AppIntents.AppIntent protocol descriptor in dyld_info.
APP_INTENT = "_$s10AppIntents0A6IntentMp"


def missing_runtime_actions(actions: dict, conformances: str) -> list[str]:
    pattern = rf"type: ([^,\n]+), protocol: {re.escape(APP_INTENT)},"
    available = set(re.findall(pattern, conformances))
    return sorted(name for name, action in actions.items()
                  if action["fullyQualifiedTypeName"].rsplit(".", 1)[-1] not in available)


def runtime_action_failures(binary: Path, actions: dict) -> list[str]:
    if not actions:
        return [f"{binary.name}: empty App Intents action catalog"]
    # Runtime records survive distribution stripping, including in an exported IPA.
    result = subprocess.run(["dyld_info", "-arch", "arm64", "-swift_protocols", str(binary)],
                            capture_output=True, text=True)
    if result.returncode:
        return [f"{binary.name}: could not inspect Swift conformances: {result.stderr.strip()}"]
    missing = missing_runtime_actions(actions, result.stdout)
    return [f"{binary.name}: missing compiled AppIntent conformances: {', '.join(missing)}"] if missing else []
