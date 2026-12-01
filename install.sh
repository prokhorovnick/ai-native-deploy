#!/usr/bin/env bash
# Установка офиса: OpenChamber с OpenCode и командой из 17 агентов (регламенты, агенты, скиллы — из этого репозитория).
# Только офис, без инфраструктуры: её потом готовят сами агенты на выделенном сервере (процесс «Подготовка среды»,
# PM → @meta). Сервер офиса: Debian 12/13, от 2 ГБ ОЗУ, Docker (ставится сам). Повторный запуск ничего не стирает.
#
#   git clone https://github.com/prokhorovnick/ai-native-deploy && cd ai-native-deploy && sudo ./install.sh
#
# Пароль OpenChamber спрашивается при установке (или --password-file). Ключ модели вносится в OpenChamber Desktop.
set -euo pipefail

REPO_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
CT=ai-native-office
IMAGE=ai-native/office
STATE=/var/lib/ai-native/office
MEMORY=2g
PORT=3000
PASSWORD_FILE=""
LLM_ENV=""
INTERACTIVE=1

usage() {
  cat <<'EOF'
Использование: sudo ./install.sh [флаги]
  --password-file <файл>   пароль OpenChamber из файла (первая строка); без флага — спросит
  --memory <объём>         предел памяти офиса (по умолчанию 2g)
  --port <порт>            порт OpenChamber на сервере (по умолчанию 3000)
  --llm-env <файл>         для автоматических проверок: OPENCODE_GO_API_KEY, LLM_DEFAULT_MODEL (обычно ключ модели
                           вносится в Desktop)
  --non-interactive        ничего не спрашивать
  -h, --help               эта справка
EOF
}

while [ $# -gt 0 ]; do
  case "$1" in
    --password-file) PASSWORD_FILE="$2"; shift 2 ;;
    --memory) MEMORY="$2"; shift 2 ;;
    --port) PORT="$2"; shift 2 ;;
    --llm-env) LLM_ENV="$2"; shift 2 ;;
    --non-interactive) INTERACTIVE=0; shift ;;
    -h|--help) usage; exit 0 ;;
    *) printf 'неизвестный флаг: %s\n' "$1" >&2; usage; exit 2 ;;
  esac
done

step() { printf '\n== %s\n' "$*"; }
ok()   { printf '  ✓ %s\n' "$*"; }
warn() { printf '  ! %s\n' "$*" >&2; }
die()  { printf '  ✗ %s\n' "$*" >&2; exit 1; }

set -a; . "${REPO_DIR}/platform/versions.env"; set +a

step "Проверка хоста"
[ "$(id -u)" -eq 0 ] || die "запустите от root: sudo ./install.sh"
. /etc/os-release
[ "${ID:-}" = debian ] || warn "проверено на Debian, здесь ${PRETTY_NAME:-неизвестно}"
mem_mb=$(awk '/MemTotal/ {print int($2/1024)}' /proc/meminfo)
[ "$mem_mb" -ge 1800 ] || die "нужно от 2 ГБ ОЗУ, здесь ${mem_mb} МБ"
disk_gb=$(df -BG --output=avail /var/lib | tail -1 | tr -dc '0-9')
[ "$disk_gb" -ge 15 ] || die "нужно от 15 ГБ свободного места в /var/lib, здесь ${disk_gb} ГБ"
ok "${PRETTY_NAME}, $(uname -m), ${mem_mb} МБ ОЗУ, свободно ${disk_gb} ГБ"
install -d -m 700 "$STATE"

step "Docker и пакеты"
need=()
for p in docker.io docker-cli git openssh-server sudo curl ca-certificates python3; do
  dpkg -s "$p" >/dev/null 2>&1 || need+=("$p")
done
if [ "${#need[@]}" -gt 0 ]; then
  DEBIAN_FRONTEND=noninteractive apt-get update -qq
  DEBIAN_FRONTEND=noninteractive apt-get install -y -qq --no-install-recommends "${need[@]}" >/dev/null \
    || die "apt не поставил: ${need[*]}"
