# Проверка и итог установки инфраструктуры.

step_smoke() {
  step "Проверка"
  if [ -x "${REPO_DIR}/tests/smoke.sh" ]; then
    # Вход проверяется на самом сервере: имена сервисов — на 127.0.0.1:443 (ServiceLB узла).
    KUBECONFIG=/etc/rancher/k3s/k3s.yaml HTTPS_PORT=443 GATEWAY_IP=127.0.0.1 \
      bash "${REPO_DIR}/tests/smoke.sh" || warn "не все проверки прошли — см. выше"
  else
    warn "tests/smoke.sh нет — проверка пропущена"
  fi
}

step_summary() {
  step "Готово"
  say "  Сервисы за Authelia: https://auth.${BASE_DOMAIN}, logs., metrics., vault. (логин customer, пароль —"
  say "  sudo cat ${SECRETS_DIR}/customer-password)."
  if [ -s "${SECRETS_DIR}/office_wg.pub" ]; then
    say "  Офис подключён туннелем; OpenChamber через вход: $(office_public_url)."
  else
    say "  Офис ещё не подключён: в офисе — as-role meta platform-install (передаёт ключи meta и туннеля)."
  fi
}
