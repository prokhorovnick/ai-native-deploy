#!/usr/bin/env bash
# Смоук: реестр образов, BuildKit, свои образы. Запуск с Mac: KUBECONFIG=local/.kube/config tests/smoke.d/40-registry.sh
set -u
cd "$(dirname "$0")/../.."
export KUBECONFIG="${KUBECONFIG:-$PWD/local/.kube/config}"

fail=0
pass() { printf '  ✓ %s\n' "$*"; }
bad()  { printf '  ✗ %s\n' "$*"; fail=1; }
check() { local d="$1"; shift; if "$@" >/dev/null 2>&1; then pass "$d"; else bad "$d"; fi; }

proxy() { kubectl get --raw "/api/v1/namespaces/infra/services/registry:5000/proxy/$1"; }

echo "== 40 реестр и BuildKit"

for d in registry buildkitd; do
  n="$(kubectl -n infra get deployment "$d" -o jsonpath='{.status.availableReplicas}' 2>/dev/null)"
  [ "${n:-0}" -ge 1 ] && pass "infra/${d} доступен" || bad "infra/${d} не доступен"
done

np="$(kubectl -n infra get svc registry -o jsonpath='{.spec.type}:{.spec.ports[0].port}:{.spec.ports[0].nodePort}' 2>/dev/null)"
[ "$np" = "NodePort:5000:30500" ] && pass "Service registry: 5000, NodePort 30500" || bad "Service registry: ${np:-нет}"
check "Service buildkitd:1234" kubectl -n infra get svc buildkitd -o jsonpath='{.spec.ports[?(@.port==1234)].port}'

check "реестр отвечает на /v2/" proxy v2/

for img in office/git office/taskwarrior; do
  tags="$(proxy "v2/${img}/tags/list" 2>/dev/null)"
  case "$tags" in
    *'"1"'*'src-'*|*'src-'*'"1"'*) pass "образ ${img}:1 есть в реестре ($(printf '%s' "$tags" | grep -o 'src-[0-9a-f]*' | head -1))" ;;
    *) bad "образа ${img}:1 нет в реестре (${tags:-пустой ответ})" ;;
  esac
done

check "buildkitd видит worker" kubectl -n infra exec deploy/buildkitd -- buildctl debug workers

# Агентский путь: buildctl по tcp, пуш в registry.infra, insecure
job="smoke-build-$$"
bk_image="$(kubectl -n infra get deployment buildkitd -o jsonpath='{.spec.template.spec.containers[0].image}')"
kubectl -n infra delete job "$job" --ignore-not-found >/dev/null 2>&1
cat <<EOF | kubectl apply -f - >/dev/null
apiVersion: batch/v1
kind: Job
metadata: {name: ${job}, namespace: infra}
spec:
  backoffLimit: 0
  activeDeadlineSeconds: 240
  template:
    spec:
      restartPolicy: Never
      containers:
        - name: build
          image: ${bk_image}
          command: ["sh", "-ec"]
          args:
            - |
              mkdir /tmp/c && cd /tmp/c
              printf 'FROM scratch\nCOPY hello /hello\n' > Dockerfile
              echo smoke > hello
              buildctl --addr tcp://buildkitd.infra.svc.cluster.local:1234 build --frontend dockerfile.v0 \
                --local context=. --local dockerfile=. \
                --output type=image,name=registry.infra.svc.cluster.local:5000/smoke/hello:1,push=true,registry.insecure=true
              buildctl --addr tcp://buildkitd.infra.svc.cluster.local:1234 prune --all >/dev/null
          securityContext: {runAsUser: 1000, runAsGroup: 1000, allowPrivilegeEscalation: false}
EOF
if kubectl -n infra wait --for=condition=complete "job/${job}" --timeout=240s >/dev/null 2>&1; then
  if proxy "v2/smoke/hello/tags/list" 2>/dev/null | grep -q '"1"'; then
    pass "buildctl собрал и запушил smoke/hello:1 в registry.infra.svc.cluster.local:5000"
  else
    bad "сборка прошла, но smoke/hello:1 нет в реестре"
  fi
else
  bad "сборка buildctl не удалась: kubectl -n infra logs job/${job}"
  kubectl -n infra logs "job/${job}" --tail=15 2>&1 | sed 's/^/      /'
fi
kubectl -n infra delete job "$job" --ignore-not-found --wait=false >/dev/null 2>&1
kubectl -n infra exec deploy/registry -- rm -rf /var/lib/registry/docker/registry/v2/repositories/smoke >/dev/null 2>&1

[ "$fail" -eq 0 ] && echo "ОК: реестр и BuildKit" || echo "ПРОВАЛ: реестр и BuildKit"
exit "$fail"
