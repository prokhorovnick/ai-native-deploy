#!/usr/bin/env bash
# Сценарии агентов в песочнице (рабочие сессии офиса, git и задачи не трогаются). Стенд — local/up.sh: харнесс
# работает в контейнере тестов рядом с офисом (та же сеть: туннель к инфраструктуре, DNS кластера), кластер — на
# ai-native-dev-1. Офис должен быть подключён к инфраструктуре (office-env → cluster).
#   tests/agents/run.sh                       все сценарии, skills из git кластера
#   tests/agents/run.sh --local-skills        проверить docs/skills из этого репозитория, не доставляя их
#   tests/agents/run.sh --only pm-intake,backend-feature --model routerai/glm-5.3 --keep
#   tests/agents/run.sh --scenarios e2e.py --timeout 10800   сквозной прогон фичи
# Итог — в tests/results/agents-<время>/ (results.json и переписка по каждому сценарию).
# Диск: старт при MIN_FREE_GB свободных (6, для e2e — 10); при STOP_FREE_GB (4) сторож останавливает прогон.
set -euo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO="$(cd "$HERE/../.." && pwd)"
OH=ai-native-office-host
TC=ai-native-tests
oh() { docker exec -i "$OH" "$@"; }                       # хост офиса
tc() { oh docker exec -i -u openchamber -e HOME=/tmp/sb/home \
         -e KUBECONFIG=/var/run/office/roles/kube/office "$TC" "$@"; }   # контейнер тестов
kubectl() { docker exec -i ai-native-dev-1 k3s kubectl "$@"; }  # кластер инфраструктуры
ONLY=""; MODEL=""; LOCAL_SKILLS=0; KEEP=0; TIMEOUT=900; SCEN=scenarios.py
while [ $# -gt 0 ]; do
  case "$1" in
    --only) ONLY="$2"; shift 2 ;;
    --model) MODEL="$2"; shift 2 ;;
    --local-skills) LOCAL_SKILLS=1; shift ;;
    --timeout) TIMEOUT="$2"; shift 2 ;;
    --keep) KEEP=1; shift ;;
    --scenarios) SCEN="$2"; shift 2 ;;
    *) echo "неизвестный флаг $1" >&2; exit 2 ;;
  esac
done

[ -n "$MODEL" ] || MODEL="$(sed -n 's/^LLM_DEFAULT_MODEL=//p' "${REPO}/local/.env" | head -n1)"
[ -n "$MODEL" ] || { echo "модель не задана: --model или LLM_DEFAULT_MODEL в local/.env" >&2; exit 2; }
[ "$(oh docker exec ai-native-office cat /var/run/office/mode 2>/dev/null)" = cluster ] \
  || { echo "офис не подключён к инфраструктуре (office-env → cluster): сначала «Подготовка среды»" >&2; exit 2; }

# Охрана диска: место, освобождённое внутри Docker Desktop, macOS сам не получает обратно, а кончившееся
# место роняет Docker вместе со стендом. Старт — при запасе, во время прогона — сторож, после — уборка.
MIN_FREE_GB="${MIN_FREE_GB:-$([ "$SCEN" = e2e.py ] && echo 10 || echo 6)}"
STOP_FREE_GB="${STOP_FREE_GB:-4}"
DOCKER_RAW="${HOME}/Library/Containers/com.docker.docker/Data/vms/0/data/Docker.raw"
free_gb() { df -k "$HOME" | awk 'NR==2 {print int($4/1024/1024)}'; }
raw_gb() { if [ -f "$DOCKER_RAW" ]; then du -k "$DOCKER_RAW" | awk '{printf "%.1f", $1/1024/1024}'; else echo "-"; fi; }
if [ "$(free_gb)" -lt "$MIN_FREE_GB" ]; then
  echo "На диске свободно $(free_gb) ГБ, для прогона нужно не меньше ${MIN_FREE_GB} (MIN_FREE_GB)" >&2
  exit 1
fi
RAW_BEFORE="$(raw_gb)"

# Остановить харнесс сигналом TERM: он уберёт текущий сценарий и запишет итоги по завершённым.
STOP_PY='import os, signal
for p in os.listdir("/proc"):
    try:
        argv = open(f"/proc/{p}/cmdline", "rb").read().split(b"\0")
        if b"/tmp/at/harness.py" in argv and int(p) != os.getpid():
            os.kill(int(p), signal.SIGTERM)
    except (OSError, ValueError):
        pass'
watchdog() {
  local f
  while sleep 30; do
    f="$(free_gb)"
    if [ "$f" -lt "$STOP_FREE_GB" ]; then
      echo "Сторож: на диске свободно ${f} ГБ (порог ${STOP_FREE_GB}) — останавливаю прогон" >&2
      tc python3 -c "$STOP_PY" >/dev/null 2>&1
      return 0
    fi
  done
}

