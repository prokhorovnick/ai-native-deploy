#!/usr/bin/env python3
"""Проверка MCP-сервера по stdio или streamable-http: запуск, авторизация, список инструментов,
минимальная полезная операция, обработка ошибки, повторное подключение.

Только стандартная библиотека. Клиент говорит по JSON-RPC 2.0.
"""
from __future__ import annotations

import json
import queue
import re
import subprocess
import threading
import time
import urllib.error
import urllib.request

PROTOCOL = "2025-06-18"
CLIENT = {"name": "office-mcp-probe", "version": "1"}


class ServerError(RuntimeError):
    """Сервер не ответил, ответил ошибкой JSON-RPC или закрыл поток."""


class RpcError(ServerError):
    """Сервер вернул ошибку JSON-RPC для запроса."""


class HttpStatusError(ServerError):
    def __init__(self, method: str, status: int, reason: str) -> None:
        super().__init__(f"{method}: HTTP {status} {reason}")
        self.status = status


class Stdio:
    """Один процесс MCP-сервера и обмен с ним."""

    def __init__(self, command: list[str], env: dict | None = None, cwd: str | None = None) -> None:
        self.command = list(command)
        self.proc = subprocess.Popen(
            self.command, stdin=subprocess.PIPE, stdout=subprocess.PIPE, stderr=subprocess.PIPE,
            env=env, cwd=cwd, text=True, bufsize=1,
        )
        self.lines: "queue.Queue[str | None]" = queue.Queue()
        self.stderr: list[str] = []
        threading.Thread(target=self._stdout, daemon=True).start()
        threading.Thread(target=self._stderr, daemon=True).start()
        self._id = 0

    def _stdout(self) -> None:
        for line in self.proc.stdout:
            self.lines.put(line)
        self.lines.put(None)

    def _stderr(self) -> None:
        for line in self.proc.stderr:
            self.stderr.append(line.rstrip("\n"))
            del self.stderr[:-200]

    def send(self, message: dict) -> None:
        if self.proc.poll() is not None:
            raise ServerError(f"процесс завершился с кодом {self.proc.returncode}; {self.tail()}")
        try:
            self.proc.stdin.write(json.dumps(message, ensure_ascii=False) + "\n")
            self.proc.stdin.flush()
        except (BrokenPipeError, ValueError) as error:
            raise ServerError(f"поток ввода закрыт: {error}; {self.tail()}") from error

    def request(self, method: str, params: dict | None = None, timeout: float = 60.0) -> dict:
        self._id += 1
        ident = self._id
        self.send({"jsonrpc": "2.0", "id": ident, "method": method, "params": params or {}})
        deadline = time.time() + timeout
        while True:
            remaining = deadline - time.time()
            if remaining <= 0:
                raise ServerError(f"таймаут {timeout:.0f} с на {method}; {self.tail()}")
            try:
                line = self.lines.get(timeout=remaining)
            except queue.Empty:
                continue
            if line is None:
                raise ServerError(f"сервер закрыл поток вывода на {method} (код {self.proc.poll()}); {self.tail()}")
            line = line.strip()
            if not line:
                continue
            try:
                message = json.loads(line)
            except json.JSONDecodeError:
                continue  # не JSON в stdout — журнал сервера, пропускаем
            if message.get("id") != ident:
                continue
            if "error" in message:
                raise RpcError(f"{method}: {json.dumps(message['error'], ensure_ascii=False)[:300]}")
            return message.get("result") or {}

    def notify(self, method: str, params: dict | None = None) -> None:
        self.send({"jsonrpc": "2.0", "method": method, "params": params or {}})

    def tail(self, lines: int = 5) -> str:
        return ("stderr: " + " | ".join(self.stderr[-lines:])) if self.stderr else "stderr пуст"

    def close(self) -> None:
        try:
            self.proc.stdin.close()
        except Exception:  # noqa: BLE001 — закрытие не должно ронять проверку
            pass
        try:
            self.proc.wait(timeout=5)
        except subprocess.TimeoutExpired:
            self.proc.terminate()
            try:
                self.proc.wait(timeout=5)
            except subprocess.TimeoutExpired:
                self.proc.kill()


