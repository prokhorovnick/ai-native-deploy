#!/usr/bin/env bash
# Смоук: Vault (распечатан, права ролей) и Authelia (вход на logs./metrics./vault.).
# С Mac: KUBECONFIG=local/.kube/config. Адрес входа: BASE_DOMAIN (localtest.me), HTTPS_PORT (8443), GATEWAY_IP (127.0.0.1).
set -uo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
export KUBECONFIG="${KUBECONFIG:-${ROOT}/local/.kube/config}"
BASE_DOMAIN="${BASE_DOMAIN:-localtest.me}"; HTTPS_PORT="${HTTPS_PORT:-8443}"; GATEWAY_IP="${GATEWAY_IP:-127.0.0.1}"
PORT_SUFFIX=":${HTTPS_PORT}"; [ "$HTTPS_PORT" = 443 ] && PORT_SUFFIX=""

fail=0
pass() { printf '  ✓ %s\n' "$*"; }
bad()  { printf '  ✗ %s\n' "$*"; fail=1; }
check() { local name="$1"; shift; if "$@" >/dev/null 2>&1; then pass "$name"; else bad "$name"; fi; }
refuse() { local name="$1"; shift; if "$@" >/dev/null 2>&1; then bad "$name (разрешено, а должно быть отказано)"; else pass "$name"; fi; }

secret_key() { kubectl -n "$1" get secret "$2" -o "jsonpath={.data['$3']}" 2>/dev/null | base64 -d; }
# vault <роль> <аргументы…>: токен роли уходит первой строкой stdin, а не аргументом
vault_as() {
  local role="$1" tok; shift
  tok="$(secret_key office role-vault-tokens "$role")"
  [ -n "$tok" ] || return 1
  printf '%s\n' "$tok" | kubectl -n security exec -i vault-0 -c vault -- \
    sh -c 'IFS= read -r VAULT_TOKEN; export VAULT_TOKEN; exec vault "$@"' sh "$@"
}
http() { # http <хост> [curl-аргументы…] → код ответа
  local host="$1"; shift
  curl -sk --max-time 20 --resolve "${host}.${BASE_DOMAIN}:${HTTPS_PORT}:${GATEWAY_IP}" -o /dev/null -w '%{http_code}' "$@" "https://${host}.${BASE_DOMAIN}${PORT_SUFFIX}/"
}

echo "Vault"
ready="$(kubectl -n security get pod vault-0 -o jsonpath='{.status.containerStatuses[*].ready}' 2>/dev/null)"
[ "$ready" = "true true" ] && pass "vault-0 Ready (vault + unsealer)" || bad "vault-0 не Ready: ${ready:-нет пода}"
st="$(kubectl -n security exec vault-0 -c vault -- vault status -format=json 2>/dev/null || true)"
[[ "$st" == *'"initialized": true'* && "$st" == *'"sealed": false'* ]] && pass "Vault инициализирован и распечатан" || bad "Vault запечатан или не инициализирован"

