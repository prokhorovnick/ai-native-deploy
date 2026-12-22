#!/usr/bin/env python3
"""Регистрация расширения OpenChamber, которое лежит в образе офиса:
вход паролем офиса, установка из папки, выдача запрошенных прав.
Повторный запуск безопасен: установленное расширение не трогаем, права выдаём один раз.

Аргументы: --url (http://127.0.0.1:3000), --password-file (office.env), --id, --path, --caps (через запятую).
"""
import argparse
import http.cookiejar
import json
import sys
import urllib.error
import urllib.request


def call(opener, url, method="GET", body=None):
    data = json.dumps(body).encode("utf-8") if body is not None else None
    headers = {"Content-Type": "application/json"} if data is not None else {}
    req = urllib.request.Request(url, data=data, method=method, headers=headers)
    try:
        with opener.open(req, timeout=60) as resp:
            raw = resp.read().decode("utf-8", "replace")
            return resp.status, (json.loads(raw) if raw.strip() else None)
    except urllib.error.HTTPError as err:
        return err.code, err.read().decode("utf-8", "replace")
    except OSError as err:
        return 0, str(err)


def guests_of(payload):
    if isinstance(payload, list):
        return payload
    if isinstance(payload, dict):
        for value in payload.values():
            if isinstance(value, list):
                return value
    return []


def find_guest(payload, guest_id):
    return next((g for g in guests_of(payload) if isinstance(g, dict) and g.get("id") == guest_id), None)


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--url", required=True)
    ap.add_argument("--password-file", required=True)
    ap.add_argument("--id", required=True)
    ap.add_argument("--path", required=True)
    ap.add_argument("--caps", default="")
    args = ap.parse_args()
    base = args.url.rstrip("/")

    password = ""
    with open(args.password_file, encoding="utf-8") as fh:
        for line in fh:
            if line.startswith("OPENCHAMBER_UI_PASSWORD="):
                password = line.split("=", 1)[1].rstrip("\n")
                break

    opener = urllib.request.build_opener(urllib.request.HTTPCookieProcessor(http.cookiejar.CookieJar()))
    status, body = call(opener, base + "/auth/session", "POST", {"password": password})
    if status != 200:
        print(f"вход в OpenChamber не выполнен ({status}): {body}")
        return 1

    status, body = call(opener, base + "/api/guests")
    if status != 200:
        print(f"список расширений не получен ({status}): {body}")
        return 1
    guest = find_guest(body, args.id)
    if guest is None:
        status, body = call(opener, base + "/api/guests", "POST", {"path": args.path})
        if status not in (200, 201):
            print(f"расширение не установлено ({status}): {body}")
            return 1
        print(f"расширение {args.id} установлено из {args.path}")
        status, body = call(opener, base + "/api/guests")
        guest = find_guest(body, args.id) if status == 200 else None
        if guest is None:
            print("расширение не найдено в списке после установки")
            return 1
    else:
        print(f"расширение {args.id} уже установлено")

    granted = guest.get("capabilityGrants") or []
    if granted:
        print(f"права уже выданы: {', '.join(map(str, granted))}")
        return 0

    caps = [c for c in args.caps.split(",") if c]
    for key in ("capabilities", "requestedCapabilities", "requested"):
        value = guest.get(key)
        if isinstance(value, list) and value and all(isinstance(v, str) for v in value):
            caps = value
            break
    if not caps:
        print("неизвестен список запрошенных прав")
        return 1
    status, body = call(opener, base + f"/api/guests/{args.id}/capabilities", "PUT", {"granted": caps})
    if status not in (200, 204):
        print(f"права не выданы ({status}): {body}")
        return 1
    print(f"права выданы: {', '.join(caps)}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
