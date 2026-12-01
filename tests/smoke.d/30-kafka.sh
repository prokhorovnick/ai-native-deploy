#!/usr/bin/env bash
# Смоук: Kafka — брокер Ready, автосоздание топиков выключено, запись и чтение сообщения.
set -uo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
export KUBECONFIG="${KUBECONFIG:-${ROOT}/local/.kube/config}"
BIN=/opt/kafka/bin
BOOT=kafka.infra.svc.cluster.local:9092

fail=0
pass() { printf '  ✓ %s\n' "$*"; }
bad()  { printf '  ✗ %s\n' "$*"; fail=1; }
k() { kubectl -n infra exec kafka-0 -c kafka -- "$@"; }
ki() { kubectl -n infra exec -i kafka-0 -c kafka -- "$@"; }

echo "Kafka"
[ "$(kubectl -n infra get pod kafka-0 -o jsonpath='{.status.containerStatuses[0].ready}' 2>/dev/null)" = true ] \
  && pass "kafka-0 Ready" || bad "kafka-0 не Ready"

topic="smoke-$(date +%s)"; msg="привет-$(date +%s)"
k "$BIN/kafka-topics.sh" --bootstrap-server "$BOOT" --create --topic "$topic" --partitions 1 --replication-factor 1 >/dev/null 2>&1 \
  && pass "топик ${topic} создан" || bad "топик не создан"
printf '%s\n' "$msg" | ki "$BIN/kafka-console-producer.sh" --bootstrap-server "$BOOT" --topic "$topic" >/dev/null 2>&1 \
  && pass "сообщение записано" || bad "сообщение не записано"
got="$(k "$BIN/kafka-console-consumer.sh" --bootstrap-server "$BOOT" --topic "$topic" --from-beginning --max-messages 1 --timeout-ms 30000 2>/dev/null)"
[ "$got" = "$msg" ] && pass "сообщение прочитано" || bad "прочитано '${got}', ожидали '${msg}'"
k "$BIN/kafka-topics.sh" --bootstrap-server localhost:9092 --list >/dev/null 2>&1 \
  && pass "брокер отвечает и на localhost:9092 (для обёртки kafka)" || bad "localhost:9092 не отвечает"
cfg="$(k "$BIN/kafka-configs.sh" --bootstrap-server "$BOOT" --entity-type brokers --entity-name 1 --describe --all 2>/dev/null)"
if grep -Eq "^ *auto.create.topics.enable=false " <<< "$cfg"; then
  pass "автосоздание топиков выключено"
else
  bad "автосоздание топиков не выключено"
fi
k "$BIN/kafka-topics.sh" --bootstrap-server "$BOOT" --delete --topic "$topic" >/dev/null 2>&1 \
  && pass "топик ${topic} удалён" || bad "топик не удалён"

exit "$fail"
