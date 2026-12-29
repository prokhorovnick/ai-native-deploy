#!/usr/bin/env bash
# Ядро: установка офиса — OpenCode и OpenChamber на сервере офиса.
# Агентов в ядре нет: они ставятся в проект из репозитория харнесса (см. README).
#   git clone https://github.com/prokhorovnick/ai-native-deploy && cd ai-native-deploy && sudo ./install.sh
#
# Пароль OpenChamber спрашивается при установке (или --password-file). Ключ модели вносится в OpenChamber Desktop.
set -euo pipefail

REPO_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
CT=ai-native-office
IMAGE=ai-native/office
STATE=/var/lib/ai-native/office
MEMORY=""
SWAP=2g
DOMAIN=""
PORT=3000
PASSWORD_FILE=""
INTERACTIVE=1

usage() {
  cat <<'EOF'
Использование: sudo ./install.sh [флаги]
  --password-file <файл>   пароль OpenChamber из файла (первая строка); без флага — спросит
  --domain <имя>           HTTPS на домене (A-запись на этот сервер, порты 80 и 443): Caddy + Let's Encrypt;
                           порт OpenChamber тогда открыт только локально
  --memory <объём>         предел памяти офиса (по умолчанию 3g на сервере от 3,6 ГБ ОЗУ,
                           2g от 2,6 ГБ, иначе ОЗУ минус 512 МБ)
  --swap <объём>           предел подкачки офиса (по умолчанию 2g; 0 — без подкачки);
                           если на сервере подкачки меньше, установщик включает файл /swapfile
  --port <порт>            порт OpenChamber на сервере (по умолчанию 3000)
  --non-interactive        ничего не спрашивать
  -h, --help               эта справка
EOF
}

while [ $# -gt 0 ]; do
  case "$1" in
    --password-file) PASSWORD_FILE="$2"; shift 2 ;;
    --domain) DOMAIN="$2"; shift 2 ;;
    --memory) MEMORY="$2"; shift 2 ;;
    --swap) SWAP="$2"; shift 2 ;;
    --port) PORT="$2"; shift 2 ;;
    --non-interactive) INTERACTIVE=0; shift ;;
    -h|--help) usage; exit 0 ;;
    *) printf 'неизвестный флаг: %s\n' "$1" >&2; usage; exit 2 ;;
  esac
done

step() { printf '\n== %s\n' "$*"; }
ok()   { printf '  ✓ %s\n' "$*"; }
warn() { printf '  ! %s\n' "$*" >&2; }
die()  { printf '  ✗ %s\n' "$*" >&2; exit 1; }

# Объём памяти в мегабайты: 3g → 3072, 2048m → 2048, 512 → 512.
to_mb() {
  local v="${1:-}" n u
  [[ "$v" =~ ^([0-9]+)([kmgKMG]?)$ ]] || return 1
  n="${BASH_REMATCH[1]}"
  u="${BASH_REMATCH[2],,}"
  case "$u" in
    g) printf '%s' "$(( n * 1024 ))" ;;
    k) printf '%s' "$(( n / 1024 ))" ;;
    *) printf '%s' "$n" ;;
  esac
}

# Память контейнера по умолчанию, МБ: от 3,6 ГБ ОЗУ — 3 ГБ, от 2,6 ГБ — 2 ГБ, иначе ОЗУ минус 512 МБ.
default_memory_mb() {
  local mem_mb="$1"
  if [ "$mem_mb" -ge 3600 ]; then printf '%s' 3072
  elif [ "$mem_mb" -ge 2600 ]; then printf '%s' 2048
  else printf '%s' "$(( mem_mb - 512 ))"
  fi
}

# Активная подкачка сервера, МБ.
server_swap_mb() {
  awk '/^SwapTotal:/ {print int($2/1024); f=1} END {if (!f) print 0}' /proc/meminfo 2>/dev/null || printf '%s' 0
}

# Включён ли этот файл подкачки.
swap_is_on() {
  [ -r /proc/swaps ] || return 1
  awk -v p="$1" 'NR>1 && $1==p {f=1} END {exit !f}' /proc/swaps
}

