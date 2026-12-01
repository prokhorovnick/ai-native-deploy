# git: gitolite на Alpine (StatefulSet git-0), ключи ролей, права по разделу «Git» договора, начальное наполнение.

GIT_HOST_FQDN="git.office.svc.cluster.local"

# Ключ ed25519 создаётся один раз и больше не меняется: git_keygen <файл> <комментарий>
git_keygen() {
  local f="$1" comment="$2"
  if [ ! -s "$f" ]; then
    ssh-keygen -q -t ed25519 -N '' -C "$comment" -f "$f" || die "ssh-keygen не создал ${f}"
  fi
  [ -s "${f}.pub" ] || ssh-keygen -y -f "$f" > "${f}.pub"
  chmod 600 "$f"
}

# Ключи на хосте: на каждую роль, office (чтение), admin (gitolite-admin), ключ хоста git-сервера.
git_keys() {
  local dir="${SECRETS_DIR}/ssh" r
  mkdir -p "$dir"; chmod 700 "$dir"
  for r in $(office_role_ids) office admin; do
    git_keygen "${dir}/${r}" "${r}@office.local"
  done
  git_keygen "${dir}/git_host" "${GIT_HOST_FQDN}"
  printf '%s,git.office.svc,git.office %s\n' "$GIT_HOST_FQDN" "$(cut -d' ' -f1,2 "${dir}/git_host.pub")" \
    > "${dir}/known_hosts"
}

git_secrets() {
  local dir="${SECRETS_DIR}/ssh" r ssh_args=() admin_args=()
  for r in $(office_role_ids) office; do
    ssh_args+=("--from-file=${r}=${dir}/${r}")
    admin_args+=("--from-file=${r}.pub=${dir}/${r}.pub")
  done
  ssh_args+=("--from-file=known_hosts=${dir}/known_hosts")
  admin_args+=("--from-file=admin.pub=${dir}/admin.pub" "--from-file=id_ed25519=${dir}/admin")
  put_secret office role-ssh "${ssh_args[@]}"
  put_secret office gitolite-admin "${admin_args[@]}"
  put_secret office git-hostkey \
    "--from-file=ssh_host_ed25519_key=${dir}/git_host" \
    "--from-file=ssh_host_ed25519_key.pub=${dir}/git_host.pub"
  ok "ключи ssh: $(office_role_ids | wc -l | tr -d ' ') ролей, office, admin; Secrets role-ssh, gitolite-admin, git-hostkey"
}

git_seed() {
  local dir="${REPO_DIR}/platform/office/gitolite"
  kc -n office create configmap gitolite-setup \
    --from-file=gitolite.conf="${dir}/gitolite.conf" --from-file=seed.sh="${dir}/seed.sh" \
    --dry-run=client -o yaml | kc apply -f - >/dev/null || die "ConfigMap gitolite-setup не записан"
  kc -n office delete job git-seed --ignore-not-found --wait=true >/dev/null
  apply_tpl "${REPO_DIR}/platform/k8s/60-git/seed-job.yaml"
  local i st
  for ((i = 0; i < 300; i++)); do
    st="$(kc -n office get job git-seed -o jsonpath='{.status.conditions[?(@.type=="Complete")].status}/{.status.conditions[?(@.type=="Failed")].status}' 2>/dev/null || true)"
    case "$st" in
      True/*) break ;;
      */True)
        kc -n office logs job/git-seed --tail=40 >&2 || true
        die "правила и наполнение git не применились (журнал выше): kubectl -n office logs job/git-seed" ;;
    esac
    sleep 2
  done
  [ "${st%%/*}" = "True" ] || die "git-seed не завершился за 10 минут: kubectl -n office describe job/git-seed"
  kc -n office logs job/git-seed 2>/dev/null || true
  kc -n office delete job git-seed --wait=false >/dev/null 2>&1 || true
}

step_git() {
  step "git (gitolite)"
  git_keys
  git_secrets
  GIT_IMAGE_SRC="$(images_hash git "$GIT_BASE_IMAGE")" apply_tpl "${REPO_DIR}/platform/k8s/60-git/git.yaml"
  wait_rollout office statefulset/git 300
  git_seed
  ok "gitolite: правила применены, репозитории spec arch knowledge skills platform stacks; products/<продукт> создаёт ops"
}
