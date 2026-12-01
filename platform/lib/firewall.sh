# Фаервол хоста: снаружи — только SSH, вход (80/443) и туннель офиса (51820/udp). Иначе k3s открыт в интернет:
# API 6443, kubelet 10250, реестр образов без пароля (NodePort 30500). Своя таблица nftables на внешнем интерфейсе,
# до DNAT kube-proxy; правила k3s не трогаются. Служба ai-native-firewall грузит её при старте.

firewall_rules() {
  local ext="$1" office=""
  [ -n "${OFFICE_ADDR:-}" ] && office="ip saddr ${OFFICE_ADDR} "
  cat <<NFT
table inet ai_native
delete table inet ai_native
table inet ai_native {
  chain ingress {
    type filter hook prerouting priority -150; policy accept;
    iifname != "${ext}" accept
    ct state established,related accept
    ct state invalid drop
    meta l4proto { icmp, ipv6-icmp } accept
    tcp dport { 22, 80, 443 } accept
    ${office}udp dport 51820 accept
    drop
  }
}
NFT
}

step_firewall() {
  step "Фаервол хоста"
  if [ "$FIREWALL" -eq 0 ]; then
    warn "фаервол не ставится (--no-firewall): снаружи открыты все порты k3s"
    return 0
  fi
  local ext
  ext="$(ip route show default | awk '{for (i = 1; i < NF; i++) if ($i == "dev") {print $(i + 1); exit}}')"
  [ -n "$ext" ] || die "не найден внешний интерфейс (нет маршрута по умолчанию)"
  install -d -m 755 /etc/ai-native
  firewall_rules "$ext" > /etc/ai-native/firewall.nft
  nft -c -f /etc/ai-native/firewall.nft || die "правила фаервола не прошли проверку"
  cat > /etc/systemd/system/ai-native-firewall.service <<'UNIT'
[Unit]
Description=AI Native: фаервол хоста (снаружи только SSH, вход и туннель офиса)
After=network-online.target
Wants=network-online.target

[Service]
Type=oneshot
RemainAfterExit=yes
ExecStart=/usr/sbin/nft -f /etc/ai-native/firewall.nft
ExecStop=/usr/sbin/nft delete table inet ai_native

[Install]
WantedBy=multi-user.target
UNIT
  systemctl daemon-reload
  systemctl enable ai-native-firewall >/dev/null 2>&1
  systemctl restart ai-native-firewall || die "фаервол не применился: journalctl -u ai-native-firewall"
  ok "фаервол на ${ext}: снаружи 22, 80, 443/tcp и 51820/udp${OFFICE_ADDR:+ (туннель — только с ${OFFICE_ADDR})}"
}