# Подкачка сервера: контейнеру нужен свой swap, а на сервере его может не быть. Включаем /swapfile
# нужного размера; нехватка прав или запрет swapon — предупреждение, установка продолжается.
ensure_swap() {
  local need_mb="$1" have_mb deficit path="/swapfile" file_mb size_mb
  have_mb="$(server_swap_mb)"
  if [ "$need_mb" -le 0 ]; then
    ok "подкачка контейнера не запрошена"
    return 0
  fi
  if [ "$have_mb" -ge "$need_mb" ]; then
    ok "подкачка сервера: ${have_mb} МБ (нужно ${need_mb} МБ) — хватает"
    return 0
  fi
  deficit=$(( need_mb - have_mb ))
  if [ -e "$path" ] && swap_is_on "$path"; then
    # Включённую подкачку не уменьшаем и не отключаем: недостающее место добираем отдельным файлом.
    path="/swapfile-extra"
    while [ -e "$path" ] && swap_is_on "$path"; do path="${path}-2"; done
  fi
  file_mb=0
  if [ -e "$path" ]; then
    file_mb=$(( $(stat -c %s "$path" 2>/dev/null || printf '0') / 1048576 ))
    if [ "$file_mb" -lt "$deficit" ]; then rm -f "$path" || true; file_mb=0; fi
  fi
  size_mb="$deficit"
  if [ "$file_mb" -gt "$size_mb" ]; then size_mb="$file_mb"; fi
  if [ "$file_mb" -eq 0 ]; then
    fallocate -l "${size_mb}M" "$path" 2>/dev/null \
      || dd if=/dev/zero of="$path" bs=1M count="$size_mb" status=none 2>/dev/null \
      || { warn "не удалось создать файл подкачки ${path}"; return 0; }
  fi
  # Готовый файл тоже готовим заново: он не включён (включённый не трогаем), значит mkswap ему не вредит.
  chmod 600 "$path" 2>/dev/null || warn "не удалось выставить права 600 на ${path}"
  mkswap "$path" >/dev/null 2>&1 || { warn "не удалось подготовить подкачку ${path} (mkswap)"; rm -f "$path"; return 0; }
  if swap_is_on "$path"; then
    ok "подкачка ${path} уже включена"
  elif swapon "$path" 2>/dev/null; then
    ok "подкачка ${path} включена (${size_mb} МБ)"
  else
    warn "не удалось включить подкачку ${path} (swapon) — подкачка контейнера работать не будет"
    rm -f "$path" || true
    return 0
  fi
  grep -q "^${path}[[:space:]]" /etc/fstab 2>/dev/null \
    || printf '%s none swap sw 0 0\n' "$path" >> /etc/fstab 2>/dev/null \
    || warn "не удалось дописать ${path} в /etc/fstab — после перезагрузки подкачка не включится"
}

set -a; . "${REPO_DIR}/platform/versions.env"; set +a

step "Проверка хоста"
[ "$(id -u)" -eq 0 ] || die "запустите от root: sudo ./install.sh"
. /etc/os-release
[ "${ID:-}" = debian ] || warn "проверено на Debian, здесь ${PRETTY_NAME:-неизвестно}"
mem_mb=$(awk '/MemTotal/ {print int($2/1024)}' /proc/meminfo)
[ "$mem_mb" -ge 1800 ] || die "нужно от 2 ГБ ОЗУ, здесь ${mem_mb} МБ"
disk_gb=$(df -BG --output=avail /var/lib | tail -1 | tr -dc '0-9')
# Первая установка тянет образ OpenChamber (~2,5 ГБ); обновлению хватает места на новый слой.
need_gb=15; docker image inspect "${IMAGE}:latest" >/dev/null 2>&1 && need_gb=5
[ "$disk_gb" -ge "$need_gb" ] || die "нужно от ${need_gb} ГБ свободного места в /var/lib, здесь ${disk_gb} ГБ"
ok "${PRETTY_NAME}, $(uname -m), ${mem_mb} МБ ОЗУ, свободно ${disk_gb} ГБ"
install -d -m 700 "$STATE"
if [ -z "$MEMORY" ]; then
  MEMORY="$(default_memory_mb "$mem_mb")m"
