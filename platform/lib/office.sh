# Шаг office: туннель WireGuard к офису и вход на его OpenChamber через Gateway.
# Офис — клиент туннеля (10.99.0.2): ходит в сервисы кластера (git, Taskwarrior, Vault, Kafka, логи, API) по их адресам.

OFFICE_WG_NET="10.99.0"
export OFFICE_WG_IP="${OFFICE_WG_NET}.2"

office_wg() {
  local conf=/etc/wireguard/wg-office.conf new
  install -d -m 700 /etc/wireguard
  [ -s /etc/wireguard/office.key ] || ( umask 077; wg genkey > /etc/wireguard/office.key )
  wg pubkey < /etc/wireguard/office.key > /etc/wireguard/office.pub
  new="$(printf '[Interface]\nAddress = %s.1/24\nListenPort = 51820\nPrivateKey = %s\n\n[Peer]\n# офис\nPublicKey = %s\nAllowedIPs = %s/32\n' \
    "$OFFICE_WG_NET" "$(cat /etc/wireguard/office.key)" "$(cat "${SECRETS_DIR}/office_wg.pub")" "$OFFICE_WG_IP")"
  if [ ! -f "$conf" ] || [ "$(cat "$conf")" != "$new" ]; then
    ( umask 077; printf '%s\n' "$new" > "$conf" )
    systemctl enable wg-quick@wg-office >/dev/null 2>&1
    systemctl restart wg-quick@wg-office || die "туннель к офису не поднялся: journalctl -u wg-quick@wg-office"
  else
    systemctl enable --now wg-quick@wg-office >/dev/null 2>&1 || die "туннель к офису не поднялся"
  fi
}

step_office() {
  step "Офис: туннель и вход"
  if [ -n "${OFFICE_WG_PUBKEY_FILE:-}" ]; then
    [ -s "$OFFICE_WG_PUBKEY_FILE" ] || die "пустой или нечитаемый ${OFFICE_WG_PUBKEY_FILE}"
    install -m 644 "$OFFICE_WG_PUBKEY_FILE" "${SECRETS_DIR}/office_wg.pub"
  fi
  if [ ! -s "${SECRETS_DIR}/office_wg.pub" ]; then
    warn "офис не подключён: нет --office-wg-pubkey-file (ключ туннеля офиса)"
    return 0
  fi
  office_wg
  ok "туннель: инфраструктура ${OFFICE_WG_NET}.1 ↔ офис ${OFFICE_WG_IP}, порт 51820/udp"
  apply_tpl "${REPO_DIR}/platform/k8s/72-office-link.yaml"
  # С доменом (и на стенде — localtest.me) — HTTPS на имени домена; сервер без домена — HTTP на адресе.
  if [ -n "${OFFICE_DOMAIN:-}" ]; then
    kc -n office delete httproute openchamber openchamber-redirect --ignore-not-found >/dev/null 2>&1 || true
  elif [ -n "$DOMAIN" ] || [ "$PROFILE" = "local" ]; then
    kc -n office delete httproute openchamber --ignore-not-found >/dev/null 2>&1 || true
    apply_tpl "${REPO_DIR}/platform/k8s/71-openchamber-route-domain.yaml"
  else
    apply_tpl "${REPO_DIR}/platform/k8s/71-openchamber-route-local.yaml"
  fi
  ok "OpenChamber офиса через вход: $(office_public_url)"
}

office_public_url() {
  if [ -n "${OFFICE_DOMAIN:-}" ]; then
    echo "https://${OFFICE_DOMAIN} (сервер офиса)"
  elif [ "$PROFILE" = "local" ]; then
    echo "https://localtest.me:8443 (стенд)"
  elif [ -n "$DOMAIN" ]; then
    echo "https://${DOMAIN}"
  else
    echo "http://$(hostname -I | awk '{print $1}')"
  fi
}
