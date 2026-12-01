#!/bin/bash
# Сеть офиса (root, из entrypoint.sh): туннель WireGuard к инфраструктуре и DNS кластера.
#   net.sh apply — применить запрос из /var/run/office/net (wg0.conf, cluster-dns); без запроса — обычная сеть Docker
#   net.sh watch — применить, только если запрос изменился с прошлого раза
# Запрос пишет office-connect (агент meta). Конфиг проверяется: только поля туннеля и адреса сетей кластера —
# никаких PostUp и прочих команд (их wg-quick выполнил бы от root).
set -euo pipefail

REQ=/var/run/office/net
STATUS="${REQ}/status"
APPLIED=/run/office-net.applied
WG_DIR=/run/office-wg
ALLOWED_NETS='^(10\.99\.0\.0/24|10\.99\.0\.1/32|10\.42\.0\.0/16|10\.43\.0\.0/16)$'

status() { printf '%s %s\n' "$(date -u +%FT%TZ)" "$*" > "$STATUS"; chown openchamber:openchamber "$STATUS" 2>/dev/null || true; }

request_sum() { { cat "${REQ}/wg0.conf" "${REQ}/cluster-dns" 2>/dev/null || true; } | sha256sum | cut -c1-16; }

validate_wg() {
  local f="$1" line key val net
  while IFS= read -r line || [ -n "$line" ]; do
    line="${line%%#*}"; line="$(printf '%s' "$line" | tr -d '[:space:]')"
    [ -z "$line" ] && continue
    case "$line" in \[Interface\]|\[Peer\]) continue ;; esac
    key="${line%%=*}"; val="${line#*=}"
    case "$key" in
      PrivateKey|PublicKey|PresharedKey) [[ "$val" =~ ^[A-Za-z0-9+/]{43}=$ ]] || { echo "ключ ${key} неверного вида"; return 1; } ;;
      Address) [[ "$val" =~ ^10\.99\.0\.[0-9]{1,3}/(24|32)$ ]] || { echo "Address вне 10.99.0.0/24"; return 1; } ;;
      Endpoint) [[ "$val" =~ ^[A-Za-z0-9.:-]+:[0-9]{1,5}$ ]] || { echo "Endpoint неверного вида"; return 1; } ;;
      PersistentKeepalive) [[ "$val" =~ ^[0-9]{1,3}$ ]] || { echo "PersistentKeepalive неверного вида"; return 1; } ;;
      AllowedIPs)
        for net in ${val//,/ }; do
          [[ "$net" =~ $ALLOWED_NETS ]] || { echo "AllowedIPs: ${net} — не сеть кластера или туннеля"; return 1; }
        done ;;
      *) echo "поле ${key} не разрешено"; return 1 ;;
    esac
  done < "$f"
}

dns_up() {
  local dns="$1" up
  [[ "$dns" =~ ^10\.43\.[0-9]{1,3}\.[0-9]{1,3}$ ]] || { echo "cluster-dns: ${dns} — не адрес сервиса кластера"; return 1; }
  up="$(awk '$1 == "nameserver" {print "--server=" $2}' /run/office-resolv.orig | head -3 | tr '\n' ' ')"
  [ -n "$up" ] || up="--server=1.1.1.1"
  [ -f /run/office-dnsmasq.pid ] && kill "$(cat /run/office-dnsmasq.pid)" 2>/dev/null || true
  # shellcheck disable=SC2086
  dnsmasq --no-resolv --server="/cluster.local/${dns}" $up --listen-address=127.0.0.1 --bind-interfaces \
    --pid-file=/run/office-dnsmasq.pid --cache-size=500
  printf 'nameserver 127.0.0.1\nsearch office.svc.cluster.local svc.cluster.local cluster.local\noptions ndots:5\n' > /etc/resolv.conf
}

dns_down() {
  [ -f /run/office-dnsmasq.pid ] && kill "$(cat /run/office-dnsmasq.pid)" 2>/dev/null || true
  rm -f /run/office-dnsmasq.pid
  cat /run/office-resolv.orig > /etc/resolv.conf
}

apply() {
  local sum err
  sum="$(request_sum)"
  ip link show wg0 >/dev/null 2>&1 && wg-quick down "${WG_DIR}/wg0.conf" >/dev/null 2>&1 || ip link del wg0 2>/dev/null || true
  if [ ! -s "${REQ}/wg0.conf" ]; then
    dns_down
    echo "$sum" > "$APPLIED"
    status "local: офис без инфраструктуры"
    return 0
  fi
  if ! err="$(validate_wg "${REQ}/wg0.conf")"; then
    status "error: ${err}"; echo "сеть офиса: ${err}" >&2
    echo "$sum" > "$APPLIED"
    return 1
  fi
  install -d -m 700 "$WG_DIR"
  install -m 600 "${REQ}/wg0.conf" "${WG_DIR}/wg0.conf"
  if ! err="$(wg-quick up "${WG_DIR}/wg0.conf" 2>&1)"; then
    status "error: туннель не поднялся: $(printf '%s' "$err" | tail -1)"; echo "$err" >&2
    echo "$sum" > "$APPLIED"
    return 1
  fi
  if [ -s "${REQ}/cluster-dns" ]; then
    if ! err="$(dns_up "$(head -n1 "${REQ}/cluster-dns")" 2>&1)"; then
      status "error: DNS кластера: ${err}"; echo "$err" >&2
      echo "$sum" > "$APPLIED"
      return 1
    fi
  fi
  echo "$sum" > "$APPLIED"
  status "connected: туннель поднят"
}

case "${1:-}" in
  apply) apply ;;
  watch) [ "$(request_sum)" = "$(cat "$APPLIED" 2>/dev/null)" ] || apply ;;
  *) echo "использование: net.sh apply|watch" >&2; exit 2 ;;
esac
