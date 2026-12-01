# Шаг kafka: один узел Kafka (KRaft) в namespace infra.

step_kafka() {
  step "Kafka ${KAFKA_IMAGE#*:}"
  apply_tpl "${REPO_DIR}/platform/k8s/45-kafka/kafka.yaml"
  wait_rollout infra statefulset/kafka 600
  # Брокер отвечает клиентам: список топиков через /opt/kafka/bin изнутри пода (по адресу из advertised.listeners).
  retry 20 3 kc -n infra exec kafka-0 -c kafka -- /opt/kafka/bin/kafka-topics.sh \
    --bootstrap-server kafka.infra.svc.cluster.local:9092 --list >/dev/null 2>&1 \
    || die "Kafka не отвечает на kafka.infra.svc.cluster.local:9092"
  ok "брокер отвечает на kafka.infra.svc.cluster.local:9092"
}
