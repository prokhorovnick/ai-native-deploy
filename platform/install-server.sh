#!/usr/bin/env bash
# Инфраструктура среды AI-native разработки на выделенном сервере Debian 13 (minimal): k3s, Istio, git, Taskwarrior,
# Vault, Authelia, Kafka, логи и метрики, реестр и сборка образов. Офис (OpenChamber с агентами) стоит отдельно
# (install.sh в корне) и подключается к инфраструктуре туннелем WireGuard. Запускает ops из офиса (platform-install)
# по задаче подготовки среды; можно и руками. Повторный запуск ничего не стирает.
#
#   sudo platform/install-server.sh --domain ai.example.com --meta-pubkey-file meta.pub --office-wg-pubkey-file office-wg.pub
#   sudo platform/install-server.sh --profile local …     # стенд в Docker: домен localtest.me, без проверок ресурсов
set -euo pipefail

REPO_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
export REPO_DIR

PROFILE=server
DOMAIN=""
PASSWORD_FILE=""
META_PUBKEY_FILE=""
DNS_UPSTREAM=""
OFFICE_WG_PUBKEY_FILE=""
OFFICE_ADDR=""
OFFICE_DOMAIN=""
INTERACTIVE=1
FIREWALL=1
ONLY_STEPS=""

usage() {
  cat <<'EOF'
Использование: sudo platform/install-server.sh [флаги]
  --domain <имя>                 домен: OpenChamber на https://<имя> (если нет --office-domain), сервисы на https://<сервис>.<имя>
  --password-file <файл>         пароль заказчика для входа в сервисы (Authelia); без флага — сгенерируется
  --meta-pubkey-file <файл>      публичный ключ meta из офиса (вход на этот сервер для обслуживания)
  --office-wg-pubkey-file <файл> публичный ключ WireGuard офиса — туннель офис ↔ инфраструктура
  --office-addr <ip>             адрес офиса: туннель и SSH принимаются только с него (по умолчанию — с любого)
  --dns "<addr…>"                DNS узла (по умолчанию 9.9.9.9 149.112.112.112)
  --office-domain <имя>          у офиса свой домен (HTTPS на сервере офиса): вход инфраструктуры OpenChamber не отдаёт
  --no-firewall                  не ставить фаервол хоста
  --profile local|server         local — стенд в Docker (без проверок ресурсов, домен localtest.me)
  --steps a,b,c                  выполнить только эти шаги
  --non-interactive              ничего не спрашивать
  -h, --help                     эта справка
EOF
}

while [ $# -gt 0 ]; do
  case "$1" in
    --domain) DOMAIN="$2"; shift 2 ;;
    --password-file) PASSWORD_FILE="$2"; shift 2 ;;
    --meta-pubkey-file) META_PUBKEY_FILE="$2"; shift 2 ;;
    --office-wg-pubkey-file) OFFICE_WG_PUBKEY_FILE="$2"; shift 2 ;;
    --office-addr) OFFICE_ADDR="$2"; shift 2 ;;
    --dns) DNS_UPSTREAM="${2//,/ }"; shift 2 ;;
    --office-domain) OFFICE_DOMAIN="$2"; shift 2 ;;
    --no-firewall) FIREWALL=0; shift ;;
    --profile) PROFILE="$2"; shift 2 ;;
    --steps) ONLY_STEPS="$2"; shift 2 ;;
    --non-interactive) INTERACTIVE=0; shift ;;
    -h|--help) usage; exit 0 ;;
    *) printf 'неизвестный флаг: %s\n' "$1" >&2; usage; exit 2 ;;
  esac
done
export META_PUBKEY_FILE OFFICE_WG_PUBKEY_FILE OFFICE_ADDR OFFICE_DOMAIN DNS_UPSTREAM FIREWALL WITH_WEB=0

set -a
# shellcheck source=platform/versions.env
. "${REPO_DIR}/platform/versions.env"
set +a

for lib in "${REPO_DIR}"/platform/lib/*.sh; do
  # shellcheck source=/dev/null
  . "$lib"
done

case "$PROFILE" in
  local) BASE_DOMAIN="localtest.me" ;;
  server) BASE_DOMAIN="${DOMAIN:-}" ;;
  *) die "--profile: local или server" ;;
esac
export PROFILE DOMAIN BASE_DOMAIN WITH_WEB

# Пароль заказчика для входа в логи, метрики, Vault UI и stage (Authelia): из файла, из прошлой установки или новый.
ask_password() {
  step "Пароль заказчика (вход в сервисы)"
  if [ -n "$PASSWORD_FILE" ]; then
    [ -r "$PASSWORD_FILE" ] || die "не читается ${PASSWORD_FILE}"
    CUSTOMER_PASSWORD="$(head -n1 "$PASSWORD_FILE")"
    [ "${#CUSTOMER_PASSWORD}" -ge 12 ] || die "пароль короче 12 символов"
  elif kc -n security get secret customer-auth >/dev/null 2>&1; then
    ok "пароль оставлен прежним"
    return 0
  else
    CUSTOMER_PASSWORD="$(rand_str 24)"
  fi
  ( umask 077; printf '%s\n' "$CUSTOMER_PASSWORD" > "${SECRETS_DIR}/customer-password" )
  put_secret security customer-auth --from-literal=password="$CUSTOMER_PASSWORD"
  ok "пароль записан: на сервере — sudo cat ${SECRETS_DIR}/customer-password (логин customer)"
}

ask_domain() {
  [ "$PROFILE" = "server" ] || return 0
  if [ -z "$BASE_DOMAIN" ] && [ "$INTERACTIVE" -eq 1 ]; then
    read -rp "  Домен сервера (A-запись на этот IP), пусто — без домена: " DOMAIN
    BASE_DOMAIN="$DOMAIN"
  fi
  if [ -z "$BASE_DOMAIN" ]; then
    BASE_DOMAIN="$(hostname -I | awk '{print $1}').sslip.io"
    warn "домен не задан: сервисы будут на ${BASE_DOMAIN} с самоподписанным сертификатом"
  fi
  export DOMAIN BASE_DOMAIN
}

step_preflight()  { host_preflight; }
step_packages()   { host_packages; }
step_dns()        { host_dns; }
step_k3s()        { k3s_install; }
step_meta()       { host_meta_user; }
step_namespaces() {
  step "Пространства имён"
  kc apply -f "${REPO_DIR}/platform/k8s/00-namespaces.yaml" >/dev/null
  ask_domain
  ask_password
}
step_istio()      { istio_install; }
step_gateway()    { gateway_install; }

ALL_STEPS="preflight packages dns firewall k3s meta namespaces istio gateway security kafka observability registry images git taskwarrior roles office smoke summary"

run_step() {
  local s="$1"
  if declare -F "step_${s}" >/dev/null; then
    "step_${s}"
  else
    warn "шаг ${s} пока не реализован — пропускаю"
  fi
}

main() {
  mkdir -p "$STATE_DIR"; chmod 700 "$STATE_DIR"
  local steps="$ALL_STEPS" s
  [ -n "$ONLY_STEPS" ] && steps="${ONLY_STEPS//,/ }"
  # Шаги после k3s требуют пароль и домен: при выборочном запуске подтягиваем их отдельно.
  for s in $steps; do
    run_step "$s"
  done
}

main "$@"
