#!/usr/bin/env bash
# Стенд ядра в Docker: сервер офиса (Debian 13 + systemd), внутри — тот же install.sh, что и на сервере заказчика.
#   ./tests/stand/up.sh        поднять стенд и поставить офис из текущего репозитория
#   ./tests/stand/down.sh      остановить (данные остаются);  ./tests/stand/destroy.sh — удалить
# OpenChamber: http://127.0.0.1:3000, пароль — в tests/stand/.env (создаётся при первом запуске).
set -euo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO="$(cd "${HERE}/../.." && pwd)"
IMAGE=ai-native-debian:13
OFFICE=ai-native-office-host
ENV_FILE="${HERE}/.env"

docker info >/dev/null 2>&1 || { echo "Docker не запущен: откройте Docker Desktop" >&2; exit 1; }
[ -f "$ENV_FILE" ] || { umask 077; printf 'OPENCHAMBER_PASSWORD=%s\n' "$(openssl rand -hex 12)" > "$ENV_FILE"; }
grep -q '^OPENCHAMBER_PASSWORD=' "$ENV_FILE" || { umask 077; printf 'OPENCHAMBER_PASSWORD=%s\n' "$(openssl rand -hex 12)" >> "$ENV_FILE"; }

BUILD_SUM="$(cat "${HERE}/Dockerfile" "${HERE}/entrypoint.sh" | shasum -a 256 | cut -c1-16)"
docker build -q --provenance=false --label "ai-native.build=${BUILD_SUM}" -t "$IMAGE" "$HERE" >/dev/null

state="$(docker inspect -f '{{.State.Status}}' "$OFFICE" 2>/dev/null || true)"
if [ -n "$state" ] && [ "$(docker inspect -f '{{index .Config.Labels "ai-native.build"}}' "$OFFICE")" != "$BUILD_SUM" ]; then
  docker rm -f "$OFFICE" >/dev/null; state=""
fi
if [ -z "$state" ]; then
  docker run -d --name "$OFFICE" --hostname "$OFFICE" \
    --privileged --cgroupns=private --security-opt seccomp=unconfined --security-opt apparmor=unconfined \
    --tmpfs /run --tmpfs /run/lock --tmpfs /tmp \
    -v ai-native-office-docker:/var/lib/docker -v ai-native-office-state:/var/lib/ai-native \
    -v "${REPO}:/opt/ai-native-deploy:ro" -p 127.0.0.1:3000:3000 "$IMAGE" >/dev/null
elif [ "$state" != running ]; then
  docker start "$OFFICE" >/dev/null
fi
for _ in $(seq 1 60); do
  case "$(docker exec "$OFFICE" systemctl is-system-running 2>/dev/null || true)" in running|degraded) break ;; esac
  sleep 2
done

# Образ OpenChamber: тянем на хосте и загружаем в Docker стенда — изнутри сеть медленная, а образ большой.
BASE_IMAGE="$(sed -n 's/^OPENCHAMBER_IMAGE=//p' "${REPO}/platform/versions.env" | head -n1)"
if ! docker exec "$OFFICE" docker image inspect "$BASE_IMAGE" >/dev/null 2>&1; then
  docker pull -q "$BASE_IMAGE" >/dev/null
  docker save "$BASE_IMAGE" | docker exec -i "$OFFICE" docker load >/dev/null
  echo "образ ${BASE_IMAGE##*:} загружен в стенд"
fi

# Сеть контейнера офиса: отдельная — сеть по умолчанию вложенного Docker совпадает с адресом самого стенда.
# Сеть создаётся в Docker внутри стенда (там, где работает install.sh).
docker exec "$OFFICE" docker network inspect ai-native-stand >/dev/null 2>&1 \
  || docker exec "$OFFICE" docker network create ai-native-stand >/dev/null

OC_PASSWORD="$(sed -n 's/^OPENCHAMBER_PASSWORD=//p' "$ENV_FILE" | head -n1)"
docker exec -i "$OFFICE" sh -c 'umask 077 && cat > /root/oc-pass' <<<"$OC_PASSWORD"
docker exec -e OFFICE_BUILD_NETWORK=host -e OFFICE_DOCKER_NETWORK=ai-native-stand "$OFFICE" \
  bash /opt/ai-native-deploy/install.sh --non-interactive --password-file /root/oc-pass
echo "OpenChamber: http://127.0.0.1:3000, пароль — в ${ENV_FILE}"
