#!/usr/bin/env bash
# Смоук: VictoriaLogs (логи подов), VictoriaMetrics (метрики), Fluent Bit.
set -uo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
export KUBECONFIG="${KUBECONFIG:-${ROOT}/local/.kube/config}"

fail=0
pass() { printf '  ✓ %s\n' "$*"; }
bad()  { printf '  ✗ %s\n' "$*"; fail=1; }
proxy() { kubectl get --raw "/api/v1/namespaces/observability/services/$1/proxy/$2" 2>/dev/null; }

echo "Логи и метрики"
for o in statefulset/victoria-logs statefulset/victoria-metrics; do
  r="$(kubectl -n observability get "$o" -o jsonpath='{.status.readyReplicas}' 2>/dev/null)"
  [ "${r:-0}" -ge 1 ] && pass "${o#*/} Ready" || bad "${o#*/} не Ready"
done
want="$(kubectl -n observability get ds fluent-bit -o jsonpath='{.status.desiredNumberScheduled}' 2>/dev/null)"
have="$(kubectl -n observability get ds fluent-bit -o jsonpath='{.status.numberReady}' 2>/dev/null)"
[ -n "$want" ] && [ "${have:-0}" = "$want" ] && [ "$want" -ge 1 ] && pass "fluent-bit Ready на ${have} узлах" || bad "fluent-bit: готово ${have:-0} из ${want:-?}"

logs="$(proxy victoria-logs:9428 'select/logsql/query?query=%7Bnamespace%3D%22istio-system%22%7D&limit=1')"
[[ "$logs" == *'"namespace":"istio-system"'* ]] && pass "в VictoriaLogs есть логи из istio-system" || bad "в VictoriaLogs нет логов из istio-system"
[[ "$logs" == *'"pod":"'* && "$logs" == *'"container":"'* ]] && pass "у записей есть поля потока namespace/pod/container" || bad "нет полей потока namespace/pod/container"

m="$(proxy victoria-metrics:8428 'api/v1/query?query=container_memory_working_set_bytes')"
[[ "$m" == *'"result":[{'* ]] && pass "в VictoriaMetrics есть container_memory_working_set_bytes" || bad "в VictoriaMetrics нет container_memory_working_set_bytes"
t="$(proxy victoria-metrics:8428 'api/v1/query?query=count(up%7Bjob%3D%22pods%22%7D%3D%3D1)')"
[[ "$t" == *'"result":[{'* ]] && pass "promscrape собирает поды с prometheus.io/scrape" || bad "нет целей job=pods"

exit "$fail"
