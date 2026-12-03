# Образцы манифестов `deploy/`

Пишет `techlead` (скилл `release-stage`, п. 2). Значения ресурсов — из `adr.md` и `spec.md` §7; пример: сервис `search-api` продукта `search`.
Имя контейнера = имя компонента: по нему (`container`) логи и метрики ищут в VictoriaLogs и VictoriaMetrics; метка пода `app` — для селекторов. Образ — `localhost:30500/<продукт>/<компонент>`;
метка `unset` заменяется при выкатке (в prod — Ops, `sed` по `newTag:`). Сервисные аннотации `prometheus.io/*` обязательны: без них Ops не подключит метрики. `Secret` называется последним элементом пути Vault
(`secret/products/<продукт>/<env>/search-api` → `Secret search-api`), ключи в Vault = имена переменных окружения.

## `deploy/base/search-api/deployment.yaml`
```yaml
apiVersion: apps/v1
kind: Deployment
metadata:
  name: search-api
  labels: {app: search-api, app.kubernetes.io/part-of: search}
spec:
  replicas: 1
  selector:
    matchLabels: {app: search-api}
  template:
    metadata:
      labels: {app: search-api, app.kubernetes.io/part-of: search}
      annotations:
        prometheus.io/scrape: "true"   # способ сбора метрик подтверждает Ops
        prometheus.io/port: "9000"
        prometheus.io/path: /metrics
    spec:
      terminationGracePeriodSeconds: 30
      securityContext: {runAsNonRoot: true, runAsUser: 10001, seccompProfile: {type: RuntimeDefault}}
      containers:
        - name: search-api
          image: localhost:30500/search/search-api:unset
          ports:
            - {name: http, containerPort: 8000}
            - {name: ops, containerPort: 9000}
          envFrom:
            - secretRef: {name: search-api}        # создаёт Ops из Vault; значений здесь нет
          env:
            - {name: LOG_LEVEL, value: INFO}
          startupProbe:   {httpGet: {path: /startz, port: ops}, periodSeconds: 5, timeoutSeconds: 5, failureThreshold: 30}
          readinessProbe: {httpGet: {path: /readyz, port: ops}, periodSeconds: 10, timeoutSeconds: 5, failureThreshold: 3}
          livenessProbe:  {httpGet: {path: /startz, port: ops}, periodSeconds: 20, timeoutSeconds: 5, failureThreshold: 6}
          resources:
            requests: {cpu: 50m, memory: 128Mi}      # из adr.md
            limits: {memory: 256Mi}
          securityContext: {allowPrivilegeEscalation: false, readOnlyRootFilesystem: true, capabilities: {drop: [ALL]}}
          volumeMounts: [{name: tmp, mountPath: /tmp}]
      volumes: [{name: tmp, emptyDir: {}}]
```

**Пробы.** `timeoutSeconds` не меньше 5 у всех проб (по умолчанию 1 с: на нагруженном сервере проба не успевает, kubelet
убивает здоровый под — база данных перезапускалась десятки раз). `exec`-проба (`pg_isready`, любая команда) запускает
процесс каждые `periodSeconds` — для неё `periodSeconds` не меньше 20, liveness — `failureThreshold` не меньше 6.
Для Postgres: `readinessProbe` — `exec: [pg_isready, -U, postgres]`, `periodSeconds: 20, timeoutSeconds: 5`;
`livenessProbe` — то же с `initialDelaySeconds: 60, periodSeconds: 30, failureThreshold: 6`.

## `deploy/base/search-api/service.yaml`
```yaml
apiVersion: v1
kind: Service
metadata:
  name: search-api
  labels: {app: search-api}
spec:
  selector: {app: search-api}
  ports:
    - {name: http, port: 8000, targetPort: http}
    - {name: ops, port: 9000, targetPort: ops}      # /readyz, /startz, /metrics: смоук и проверки Ops
```

## `deploy/base/search-api/kustomization.yaml`
```yaml
apiVersion: kustomize.config.k8s.io/v1beta1
kind: Kustomization
resources: [deployment.yaml, service.yaml]
```

## `deploy/overlays/stage/kustomization.yaml` (prod — то же, `namespace: search-prod`, `ENV=prod`, метки `vX.Y.Z` ставит Ops)
```yaml
apiVersion: kustomize.config.k8s.io/v1beta1
kind: Kustomization
namespace: search-stage
resources:
  - ../../base/search-api
  - ../../base/search-api-relay
images:
  - name: localhost:30500/search/search-api
    newTag: unset
  - name: localhost:30500/search/search-api-relay
    newTag: unset
patches:
  - target: {kind: Deployment}
    patch: |-
      - {op: add, path: /spec/template/spec/containers/0/env/-, value: {name: ENV, value: stage}}
      - {op: add, path: /spec/template/spec/containers/0/env/-, value: {name: KAFKA_TOPIC_PREFIX, value: "stage."}}
```
`newTag:` на отдельной строке — на это рассчитан `sed` в `release-stage`. Один брокер Kafka на stage и prod: префикс топиков окружения — предложение до решения архитектора (см. `python-service`).

## Relay outbox
Отдельный `Deployment` `search-api-relay`: тот же образ с командой `python -m search_api.relay` (или свой `Dockerfile`), `replicas: 1`, `strategy: {type: Recreate}`, те же пробы и порт `ops`.

## ETL по расписанию (`CronJob`)
```yaml
apiVersion: batch/v1
kind: CronJob
metadata:
  name: etl-events
  labels: {app: etl-events}
spec:
  schedule: "0 * * * *"
  concurrencyPolicy: Forbid
  successfulJobsHistoryLimit: 3
  failedJobsHistoryLimit: 3
  jobTemplate:
    spec:
      activeDeadlineSeconds: 1800
      backoffLimit: 1
      template:
        metadata:
          labels: {app: etl-events}
        spec:
          restartPolicy: Never
          securityContext: {runAsNonRoot: true, runAsUser: 10001}
          containers:
            - name: etl-events
              image: localhost:30500/search/etl-events:unset
              envFrom: [{secretRef: {name: etl-events}}]
              resources: {requests: {cpu: 50m, memory: 128Mi}, limits: {memory: 512Mi}}
              securityContext: {allowPrivilegeEscalation: false, readOnlyRootFilesystem: true, capabilities: {drop: [ALL]}}
```

## Web (nginx без root)
Контейнер `nginxinc/nginx-unprivileged`, порт `http: 8080`; `/readyz` и `/startz` отдаёт `nginx.conf` (`return 200 "ok"`); пробы `httpGet` на `port: http`; `requests: {cpu: 10m, memory: 32Mi}`.
