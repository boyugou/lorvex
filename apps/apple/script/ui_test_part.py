#!/usr/bin/env python3
"""Print the interface test classes of one share of the suite.

Usage: script/ui_test_part.py 2/3 [class to leave out ...]

Every class falls into exactly one share, and the shares hold about the same
number of tests: the classes go, largest first, to the share that is smallest so
far. `script/ios_ui_tests.sh --part` uses it.
"""

import re
import sys
from pathlib import Path

TESTS = Path(__file__).resolve().parent.parent / "Tests" / "LorvexMobileUITests"


def classes(folder: Path) -> dict[str, int]:
    """The test classes in `folder` and how many tests each has."""
    counts: dict[str, int] = {}
    for file in sorted(folder.glob("*.swift")):
        name = None
        for line in file.read_text(encoding="utf-8").splitlines():
            if match := re.match(r"(?:final )?class (\w+): XCTestCase\b", line):
                name = match[1]
                counts[name] = 0
            elif name and re.match(r"\s+(?:@MainActor )?func test\w*\(", line):
                counts[name] += 1
    return {name: count for name, count in counts.items() if count}


def shares(counts: dict[str, int], number: int) -> list[list[str]]:
    result: list[list[str]] = [[] for _ in range(number)]
    sizes = [0] * number
    for name, count in sorted(counts.items(), key=lambda item: (-item[1], item[0])):
        smallest = sizes.index(min(sizes))
        result[smallest].append(name)
        sizes[smallest] += count
    return result


def main() -> int:
    match = re.fullmatch(r"([1-9]\d*)/([1-9]\d*)", sys.argv[1] if len(sys.argv) > 1 else "")
    if not match or int(match[1]) > int(match[2]):
        print("usage: ui_test_part.py <part>/<parts> [class to leave out ...]", file=sys.stderr)
        return 2
    counts = classes(TESTS)
    for name in sys.argv[2:]:
        counts.pop(name, None)
    print("\n".join(shares(counts, int(match[2]))[int(match[1]) - 1]))
    return 0


if __name__ == "__main__":
    sys.exit(main())
