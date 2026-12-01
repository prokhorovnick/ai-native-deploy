#!/bin/bash
# Старт офиса от пользователя openchamber: рабочая копия, агенты, конфиг OpenCode — затем OpenChamber.
set -uo pipefail
# Хост офиса (для обёртки host роли meta) — шлюз сети Docker.
HOST_IP="$(ip route show default | awk '{print $3; exit}')"
export HOST_IP
bash /opt/office/files/bootstrap.sh || echo "bootstrap: не всё выполнено — см. выше" >&2
cd "$HOME"
exec sh "${HOME}/openchamber-entrypoint.sh"