WATCHDOG=""
finish() {
  local rc=$?
  set +e
  [ -n "$WATCHDOG" ] && { kill "$WATCHDOG"; wait "$WATCHDOG"; } 2>/dev/null
  if oh docker inspect "$TC" >/dev/null 2>&1; then
    local out
    out="${REPO}/tests/results/agents-$(date +%Y%m%d-%H%M%S)"
    if mkdir -p "$out" && tc tar -C /tmp/agent-results/run -cf - . 2>/dev/null | tar -x -C "$out"; then
      echo "Результаты: ${out}"
    fi
  fi
  # Реестр и BuildKit песочница не изолирует: образы учебного продукта demo убираем, место освобождаем.
  if kubectl -n infra exec deploy/registry -- test -d /var/lib/registry/docker/registry/v2/repositories/demo 2>/dev/null; then
    kubectl -n infra exec deploy/registry -- sh -c 'rm -rf /var/lib/registry/docker/registry/v2/repositories/demo &&
      registry garbage-collect --delete-untagged /etc/distribution/config.yml >/dev/null 2>&1' && echo "Образы demo убраны из реестра"
    # После garbage-collect — перезапуск реестра: в памяти работающего процесса не остаётся сведений об удалённых слоях.
    kubectl -n infra rollout restart deploy/registry >/dev/null 2>&1 && kubectl -n infra rollout status deploy/registry --timeout=120s >/dev/null 2>&1
    kubectl -n infra exec deploy/buildkitd -- buildctl --addr tcp://127.0.0.1:1234 prune --all >/dev/null 2>&1
  fi
  [ "$KEEP" -eq 1 ] || oh docker rm -f "$TC" >/dev/null 2>&1
  # Уборка с Mac: namespaces, появившиеся за прогон (харнесс убирает их сам, но не сможет, если под тестов без сети).
  if [ -n "${NS_BEFORE:-}" ]; then
    local left
    left="$(comm -13 <(printf '%s\n' "$NS_BEFORE") <(kubectl get ns -o name 2>/dev/null | sort))"
    if [ -n "$left" ]; then
      echo "$left" | xargs kubectl delete --wait=false >/dev/null 2>&1
      echo "Убраны namespaces прогона: $(echo "$left" | tr '\n' ' ')"
    fi
  fi
  # Локальный стенд: неиспользуемые образы узла и TRIM, чтобы файл диска Docker вернул место macOS.
  if docker inspect ai-native-dev-1 >/dev/null 2>&1; then
    docker exec ai-native-dev-1 sh -c 'k3s crictl rmi --prune >/dev/null 2>&1; fstrim /var/lib/rancher >/dev/null 2>&1'
    oh sh -c 'fstrim /var/lib/docker >/dev/null 2>&1' || true
    echo "Диск Docker: ${RAW_BEFORE} → $(raw_gb) ГБ; свободно на диске: $(free_gb) ГБ"
  fi
  exit "$rc"
}
trap finish EXIT

set -a; . "${REPO}/platform/versions.env"; set +a
NS_BEFORE="$(kubectl get ns -o name | sort)"
# Контейнер тестов: образ офиса, сеть офиса (туннель и DNS кластера), ключи ролей — только чтение, память до 2 ГБ.
oh docker rm -f "$TC" >/dev/null 2>&1 || true
oh docker run -d --name "$TC" --network container:ai-native-office --memory 2g --memory-swap 2g \
  -v ai-native-office-run:/var/run/office:ro --entrypoint sleep ai-native/office:latest infinity >/dev/null
oh sh -c "docker exec ai-native-office cat /etc/resolv.conf | docker exec -i -u root $TC sh -c 'cat > /etc/resolv.conf'"
oh docker exec -u root "$TC" sh -c 'mkdir -p /tmp/sb /tmp/agent-results && chown openchamber:openchamber /tmp/sb /tmp/agent-results'

# Харнесс, сценарии и заготовки (fixtures) — одним архивом.
COPYFILE_DISABLE=1 tar -C "$HERE" --exclude='__pycache__' -cf - harness.py scenarios.py e2e.py fixtures \
  | tc sh -c 'rm -rf /tmp/at && mkdir -p /tmp/at && tar --warning=no-unknown-keyword -x -C /tmp/at'
args=(--model "$MODEL" --scenarios "/tmp/at/${SCEN}" --timeout "$TIMEOUT" --out /tmp/agent-results/run)
[ -n "$ONLY" ] && args+=(--only "$ONLY")
[ "$KEEP" -eq 1 ] && args+=(--keep)
if [ "$LOCAL_SKILLS" -eq 1 ]; then
  COPYFILE_DISABLE=1 tar -C "${REPO}/docs/skills" -cf - . | tc sh -c 'rm -rf /tmp/at/skills && mkdir -p /tmp/at/skills && tar --warning=no-unknown-keyword -x -C /tmp/at/skills'
  args+=(--skills /tmp/at/skills)
fi
# Ключ модели — через stdin в файл, который харнесс читает и сразу удаляет (не в аргументах команд).
grep -E '^(OPENCODE_GO_API_KEY|LLM_DEFAULT_MODEL)=' "${REPO}/local/.env" | tc sh -c 'umask 077; cat > /tmp/at/.llm.env'

echo "Модель: ${MODEL}; свободно на диске: $(free_gb) ГБ, сторож остановит прогон при ${STOP_FREE_GB} ГБ"
watchdog &
WATCHDOG=$!
set +e
HOST_IP="$(oh docker network inspect bridge -f '{{(index .IPAM.Config 0).Gateway}}')"
oh docker exec -i -u openchamber -e HOME=/tmp/sb/home -e KUBECONFIG=/var/run/office/roles/kube/office -e HOST_IP="$HOST_IP" \
  "$TC" python3 /tmp/at/harness.py "${args[@]}"
rc=$?
set -e
exit "$rc"
