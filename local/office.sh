#!/usr/bin/env bash
# Команда в контейнере офиса на стенде (он внутри ai-native-office-host).
#   ./local/office.sh <команда…>        от пользователя openchamber
#   ./local/office.sh --root <команда…> от root
#   ./local/office.sh --docker <аргументы docker…>   docker хоста офиса (logs, stats …)
set -euo pipefail
H=ai-native-office-host
case "${1:-}" in
  --docker) shift; exec docker exec -i "$H" docker "$@" ;;
  --root) shift; exec docker exec -i "$H" docker exec -i ai-native-office "$@" ;;
  *) exec docker exec -i "$H" docker exec -i -u openchamber -e HOME=/home/openchamber ai-native-office "$@" ;;
esac
