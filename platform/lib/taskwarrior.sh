# Taskwarrior в namespace office: StatefulSet taskwarrior-0, контейнер task, база на томе 1 ГБ.

step_taskwarrior() {
  step "Taskwarrior"
  local dir="${REPO_DIR}/platform/k8s/61-taskwarrior"
  kc -n office create configmap taskwarrior-config --from-file=taskrc="${dir}/taskrc" \
    --dry-run=client -o yaml | kc apply -f - >/dev/null || die "ConfigMap taskwarrior-config не записан"
  TASKWARRIOR_IMAGE_SRC="$(images_hash taskwarrior "$TASKWARRIOR_BASE_IMAGE")" \
  TASKRC_SUM="$(sha256sum "${dir}/taskrc" | cut -c1-12)" \
    apply_tpl "${dir}/taskwarrior.yaml"
  wait_rollout office statefulset/taskwarrior 300
  kc -n office exec taskwarrior-0 -c task -- task --version >/dev/null \
    || die "task не запускается в taskwarrior-0: kubectl -n office logs taskwarrior-0"
  ok "task $(kc -n office exec taskwarrior-0 -c task -- task --version), UDA: role feature gate rework sev"
}
