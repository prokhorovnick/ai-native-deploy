#!/usr/bin/env bash
# Локальный стенд в Docker: как у заказчика — сервер офиса и пустой сервер разработки.
#   ai-native-office-host — Debian 13 + systemd; внутри install.sh ставит Docker и офис (контейнер, память до 2 ГБ)
#   ai-native-dev-1       — Debian 13 + systemd + SSH, пустой: инфраструктуру на нём готовят агенты (PM → @meta)
#   ./local/up.sh              поднять или обновить стенд (офис переустанавливается из текущего репозитория)
#   ./local/up.sh --dev-key    добавить ключ meta офиса на dev-1 (то, что делает заказчик по просьбе PM)
# OpenChamber: http://127.0.0.1:3000, пароль — OPENCHAMBER_PASSWORD в local/.env. Вход инфраструктуры: https://*.localtest.me:8443
set -euo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO="$(dirname "$HERE")"
IMAGE=ai-native-debian:13
NET=ai-native
OFFICE=ai-native-office-host
DEV=ai-native-dev-1
ENV_FILE="${HERE}/.env"
MIN_FREE_GB="${MIN_FREE_GB:-8}"

docker info >/dev/null 2>&1 || { echo "Docker не запущен: откройте Docker Desktop" >&2; exit 1; }
free_gb=$(df -k "$HOME" | awk 'NR==2 {print int($4/1024/1024)}')
[ "$free_gb" -ge "$MIN_FREE_GB" ] || { echo "на диске свободно ${free_gb} ГБ, нужно от ${MIN_FREE_GB}" >&2; exit 1; }
[ -f "$ENV_FILE" ] || { echo "нет ${ENV_FILE}: OPENCHAMBER_PASSWORD и (для проверок) OPENCODE_GO_API_KEY" >&2; exit 1; }
if ! grep -q '^OPENCHAMBER_PASSWORD=' "$ENV_FILE"; then
  printf 'OPENCHAMBER_PASSWORD=%s\n' "$(openssl rand -hex 12)" >> "$ENV_FILE"
  chmod 600 "$ENV_FILE"
fi

if [ "${1:-}" = "--dev-key" ]; then
  key="$(docker exec "$OFFICE" docker exec ai-native-office cat /var/run/office/meta/id_ed25519.pub 2>/dev/null || true)"
  [ -n "$key" ] || key="$(docker exec "$OFFICE" docker exec -u openchamber ai-native-office host key)"
  docker exec -i "$DEV" sh -c 'install -d -m 700 /root/.ssh && touch /root/.ssh/authorized_keys && chmod 600 /root/.ssh/authorized_keys
    read -r k; grep -qxF "$k" /root/.ssh/authorized_keys || echo "$k" >> /root/.ssh/authorized_keys' <<<"$key"
  echo "ключ meta добавлен root на ${DEV} ($(docker inspect -f '{{(index .NetworkSettings.Networks "'"$NET"'").IPAddress}}' "$DEV"))"
  exit 0
fi

BUILD_SUM="$(cat "${HERE}/Dockerfile" "${HERE}/entrypoint.sh" | shasum -a 256 | cut -c1-16)"
docker build -q --provenance=false --label "ai-native.build=${BUILD_SUM}" -t "$IMAGE" "$HERE" >/dev/null
docker network inspect "$NET" >/dev/null 2>&1 || docker network create "$NET" >/dev/null

run_host() {  # run_host <имя> <аргументы docker run…>
  local name="$1"; shift
  local state
  state="$(docker inspect -f '{{.State.Status}}' "$name" 2>/dev/null || true)"
  if [ -n "$state" ] && [ "$(docker inspect -f '{{index .Config.Labels "ai-native.build"}}' "$name")" != "$BUILD_SUM" ]; then
    docker rm -f "$name" >/dev/null; state=""
  fi
  if [ -z "$state" ]; then
    docker run -d --name "$name" --hostname "$name" --network "$NET" \
      --privileged --cgroupns=private --security-opt seccomp=unconfined --security-opt apparmor=unconfined \
      --tmpfs /run --tmpfs /run/lock --tmpfs /tmp "$@" "$IMAGE" >/dev/null
  elif [ "$state" != running ]; then
    docker start "$name" >/dev/null
  fi
  for _ in $(seq 1 60); do
    case "$(docker exec "$name" systemctl is-system-running 2>/dev/null || true)" in running|degraded) return 0 ;; esac
    sleep 2
  done
}

# Сервер офиса: Docker внутри (том для образов), репозиторий — только чтение.
run_host "$OFFICE" -v ai-native-office-docker:/var/lib/docker -v ai-native-office-state:/var/lib/ai-native \
  -v "${REPO}:/opt/ai-native-deploy:ro" -p 127.0.0.1:3000:3000
# Пустой сервер разработки: тома для k3s, порты входа инфраструктуры.
run_host "$DEV" -v ai-native-dev1-rancher:/var/lib/rancher -v ai-native-dev1-kubelet:/var/lib/kubelet \
  -v ai-native-dev1-state:/var/lib/ai-native -p 127.0.0.1:8443:443 -p 127.0.0.1:8080:80

OC_PASSWORD="$(sed -n 's/^OPENCHAMBER_PASSWORD=//p' "$ENV_FILE" | head -n1)"
docker exec -i "$OFFICE" sh -c 'umask 077 && cat > /root/oc-pass' <<<"$OC_PASSWORD"
grep -E '^(OPENCODE_GO_API_KEY|LLM_DEFAULT_MODEL)=' "$ENV_FILE" | docker exec -i "$OFFICE" sh -c 'umask 077 && cat > /root/llm.env'
docker exec "$OFFICE" bash /opt/ai-native-deploy/install.sh --non-interactive --password-file /root/oc-pass --llm-env /root/llm.env
echo "dev-1: $(docker inspect -f '{{(index .NetworkSettings.Networks "'"$NET"'").IPAddress}}' "$DEV") (пустой; ключ meta — ./local/up.sh --dev-key)"
