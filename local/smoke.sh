#!/usr/bin/env bash
# Проверки стенда: инфраструктура — внутри ai-native-dev-1 (из снимка, который туда поставил meta), офис — на его хосте.
set -uo pipefail
rc=0
docker exec -e HTTPS_PORT=443 -e GATEWAY_IP=127.0.0.1 -e BASE_DOMAIN=localtest.me -e KUBECONFIG=/etc/rancher/k3s/k3s.yaml \
  ai-native-dev-1 bash /opt/ai-native/tests/smoke.sh || rc=1
docker exec ai-native-office-host bash /opt/ai-native-deploy/tests/office-smoke.sh || rc=1
exit "$rc"
