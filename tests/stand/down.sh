#!/usr/bin/env bash
# Остановить стенд (данные остаются).
set -euo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
docker stop -t 20 ai-native-office-host >/dev/null 2>&1 || true
echo "стенд остановлен"
