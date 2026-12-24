"""Recognize a stalled Xcode launch before the first UI interaction."""

import re
import sys
from pathlib import Path


def stuck_launch(log: str) -> bool:
    """A first launch timed out, then the same test stuck on launch on retry."""
    cases = re.findall(r"^Test Case '([^']+)' started", log, re.MULTILINE)
    if len(cases) != 2 or cases[0] != cases[1]:
        return False
    errors = [line for line in log.splitlines() if "error:" in line]
    if len(errors) != 1 or "Timed out while launching application via Xcode." not in errors[0]:
        return False
    # A launch later in a test (including a relaunch after an edit) is part
    # of what the test verifies. Never retry the suite after that.
    steps = re.findall(r"^\s*t =\s*[\d.]+s\s+(.+)$", log, re.MULTILINE)
    return steps.count("Launch com.lorvex.apple") == 2 and all(
        step.startswith("Start Test at ")
        or step in ("Set Up", "Open com.lorvex.apple", "Launch com.lorvex.apple", "Tear Down")
        for step in steps
    )


if __name__ == "__main__":
    sys.exit(0 if stuck_launch(Path(sys.argv[1]).read_text(errors="replace")) else 1)
