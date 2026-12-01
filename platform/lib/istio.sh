# Istio ambient и вход в кластер.

istio_install() {
  step "Istio ${ISTIO_VERSION} (ambient)"
  # CRD Gateway API ставит сам k3s (HelmChart gateway-api-crd) — ждём их, свои не применяем.
  retry 60 3 kc get crd gateways.gateway.networking.k8s.io >/dev/null 2>&1 \
    || die "k3s не поставил CRD Gateway API"
  ok "Gateway API $(kc get crd gateways.gateway.networking.k8s.io -o jsonpath='{.metadata.annotations.gateway\.networking\.k8s\.io/bundle-version}') (из k3s)"
  apply_tpl "${REPO_DIR}/platform/k8s/10-istio.yaml"
  wait_rollout istio-system deployment/istiod 600
  wait_rollout istio-system daemonset/istio-cni-node 600
  wait_rollout istio-system daemonset/ztunnel 600
  mesh_heal_install
}

# Поды, поднятые при старте узла раньше сетки, остаются без перехвата ambient (platform/host/mesh-heal.sh).
# Служба лечит их при каждом старте хоста; шаг istio — сразу, если узел только что перезапускался.
mesh_heal_install() {
  install -m 0755 "${REPO_DIR}/platform/host/mesh-heal.sh" /usr/local/sbin/ai-native-mesh-heal
  install -m 0644 "${REPO_DIR}/platform/host/ai-native-mesh-heal.service" /etc/systemd/system/ai-native-mesh-heal.service
  systemctl daemon-reload
  systemctl enable ai-native-mesh-heal.service >/dev/null 2>&1 || warn "служба ai-native-mesh-heal не включилась"
  local out
  out="$(/usr/local/sbin/ai-native-mesh-heal 2>&1)" || warn "mesh-heal: $(printf '%s' "$out" | tail -1)"
  ok "сетка после перезапуска узла: служба ai-native-mesh-heal; $(printf '%s' "$out" | tail -1 | sed 's/^mesh-heal: //')"
}

# Сертификат входа. Локально и без домена — самоподписанный на BASE_DOMAIN и *.BASE_DOMAIN.
gateway_tls() {
  local crt="${SECRETS_DIR}/gateway.crt" key="${SECRETS_DIR}/gateway.key"
  if [ ! -s "$crt" ] || ! openssl x509 -in "$crt" -noout -checkhost "auth.${BASE_DOMAIN}" 2>/dev/null | grep -q 'does match'; then
    openssl req -x509 -newkey rsa:2048 -nodes -days 825 -subj "/CN=${BASE_DOMAIN}" \
      -addext "subjectAltName=DNS:${BASE_DOMAIN},DNS:*.${BASE_DOMAIN}" \
      -keyout "$key" -out "$crt" >/dev/null 2>&1 || die "не создался сертификат входа"
    chmod 600 "$key"
  fi
  kc -n istio-ingress create secret tls gateway-tls --cert="$crt" --key="$key" --dry-run=client -o yaml \
    | kc apply -f - >/dev/null || die "Secret gateway-tls не записан"
  ok "сертификат входа: ${BASE_DOMAIN}, *.${BASE_DOMAIN} (самоподписанный)"
}

gateway_install() {
  step "Вход: Istio Gateway"
  gateway_tls
  apply_tpl "${REPO_DIR}/platform/k8s/20-gateway.yaml"
  wait_rollout istio-ingress deployment/public-istio 300
  if [ "$PROFILE" = "server" ] && [ -n "$DOMAIN" ]; then
    gateway_acme
  fi
}

# Домен задан: Let's Encrypt через cert-manager. Пока сертификат выпускается, вход работает на
# самоподписанном; cert-manager заменит Secret gateway-tls, Gateway подхватит его сам.
gateway_acme() {
  apply_tpl "${REPO_DIR}/platform/k8s/25-tls-acme.yaml"
  wait_rollout cert-manager deployment/cert-manager-webhook 600
  # Вебхук cert-manager отвечает не сразу после готовности пода — повторяем применение.
  retry 20 6 apply_tpl_try "${REPO_DIR}/platform/k8s/26-tls-certificate.yaml" \
    || die "не применились ClusterIssuer и Certificate: kubectl -n cert-manager logs deploy/cert-manager"
  if kc -n istio-ingress wait --for=condition=Ready certificate/gateway-tls --timeout=300s >/dev/null 2>&1; then
    ok "сертификат Let's Encrypt для ${DOMAIN} и поддоменов выпущен"
  else
    warn "сертификат ещё не выпущен: проверьте A-записи ${DOMAIN}, auth., logs., metrics., vault. на этот сервер и порт 80;"
    warn "  статус: kubectl -n istio-ingress describe certificate gateway-tls"
  fi
}
