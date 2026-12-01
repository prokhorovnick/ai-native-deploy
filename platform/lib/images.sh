# Свои образы (git, taskwarrior): собираются BuildKit-ом кластера и пушатся в реестр.
# Пересборка — только если изменились исходники или базовый образ: хэш лежит в теге src-<хэш>.

IMAGES_REGISTRY_INTERNAL="registry.infra.svc.cluster.local:5000"

# Хэш исходников каталога platform/images/<имя> и базового образа.
images_hash() {
  local dir="${REPO_DIR}/platform/images/$1" base="$2" f
  {
    printf '%s\n' "$base"
    while IFS= read -r f; do
      printf '%s\n' "$f"
      cat "${dir}/${f}"
    done < <(cd "$dir" && find . -type f | LC_ALL=C sort)
  } | sha256sum | cut -c1-12
}

# Тег есть в реестре? Спрашиваем через прокси API-сервера: ни curl, ни NodePort не нужны.
images_tag_exists() {
  local path="$1" tag="$2"
  kc get --raw "/api/v1/namespaces/infra/services/registry:5000/proxy/v2/${path}/tags/list" 2>/dev/null \
    | grep -q "\"${tag}\""
}

# images_build <каталог в platform/images> <образ из versions.env> <базовый образ>
images_build() {
  local name="$1" image="$2" base="$3"
  local path tag hash htag job ctx
  path="${image#*/}"; path="${path%:*}"      # office/git
  tag="${image##*:}"                          # 1
  hash="$(images_hash "$name" "$base")"
  htag="src-${hash}"
  if images_tag_exists "$path" "$htag" && images_tag_exists "$path" "$tag"; then
    ok "${image} уже собран из этих исходников (${htag})"
    return 0
  fi
  job="build-${name}"; ctx="build-${name}-ctx"
  say "  сборка ${image} (${htag})…"
  kc -n infra delete job "$job" --ignore-not-found --wait=true >/dev/null
  kc -n infra create configmap "$ctx" --from-file="${REPO_DIR}/platform/images/${name}" \
    --dry-run=client -o yaml | kc apply -f - >/dev/null || die "ConfigMap ${ctx} не записан"
  BUILD_JOB="$job" BUILD_CTX="$ctx" BUILD_BASE="$base" \
  BUILD_NAMES="${IMAGES_REGISTRY_INTERNAL}/${path}:${tag},${IMAGES_REGISTRY_INTERNAL}/${path}:${htag}" \
    apply_tpl "${REPO_DIR}/platform/k8s/40-registry/build-job.yaml"
  local i st
  for ((i = 0; i < 500; i++)); do
    st="$(kc -n infra get job "$job" -o jsonpath='{.status.conditions[?(@.type=="Complete")].status}/{.status.conditions[?(@.type=="Failed")].status}' 2>/dev/null || true)"
    case "$st" in
      True/*) break ;;
      */True)
        kc -n infra logs "job/${job}" --tail=40 >&2 || true
        die "сборка ${image} не удалась (журнал выше): kubectl -n infra logs job/${job}" ;;
    esac
    sleep 3
  done
  [ "${st%%/*}" = "True" ] || die "сборка ${image} не завершилась за 25 минут: kubectl -n infra describe job/${job}"
  kc -n infra logs "job/${job}" --tail=2 2>/dev/null | sed 's/^/    /' || true
  kc -n infra delete job "$job" --wait=false >/dev/null 2>&1 || true
  kc -n infra delete configmap "$ctx" >/dev/null 2>&1 || true
  images_tag_exists "$path" "$htag" || die "после сборки в реестре нет ${path}:${htag}"
  ok "${image} собран и запушен (${htag}), кэш BuildKit очищен"
}

step_images() {
  step "Свои образы: git и taskwarrior"
  wait_rollout infra deployment/buildkitd 300
  images_build git "$OFFICE_GIT_IMAGE" "$GIT_BASE_IMAGE"
  images_build taskwarrior "$OFFICE_TASKWARRIOR_IMAGE" "$TASKWARRIOR_BASE_IMAGE"
}