stamp="$(date +%s)"
check "ops: kv put secret/products/smoke/stage/k" vault_as ops kv put secret/products/smoke/stage/k "v=${stamp}"
[ "$(vault_as ops kv get -field=v secret/products/smoke/stage/k 2>/dev/null)" = "$stamp" ] && pass "ops: kv get возвращает записанное" || bad "ops: kv get не вернул записанное"
check "ops: kv put secret/products/smoke/prod/k" vault_as ops kv put secret/products/smoke/prod/k "v=${stamp}"
[ "$(vault_as ops kv get -field=v secret/products/smoke/prod/k 2>/dev/null)" = "$stamp" ] && pass "ops: читает prod" || bad "ops: не читает prod"
refuse "tester: чтение secret/products/smoke/prod/k запрещено" vault_as tester kv get secret/products/smoke/prod/k
check  "tester: чтение secret/products/smoke/stage/k разрешено" vault_as tester kv get secret/products/smoke/stage/k
refuse "tester: запись в stage запрещена" vault_as tester kv put secret/products/smoke/stage/k v=1
refuse "techlead: чтение prod запрещено" vault_as techlead kv get secret/products/smoke/prod/k
check  "techlead: чтение stage разрешено" vault_as techlead kv get secret/products/smoke/stage/k
check  "pm: запись secret/incoming/smoke" vault_as pm kv put secret/incoming/smoke "v=${stamp}"
refuse "pm: чтение secret/incoming/smoke запрещено" vault_as pm kv get secret/incoming/smoke
check  "ops: чтение secret/incoming/smoke" vault_as ops kv get secret/incoming/smoke
check  "ops: запись secret/data/smoke/k (раздел данных)" vault_as ops kv put secret/data/smoke/k "v=${stamp}"
check  "data-engineer: чтение secret/data/smoke/k" vault_as data-engineer kv get secret/data/smoke/k
refuse "data-engineer: запись в secret/data/smoke/k запрещена" vault_as data-engineer kv put secret/data/smoke/k v=1
refuse "data-analyst: чтение stage запрещено" vault_as data-analyst kv get secret/products/smoke/stage/k
# Уборка корневым токеном — проверка запущена на самом сервере (install-server.sh, шаг smoke).
if [ -r /var/lib/ai-native/secrets/vault-init.json ]; then
  root="$(sed -n 's/.*"root_token": *"\([^"]*\)".*/\1/p' /var/lib/ai-native/secrets/vault-init.json)"
  for p in products/smoke/stage/k products/smoke/prod/k incoming/smoke data/smoke/k; do
    printf '%s\n' "$root" | kubectl -n security exec -i vault-0 -c vault -- \
      sh -c 'IFS= read -r VAULT_TOKEN; export VAULT_TOKEN; exec vault kv metadata delete "$1"' sh "secret/$p" >/dev/null 2>&1
  done
fi

echo "Authelia"
check "под authelia Ready" kubectl -n security wait --for=condition=Ready pod -l app=authelia --timeout=30s
[ "$(http auth)" = 200 ] && pass "auth.${BASE_DOMAIN}: портал отвечает 200" || bad "auth.${BASE_DOMAIN}: портал не отвечает"
ocpass="$(secret_key security customer-auth password)"
for h in logs metrics vault; do
  out="$(curl -sk --max-time 20 --resolve "${h}.${BASE_DOMAIN}:${HTTPS_PORT}:${GATEWAY_IP}" -o /dev/null -w '%{http_code} %{redirect_url}' -H 'Accept: text/html' "https://${h}.${BASE_DOMAIN}${PORT_SUFFIX}/")"
  [[ "$out" == "302 https://auth.${BASE_DOMAIN}"* ]] && pass "${h}.: без входа → 302 на auth" || bad "${h}.: без входа ожидали 302 на auth, получили: ${out}"
  code="$(http "$h" -u "customer:${ocpass}")"
  case "$code" in 200|301|302|307) pass "${h}.: Basic customer → ${code}" ;; *) bad "${h}.: Basic customer → ${code}" ;; esac
done
[ "$(http logs -u "customer:неверный-пароль")" = 401 ] && pass "logs.: неверный пароль → 401" || bad "logs.: неверный пароль не дал 401"
[ "$(http logs -u "customer:${ocpass}")" = 200 ] && pass "logs.: Basic customer → 200" || bad "logs.: Basic customer не дал 200"
opspass="$(secret_key office role-authelia ops)"; pmpass="$(secret_key office role-authelia pm)"
[ "$(http logs -u "ops:${opspass}")" = 200 ] && pass "logs.: роль ops (operations) → 200" || bad "logs.: роль ops не вошла"
[ "$(http logs -u "pm:${pmpass}")" = 403 ] && pass "logs.: роль pm (management) → 403" || bad "logs.: роль pm должна получать 403"

# stage продукта — за входом: маршрут на шлюзе в namespace <продукт>-stage (бэкенда нет — вход проверяется раньше).
ST="smoke$(date +%s)-stage"
kubectl create namespace "$ST" >/dev/null 2>&1
kubectl apply -f - >/dev/null 2>&1 <<YAML
apiVersion: gateway.networking.k8s.io/v1
kind: HTTPRoute
metadata: {name: smoke, namespace: ${ST}}
spec:
  parentRefs: [{name: public, namespace: istio-ingress}]
  hostnames: ["${ST}.${BASE_DOMAIN}"]
  rules: [{backendRefs: [{name: smoke, port: 80}]}]
YAML
out=""
for _ in $(seq 1 15); do
  out="$(curl -sk --max-time 10 --resolve "${ST}.${BASE_DOMAIN}:${HTTPS_PORT}:${GATEWAY_IP}" -o /dev/null -w '%{http_code} %{redirect_url}' -H 'Accept: text/html' "https://${ST}.${BASE_DOMAIN}${PORT_SUFFIX}/")"
  [[ "$out" == 302* ]] && break
  sleep 2
done
[[ "$out" == "302 https://auth.${BASE_DOMAIN}"* ]] && pass "stage продукта (${ST}.): без входа → 302 на auth" || bad "stage продукта без входа: ожидали 302 на auth, получили: ${out}"
kubectl delete namespace "$ST" --wait=false >/dev/null 2>&1

exit "$fail"