fi
memory_mb="$(to_mb "$MEMORY")" || die "неверный объём памяти: ${MEMORY} (пример: 3g, 2048m)"
[ "$memory_mb" -gt 0 ] || die "память должна быть больше нуля: ${MEMORY}"
# Подкачка контейнера: по умолчанию 2 ГБ, 0 — без подкачки.
swap_mb="$(to_mb "$SWAP")" || die "неверный объём подкачки: ${SWAP} (пример: 2g, 2048m)"
# Домен запоминается: повторный запуск без --domain оставляет прежний.
if [ -n "$DOMAIN" ]; then
  [[ "$DOMAIN" =~ ^[a-z0-9.-]+$ ]] || die "домен неверного вида: ${DOMAIN}"
  printf '%s\n' "$DOMAIN" > "${STATE}/domain"
elif [ -s "${STATE}/domain" ]; then
  DOMAIN="$(cat "${STATE}/domain")"
fi

step "Docker и пакеты"
pkgs=(docker.io docker-cli git curl ca-certificates python3)
[ -n "$DOMAIN" ] && pkgs+=(caddy)
need=()
for p in "${pkgs[@]}"; do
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

step "Пользователь meta (агент meta обслуживает сервер офиса)"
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
  # Прежний пароль заказчика не отвергаем — только предупреждаем.
  [ "${#pass}" -ge 12 ] || { warn "прежний пароль короче 12 символов — смените: --password-file"; kept_short=1; }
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
[ "${#pass}" -ge 12 ] || [ "${kept_short:-0}" = 1 ] || die "пароль короче 12 символов"
( umask 077; printf 'OPENCHAMBER_UI_PASSWORD=%s\n' "$pass" > "${STATE}/office.env" )
unset pass again
ok "пароль — в ${STATE}/office.env (только root)"

step "Образ офиса"
ctx="$(mktemp -d)"
trap 'rm -rf "$ctx"' EXIT
# Снимок репозитория без неотслеживаемого (tests/stand/.env, результаты тестов).
if git -C "$REPO_DIR" rev-parse --verify -q HEAD >/dev/null 2>&1; then
  git -C "$REPO_DIR" -c safe.directory='*' archive --format=tar HEAD | tar -x -C "$ctx"
else
  tar -C "$REPO_DIR" --exclude=./.git --exclude=./tests/results -cf - . | tar -x -C "$ctx"
fi
src_sum="$(cd "$ctx" && find . -type f -print0 | sort -z | xargs -0 sha256sum | sha256sum | cut -c1-12)"
if docker image inspect "${IMAGE}:${src_sum}" >/dev/null 2>&1; then
  ok "образ ${IMAGE}:${src_sum} уже собран"
else
  # OFFICE_BUILD_NETWORK=host — для стенда: внутри контейнера со вложенным Docker сеть сборки идёт через
  # сеть самого контейнера, иначе DNS в сборочном контейнере не работает.
  build_net=(); [ -n "${OFFICE_BUILD_NETWORK:-}" ] && build_net=(--network "${OFFICE_BUILD_NETWORK}")
  docker build -q "${build_net[@]}" --build-arg OPENCHAMBER_IMAGE="$OPENCHAMBER_IMAGE" \
    --build-arg KROKI_IMAGE="$KROKI_IMAGE" \
    --build-arg KROKI_BPMN_IMAGE="$KROKI_BPMN_IMAGE" \
    --build-arg PLANTUML_VERSION="$PLANTUML_VERSION" --build-arg PLANTUML_SHA256="$PLANTUML_SHA256" \
    --build-arg PLANTUML_EXT_REPO="$PLANTUML_EXT_REPO" --build-arg PLANTUML_EXT_REF="$PLANTUML_EXT_REF" \
    -f "${ctx}/platform/office/Dockerfile" \
    -t "${IMAGE}:${src_sum}" -t "${IMAGE}:latest" "$ctx" >/dev/null || die "образ не собрался"
  ok "образ ${IMAGE}:${src_sum} собран (OpenChamber ${OPENCHAMBER_IMAGE##*:})"
  # Прошлые версии образа офиса: один предыдущий (самый новый) оставляем для отката, более старые удаляем.
  prev="$(docker image ls "$IMAGE" --format '{{.CreatedAt}}|{{.Tag}}' | sort -r | cut -d'|' -f2 \
    | grep -v -x -e latest -e "$src_sum" || true)"
  printf '%s\n' "$prev" | tail -n +2 \
    | while read -r t; do [ -n "$t" ] && docker rmi "${IMAGE}:${t}" >/dev/null 2>&1 || true; done
