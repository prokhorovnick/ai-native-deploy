#!/usr/bin/env bash
# Смоук: git (gitolite), Taskwarrior, роли и kubeconfig. Запуск с Mac: tests/smoke.d/60-office.sh
# Тестовые данные (репозиторий products/smoke-*, ветки, задача) удаляются в конце.
set -u
cd "$(dirname "$0")/../.."
ROOT="$PWD"
export KUBECONFIG="${KUBECONFIG:-$ROOT/local/.kube/config}"

fail=0
pass() { printf '  ✓ %s\n' "$*"; }
bad()  { printf '  ✗ %s\n' "$*"; fail=1; }
check() { local d="$1"; shift; if "$@" >/dev/null 2>&1; then pass "$d"; else bad "$d"; fi; }
expect_ok()   { local d="$1"; shift; if "$@" >/dev/null 2>&1; then pass "$d"; else bad "$d"; fi; }
expect_deny() { local d="$1"; shift; if "$@" >/dev/null 2>&1; then bad "$d (ожидали отказ, прошло)"; else pass "$d"; fi; }

WORK="$(mktemp -d)"
PF_PID=""
TASK_UUID=""
PRODUCT="smoke-$(date +%s)"
cleanup() {
  [ -n "$PF_PID" ] && { kill "$PF_PID" >/dev/null 2>&1; wait "$PF_PID" 2>/dev/null; }
  if [ -n "$TASK_UUID" ]; then
    task_exec task "$TASK_UUID" delete >/dev/null 2>&1; task_exec task "$TASK_UUID" purge >/dev/null 2>&1
  fi
  kubectl -n office exec git-0 -- rm -rf "/var/lib/git/repositories/products/${PRODUCT}.git" >/dev/null 2>&1
  rm -rf "$WORK"
}
trap cleanup EXIT

task_exec() { kubectl -n office exec -i taskwarrior-0 -c task -- "$@"; }
secret_key() { kubectl -n office get secret "$1" -o "jsonpath={.data['$2']}" 2>/dev/null | base64 -d; }

echo "== 60 office: git, Taskwarrior, роли"

# --- Поды
for p in git-0 taskwarrior-0; do
  ready="$(kubectl -n office get pod "$p" -o jsonpath='{.status.conditions[?(@.type=="Ready")].status}' 2>/dev/null)"
  [ "$ready" = "True" ] && pass "office/${p} Ready" || bad "office/${p} не Ready"
done
case "$(kubectl -n office get pod git-0 -o jsonpath='{.spec.containers[0].image}' 2>/dev/null)" in
  localhost:30500/office/git:*) pass "git-0 запущен из образа localhost:30500 (узел тянет из реестра)" ;;
  *) bad "git-0 запущен не из localhost:30500" ;;
esac
check "Service git:22" kubectl -n office get svc git -o jsonpath='{.spec.ports[?(@.port==22)].port}'

# --- Секреты и роли
ROLES="$(sed -n '/^# >>> roles/,/^# <<< roles/p' platform/office/bin/as-role | sed -e '1d;$d' -e "s/^ROLE_TABLE='//" -e "s/'\$//" | cut -d'|' -f1)"
nroles="$(printf '%s\n' "$ROLES" | wc -l | tr -d ' ')"
missing=""
for r in $ROLES office; do
  [ -n "$(secret_key role-ssh "$r")" ] || missing="$missing $r"
done
[ -z "$missing" ] && [ -n "$(secret_key role-ssh known_hosts)" ] \
  && pass "Secret role-ssh: ключи ${nroles} ролей, office и known_hosts" || bad "Secret role-ssh неполный:${missing}"
missing=""
for r in $ROLES; do
  [ -n "$(secret_key role-kubeconfigs "$r")" ] || missing="$missing $r"
done
[ -z "$missing" ] && pass "Secret role-kubeconfigs: kubeconfig на каждую из ${nroles} ролей" || bad "Secret role-kubeconfigs: нет${missing}"
check "Secret gitolite-admin" test -n "$(secret_key gitolite-admin id_ed25519)"