class Http:
    """Транспорт streamable-http: JSON-RPC по POST, ответ — JSON или поток SSE."""

    def __init__(self, url: str, headers: dict | None = None) -> None:
        self.url = url
        self.headers = dict(headers or {})
        self.session_id: str | None = None
        self.protocol_version: str | None = None
        self._id = 0

    def _post(self, message: dict, timeout: float) -> dict | None:
        headers = {**self.headers, "Content-Type": "application/json",
                   "Accept": "application/json, text/event-stream"}
        if self.session_id:
            headers["Mcp-Session-Id"] = self.session_id
        if self.protocol_version:
            headers["MCP-Protocol-Version"] = self.protocol_version
        request = urllib.request.Request(self.url, data=json.dumps(message).encode(), headers=headers, method="POST")
        with urllib.request.urlopen(request, timeout=timeout) as response:
            session = response.headers.get("Mcp-Session-Id")
            if session:
                self.session_id = session
            raw = response.read().decode(errors="replace").strip()
        if raw.startswith("event:") or raw.startswith("data:"):
            for line in raw.splitlines():
                if line.startswith("data:"):
                    try:
                        return json.loads(line[5:].strip())
                    except json.JSONDecodeError:
                        continue
            return None
        try:
            return json.loads(raw) if raw else None
        except json.JSONDecodeError:
            return None

    def request(self, method: str, params: dict | None = None, timeout: float = 60.0) -> dict:
        self._id += 1
        ident = self._id
        try:
            message = self._post({"jsonrpc": "2.0", "id": ident, "method": method, "params": params or {}}, timeout)
        except urllib.error.HTTPError as error:
            raise HttpStatusError(method, error.code, error.reason) from error
        except (urllib.error.URLError, TimeoutError, OSError) as error:
            raise ServerError(f"{method}: транспорт недоступен ({error})") from error
        if not isinstance(message, dict) or message.get("id") != ident:
            raise ServerError(f"{method}: нет ответа на запрос {ident}")
        if "error" in message:
            raise RpcError(f"{method}: {json.dumps(message['error'], ensure_ascii=False)[:300]}")
        result = message.get("result")
        if not isinstance(result, dict):
            raise ServerError(f"{method}: результат JSON-RPC отсутствует или не является объектом")
        if method == "initialize":
            self.protocol_version = result.get("protocolVersion")
        return result

    def notify(self, method: str, params: dict | None = None) -> None:
        try:
            self._post({"jsonrpc": "2.0", "method": method, "params": params or {}}, 30.0)
        except urllib.error.HTTPError as error:
            raise HttpStatusError(method, error.code, error.reason) from error
        except (urllib.error.URLError, TimeoutError, OSError) as error:
            raise ServerError(f"{method}: транспорт недоступен ({error})") from error

    def tail(self, lines: int = 5) -> str:
        return "транспорт streamable-http"

    def close(self) -> None:
        return


def text_of(result: dict) -> str:
    """Текст результата вызова: части content типа text."""
    parts = []
    for item in result.get("content") or []:
        if isinstance(item, dict) and item.get("type") == "text":
            parts.append(str(item.get("text") or ""))
    return "\n".join(parts).strip()


def is_failure(result: dict, prefixes: list[str] | None = None) -> bool:
    """Отказ вызова: флаг isError или текст, начинающийся с известного признака ошибки.

    Часть серверов (FastMCP) возвращает ошибку обычным текстом «Error: …» без isError,
    поэтому признаки ошибки задаются в реестре (`probe.failure_prefixes`).
    """
    if result.get("isError"):
        return True
    text = text_of(result).lstrip()
    return any(text.startswith(prefix) for prefix in prefixes or [])