fi
systemctl enable --now docker >/dev/null 2>&1 || true
for _ in $(seq 1 30); do docker info >/dev/null 2>&1 && break; sleep 2; done
docker info >/dev/null 2>&1 || die "Docker не запущен: systemctl status docker"
ok "Docker $(docker version --format '{{.Server.Version}}')"

step "Пользователь meta (агент meta обслуживает этот сервер)"
id meta >/dev/null 2>&1 || useradd -m -s /bin/bash -c "AI agent meta" meta
printf 'meta ALL=(ALL) NOPASSWD:ALL\n' > /etc/sudoers.d/90-meta
chmod 440 /etc/sudoers.d/90-meta
install -d -m 700 -o meta -g meta /home/meta/.ssh
if [ ! -s "${STATE}/meta_ed25519" ]; then
  ssh-keygen -q -t ed25519 -N '' -C "meta@ai-native-office" -f "${STATE}/meta_ed25519"
fi
install -m 600 -o meta -g meta "${STATE}/meta_ed25519.pub" /home/meta/.ssh/authorized_keys
install -d /etc/ssh/sshd_config.d
printf 'Match User meta\n    PasswordAuthentication no\n    KbdInteractiveAuthentication no\n' > /etc/ssh/sshd_config.d/90-ai-native.conf
systemctl reload ssh >/dev/null 2>&1 || systemctl reload sshd >/dev/null 2>&1 || true
ok "meta: вход по ключу, sudo без пароля"

step "Пароль OpenChamber"
if [ -n "$PASSWORD_FILE" ]; then
  [ -r "$PASSWORD_FILE" ] || die "не читается ${PASSWORD_FILE}"
  pass="$(head -n1 "$PASSWORD_FILE")"
elif [ -s "${STATE}/office.env" ] && grep -q '^OPENCHAMBER_UI_PASSWORD=' "${STATE}/office.env"; then
  pass="$(sed -n 's/^OPENCHAMBER_UI_PASSWORD=//p' "${STATE}/office.env" | head -n1)"
  ok "пароль оставлен прежним"
elif [ "$INTERACTIVE" -eq 1 ]; then
  while :; do
    read -rsp "  Придумайте пароль OpenChamber (от 12 символов): " pass; echo
    read -rsp "  Повторите: " again; echo
    [ "$pass" = "$again" ] && [ "${#pass}" -ge 12 ] && break
    warn "пароли не совпали или короче 12 символов"
  done
else
  die "нет пароля: передайте --password-file"
fi
[ "${#pass}" -ge 12 ] || die "пароль короче 12 символов"
( umask 077
  printf 'OPENCHAMBER_UI_PASSWORD=%s\n' "$pass" > "${STATE}/office.env"
  if [ -n "$LLM_ENV" ]; then
    [ -r "$LLM_ENV" ] || die "не читается ${LLM_ENV}"
    grep -E '^(OPENCODE_GO_API_KEY|LLM_DEFAULT_MODEL|LLM_BASE_URL|LLM_API_KEY|LLM_MODELS)=' "$LLM_ENV" >> "${STATE}/office.env" || true
  fi )
unset pass again
ok "пароль — в ${STATE}/office.env (только root)"

step "Образ офиса"
ctx="$(mktemp -d)"
trap 'rm -rf "$ctx"' EXIT
# Снимок репозитория без неотслеживаемого (local/.env, результаты тестов): git archive, иначе копия с исключениями.
if git -C "$REPO_DIR" rev-parse --verify -q HEAD >/dev/null 2>&1; then
  git -C "$REPO_DIR" -c safe.directory='*' archive --format=tar HEAD | tar -x -C "$ctx"
else
  tar -C "$REPO_DIR" --exclude=./.git --exclude=./local --exclude=./tests/results -cf - . | tar -x -C "$ctx"
fi
src_sum="$(cd "$ctx" && find . -type f -print0 | sort -z | xargs -0 sha256sum | sha256sum | cut -c1-12)"
if docker image inspect "${IMAGE}:${src_sum}" >/dev/null 2>&1; then
  ok "образ ${IMAGE}:${src_sum} уже собран"
