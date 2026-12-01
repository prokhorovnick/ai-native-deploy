#!/usr/bin/env bash
# Смоук платформы: запускает tests/smoke.d/*.sh по порядку и печатает итог.
#   на сервере инфраструктуры: sudo HTTPS_PORT=443 GATEWAY_IP=127.0.0.1 tests/smoke.sh (так делает install-server.sh)
#   стенд: ./local/smoke.sh (запускает это внутри ai-native-dev-1). Офис проверяет tests/office-smoke.sh.
# Каждый скрипт печатает ✓/✗ по пунктам и выходит с 0 (всё прошло) или 1.
set -uo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO="$(dirname "$HERE")"
if [ -z "${KUBECONFIG:-}" ]; then
  if [ -r /etc/rancher/k3s/k3s.yaml ]; then export KUBECONFIG=/etc/rancher/k3s/k3s.yaml
  elif [ -r "${REPO}/local/.kube/config" ]; then export KUBECONFIG="${REPO}/local/.kube/config"
  fi
fi
export HTTPS_PORT="${HTTPS_PORT:-8443}"
export BASE_DOMAIN="${BASE_DOMAIN:-localtest.me}"

failed=()
for t in "${HERE}"/smoke.d/*.sh; do
  [ -e "$t" ] || continue
  printf '\n── %s\n' "$(basename "$t")"
  if ! bash "$t"; then failed+=("$(basename "$t")"); fi
done

printf '\n'
if [ "${#failed[@]}" -eq 0 ]; then
  echo "Смоук: всё прошло"
else
  echo "Смоук: не прошли — ${failed[*]}"
  exit 1
fi
