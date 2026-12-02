# k3s: один узел, без Traefik (вход — Istio Gateway), реестр образов кластера как зеркало.

k3s_install() {
  step "k3s ${K3S_VERSION}"
  mkdir -p /etc/rancher/k3s
  cat > /etc/rancher/k3s/registries.yaml <<'EOF'
mirrors:
  "localhost:30500":
    endpoint:
      - "http://localhost:30500"
EOF
  if command -v k3s >/dev/null 2>&1 && k3s --version 2>/dev/null | grep -qF "$K3S_VERSION"; then
    systemctl is-active --quiet k3s || systemctl start k3s
    ok "k3s ${K3S_VERSION} уже стоит"
  else
    local script="${STATE_DIR}/k3s-install.sh"
    # Скрипт установки берём из того же тега, что и бинарник.
    curl -fsSL --retry 3 -o "$script" "https://raw.githubusercontent.com/k3s-io/k3s/${K3S_VERSION/+/%2B}/install.sh" \
      || die "не скачался установщик k3s"
    INSTALL_K3S_VERSION="$K3S_VERSION" \
    INSTALL_K3S_EXEC="server --disable=traefik --write-kubeconfig-mode=600 --tls-san=127.0.0.1" \
      sh "$script" >/dev/null || die "k3s не установился: journalctl -u k3s"
    ok "k3s установлен"
  fi
  retry 60 3 kc get nodes >/dev/null 2>&1 || die "API k3s не отвечает"
  kc wait --for=condition=Ready node --all --timeout=420s >/dev/null || die "узел не готов: kubectl describe node"
  ok "узел готов"
  k3s_containerd_tune
}

# Сжатые слои образов после распаковки не нужны: containerd их выбрасывает — образы занимают на
# диске примерно вдвое меньше. Ключ лежит внутри таблицы, которую задаёт базовый шаблон k3s, поэтому
# шаблон — копия сгенерированного config.toml с добавленной строкой (после обновления k3s пересоздать:
# удалить config-v3.toml.tmpl и запустить install.sh --steps k3s).
k3s_containerd_tune() {
  local dir=/var/lib/rancher/k3s/agent/etc/containerd
  local tmpl="${dir}/config-v3.toml.tmpl"
  if [ -f "$tmpl" ] && grep -q 'discard_unpacked_layers = true' "$tmpl"; then
    return 0
  fi
  grep -q "^\[plugins.'io.containerd.cri.v1.images'\]$" "${dir}/config.toml" \
    || { warn "в config.toml containerd нет секции образов — сжатые слои останутся"; return 0; }
  sed "/^\[plugins.'io.containerd.cri.v1.images'\]$/a\\
  discard_unpacked_layers = true" "${dir}/config.toml" > "$tmpl"
  systemctl restart k3s
  retry 60 3 kc get nodes >/dev/null 2>&1 || die "API k3s не отвечает после перезапуска"
  kc wait --for=condition=Ready node --all --timeout=420s >/dev/null || die "узел не готов после перезапуска"
  ok "containerd: сжатые слои выбрасываются после распаковки"
}
