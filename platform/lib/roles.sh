# Роли: ServiceAccount, права в Kubernetes и kubeconfig на роль (Secret office/role-kubeconfigs).
# Список ролей — в platform/office/bin/as-role (между метками >>> roles и <<< roles).

office_role_table() {
  sed -n "/^# >>> roles/,/^# <<< roles/p" "${REPO_DIR}/platform/office/bin/as-role" \
    | sed -e '1d;$d' -e "s/^ROLE_TABLE='//" -e "s/'\$//"
}

office_role_ids() { office_role_table | cut -d'|' -f1; }

roles_subjects() {
  local r
  for r in "$@"; do
    printf '  - {kind: ServiceAccount, name: role-%s, namespace: office}\n' "$r"
  done
}

# roles_binding <RoleBinding|ClusterRoleBinding> <имя> <namespace|-> <Role|ClusterRole> <роль-rbac> <роли…>
roles_binding() {
  local kind="$1" name="$2" ns="$3" rkind="$4" rname="$5"; shift 5
  printf -- '---\napiVersion: rbac.authorization.k8s.io/v1\nkind: %s\nmetadata:\n  name: %s\n' "$kind" "$name"
  [ "$ns" = "-" ] || printf '  namespace: %s\n' "$ns"
  printf 'roleRef: {apiGroup: rbac.authorization.k8s.io, kind: %s, name: %s}\nsubjects:\n' "$rkind" "$rname"
  roles_subjects "$@"
}

roles_rbac() {
  local r
  apply_tpl "${REPO_DIR}/platform/k8s/62-roles/rbac.yaml" "${REPO_DIR}/platform/k8s/62-roles/admission.yaml"
  {
    for r in $(office_role_ids); do
      printf -- '---\napiVersion: v1\nkind: ServiceAccount\nmetadata:\n  name: role-%s\n  namespace: office\n  labels: {app.kubernetes.io/part-of: office-roles}\n' "$r"
      printf -- '---\napiVersion: v1\nkind: Secret\ntype: kubernetes.io/service-account-token\nmetadata:\n  name: role-%s-token\n  namespace: office\n  annotations: {kubernetes.io/service-account.name: role-%s}\n' "$r" "$r"
    done
    # Токен ServiceAccount openchamber — kubeconfig «office» для обёрток офиса (task) за туннелем.
    printf -- '---\napiVersion: v1\nkind: Secret\ntype: kubernetes.io/service-account-token\nmetadata:\n  name: openchamber-token\n  namespace: office\n  annotations: {kubernetes.io/service-account.name: openchamber}\n'
    roles_binding ClusterRoleBinding office-role-ops - ClusterRole cluster-admin ops
    roles_binding ClusterRoleBinding office-role-view - ClusterRole view monitoring finance security
    roles_binding ClusterRoleBinding office-role-observer - ClusterRole office-observer monitoring finance security
    roles_binding RoleBinding kafka-exec infra Role kafka-exec data-analyst data-engineer backend techlead ops tester
    roles_binding RoleBinding vault-exec security Role vault-exec pm ops techlead tester data-analyst data-engineer
  } | kc apply -f - >/dev/null || die "RBAC ролей не применился"
}

# kubeconfig на роль: токен ServiceAccount (не истекает), адрес API — изнутри кластера. Namespace в контексте задан явно:
# без него kubectl в поде берёт namespace пода (office), и манифест без namespace попадает в рабочее место агентов.
roles_kubeconfigs() {
  local r tmp token ca i args=()
  tmp="$(mktemp -d)"; chmod 700 "$tmp"
  for r in $(office_role_ids) office; do
    local sec="role-${r}-token"
    [ "$r" = office ] && sec=openchamber-token
    token=""
    for ((i = 0; i < 40; i++)); do
      token="$(kc -n office get secret "$sec" -o jsonpath='{.data.token}' 2>/dev/null || true)"
      [ -n "$token" ] && break
      sleep 1
    done
    [ -n "$token" ] || die "нет токена ServiceAccount для ${r}: kubectl -n office get secret ${sec}"
    ca="$(kc -n office get secret "$sec" -o jsonpath='{.data.ca\.crt}')"
    cat > "${tmp}/${r}" <<EOF
apiVersion: v1
kind: Config
clusters:
  - name: office
    cluster:
      server: https://kubernetes.default.svc
      certificate-authority-data: ${ca}
users:
  - name: ${r}
    user:
      token: $(printf '%s' "$token" | base64 -d)
contexts:
  - name: office
    context: {cluster: office, user: ${r}, namespace: default}
current-context: office
EOF
    args+=("--from-file=${r}=${tmp}/${r}")
  done
  put_secret office role-kubeconfigs "${args[@]}"
  rm -rf "$tmp"
}

step_roles() {
  step "Роли: ServiceAccount, права, kubeconfig"
  roles_rbac
  ok "ServiceAccount и права ролей применены ($(office_role_ids | wc -l | tr -d ' ') ролей + openchamber)"
  roles_kubeconfigs
  ok "kubeconfig ролей записаны в Secret office/role-kubeconfigs"
}