else
  docker build -q --build-arg OPENCHAMBER_IMAGE="$OPENCHAMBER_IMAGE" -f "${ctx}/platform/office/Dockerfile" \
    -t "${IMAGE}:${src_sum}" -t "${IMAGE}:latest" "$ctx" >/dev/null || die "образ не собрался"
  ok "образ ${IMAGE}:${src_sum} собран (OpenChamber ${OPENCHAMBER_IMAGE##*:})"
fi

step "Офис"
docker volume create ai-native-office-data >/dev/null
docker volume create ai-native-office-run >/dev/null
# Ключ meta — в том ключей офиса (агенту закрыт правилами OpenCode); ключ этого хоста — в known_hosts.
docker run --rm -i --entrypoint sh -v ai-native-office-run:/r "${IMAGE}:${src_sum}" -c '
  mkdir -p /r/meta && umask 077 && cat > /r/meta/id_ed25519 && chown -R 1000:1000 /r/meta && chmod 700 /r/meta' \
  < "${STATE}/meta_ed25519"
docker run --rm -i --entrypoint sh -v ai-native-office-run:/r "${IMAGE}:${src_sum}" -c '
  cat > /r/meta/id_ed25519.pub && chown 1000:1000 /r/meta/id_ed25519.pub' < "${STATE}/meta_ed25519.pub"
gw="$(docker network inspect bridge -f '{{(index .IPAM.Config 0).Gateway}}')"
printf '%s %s\n' "$gw" "$(cut -d' ' -f1-2 /etc/ssh/ssh_host_ed25519_key.pub)" \
  | docker run --rm -i --entrypoint sh -v ai-native-office-run:/r "${IMAGE}:${src_sum}" -c '
    cat > /r/meta/known_hosts && chown 1000:1000 /r/meta/known_hosts'

# Контейнер пересоздаётся, если сменились образ, память, порт или пароль (тома с данными остаются).
cfg="$(printf '%s %s %s %s' "${IMAGE}:${src_sum}" "$MEMORY" "$PORT" "$(sha256sum "${STATE}/office.env" | cut -c1-12)" | sha256sum | cut -c1-12)"
if [ "$(docker inspect -f '{{index .Config.Labels "ai-native.config"}}' "$CT" 2>/dev/null || true)" != "$cfg" ]; then
  docker rm -f "$CT" >/dev/null 2>&1 || true
  docker run -d --name "$CT" --restart unless-stopped --label "ai-native.config=${cfg}" \
    --memory "$MEMORY" --memory-swap "$MEMORY" \
    --cap-add NET_ADMIN \
    --env-file "${STATE}/office.env" \
    -p "${PORT}:3000" \
    -v ai-native-office-data:/data -v ai-native-office-run:/var/run/office \
    "${IMAGE}:${src_sum}" >/dev/null || die "контейнер офиса не запустился"
  ok "контейнер ${CT} запущен (память до ${MEMORY})"
else
  ok "контейнер ${CT} уже на этой версии"
fi

printf '  ждём OpenChamber'
for _ in $(seq 1 120); do
  code="$(curl -s -o /dev/null -w '%{http_code}' "http://127.0.0.1:${PORT}/" 2>/dev/null || true)"
  [ "$code" = 200 ] && break
  printf '.'; sleep 5
done
echo
[ "$code" = 200 ] || die "OpenChamber не ответил за 10 минут: docker logs ${CT}"
ok "OpenChamber отвечает"

step "Проверка офиса"
OC_URL="http://127.0.0.1:${PORT}" bash "${REPO_DIR}/tests/office-smoke.sh" || warn "не все проверки офиса прошли — см. выше"

addr="$(hostname -I | awk '{print $1}')"
step "Готово"
printf '  OpenChamber Desktop → Settings → Remote Instances → Add server: http://%s:%s, пароль — заданный выше.\n' "$addr" "$PORT"
printf '  Ключ модели: в Desktop подключите провайдера (например, OpenCode Go) и выберите модель.\n'
printf '  Первая задача PM: «Подготовь среду для продакшна» — он спросит серверы и проведёт через установку.\n'
printf '  Порт %s открыт без шифрования: до готовой среды заходите через SSH-туннель или в доверенной сети.\n' "$PORT"
