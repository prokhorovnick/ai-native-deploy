#!/bin/bash
# Старт офиса от пользователя openchamber: адрес сервера офиса для команды host — и OpenChamber.
set -uo pipefail
# Адрес сервера офиса (шлюз сети Docker) — для обёртки host.
HOST_IP="$(ip route show default | awk '{print $3; exit}')"
export HOST_IP
cd "$HOME"
exec sh "${HOME}/openchamber-entrypoint.sh"
