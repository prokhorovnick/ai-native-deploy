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
    [ "$mem_mb" -ge 7500 ] || die "нужно от 8 ГБ ОЗУ, здесь ${mem_mb} МБ"
    [ "$cpu" -ge 4 ] || warn "рекомендуется от 4 vCPU, здесь ${cpu}"
    [ "$disk_gb" -ge 40 ] || die "нужно от 40 ГБ свободного места в /var/lib, здесь ${disk_gb} ГБ"
  fi
  ok "${PRETTY_NAME}, ${mem_mb} МБ ОЗУ, ${cpu} vCPU, свободно ${disk_gb} ГБ"
  mkdir -p "$SECRETS_DIR"; chmod 700 "$STATE_DIR" "$SECRETS_DIR"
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
  install -m 600 -o meta -g meta "${SECRETS_DIR}/meta_office.pub" /home/meta/.ssh/authorized_keys
  cat > /etc/ssh/sshd_config.d/90-ai-native.conf <<'EOF'
Match User meta
    PasswordAuthentication no
    KbdInteractiveAuthentication no
EOF
  systemctl reload ssh >/dev/null 2>&1 || systemctl reload sshd >/dev/null 2>&1 || true
  ok "meta: sudo без пароля, вход по ключу офиса"
}
