# Шаг security: Vault (секреты ролей) и Authelia (вход людей и агентов).
#
# Токены Vault для ролей — периодические (period 87600h = 10 лет, продление не нужно) и без родителя,
# потолок TTL в конфиге Vault поднят до тех же 10 лет. Их выдаёт корневой токен, который остаётся
# только на хосте (vault-init.json). Токены лежат в Secret office/role-vault-tokens (ключ = ID роли).

SEC_VAULT_ROLES="pm ops techlead tester data-analyst data-engineer"
SEC_VAULT_TOKEN_PERIOD="87600h"

sec_https_port() {
  HTTPS_PORT="${HTTPS_PORT:-$([ "$PROFILE" = local ] && echo 8443 || echo 443)}"
  export HTTPS_PORT
}

# Роли и отделы из договора среды: «id отдел» по строке.
sec_roles() {
  awk -F'|' '
    /^## Роли и отделы/ { f = 1; next }
    /^## /              { f = 0 }
    f && $2 ~ /`/ && NF >= 4 { id = $2; d = $4; gsub(/[` ]/, "", id); gsub(/[` ]/, "", d); print id, d }
  ' "${REPO_DIR}/docs/politics/general/conventions.md"
}

# secret_value из common.sh падает на SIGPIPE при set -o pipefail (tr | head в rand_str) — вызываем без pipefail.
sec_secret() { ( set +o pipefail; secret_value "$@" ); }

sec_sha() { sha256sum | cut -d' ' -f1; }

# Выполнить vault в поде от имени токена. Токен идёт первой строкой stdin, а не аргументом или env
# (иначе он виден в списке процессов хоста). Остальной stdin отдаётся vault.
sec_vault() {
  local tok="$1"; shift
  printf '%s\n' "$tok" | kc -n security exec -i vault-0 -c vault -- \
    sh -c 'IFS= read -r VAULT_TOKEN; export VAULT_TOKEN; exec vault "$@"' sh "$@"
}
sec_vault_in() {
  local tok="$1"; shift
  { printf '%s\n' "$tok"; cat; } | kc -n security exec -i vault-0 -c vault -- \
    sh -c 'IFS= read -r VAULT_TOKEN; export VAULT_TOKEN; exec vault "$@"' sh "$@"
}

sec_vault_status() { kc -n security exec vault-0 -c vault -- vault status -format=json 2>/dev/null || true; }
sec_vault_responds() { [[ "$(sec_vault_status)" == *'"initialized"'* ]]; }
sec_root_token() { sed -n 's/.*"root_token": *"\([^"]*\)".*/\1/p' "${SECRETS_DIR}/vault-init.json"; }
sec_unseal_key() { tr -d ' \n' < "${SECRETS_DIR}/vault-init.json" | sed -n 's/.*"unseal_keys_b64":\["\([^"]*\)".*/\1/p'; }

# StatefulSet не обновляет неготовый под (Vault до инициализации не Ready): пересоздаём его сами.
sec_restart_stuck() {
  local pod="$1-0" obj="$2"
  sleep 3
  if [ "$(kc -n security get "$obj" -o jsonpath='{.status.currentRevision}')" != "$(kc -n security get "$obj" -o jsonpath='{.status.updateRevision}')" ] \
     && [ "$(kc -n security get pod "$pod" -o jsonpath='{.status.containerStatuses[?(@.name=="vault")].ready}' 2>/dev/null)" != true ]; then
    kc -n security delete pod "$pod" --wait=false >/dev/null
  fi
}

sec_vault_init() {
  local st; st="$(sec_vault_status)"
  if [[ "$st" == *'"initialized": false'* ]]; then
    local tmp="${SECRETS_DIR}/vault-init.json.new"
    [ -s "${SECRETS_DIR}/vault-init.json" ] && cp -p "${SECRETS_DIR}/vault-init.json" "${SECRETS_DIR}/vault-init.json.old"
    ( umask 077
      kc -n security exec vault-0 -c vault -- vault operator init -key-shares=1 -key-threshold=1 -format=json > "$tmp" ) \
      || die "vault operator init не выполнился"
    grep -q '"root_token"' "$tmp" || die "vault operator init: нет корневого токена в ответе"
    chmod 600 "$tmp"; mv "$tmp" "${SECRETS_DIR}/vault-init.json"
    done_mark vault-init
    ok "Vault инициализирован: ключи и корневой токен — на хосте, ${SECRETS_DIR}/vault-init.json"
  elif [ ! -s "${SECRETS_DIR}/vault-init.json" ]; then
    die "Vault уже инициализирован, но нет ${SECRETS_DIR}/vault-init.json: ключ распечатывания потерян (удалите том vault-0 и повторите)"
  fi
  # Ключ — в Secret только для сайдкара unsealer.
  local keyfile="${SECRETS_DIR}/vault-unseal.key"
  ( umask 077; sec_unseal_key | tr -d "\n" > "$keyfile" )
  [ -s "$keyfile" ] || die "в vault-init.json нет ключа распечатывания"
  put_secret security vault-unseal --from-file=key="$keyfile"
}

sec_vault_unseal() {
  [[ "$(sec_vault_status)" == *'"sealed": true'* ]] || return 0
  sec_unseal_key | tr -d "\n" | kc -n security exec -i vault-0 -c vault -- vault write sys/unseal key=- >/dev/null \
    || die "не удалось распечатать Vault"
  ok "Vault распечатан"
}

sec_vault_active() {
  local st; st="$(sec_vault_status)"
  [[ "$st" == *'"sealed": false'* ]] && sec_vault "$(sec_root_token)" secrets list >/dev/null 2>&1
}

sec_vault_policies() {
  local root="$1" role
  for role in $SEC_VAULT_ROLES; do
    sec_vault_in "$root" policy write "role-${role}" - < "${REPO_DIR}/platform/k8s/30-security/vault-policies/role-${role}.hcl" >/dev/null \
      || die "не записана политика role-${role}"
  done
  ok "политики Vault: $(printf 'role-%s ' $SEC_VAULT_ROLES)"
}

sec_vault_tokens() {
  local root="$1" role tok dir created=0
  dir="$(mktemp -d -p "$SECRETS_DIR" vault-tokens.XXXXXX)"
  for role in $SEC_VAULT_ROLES; do
    tok="$(kc -n office get secret role-vault-tokens -o "jsonpath={.data['${role}']}" 2>/dev/null | base64 -d 2>/dev/null || true)"
    if [ -n "$tok" ] && [[ "$(sec_vault "$tok" token lookup -format=json 2>/dev/null | tr -d ' \n')" == *"\"role-${role}\""* ]]; then
      :
    else
      tok="$(sec_vault "$root" token create -orphan "-policy=role-${role}" "-period=${SEC_VAULT_TOKEN_PERIOD}" \
        "-display-name=role-${role}" -field=token)" || die "не выдан токен Vault для ${role}"
      created=$((created + 1))
    fi
    ( umask 077; printf '%s' "$tok" > "${dir}/${role}" )
  done
  local args=() 
  for role in $SEC_VAULT_ROLES; do args+=("--from-file=${role}=${dir}/${role}"); done
  put_secret office role-vault-tokens "${args[@]}"
  rm -rf "$dir"
  ok "токены Vault ролей (${SEC_VAULT_ROLES// /, }): новых ${created}, Secret office/role-vault-tokens"
}

sec_vault_install() {
  step "Vault ${VAULT_IMAGE#*:}"
  local sum
  unset VAULT_SUM
  sum="$(envsubst_safe < "${REPO_DIR}/platform/k8s/30-security/vault.yaml" | sec_sha)"
  VAULT_SUM="$sum"; export VAULT_SUM
  apply_tpl "${REPO_DIR}/platform/k8s/30-security/vault.yaml"
  sec_restart_stuck vault statefulset/vault
  retry 60 3 sec_vault_responds || die "Vault не отвечает: kubectl -n security describe pod vault-0"
  sec_vault_init
  sec_vault_unseal
  wait_rollout security statefulset/vault 300
  retry 30 2 sec_vault_active || die "Vault не стал активным"
  local root; root="$(sec_root_token)"
  if [[ "$(sec_vault "$root" secrets list -format=json | tr -d ' \n')" != *'"secret/"'* ]]; then
    sec_vault "$root" secrets enable -path=secret -version=2 kv >/dev/null || die "не включён kv-v2 на secret/"
  fi
  ok "kv-v2 на secret/"
  sec_vault_policies "$root"
  sec_vault_tokens "$root"
}

# Пользователи Authelia: customer (пароль OpenChamber) и по одному на роль. Хэши argon2 считает сама
# authelia в одноразовом поде: пароли идут через stdin, в манифестах и аргументах хоста их нет.
# Кэш хэшей на хосте не даёт менять Secret при повторном запуске.
sec_authelia_hashes() {
  local dir="${SECRETS_DIR}/authelia-hash" todo="" line u p
  mkdir -p "$dir"; chmod 700 "$dir"
  sec_load_passwords
  for u in "${!SEC_PW[@]}"; do
    p="${SEC_PW[$u]}"
    if [ ! -s "${dir}/${u}.hash" ] || [ "$(cat "${dir}/${u}.sha" 2>/dev/null)" != "$(printf '%s' "$p" | sec_sha)" ]; then
      todo+="${u}:${p}"$'\n'
    fi
  done
  [ -n "$todo" ] || return 0
  local out
  kc -n security delete pod authelia-hash --ignore-not-found >/dev/null 2>&1 || true
  out="$(printf '%s' "$todo" | kc -n security run authelia-hash -i --rm --restart=Never --quiet \
    --image="${AUTHELIA_IMAGE}" --command -- sh -c '
      while IFS= read -r line; do
        u="${line%%:*}"; p="${line#*:}"
        h="$(authelia crypto hash generate argon2 --no-confirm -m 32768 -p 2 --password "$p")" || exit 1
        printf "%s %s\n" "$u" "${h#Digest: }"
      done')" || die "authelia не посчитала хэши паролей"
  while read -r u line; do
    [ -n "$u" ] && [[ "$line" == '$argon2id$'* ]] || continue
    p="${SEC_PW[$u]}"
    ( umask 077
      printf '%s' "$line" > "${dir}/${u}.hash"
      printf '%s' "$p" | sec_sha > "${dir}/${u}.sha" )
  done <<< "$out"
  for u in $(printf '%s' "$todo" | cut -d: -f1); do
    [ -s "${dir}/${u}.hash" ] || die "нет хэша пароля для ${u}"
  done
}

sec_customer_password() {
  if [ -n "${CUSTOMER_PASSWORD:-}" ]; then printf '%s' "$CUSTOMER_PASSWORD"; return; fi
  kc -n security get secret customer-auth -o jsonpath='{.data.password}' | base64 -d
}

# Пароли customer и ролей: SEC_PW[пользователь]=пароль
sec_load_passwords() {
  declare -gA SEC_PW=()
  SEC_PW[customer]="$(sec_customer_password)"
  local id dept
  while read -r id dept; do
    SEC_PW[$id]="$(sec_secret "authelia-pass-${id}" 32)"
  done < <(sec_roles)
}

sec_authelia_users() {
  local dir="${SECRETS_DIR}/authelia-hash" f="${SECRETS_DIR}/authelia-users.yml" id dept
  ( umask 077
    {
      printf 'users:\n'
      printf "  customer:\n    disabled: false\n    displayname: 'Заказчик'\n    email: 'customer@%s'\n    password: '%s'\n    groups:\n      - admins\n" \
        "$BASE_DOMAIN" "$(cat "${dir}/customer.hash")"
      while read -r id dept; do
        printf "  %s:\n    disabled: false\n    displayname: '%s'\n    email: '%s@%s'\n    password: '%s'\n    groups:\n      - %s\n" \
          "$id" "$id" "$id" "$BASE_DOMAIN" "$(cat "${dir}/${id}.hash")" "$dept"
      done < <(sec_roles)
    } > "${f}.new" )
  mv "${f}.new" "$f"
  put_secret security authelia-users --from-file=users.yml="$f"
}

sec_authelia_install() {
  step "Authelia ${AUTHELIA_IMAGE#*:}"
  sec_secret authelia-jwt 64 >/dev/null
  sec_secret authelia-session 64 >/dev/null
  sec_secret authelia-storage 64 >/dev/null
  put_secret security authelia-secrets \
    --from-file=jwt="${SECRETS_DIR}/authelia-jwt" \
    --from-file=session="${SECRETS_DIR}/authelia-session" \
    --from-file=storage="${SECRETS_DIR}/authelia-storage"

  sec_authelia_hashes
  sec_authelia_users
  local args=() id dept
  while read -r id dept; do args+=("--from-file=${id}=${SECRETS_DIR}/authelia-pass-${id}"); done < <(sec_roles)
  put_secret office role-authelia "${args[@]}"
  ok "пользователи: customer и роли ($(sec_roles | wc -l)); пароли ролей — Secret office/role-authelia"

  BASE_DOMAIN_RE="${BASE_DOMAIN//./\\.}"
  AUTHELIA_URL="https://auth.${BASE_DOMAIN}"
  [ "$HTTPS_PORT" = 443 ] || AUTHELIA_URL="${AUTHELIA_URL}:${HTTPS_PORT}"
  export BASE_DOMAIN_RE AUTHELIA_URL
  unset AUTHELIA_SUM
  AUTHELIA_SUM="$(envsubst_safe < "${REPO_DIR}/platform/k8s/30-security/authelia.yaml" | sec_sha)"
  export AUTHELIA_SUM
  apply_tpl "${REPO_DIR}/platform/k8s/30-security/authelia.yaml"
  wait_rollout security deployment/authelia 300
  ok "вход: ${AUTHELIA_URL}"
}

step_security() {
  sec_https_port
  sec_vault_install
  sec_authelia_install
}
