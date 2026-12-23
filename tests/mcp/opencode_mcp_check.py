#!/usr/bin/env python3
"""Проверка подключения MCP-серверов в OpenCode на стенде.

Что проверяет: OpenCode читает конфигурацию проекта (`<проект>/opencode.json`),
подключает перечисленные MCP-серверы (статус connected), отключает и подключает
каждый снова без перезапуска OpenCode.

Запуск (в каталоге проекта с opencode.json):
    python3 tests/mcp/opencode_mcp_check.py --project <каталог> --servers openstack,gitea,ssh
"""
from __future__ import annotations

import argparse
import base64
import json
import os
import secrets
import subprocess
import sys
import time
import urllib.error
import urllib.parse
import urllib.request
from pathlib import Path


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("--project", required=True)
    parser.add_argument("--servers", required=True, help="имена серверов через запятую")
    parser.add_argument("--port", type=int, default=4096)
    parser.add_argument("--opencode", default="opencode")
    parser.add_argument("--startup", type=float, default=180.0, help="сколько ждать подключения при старте, с")
    args = parser.parse_args()

    project = Path(args.project).resolve()
    names = [name.strip() for name in args.servers.split(",") if name.strip()]
    password = secrets.token_hex(16)
    env = os.environ.copy()
    env["OPENCODE_SERVER_PASSWORD"] = password
    log_path = project / "opencode-mcp-check.log"
    log = open(log_path, "w", encoding="utf-8")
    proc = subprocess.Popen([args.opencode, "serve", "--port", str(args.port), "--hostname", "127.0.0.1"],
                            cwd=project, env=env, stdout=log, stderr=subprocess.STDOUT)
    base = f"http://127.0.0.1:{args.port}"
    auth = "Basic " + base64.b64encode(f"opencode:{password}".encode()).decode()
    query = urllib.parse.urlencode({"directory": str(project)})

    def call(method: str, path: str) -> dict:
        request = urllib.request.Request(f"{base}{path}?{query}", method=method, headers={"Authorization": auth})
        with urllib.request.urlopen(request, timeout=60) as response:
            raw = response.read().decode()
        return json.loads(raw) if raw else {}

    def statuses() -> dict:
        payload = call("GET", "/api/mcp")
        data = payload.get("data") if isinstance(payload, dict) else payload
        if isinstance(data, dict):
            return {name: (item or {}).get("status") or {} for name, item in data.items()}
        return {item.get("name", "?"): item.get("status") or {} for item in data or []}

    def settle(timeout: float) -> dict:
        """Ждёт, пока все серверы выйдут из состояния pending."""
        deadline = time.time() + timeout
        state: dict = {}
        while time.time() < deadline:
            try:
                state = statuses()
            except (urllib.error.URLError, json.JSONDecodeError, OSError):
                state = {}
            if state and all(name in state for name in names) and all(state[name].get("status") != "pending" for name in names):
                return state
            time.sleep(2.0)
        return state

    steps: list[dict] = []
    try:
        state = settle(args.startup)
        for name in names:
            status = state.get(name) or {}
            steps.append({"server": name, "step": "подключён при старте", "ok": status.get("status") == "connected",
                          "detail": json.dumps(status, ensure_ascii=False)[:500]})
        for name in names:
            call("POST", f"/api/experimental/mcp/{name}/disconnect")
            off = (settle(60.0).get(name) or {})
            call("POST", f"/api/experimental/mcp/{name}/connect")
            on = (settle(120.0).get(name) or {})
            steps.append({"server": name, "step": "отключён", "ok": off.get("status") == "disabled",
                          "detail": json.dumps(off, ensure_ascii=False)[:300]})
            steps.append({"server": name, "step": "подключён снова", "ok": on.get("status") == "connected",
                          "detail": json.dumps(on, ensure_ascii=False)[:500]})
    finally:
        proc.terminate()
        try:
            proc.wait(timeout=10)
        except subprocess.TimeoutExpired:
            proc.kill()
        log.close()
    result = {"ok": all(step["ok"] for step in steps), "steps": steps, "log": str(log_path)}
    print(json.dumps(result, ensure_ascii=False, indent=2))
    return 0 if result["ok"] else 1


if __name__ == "__main__":
    sys.exit(main())
