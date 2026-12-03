# Шаг observability: VictoriaLogs, VictoriaMetrics (promscrape), Fluent Bit; vmui — за Authelia.

obs_sum() { envsubst_safe < "$1" | sha256sum | cut -d' ' -f1; }

obs_logs_has() {
  kc get --raw "/api/v1/namespaces/observability/services/victoria-logs:9428/proxy/select/logsql/query?query=%7Bnamespace%3D%22$1%22%7D&limit=1" 2>/dev/null | grep -q .
}

obs_metrics_has() {
  kc get --raw "/api/v1/namespaces/observability/services/victoria-metrics:8428/proxy/api/v1/query?query=$1" 2>/dev/null | grep -q '"result":\[{'
}

step_observability() {
  step "Логи и метрики (VictoriaLogs ${VICTORIA_LOGS_IMAGE#*:}, VictoriaMetrics ${VICTORIA_METRICS_IMAGE#*:}, Fluent Bit ${FLUENT_BIT_IMAGE#*:})"
  local dir="${REPO_DIR}/platform/k8s/50-observability"
  unset VM_SUM FLB_SUM NE_SUM
  VM_SUM="$(obs_sum "${dir}/victoria.yaml")"; FLB_SUM="$(obs_sum "${dir}/fluent-bit.yaml")"
  NE_SUM="$(obs_sum "${dir}/node-exporter.yaml")"
  export VM_SUM FLB_SUM NE_SUM
  apply_tpl "${dir}/victoria.yaml" "${dir}/fluent-bit.yaml" "${dir}/node-exporter.yaml"
  wait_rollout observability statefulset/victoria-logs 300
  wait_rollout observability statefulset/victoria-metrics 300
  wait_rollout observability daemonset/fluent-bit 300
  wait_rollout observability daemonset/node-exporter 300
  retry 40 3 obs_logs_has istio-system || die "в VictoriaLogs нет логов из istio-system"
  ok "логи подов приходят в VictoriaLogs"
  retry 40 3 obs_metrics_has container_memory_working_set_bytes || die "в VictoriaMetrics нет container_memory_working_set_bytes"
  retry 40 3 obs_metrics_has node_filesystem_avail_bytes || die "в VictoriaMetrics нет node_filesystem_avail_bytes (node-exporter)"
  ok "метрики узла (node-exporter) и cAdvisor приходят в VictoriaMetrics"
}