# --- Ключи в каталог теста
mkdir -p "$WORK/keys"
for r in ops techlead backend pm methodologist office; do
  secret_key role-ssh "$r" > "$WORK/keys/$r"; chmod 600 "$WORK/keys/$r"
done
secret_key role-ssh known_hosts > "$WORK/known_hosts"

PORT=$((20000 + RANDOM % 20000))
kubectl -n office port-forward svc/git "${PORT}:22" >"$WORK/pf.log" 2>&1 &
PF_PID=$!
U="ssh://git@127.0.0.1:${PORT}"
gitr() { # gitr <ключ> <git-аргументы…>
  local r="$1"; shift
  GIT_TERMINAL_PROMPT=0 GIT_SSH_COMMAND="ssh -i $WORK/keys/$r -p $PORT -o IdentitiesOnly=yes -o BatchMode=yes -o ConnectTimeout=10 -o HostKeyAlias=git.office.svc.cluster.local -o UserKnownHostsFile=$WORK/known_hosts" \
    git "$@"
}
up=0
for _ in $(seq 1 20); do
  gitr office ls-remote "$U/spec" >/dev/null 2>&1 && { up=1; break; }
  sleep 1
done
[ "$up" -eq 1 ] && pass "ssh к git.office по ключу office; ключ хоста совпадает с known_hosts" || bad "ssh к git.office не работает (port-forward: $(tail -1 "$WORK/pf.log"))"

# --- Вход только по ключам
expect_deny "вход без ключа запрещён" env GIT_SSH_COMMAND="ssh -p $PORT -o BatchMode=yes -o PreferredAuthentications=password,keyboard-interactive -o PubkeyAuthentication=no -o HostKeyAlias=git.office.svc.cluster.local -o UserKnownHostsFile=$WORK/known_hosts" git ls-remote "$U/spec"

# --- Клоны ключом office и начальное наполнение
has_files() { [ -d "$1" ] && [ -n "$(find "$1" -type f -print -quit 2>/dev/null)" ]; }
for pair in knowledge:docs/politics skills:docs/skills spec:docs/spec arch:docs/arch stacks:docs/stacks platform:HEAD; do
  repo="${pair%%:*}"; src="${pair#*:}"
  if gitr office clone -q "$U/$repo" "$WORK/clone-$repo" >/dev/null 2>&1; then
    files="$(find "$WORK/clone-$repo" -path "$WORK/clone-$repo/.git" -prune -o -type f -print 2>/dev/null | wc -l | tr -d ' ')"
    if [ "$src" = "HEAD" ] || has_files "$ROOT/$src"; then
      [ "$files" -gt 0 ] && pass "office клонирует ${repo}: ${files} файлов (сид из ${src})" || bad "${repo} пуст, а источник ${src} не пуст: install.sh --steps git"
    else
      pass "office клонирует ${repo} (источник ${src} пуст — пустой репозиторий допустим)"
    fi
  else
    bad "office не клонирует ${repo}"
  fi
done
[ -f "$WORK/clone-platform/install.sh" ] && [ ! -f "$WORK/clone-platform/local/.env" ] \
  && pass "platform: install.sh на месте, local/.env и секреты не попали" || bad "platform: нет install.sh или попал local/.env"
git -C "$WORK/clone-platform" -c user.name=t -c user.email=t@t commit -q --allow-empty -m "t: смоук"
expect_deny "office не пишет (только чтение)" gitr office -C "$WORK/clone-platform" push origin HEAD:refs/heads/proposal/office/smoke

