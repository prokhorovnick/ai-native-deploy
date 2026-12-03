# Хост: проверки, пакеты, пользователь meta.

host_preflight() {
  step "Проверка хоста"
  [ "$(id -u)" -eq 0 ] || die "запустите от root: sudo ./install.sh"
  . /etc/os-release
  [ "${ID:-}" = "debian" ] || die "нужен Debian, а здесь ${PRETTY_NAME:-неизвестно}"
  [ "${VERSION_ID:-0}" -ge 13 ] 2>/dev/null || warn "проверено на Debian 13, здесь ${PRETTY_NAME}"
  local mem_mb cpu disk_gb
  mem_mb=$(awk '/MemTotal/ {print int($2/1024)}' /proc/meminfo)
  cpu=$(nproc)
  disk_gb=$(df -BG --output=avail /var/lib | tail -1 | tr -dc '0-9')
  if [ "$PROFILE" = "server" ]; then
    [ "$mem_mb" -ge 3500 ] || die "нужно от 4 ГБ ОЗУ (рекомендуется 8), здесь ${mem_mb} МБ"
    [ "$cpu" -ge 2 ] || die "нужно от 2 vCPU (рекомендуется 4), здесь ${cpu}"
    [ "$cpu" -ge 4 ] || warn "рекомендуется от 4 vCPU, здесь ${cpu}: сборки и установка будут медленнее"
    [ "$disk_gb" -ge 25 ] || die "нужно от 25 ГБ свободного места в /var/lib (рекомендуется 60), здесь ${disk_gb} ГБ"
    if [ "$mem_mb" -lt 7500 ]; then
      warn "ОЗУ ${mem_mb} МБ меньше рекомендуемых 8 ГБ: добавляю swap, под нагрузкой сервисы будут медленнее"
      host_swap
    fi
  fi
  ok "${PRETTY_NAME}, ${mem_mb} МБ ОЗУ, ${cpu} vCPU, свободно ${disk_gb} ГБ"
  mkdir -p "$SECRETS_DIR"; chmod 700 "$STATE_DIR" "$SECRETS_DIR"
}

# Swap 4 ГБ при малой памяти: файл /swapfile, в fstab; повторный запуск ничего не меняет.
host_swap() {
  if [ "$(awk '/SwapTotal/ {print $2}' /proc/meminfo)" -gt 1000000 ]; then
    ok "swap уже есть: $(free -h | awk '/Swap/ {print $2}')"; return 0
  fi
  [ -f /swapfile ] || { fallocate -l 4G /swapfile 2>/dev/null || dd if=/dev/zero of=/swapfile bs=1M count=4096 status=none; }
  chmod 600 /swapfile
  mkswap /swapfile >/dev/null 2>&1 || true
  swapon /swapfile 2>/dev/null || true
  grep -q '^/swapfile ' /etc/fstab || echo '/swapfile none swap sw 0 0' >> /etc/fstab
  sysctl -q -w vm.swappiness=10 || true
  echo 'vm.swappiness=10' > /etc/sysctl.d/90-ai-native-swap.conf
  ok "swap 4 ГБ: /swapfile"
}

host_packages() {
  step "Пакеты хоста"
  local need=() p
  # git и python3 — для проверки установки на самом сервере (tests/smoke.sh) и для meta.
  for p in curl ca-certificates openssl openssh-server sudo git python3 wireguard-tools nftables; do
    dpkg -s "$p" >/dev/null 2>&1 || need+=("$p")
  done
  if [ "${#need[@]}" -gt 0 ]; then
    DEBIAN_FRONTEND=noninteractive apt-get update -qq
    DEBIAN_FRONTEND=noninteractive apt-get install -y -qq --no-install-recommends "${need[@]}" >/dev/null \
      || die "apt не поставил: ${need[*]}"
  fi
  systemctl enable --now ssh >/dev/null 2>&1 || systemctl enable --now sshd >/dev/null 2>&1 || true
  ok "curl, openssl, sshd, git, python3, wireguard, nftables на месте"
}

# DNS узла. Провайдерские 1.1.1.1/8.8.8.8 отдают 0 answers на youtube.com; Quad9 резолвит.
# Значение — параметр установщика (--dns или DNS_UPSTREAM); шаг идемпотентен.
host_dns() {
  step "DNS узла"
  local dns="${DNS_UPSTREAM:-9.9.9.9 149.112.112.112}" fb="${DNS_FALLBACK:-9.9.9.9}"
  local f=/etc/systemd/resolved.conf.d/dns-servers.conf
  install -d -m 755 /etc/systemd/resolved.conf.d
  if [ -s "$f" ] && grep -qx "DNS=${dns}" "$f"; then
    ok "DNS узла уже ${dns}"
    return 0
  fi
  [ -s "$f" ] && cp -a "$f" "${f}.bak-$(date -u +%Y%m%dT%H%M%SZ)"
  printf '[Resolve]\nDNS=%s\nFallbackDNS=%s\n' "$dns" "$fb" > "$f"
  systemctl restart systemd-resolved
  ok "DNS узла: ${dns} (fallback ${fb})"
}

# meta — агент, который настраивает хост. Вход только по ключу, sudo без пароля.
host_meta_user() {
  step "Пользователь meta"
  id meta >/dev/null 2>&1 || useradd -m -s /bin/bash -c "AI agent meta" meta
  printf 'meta ALL=(ALL) NOPASSWD:ALL\n' > /etc/sudoers.d/90-meta
  chmod 440 /etc/sudoers.d/90-meta
  install -d -m 700 -o meta -g meta /home/meta/.ssh
  # Ключ meta — из офиса (--meta-pubkey-file): агент meta живёт в офисе и заходит сюда обслуживать сервер.
  if [ -n "${META_PUBKEY_FILE:-}" ]; then
    [ -s "$META_PUBKEY_FILE" ] || die "пустой или нечитаемый ${META_PUBKEY_FILE}"
    install -m 644 "$META_PUBKEY_FILE" "${SECRETS_DIR}/meta_office.pub"
  fi
  [ -s "${SECRETS_DIR}/meta_office.pub" ] || die "нет ключа meta: передайте --meta-pubkey-file (ключ из офиса: as-role meta host key)"
  # Ключ офиса ограничен адресом выхода офиса (--office-addr): из контейнера с недоверенным текстом
  # нельзя войти с другого адреса. Нет адреса — ключ без from= (не рекомендуется; R4).
  if [ -n "${OFFICE_ADDR:-}" ]; then
    ( umask 077
      printf 'from="%s" %s\n' "$OFFICE_ADDR" "$(cat "${SECRETS_DIR}/meta_office.pub")" \
        > /home/meta/.ssh/authorized_keys )
    chown meta:meta /home/meta/.ssh/authorized_keys
    chmod 600 /home/meta/.ssh/authorized_keys
    ok "ключ meta ограничен from=\"${OFFICE_ADDR}\""
  else
    warn "OFFICE_ADDR не задан: ключ meta без from= (R4)"
    install -m 600 -o meta -g meta "${SECRETS_DIR}/meta_office.pub" /home/meta/.ssh/authorized_keys
  fi
  cat > /etc/ssh/sshd_config.d/90-ai-native.conf <<'EOF'
Match User meta
    PasswordAuthentication no
    KbdInteractiveAuthentication no
EOF
  systemctl reload ssh >/dev/null 2>&1 || systemctl reload sshd >/dev/null 2>&1 || true
  ok "meta: sudo без пароля, вход по ключу офиса"
}
