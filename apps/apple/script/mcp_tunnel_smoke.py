#!/usr/bin/env python3
"""Test the official tunnel client on loopback, without an account or an installed app.

uv run python script/mcp_tunnel_smoke.py --host .build/debug/LorvexMCPHost
"""

import argparse
import http.client
import json
from pathlib import Path
import shlex
import shutil
import subprocess
import tempfile
import time
from urllib.parse import urlsplit

from mcp_stdio_smoke import is_sandboxed_binary


def exercise(url: str) -> None:
    target = urlsplit(url)
    if target.scheme != "http" or target.hostname != "127.0.0.1" or not target.port:
        raise RuntimeError("expected a loopback development proxy")
    headers = {"Content-Type": "application/json", "Accept": "application/json, text/event-stream"}

    def rpc(number, method, params):
        request = {"jsonrpc": "2.0", "method": method, "params": params}
        if number is not None:
            request["id"] = number
        conn = http.client.HTTPConnection("127.0.0.1", target.port, timeout=15)
        try:
            conn.request("POST", target.path, json.dumps(request), headers)
            response = conn.getresponse()
            raw = response.read().decode()
            if response.status not in (200, 202, 204):
                raise RuntimeError(f"{method}: HTTP {response.status} {raw[:300]}")
            if session := response.getheader("Mcp-Session-Id"):
                headers["Mcp-Session-Id"] = session
            if number is None:
                return
            if "event-stream" in response.getheader("Content-Type", ""):
                raw = next(line[5:] for line in raw.splitlines() if line.startswith("data:"))
            body = json.loads(raw)
            if body.get("id") != number or "result" not in body:
                raise RuntimeError(f"{method}: unexpected response {raw[:300]}")
            return body["result"]
        finally:
            conn.close()

    hello = rpc(1, "initialize", {
        "protocolVersion": "2025-11-25", "capabilities": {},
        "clientInfo": {"name": "Lorvex tunnel check", "version": "1"},
    })
    headers["MCP-Protocol-Version"] = hello["protocolVersion"]
    rpc(None, "notifications/initialized", {})
    tools = rpc(2, "tools/list", {})["tools"]
    if not {"get_sync_status", "create_task"} <= {tool["name"] for tool in tools}:
        raise RuntimeError("missing Lorvex tools")
    args = {"title": "Check the route", "idempotency_key": "sample-tunnel-check"}

    def call(number, name, arguments):
        return rpc(number, "tools/call", {"name": name, "arguments": arguments})

    first = call(3, "create_task", args)["structuredContent"]
    replay = call(4, "create_task", args)["structuredContent"]
    if not first.get("id") or first["id"] != replay.get("id"):
        raise RuntimeError("keyed retry did not replay")
    if not call(5, "create_task", dict(args, idempotency_key="")).get("isError"):
        raise RuntimeError("blank retry key was accepted")
    sync = call(6, "get_sync_status", {})["structuredContent"]
    if "sync_health" not in sync:
        raise RuntimeError("missing workspace status")
    print(f"{len(tools)} tools, create, retry, invalid key and sync status passed")


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--host", type=Path, required=True)
    parser.add_argument("--client", default="tunnel-client")
    args = parser.parse_args()
    binary = shutil.which(args.client)
    if not binary:
        parser.error("install the official tunnel-client or supply --client")
    host = args.host.resolve(strict=True)
    if ".app/" in str(host) or is_sandboxed_binary(host):
        parser.error("use an unsandboxed SwiftPM development build only")

    with tempfile.TemporaryDirectory(prefix="lorvex-tunnel-") as tmp:
        root = Path(tmp)
        env = {"HOME": tmp, "PATH": "/usr/bin:/bin", "TMPDIR": tmp}
        launcher = root / "Sample Helper"
        launcher.write_text(
            "#!/bin/sh\nset -eu\nexport LORVEX_APPLE_DB_PATH=" + shlex.quote(str(root / "sample.db"))
            + "\nexec " + shlex.quote(str(host)) + "\n", encoding="utf-8")
        launcher.chmod(0o700)
        profile = ["--profile-dir", tmp, "--profile", "lorvex"]
        subprocess.run([binary, "init", "--sample", "sample_mcp_stdio_local", *profile,
                        "--tunnel-id", "tunnel_" + "2" * 32,
                        "--mcp-command", shlex.quote(str(launcher))],
                       check=True, env=env, stdout=subprocess.DEVNULL, timeout=15)
        path = root / "proxy.json"
        with (root / "dev.log").open("w") as log:
            process = subprocess.Popen(
                [binary, "dev", "proxy", *profile, "--listen", "127.0.0.1:0",
                 "--duration", "45s", "--url-file", str(path)],
                env=env, stdout=log, stderr=log)
            try:
                for _ in range(150):
                    if path.exists() and path.stat().st_size:
                        break
                    if process.poll() is not None:
                        raise RuntimeError("local development proxy exited before readiness")
                    time.sleep(0.1)
                exercise(json.loads(path.read_text())["mcp_url"])
                if not (root / "sample.db").is_file():
                    raise RuntimeError("missing isolated store")
            finally:
                process.terminate()
                try:
                    process.wait(timeout=5)
                except subprocess.TimeoutExpired:
                    process.kill()
                    process.wait()


if __name__ == "__main__":
    main()
