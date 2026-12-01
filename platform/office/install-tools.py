#!/usr/bin/env python3
"""Ставит CLI агентов в ~/.local/tools/bin по tools.lock: скачать, сверить sha256, распаковать.

Запускается при сборке образа офиса (TOOLS_DIR=/opt/tools/bin). Уже стоящий инструмент с той же суммой не качается
повторно, поэтому перезапуск пода почти мгновенный. Неверная сумма — ошибка, инструмент не ставится.
"""
import hashlib
import io
import os
import platform
import sys
import tarfile
import tempfile
import urllib.request

LOCK = sys.argv[1] if len(sys.argv) > 1 else "/opt/office/files/tools.lock"
DEST = os.environ.get("TOOLS_DIR") or os.path.expanduser("~/.local/tools/bin")
STAMPS = os.environ.get("TOOLS_STAMPS") or os.path.expanduser("~/.local/tools/stamps")
ARCH = {"aarch64": "arm64", "arm64": "arm64", "x86_64": "amd64", "amd64": "amd64"}.get(platform.machine())


def download(url):
    with urllib.request.urlopen(url, timeout=300) as resp, tempfile.SpooledTemporaryFile(max_size=64 << 20) as buf:
        digest = hashlib.sha256()
        while True:
            chunk = resp.read(1 << 20)
            if not chunk:
                break
            digest.update(chunk)
            buf.write(chunk)
        buf.seek(0)
        return digest.hexdigest(), buf.read()


def deb_data(data):
    """Пакет Debian — архив ar; файлы пакета лежат в его члене data.tar.*."""
    if data[:8] != b"!<arch>\n":
        raise RuntimeError("не пакет .deb")
    pos = 8
    while pos + 60 <= len(data):
        name, size = data[pos:pos + 16].decode().strip().rstrip("/"), int(data[pos + 48:pos + 58].decode())
        if name.startswith("data.tar"):
            return data[pos + 60:pos + 60 + size]
        pos += 60 + size + size % 2
    raise RuntimeError("в .deb нет data.tar")


def extract(data, member, url):
    if member == "-":
        return data
    if url.endswith(".deb"):
        data = deb_data(data)
    with tarfile.open(fileobj=io.BytesIO(data), mode="r:*") as tar:
        f = tar.extractfile(member)
        if f is None:
            raise RuntimeError(f"в архиве нет {member}")
        return f.read()


def main():
    if ARCH is None:
        sys.exit(f"неизвестная архитектура {platform.machine()}")
    os.makedirs(DEST, exist_ok=True)
    os.makedirs(STAMPS, exist_ok=True)
    failed = 0
    for line in open(LOCK, encoding="utf-8"):
        if not line.strip() or line.startswith("#"):
            continue
        name, arch, url, sha, member = line.split()
        if arch != ARCH:
            continue
        stamp = os.path.join(STAMPS, name)
        target = os.path.join(DEST, name)
        if os.path.exists(target) and os.path.exists(stamp) and open(stamp).read().strip() == sha:
            continue
        try:
            got, data = download(url)
            if got != sha:
                raise RuntimeError(f"sha256 не совпал: {got}")
            payload = extract(data, member, url)
            tmp = target + ".tmp"
            with open(tmp, "wb") as out:
                out.write(payload)
            os.chmod(tmp, 0o755)
            os.replace(tmp, target)
            with open(stamp, "w") as s:
                s.write(sha)
            print(f"установлен {name}")
        except Exception as exc:  # noqa: BLE001 — сообщаем и идём дальше, итог — код выхода
            failed += 1
            print(f"не установлен {name}: {exc}", file=sys.stderr)
    sys.exit(1 if failed else 0)


if __name__ == "__main__":
    main()
