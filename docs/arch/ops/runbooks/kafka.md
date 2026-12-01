# Runbook: Kafka (`infra/kafka-0`)

## 1. Сведения
Брокер Apache Kafka 4.4 в режиме KRaft, один узел, StatefulSet `infra/kafka`, том `data-kafka-0` (`/var/lib/kafka/data`).
Владелец — `ops`. Зависят: доменные события продуктов, обёртка `kafka`.

## 2. Симптом и влияние
Под `kafka-0` в `CrashLoopBackOff`, проба запуска не проходит; продюсеры и потребители не подключаются, события копятся в outbox
сервисов. Частая причина после нехватки места на узле или его аварийного перезапуска — файл контрольной точки, забитый нулями:
в журнале `Malformed line in checkpoint file` и `Shutdown broker because all log dirs ... have failed`.

## 3. Первые проверки
```bash
as-role ops kubectl -n infra get pod kafka-0
as-role ops kubectl -n infra logs kafka-0 --previous | grep -E 'Malformed line in checkpoint|log dirs .* have failed'
```
Причина другая (нехватка памяти, недоступность тома) — эскалация PM, этот runbook не применять.

## 4. Восстановление (повреждённая контрольная точка)
Контрольные точки (`*-checkpoint`) брокер пересоздаёт сам; сообщения в сегментах журнала не трогаются.
```bash
as-role ops kubectl -n infra scale statefulset kafka --replicas=0
as-role ops kubectl -n infra wait --for=delete pod/kafka-0 --timeout=120s
as-role ops kubectl apply -f - <<'EOF'
apiVersion: v1
kind: Pod
metadata: { name: kafka-checkpoint-fix, namespace: infra }
spec:
  restartPolicy: Never
  securityContext: { runAsUser: 1000, runAsGroup: 1000, fsGroup: 1000 }
  containers:
    - name: fix
      image: apache/kafka:4.4.0
      command: ["sh", "-c", "cd /data && for f in *checkpoint; do if [ -s \"$f\" ] && [ -z \"$(head -c 4096 \"$f\" | tr -d '\\000' | head -c 1)\" ]; then mv \"$f\" \"$f.corrupt\" && echo \"убран $f\"; fi; done"]
      volumeMounts: [{ name: data, mountPath: /data }]
  volumes:
    - { name: data, persistentVolumeClaim: { claimName: data-kafka-0 } }
EOF
as-role ops kubectl -n infra wait --for=jsonpath='{.status.phase}'=Succeeded pod/kafka-checkpoint-fix --timeout=120s
as-role ops kubectl -n infra logs kafka-checkpoint-fix        # какие файлы убраны
as-role ops kubectl -n infra delete pod kafka-checkpoint-fix
as-role ops kubectl -n infra scale statefulset kafka --replicas=1
```
Каждая команда — аннотацией в задаче инцидента (время UTC). Файлы `*.corrupt` удалить после проверки (шаг 6).

## 5. Откат и эскалация
Брокер не стартует и после восстановления — SEV по `knowledge/operations/incidents.md`, `HANDOFF ops -> pm`; данные тома не
удалять без решения заказчика.

## 6. Проверка восстановления
`as-role ops kubectl -n infra rollout status statefulset/kafka`; `as-role ops kafka topics --list` отвечает; смоук
`tests/smoke.d/30-kafka.sh` зелёный; у сервисов `outbox_pending` падает до нуля.

## 7. Поддержка
2026-11-29, `ops`: составлен после восстановления стенда — нехватка места на диске Mac обнулила
`replication-offset-checkpoint`.
