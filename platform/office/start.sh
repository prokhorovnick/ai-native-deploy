#!/bin/bash
# Старт офиса от пользователя openchamber: адрес сервера офиса для команды host — и OpenChamber.
set -uo pipefail
# Адрес сервера офиса (шлюз сети Docker) — для обёртки host.
HOST_IP="$(ip route show default | awk '{print $3; exit}')"
export HOST_IP
cd "$HOME"
# Глобальная команда /office-hire — доступна в любом проекте офиса. Файл ядра: копируем, если его нет.
install -d -m 755 "${HOME}/.config/opencode/commands"
if [ ! -s "${HOME}/.config/opencode/commands/office-hire.md" ]; then
  install -m 644 /opt/office/files/commands/office-hire.md "${HOME}/.config/opencode/commands/office-hire.md"
fi
exec sh "${HOME}/openchamber-entrypoint.sh"
