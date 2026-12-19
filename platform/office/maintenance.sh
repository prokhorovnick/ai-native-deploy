#!/usr/bin/env bash
# Уборка офиса: раз в час проверяет диск и, если свободного места мало, чистит мусор офиса.
# Что чистим: core-дампы процесса OpenCode, временные work-деревья (/tmp/opencode — tmpfs, но переживает
# перезапуск контейнера), старые образы Docker и кэш сборки. Данные в томах (/data) не трогаем.
set -uo pipefail
CT=ai-native-office
THRESHOLD=80   # процент занятого диска, с которого начинаем чистить
LOG=/var/log/office-maintenance.log

say() { printf '%s %s\n' "$(date -u +%FT%TZ)" "$*" >> "$LOG"; }

used_pct="$(df -P / | awk 'NR==2 {gsub(/%/,"",$5); print $5}')"
[ "${used_pct:-0}" -ge "$THRESHOLD" ] || exit 0

before="$(df -BG --output=avail / | tail -1 | tr -dc '0-9')"
say "диск занят на ${used_pct}% — уборка"

if docker inspect "$CT" >/dev/null 2>&1; then
  docker exec -u root "$CT" bash -c 'rm -f /home/openchamber/core.* 2>/dev/null; rm -rf /tmp/opencode/work 2>/dev/null' >/dev/null 2>&1 || true
fi
docker image prune -f >/dev/null 2>&1 || true
docker builder prune -af >/dev/null 2>&1 || true
journalctl --vacuum-time=7d >/dev/null 2>&1 || true

after="$(df -BG --output=avail / | tail -1 | tr -dc '0-9')"
say "уборка закончена: свободно было ${before} ГБ, стало ${after} ГБ"