def session(server, call: dict | None,
            init_timeout: float = 120.0, call_timeout: float = 60.0,
            failure_prefixes: list[str] | None = None) -> tuple[list[dict], list[str]]:
    """Один сеанс: initialize → tools/list → вызов инструмента. `server` — Stdio или Http."""
    steps: list[dict] = []
    names: list[str] = []
    stage = "initialize"
    try:
        started = time.time()
        info = server.request("initialize", {"protocolVersion": PROTOCOL, "capabilities": {}, "clientInfo": CLIENT},
                              timeout=init_timeout)
        stage = "notifications/initialized"
        server.notify(stage)
        meta = info.get("serverInfo") or {}
        steps.append({"step": "initialize", "ok": True, "seconds": round(time.time() - started, 1),
                      "detail": f"{meta.get('name', '?')} {meta.get('version', '')}; протокол {info.get('protocolVersion', '?')}".strip()})
        stage = "tools/list"
        tools = server.request(stage, {}, timeout=init_timeout).get("tools") or []
        names = [str(tool.get("name")) for tool in tools if tool.get("name")]
        steps.append({"step": "tools/list", "ok": bool(names), "detail": f"инструментов: {len(names)}; {', '.join(names[:15])}"})
        if call:
            stage = "tools/call"
            result = server.request(stage, {"name": call["tool"], "arguments": call.get("arguments") or {}},
                                    timeout=call_timeout)
            is_error = is_failure(result, failure_prefixes)
            steps.append({"step": f"вызов {call['tool']}", "ok": not is_error, "is_error": is_error,
                          "detail": text_of(result)[:400] or "(пустой результат)"})
    except ServerError as error:
        failure = {"step": stage, "ok": False, "detail": str(error)[:500]}
        if isinstance(error, RpcError):
            failure["is_error"] = True
        if isinstance(error, HttpStatusError):
            failure["http_status"] = error.status
        steps.append(failure)
    finally:
        server.close()
    return steps, names


def verify_client(make_client, make_auth_client, probe: dict, *, auth_status: int | None = None) -> dict:
    """Полная проверка: рабочий сеанс, ошибка по существу, ошибка авторизации, повторное подключение."""
    steps: list[dict] = []
    prefixes = probe.get("failure_prefixes") or []
    first, names = session(make_client(), probe.get("call"), failure_prefixes=prefixes)
    steps += [{"phase": "запуск, авторизация, список инструментов, операция", **item} for item in first]
    forbidden = [pattern for pattern in probe.get("forbidden") or [] if any(re.search(pattern, name) for name in names)]
    steps.append({"phase": "запуск, авторизация, список инструментов, операция", "step": "запрещённые инструменты",
                  "ok": not forbidden, "detail": f"найдены: {forbidden}" if forbidden else "не найдены"})
    if probe.get("error"):
        error_steps, error_names = session(make_client(), probe["error"], failure_prefixes=prefixes)
        last = error_steps[-1]
        expected = probe["error"].get("detail_contains", "")
        rejected = (probe["error"]["tool"] in error_names and all(item["ok"] for item in error_steps[:-1])
                    and last.get("is_error") and expected in last["detail"])
        steps.append({"phase": "обработка ошибки", "step": f"вызов {probe['error']['tool']} с неверными данными",
                      "ok": bool(rejected), "detail": last["detail"][:400]})
    if make_auth_client is not None:
        auth_steps, _ = session(make_auth_client(), probe.get("call"), failure_prefixes=prefixes)
        failed = [item for item in auth_steps if not item["ok"] or item.get("is_error")]
        rejected = bool(failed) if auth_status is None else (
            len(auth_steps) == 1 and auth_steps[0]["step"] == "initialize"
            and auth_steps[0].get("http_status") == auth_status
        )
        steps.append({"phase": "ошибка авторизации", "step": "сеанс с неверными учётными данными",
                      "ok": rejected, "detail": (failed[-1]["detail"] if failed else "отказа не было")[:400]})
    again, again_names = session(make_client(), probe.get("call"), failure_prefixes=prefixes)
    steps += [{"phase": "повторное подключение", **item} for item in again]
    same_tools = bool(names) and sorted(again_names) == sorted(names)
    steps.append({"phase": "повторное подключение", "step": "тот же список инструментов",
                  "ok": same_tools, "detail": f"совпал: {same_tools}"})
    return {"ok": all(item["ok"] for item in steps), "tools": names, "steps": steps}


def verify(command: list[str], env: dict | None, probe: dict,
           auth_command: list[str] | None = None, auth_env: dict | None = None) -> dict:
    """Проверка сервера по stdio."""
    return verify_client(lambda: Stdio(command, env),
                         (lambda: Stdio(auth_command or command, auth_env or env)) if (auth_command or auth_env) else None,
                         probe)


def verify_http(url: str, headers: dict | None, probe: dict, auth_headers: dict | None = None) -> dict:
    """Проверка сервера по streamable-http. `auth_headers` — заголовки сеанса с неверными учётными данными."""
    return verify_client(lambda: Http(url, headers),
                         (lambda: Http(url, auth_headers)) if auth_headers is not None else None,
                         probe, auth_status=401)
