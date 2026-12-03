#!/usr/bin/env python3
from __future__ import annotations

from pathlib import Path
import sys


ROOT = Path(__file__).resolve().parents[1]

# Keep a single concern together. Fixture-heavy test suites have a larger budget.
SOURCE_MAX_LINES = 800
TEST_MAX_LINES = 1600

# Per-file ceilings keep older suites and pipelines bounded until their next
# semantic split. The reason describes what has to move together.
WAIVERS = {
    "core/Sources/LorvexSync/ApplyTask.swift": (850, "Task merge and dependent field reconciliation"),
    "core/Sources/LorvexSync/PendingInboxDrain.swift": (850, "Ordered inbox replay transaction"),
    "script/localization_transfer.py": (1091, "Catalog translation exchange and markup round trip"),
    "script/mcp_stdio_smoke.py": (925, "End-to-end MCP session with a disposable workspace"),
    "script/verify_apple_platform_manifest.py": (976, "Platform ownership and dependency audit"),
    "script/verify_migration_ladder.py": (986, "Released schema compatibility checks"),
    "script/verify_sync_payload_contract.py": (1124, "Wire contract and frozen-version audit"),
    "script/verify_localization_catalog.py": (2727, "Catalog, bundle and source checks predate coverage"),
    "script/test_verify_localization_catalog.py": (2478, "Fixtures for the combined localization verifier"),
    "Tests/LorvexCoreServiceTests/SwiftLorvexCoreServiceEnvelopeSyncTests.swift": (3400, "Service envelope integration fixtures"),
    "Tests/LorvexAppleTests/ZZMCPToolFuzzProbeTests.swift": (1958, "MCP corpus and its probe harness"),
}
# These per-language parser corpora keep phrases together with their expected parses.
for language, ceiling in {
    "Bengali": 1815, "Hebrew": 1641, "Marathi": 1643, "Tamil": 2142, "Telugu": 1948, "Vietnamese": 1704
}.items():
    WAIVERS[f"Tests/LorvexAppleTests/CaptureParser{language}Tests.swift"] = (ceiling, f"{language} phrase corpus")


def swift_source_roots(sources_root: Path) -> list[Path]:
    if not sources_root.exists():
        return []
    return sorted(path for path in sources_root.iterdir() if path.is_dir())


def hotspot_failures(
    *,
    root: Path = ROOT,
    sources_roots: list[Path] | None = None,
) -> list[str]:
    failures: list[str] = []
    swift_roots = sources_roots if sources_roots is not None else [root / "Sources", root / "core/Sources"]
    budgets = {}
    for source_root in swift_roots:
        for target in swift_source_roots(source_root):
            budgets.update(dict.fromkeys(target.rglob("*.swift"), SOURCE_MAX_LINES))
    for test_root in (root / "Tests", root / "core/Tests"):
        budgets.update(dict.fromkeys(test_root.rglob("*.swift"), TEST_MAX_LINES))
    for path in (root / "script").rglob("*"):
        if path.suffix in {".py", ".sh", ".swift"} and path.is_file():
            budgets[path] = TEST_MAX_LINES if path.name.startswith("test_") else SOURCE_MAX_LINES
    for path, budget in sorted(budgets.items()):
        rel = path.relative_to(root).as_posix()
        cap, reason = WAIVERS.get(rel, (budget, "Split the file by responsibility."))
        lines = len(path.read_bytes().splitlines())
        if lines > cap:
            failures.append(f"{rel} has {lines} lines; cap is {cap}. {reason}")
    return failures


def main() -> int:
    failures = hotspot_failures()

    if failures:
        print("Hotspot verification failed:", file=sys.stderr)
        for failure in failures:
            print(f"- {failure}", file=sys.stderr)
        return 1

    print(f"Hotspot verification passed: sources and scripts <= {SOURCE_MAX_LINES} lines, "
          f"tests <= {TEST_MAX_LINES}, with {len(WAIVERS)} named ceilings.")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