# --- products/<тест>: создаёт ops; main — только techlead; ветки разработчиков; теги — ops
expect_deny "backend не создаёт репозиторий products/*" gitr backend ls-remote "$U/products/${PRODUCT}"
expect_ok   "ops создаёт products/${PRODUCT}" gitr ops ls-remote "$U/products/${PRODUCT}"
P="$WORK/product"
gitr techlead clone -q "$U/products/${PRODUCT}" "$P" >/dev/null 2>&1
cd "$P" 2>/dev/null || { bad "не клонируется products/${PRODUCT}"; exit 1; }
git config user.name "Смоук"; git config user.email smoke@office.local
git checkout -q -b main 2>/dev/null
echo smoke > README.md; git add README.md; git commit -qm "chore: смоук"
expect_deny "backend не пушит в main продукта" gitr backend push origin HEAD:refs/heads/main
expect_deny "ops не пушит в main продукта" gitr ops push origin HEAD:refs/heads/main
expect_ok   "techlead пушит в main продукта" gitr techlead push origin HEAD:refs/heads/main
expect_ok   "backend пушит feature/…" gitr backend push origin HEAD:refs/heads/feature/smoke-1a2b3c4d
expect_ok   "backend пушит bugfix/…" gitr backend push origin HEAD:refs/heads/bugfix/smoke-1a2b3c4d
expect_deny "backend не пушит произвольную ветку" gitr backend push origin HEAD:refs/heads/dev
git tag v0.0.1
expect_deny "backend не пушит тег v*" gitr backend push origin v0.0.1
expect_ok   "ops пушит тег v*" gitr ops push origin v0.0.1
expect_ok   "backend удаляет свою feature-ветку" gitr backend push origin :refs/heads/feature/smoke-1a2b3c4d
cd "$ROOT" || exit 1

# --- skills и knowledge: права по отделам (проверяем только отказы и свою ветку, main не меняем)
if [ -d "$WORK/clone-skills/.git" ]; then
  S="$WORK/clone-skills"
  git -C "$S" -c user.name=t -c user.email=t@t commit -q --allow-empty -m "t: смоук"
  expect_deny "backend не пушит в main skills" gitr backend -C "$S" push origin HEAD:refs/heads/main
  expect_ok   "backend пушит proposal/backend/… в skills" gitr backend -C "$S" push origin HEAD:refs/heads/proposal/backend/smoke
  expect_deny "backend не пушит чужой proposal/pm/…" gitr backend -C "$S" push origin HEAD:refs/heads/proposal/pm/smoke
  gitr backend -C "$S" push -q origin :refs/heads/proposal/backend/smoke >/dev/null 2>&1
fi
if [ -d "$WORK/clone-stacks/.git" ]; then
  T="$WORK/clone-stacks"
  git -C "$T" -c user.name=t -c user.email=t@t commit -q --allow-empty -m "t: смоук"
  expect_deny "backend не пушит в main stacks (стеки ведёт Ops)" gitr backend -C "$T" push origin HEAD:refs/heads/main
  expect_deny "techlead не пушит в main stacks" gitr techlead -C "$T" push origin HEAD:refs/heads/main
fi
if [ -d "$WORK/clone-knowledge/.git" ]; then
  K="$WORK/clone-knowledge"
  mkdir -p "$K/security"; echo smoke > "$K/security/smoke.md"
  git -C "$K" add -A; git -C "$K" -c user.name=t -c user.email=t@t commit -q -m "t: смоук"
  expect_deny "pm не пушит в knowledge/security/" gitr pm -C "$K" push origin HEAD:refs/heads/main
  expect_deny "backend не пушит в knowledge/security/" gitr backend -C "$K" push origin HEAD:refs/heads/main
fi

# --- Taskwarrior
out="$(task_exec task add project:smoke.test +feature role:backend gate:G1 rework:1 sev:SEV2 feature:spec/smoke/2026-01-01-test 'Проверка: кириллица и "кавычки"' 2>&1)"
TASK_UUID="$(printf '%s' "$out" | grep -Eo '[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}' | head -1)"
[ -n "$TASK_UUID" ] && pass "task add: ${TASK_UUID:0:8}" || bad "task add не вернул UUID: ${out}"
exp="$(task_exec task "$TASK_UUID" export 2>/dev/null)"
if printf '%s' "$exp" | python3 -c '
import sys, json
t = json.load(sys.stdin)[0]
assert t["role"] == "backend" and t["gate"] == "G1" and t["rework"] == 1 and t["sev"] == "SEV2"
assert t["feature"] == "spec/smoke/2026-01-01-test" and t["project"] == "smoke.test" and "feature" in t["tags"]
assert t["description"] == "Проверка: кириллица и \"кавычки\""
' 2>/dev/null; then
  pass "task export: UDA role, gate, rework, sev, feature и кириллица сохранились (json.array)"
