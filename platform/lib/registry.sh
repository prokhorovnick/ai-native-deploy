# Реестр образов и BuildKit в namespace infra.

step_registry() {
  step "Реестр образов и BuildKit"
  apply_tpl "${REPO_DIR}/platform/k8s/40-registry/registry.yaml" \
            "${REPO_DIR}/platform/k8s/40-registry/buildkitd.yaml"
  wait_rollout infra deployment/registry 300
  wait_rollout infra deployment/buildkitd 420
  # Узел тянет образы как localhost:30500 (registries.yaml k3s) — NodePort должен отвечать.
  if command -v curl >/dev/null 2>&1; then
    retry 30 2 curl -fsS -o /dev/null http://localhost:30500/v2/ \
      || die "реестр не отвечает на localhost:30500 (NodePort): kubectl -n infra get svc registry"
    ok "реестр отвечает: localhost:30500 (узел), registry.infra.svc.cluster.local:5000 (кластер)"
  fi
}
