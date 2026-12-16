#!/usr/bin/env python3
"""Run a single sample operation on the separate Debug iOS receiver."""
import argparse
from pathlib import Path
import subprocess
import tempfile
import time
from uuid import UUID, uuid4


BUNDLE = "com.lorvex.apple.proposalqa"
STEPS = ("local", "reopen-local", "pair", "accept", "decline", "edit", "reopen-edited", "revoke")


def run(device: str, pairing: UUID, step: str) -> str:
    if step not in STEPS:
        raise ValueError("Unknown proposal probe step")
    nonce = str(uuid4()).upper()
    base = ["xcrun", "devicectl", "device"]
    target = ["--device", device, "--quiet"]
    launch = subprocess.run([
        *base, "process", "launch", *target, "--timeout", "30",
        "--terminate-existing", BUNDLE, "--", "--proposal-peer",
        str(pairing), step, nonce,
    ], capture_output=True)
    if launch.returncode:
        raise SystemExit("Could not start Lorvex QA. Check installation, USB and device lock.")
    # Never read the store or enumerate user files. The receipt belongs
    # only to this command and contains no task or account identifiers.
    with tempfile.TemporaryDirectory() as directory:
        receipt = Path(directory) / "result.txt"
        deadline = time.monotonic() + 60
        while time.monotonic() < deadline:
            time.sleep(1)
            copied = subprocess.run([
                *base, "copy", "from", *target, "--timeout", "8",
                "--domain-type", "appDataContainer", "--domain-identifier", BUNDLE,
                "--source", f"Library/Caches/peer-{nonce}.txt", "--destination", str(receipt),
            ], capture_output=True)
            if copied.returncode == 0:
                return receipt.read_text(encoding="utf-8")
    raise SystemExit("No QA result within 60 seconds. Check the device before retrying.")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--device", required=True, help="devicectl device identifier")
    parser.add_argument("pairing", type=UUID, help="Disposable test run UUID")
    parser.add_argument("step", choices=STEPS)
    args = parser.parse_args()
    result = run(args.device, args.pairing, args.step)
    print(f"{args.step}: {result}")
    raise SystemExit(0 if result == "Passed" else 1)