else
  bad "task export: поля не совпали: ${exp}"
fi
expect_ok "task <uuid> done (без вопросов)" task_exec task "$TASK_UUID" done
st="$(task_exec task "$TASK_UUID" export 2>/dev/null | python3 -c 'import sys,json; print(json.load(sys.stdin)[0]["status"])' 2>/dev/null)"
[ "$st" = "completed" ] && pass "задача завершена: status=completed" || bad "статус после done: ${st}"
task_exec task "$TASK_UUID" delete >/dev/null 2>&1; task_exec task "$TASK_UUID" purge >/dev/null 2>&1; TASK_UUID=""

# --- RBAC: kubeconfig ролей (адрес API с Mac подменяем — внутри кластера https://kubernetes.default.svc)
API="$(kubectl config view --minify -o jsonpath='{.clusters[0].cluster.server}')"
for r in techlead ops monitoring; do secret_key role-kubeconfigs "$r" > "$WORK/kube-$r"; chmod 600 "$WORK/kube-$r"; done
grep -q 'server: https://kubernetes.default.svc' "$WORK/kube-techlead" && pass "kubeconfig техлида указывает на https://kubernetes.default.svc" || bad "kubeconfig техлида: другой адрес API"
rk() { local r="$1"; shift; kubectl --kubeconfig "$WORK/kube-$r" --server "$API" "$@"; }
expect_deny "kubeconfig techlead не создаёт под в office" rk techlead -n office run smoke-x --image=x --dry-run=server
expect_deny "kubeconfig techlead не читает секреты в office" rk techlead -n office get secrets
expect_ok   "kubeconfig ops: cluster-admin" rk ops auth can-i '*' '*'
grep -q 'namespace: default' "$WORK/kube-ops" && pass "kubeconfig ops: namespace задан явно (не namespace пода office)" || bad "kubeconfig ops: нет namespace в контексте"
expect_deny "ops: в office не создаёт (платформа — через install.sh)" rk ops -n office create configmap smoke-vap --from-literal=a=b --dry-run=server
expect_deny "ops: без -n не создаёт (namespace default — платформа)" rk ops create configmap smoke-vap --from-literal=a=b --dry-run=server
expect_deny "ops: не правит Kafka в infra" rk ops -n infra annotate statefulset kafka smoke=1 --dry-run=server
expect_ok   "ops: рестарт пода платформы (delete pod)" rk ops -n office delete pod taskwarrior-0 --dry-run=server
expect_deny "ops: не масштабирует Kafka" rk ops -n infra scale statefulset kafka --replicas=0 --dry-run=server
expect_ok   "ops: создаёт namespace продукта" rk ops create namespace "${PRODUCT}-stage" --dry-run=server
expect_ok   "kubeconfig monitoring читает поды кластера" rk monitoring get pods -A
expect_deny "kubeconfig monitoring не читает секреты" rk monitoring -n office get secrets
imp() { kubectl auth can-i "$@"; }
check "techlead: exec в kafka-0" imp create pods/kafka-0 --subresource=exec -n infra --as=system:serviceaccount:office:role-techlead
check "pm: exec в vault-0" imp create pods/vault-0 --subresource=exec -n security --as=system:serviceaccount:office:role-pm
expect_deny "pm: нет exec в kafka-0" imp create pods/kafka-0 --subresource=exec -n infra --as=system:serviceaccount:office:role-pm
expect_deny "backend: нет exec в vault-0" imp create pods/vault-0 --subresource=exec -n security --as=system:serviceaccount:office:role-backend
check "openchamber: exec в taskwarrior-0" imp create pods/taskwarrior-0 --subresource=exec -n office --as=system:serviceaccount:office:openchamber
expect_deny "openchamber: нет exec в git-0" imp create pods/git-0 --subresource=exec -n office --as=system:serviceaccount:office:openchamber

[ "$fail" -eq 0 ] && echo "ОК: office" || echo "ПРОВАЛ: office"
exit "$fail"
