# Общие функции install.sh: вывод, ожидания, kubectl, состояние. Подключается через source.

STATE_DIR="${STATE_DIR:-/var/lib/ai-native}"
SECRETS_DIR="${STATE_DIR}/secrets"

say()  { printf '%s\n' "$*"; }
step() { printf '\n== %s\n' "$*"; }
ok()   { printf '  ✓ %s\n' "$*"; }
warn() { printf '  ! %s\n' "$*" >&2; }
die()  { printf '  ✗ %s\n' "$*" >&2; exit 1; }

kc() { k3s kubectl "$@"; }

# Повтор команды с паузой: retry <попыток> <пауза> <команда…>
retry() {
  local n="$1" pause="$2" i; shift 2
  for ((i = 1; i <= n; i++)); do
    if "$@"; then return 0; fi
    sleep "$pause"
  done
  return 1
}

# Ждать, пока объект появится: wait_exists <namespace> <kind/name> [секунд]
wait_exists() {
  local ns="$1" obj="$2" t="${3:-180}" i
  for ((i = 0; i < t; i += 3)); do
    kc -n "$ns" get "$obj" >/dev/null 2>&1 && return 0
    sleep 3
  done
  return 1
}

# Ждать готовности: wait_rollout <namespace> <deployment|statefulset|daemonset>/<name> [секунд]
wait_rollout() {
  local ns="$1" obj="$2" t="${3:-300}"
  wait_exists "$ns" "$obj" "$t" || die "${obj} в ${ns} не появился за ${t} с"
  if ! kc -n "$ns" rollout status "$obj" --timeout="${t}s" >/dev/null; then
    rollout_diag "$ns" "$obj"
    die "${obj} в ${ns} не готов за ${t} с: kubectl -n ${ns} describe ${obj}"
  fi
  ok "${ns}/${obj} готов"
}

# Почему не поднялось: поды объекта, их контейнеры (включая init) и последние события — в журнал установки.
rollout_diag() {
  local ns="$1" obj="$2" sel
  sel="$(kc -n "$ns" get "$obj" -o go-template='{{range $k, $v := .spec.selector.matchLabels}}{{$k}}={{$v}},{{end}}' 2>/dev/null | sed 's/,$//')"
  [ -n "$sel" ] || return 0
  warn "поды ${obj}:"
  kc -n "$ns" get pods -l "$sel" -o go-template='{{range .items}}  {{.metadata.name}} {{.status.phase}}{{range .status.initContainerStatuses}} init:{{.name}}={{if .state.running}}running{{else if .state.waiting}}{{.state.waiting.reason}}{{else if .state.terminated}}{{.state.terminated.reason}}({{.state.terminated.exitCode}}){{end}}/r{{.restartCount}}{{end}}{{range .status.containerStatuses}} {{.name}}={{if .state.running}}running{{else if .state.waiting}}{{.state.waiting.reason}}{{else if .state.terminated}}{{.state.terminated.reason}}{{end}}/r{{.restartCount}}{{end}}{{"\n"}}{{end}}' 2>&1 | sed 's/^/    /' >&2
  kc -n "$ns" get events --sort-by=.lastTimestamp 2>/dev/null | tail -8 | sed 's/^/    /' >&2
  local p c
  for p in $(kc -n "$ns" get pods -l "$sel" -o name 2>/dev/null | head -2); do
    for c in $(kc -n "$ns" get "$p" -o jsonpath='{.spec.initContainers[*].name} {.spec.containers[*].name}' 2>/dev/null); do
      kc -n "$ns" logs "$p" -c "$c" --tail=12 2>/dev/null | sed "s/^/    ${c}: /" >&2
    done
  done
}

# Подставить переменные ${VAR} из окружения в файл и применить: apply_tpl <файл>…
apply_tpl() {
  local f
  for f in "$@"; do
    envsubst_safe < "$f" | kc apply -f - >/dev/null || die "не применился ${f}"
  done
}

# То же без выхода при ошибке — для повторов: retry 10 5 apply_tpl_try <файл>
apply_tpl_try() { envsubst_safe < "$1" | kc apply -f - >/dev/null 2>&1; }

# Подстановка только ${UPPER_CASE} переменных, которые заданы в окружении; остальное не трогаем.
envsubst_safe() {
  perl -pe 's/\$\{([A-Z][A-Z0-9_]*)\}/exists $ENV{$1} ? $ENV{$1} : "\${$1}"/ge'
}

# Случайная строка для паролей и ключей: rand_str [длина]
rand_str() { openssl rand -base64 96 | tr -dc 'A-Za-z0-9' | cut -c1-"${1:-32}"; }  # без tr | head: под pipefail head роняет tr сигналом

# Значение из файла секретов, создаётся один раз: secret_value <имя> [длина]
secret_value() {
  local f="${SECRETS_DIR}/$1"
  if [ ! -s "$f" ]; then
    umask 077; rand_str "${2:-32}" > "$f"
  fi
  cat "$f"
}

# Создать или обновить Secret из пар ключ=файл: put_secret <ns> <имя> --from-file=… --from-literal=…
put_secret() {
  local ns="$1" name="$2"; shift 2
  kc -n "$ns" create secret generic "$name" "$@" --dry-run=client -o yaml | kc apply -f - >/dev/null \
    || die "Secret ${ns}/${name} не записан"
}

# Шаг уже сделан? Маркеры — только для необратимых действий (инициализация Vault и т.п.).
done_mark()  { : > "${STATE_DIR}/done.$1"; }
is_done()    { [ -f "${STATE_DIR}/done.$1" ]; }