fi

step "Уборка офиса по расписанию"
install -m 755 "${REPO_DIR}/platform/office/maintenance.sh" /usr/local/sbin/office-maintenance.sh
install -m 644 "${REPO_DIR}/platform/office/office-maintenance.service" /etc/systemd/system/office-maintenance.service
install -m 644 "${REPO_DIR}/platform/office/office-maintenance.timer" /etc/systemd/system/office-maintenance.timer
systemctl daemon-reload >/dev/null 2>&1 || true
systemctl enable --now office-maintenance.timer >/dev/null 2>&1 || true
ok "таймер office-maintenance.timer: уборка раз в час, если диск занят больше 80%"

step "Подкачка сервера"
ensure_swap "$swap_mb"

step "Офис"
docker volume create ai-native-office-data >/dev/null
docker volume create ai-native-office-run >/dev/null
# Ключ meta — в том ключей офиса (агенту закрыт правилами OpenCode); ключ сервера — в known_hosts.
docker run --rm -i --entrypoint sh -v ai-native-office-run:/r "${IMAGE}:${src_sum}" -c '
  mkdir -p /r/meta && umask 077 && cat > /r/meta/id_ed25519 && chown -R 1000:1000 /r/meta && chmod 700 /r/meta' \
  < "${STATE}/meta_ed25519"
docker run --rm -i --entrypoint sh -v ai-native-office-run:/r "${IMAGE}:${src_sum}" -c '
  cat > /r/meta/id_ed25519.pub && chown 1000:1000 /r/meta/id_ed25519.pub' < "${STATE}/meta_ed25519.pub"
# Контейнер пересоздаётся, если сменились образ, память, подкачка, порт или пароль (тома с данными остаются).
# Порт OpenChamber открыт всегда (пароль защищает); домен добавляет HTTPS через Caddy.
bind="${PORT}:3000"
cfg="$(printf '%s %s %s %s %s %s %s' "${IMAGE}:${src_sum}" "$memory_mb" "$swap_mb" "$bind" \
  "${OFFICE_DOCKER_NETWORK:-}" "$(sha256sum "${STATE}/office.env" | cut -c1-12)" | sha256sum | cut -c1-12)"
if [ "$(docker inspect -f '{{index .Config.Labels "ai-native.config"}}' "$CT" 2>/dev/null || true)" != "$cfg" ]; then
  docker rm -f "$CT" >/dev/null 2>&1 || true
  # OFFICE_DOCKER_NETWORK — своя сеть для контейнера (стенд: сеть по умолчанию совпадает с сетью самого стенда).
  net_args=(); [ -n "${OFFICE_DOCKER_NETWORK:-}" ] && net_args=(--network "${OFFICE_DOCKER_NETWORK}")
  # ulimit core=0 — падающий процесс не пишет multi-гигабайтный core-дамп в слой контейнера (диск забивался
  # так четыре раза за неделю). /tmp — tmpfs с лимитом: временные файлы OpenCode (work-деревья) не съедают диск
  # и исчезают при перезапуске.
  docker run -d --name "$CT" --restart unless-stopped --label "ai-native.config=${cfg}" "${net_args[@]}" \
    --memory "${memory_mb}m" --memory-swap "$(( memory_mb + swap_mb ))m" \
    --ulimit core=0 \
    --tmpfs /tmp:rw,size=2g,mode=1777 \
    --env-file "${STATE}/office.env" \
    -p "$bind" \
    -v ai-native-office-data:/data -v ai-native-office-run:/var/run/office \
    "${IMAGE}:${src_sum}" >/dev/null || die "контейнер офиса не запустился"
  ok "контейнер ${CT} запущен (память до ${memory_mb} МБ, подкачка до ${swap_mb} МБ)"
else
  ok "контейнер ${CT} уже на этой версии"
fi

