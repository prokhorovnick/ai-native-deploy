#!/usr/bin/env bash
# Удалить стенд вместе с данными: офис, сервер разработки, их тома. Чужие контейнеры и тома не трогаются.
set -euo pipefail
read -rp "Удалить стенд и все его данные? Введите yes: " answer
[ "$answer" = "yes" ] || { echo "отменено"; exit 1; }
docker rm -f ai-native-office-host ai-native-dev-1 ai-native-server >/dev/null 2>&1 || true
for v in ai-native-office-docker ai-native-office-state ai-native-dev1-rancher ai-native-dev1-kubelet ai-native-dev1-state \
         ai-native-rancher ai-native-kubelet ai-native-state; do
  docker volume rm "$v" >/dev/null 2>&1 || true
done
docker network rm ai-native >/dev/null 2>&1 || true
echo "стенд удалён"
