#!/usr/bin/env bash
# Остановить стенд. Тома (данные офиса и инфраструктуры) остаются: ./local/up.sh поднимет всё обратно.
set -euo pipefail
docker stop ai-native-office-host ai-native-dev-1 >/dev/null 2>&1 || true
echo "стенд остановлен, данные на месте"