# Отпечаток сервера офиса — для команды host (вход meta по ключу). Шлюз берём у созданного контейнера:
# сеть контейнера может отличаться от сети по умолчанию.
gw="$(docker inspect -f '{{range .NetworkSettings.Networks}}{{.Gateway}}{{end}}' "$CT")"
printf '%s %s\n' "$gw" "$(cut -d' ' -f1-2 /etc/ssh/ssh_host_ed25519_key.pub)" \
  | docker run --rm -i --entrypoint sh -e GW="$gw" -v ai-native-office-run:/r "${IMAGE}:${src_sum}" -c '
    k=/r/meta/known_hosts; touch "$k"; grep -v "^${GW} " "$k" > "$k.new" || true; cat >> "$k.new"
    mv "$k.new" "$k" && chown 1000:1000 "$k"'
ok "отпечаток сервера офиса записан"

printf '  ждём OpenChamber'
for _ in $(seq 1 120); do
  code="$(curl -s -o /dev/null -w '%{http_code}' "http://127.0.0.1:${PORT}/" 2>/dev/null || true)"
  [ "$code" = 200 ] && break
  printf '.'; sleep 5
done
echo
[ "$code" = 200 ] || die "OpenChamber не ответил за 10 минут: docker logs ${CT}"
ok "OpenChamber отвечает"

step "Расширения"
# Расширения лежат в образе; ставим их через API OpenChamber под паролем офиса. Повторный запуск ничего не ломает.
python3 "${REPO_DIR}/platform/office/register-extension.py" --url "http://127.0.0.1:${PORT}" \
  --password-file "${STATE}/office.env" --id "${PLANTUML_EXT_ID}" --path /opt/office/extensions/plantuml \
  --caps "${PLANTUML_EXT_CAPS}" \
  || warn "расширение PlantUML не зарегистрировано — добавьте вручную: Settings → Extensions → Add → /opt/office/extensions/plantuml"
python3 "${REPO_DIR}/platform/office/register-extension.py" --url "http://127.0.0.1:${PORT}" \
  --password-file "${STATE}/office.env" --id "${KROKI_EXT_ID}" --path /opt/office/extensions/kroki \
  --caps "${KROKI_EXT_CAPS}" \
  || warn "расширение Kroki не зарегистрировано — добавьте вручную: Settings → Extensions → Add → /opt/office/extensions/kroki"

if [ -n "$DOMAIN" ]; then
  step "HTTPS: ${DOMAIN}"
  printf '%s {\n\treverse_proxy 127.0.0.1:%s\n}\n' "$DOMAIN" "$PORT" > /etc/caddy/Caddyfile
  systemctl enable caddy >/dev/null 2>&1 || true
  systemctl reload caddy >/dev/null 2>&1 || systemctl restart caddy || die "Caddy не запустился: journalctl -u caddy"
  for _ in $(seq 1 30); do
    code="$(curl -s -o /dev/null -w '%{http_code}' "https://${DOMAIN}/" 2>/dev/null || true)"
    [ "$code" = 200 ] && break; sleep 4
  done
  if [ "$code" = 200 ]; then ok "https://${DOMAIN} отвечает (сертификат Let's Encrypt)"
  else warn "https://${DOMAIN} пока не отвечает: A-запись на этот сервер, порты 80 и 443; journalctl -u caddy"; fi
fi

step "Проверка офиса"
OC_URL="http://127.0.0.1:${PORT}" bash "${REPO_DIR}/tests/office-smoke.sh" || warn "не все проверки офиса прошли — см. выше"

addr="$(hostname -I | awk '{print $1}')"
url="http://${addr}:${PORT}"; [ -n "$DOMAIN" ] && url="https://${DOMAIN}"
step "Готово"
printf '  OpenChamber Desktop → Settings → Remote Instances → Add server: %s, пароль — заданный выше.\n' "$url"
printf '  Ключ модели: в Desktop подключите провайдера (например, OpenCode Go) и выберите модель.\n'
printf '  Агенты в ядре нет: ставьте их в проект из репозитория харнесса (README, раздел «Харнесс»).\n'
[ -n "$DOMAIN" ] && printf '  Порт %s тоже открыт (без шифрования) — пароль защищает; закройте его фаерволом, если не нужен.\n' "$PORT"
