#!/usr/bin/env bash
# Удалить стенд вместе с данными.
set -euo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
docker exec ai-native-office-host docker rm -f ai-native-office >/dev/null 2>&1 || true
docker exec ai-native-office-host docker volume rm ai-native-office-data ai-native-office-run >/dev/null 2>&1 || true
docker rm -f ai-native-office-host >/dev/null 2>&1 || true
docker volume rm ai-native-office-docker ai-native-office-state >/dev/null 2>&1 || true
rm -f "${HERE}/.env"
echo "стенд удалён"
