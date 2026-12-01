# Запросы тестировщика: логи, метрики, сервисы stage

Адрес пиши в команде **буквально** (правила разрешают `curl` только к VictoriaLogs `:9428`, VictoriaMetrics `:8428` и сервисам `*-stage.svc.cluster.local`).
Договорённость с Ops (`knowledge/operations/observability.md`): Fluent Bit кладёт в поток `namespace`, `pod`, `container`; JSON сервиса остаётся в `_msg`, его поля (`level`, `message`, `extra`) достаются `| unpack_json`;
сервис в запросах — `container`. В метриках те же метки. На стенде запросы не проверялись: не совпало — сообщи PM (для Ops), не подгоняй.
`search` — пример продукта; окно «до» — интервал перед началом проверки, «после» — время прогона.

## Логи (VictoriaLogs)
```
curl -s http://victoria-logs.observability.svc.cluster.local:9428/select/logsql/query -d 'query=_time:30m namespace:="search-stage" | unpack_json | filter level:ERROR | stats by (container) count() errors'
curl -s http://victoria-logs.observability.svc.cluster.local:9428/select/logsql/query -d 'query=_time:30m namespace:="search-stage" | unpack_json | filter level:ERROR | top 10 by (message)'
curl -s http://victoria-logs.observability.svc.cluster.local:9428/select/logsql/query -d 'query=_time:30m namespace:="search-stage" container:="search-api" | unpack_json | limit 20'
curl -s http://victoria-logs.observability.svc.cluster.local:9428/select/logsql/hits -d 'query=namespace:="search-stage" ERROR' -d 'start=3h' -d 'end=now' -d 'step=15m'
```
Первый и второй — новый фон ошибок: сравни топ шаблонов «до» и «после» (`hits` показывает, когда фон появился). Третий — события конкретного прогона (поля `message`, `extra`).

## Метрики (VictoriaMetrics)
```
curl -s http://victoria-metrics.observability.svc.cluster.local:8428/api/v1/query --data-urlencode 'query=sum by (container) (rate(http_requests_total{namespace="search-stage",status=~"5.."}[5m]))'
curl -s http://victoria-metrics.observability.svc.cluster.local:8428/api/v1/query --data-urlencode 'query=histogram_quantile(0.95, sum by (le, container) (rate(http_request_duration_seconds_bucket{namespace="search-stage"}[5m])))'
```

## Сервис stage (внутри кластера)
```
curl -s -o /dev/null -w '%{http_code}\n' http://search-api.search-stage.svc.cluster.local:8000/api/v1/search?genre=rock
curl -s -o /dev/null -w '%{http_code}\n' http://search-api.search-stage.svc.cluster.local:9000/readyz
```
Порт 8000 — API, 9000 — служебный (`/metrics`, `/readyz`, `/startz`). Состояние подов: `as-role tester kubectl -n search-stage get pods` (Ready, RESTARTS).

## Kafka (чтение)
```
as-role tester kafka topics --list
as-role tester kafka console-consumer --topic stage.track.events --from-beginning --max-messages 5 --timeout-ms 10000
```
Имя топика — по `asyncapi.yaml` и префиксу окружения. Запись в топики тестировщику закрыта.

## Секреты тестовых учёток
`TEST_USER_TOKEN=$(as-role tester vault kv get -field=token secret/products/search/stage/e2e-user)` — значение только в переменную команды (`TEST_USER_TOKEN=… uv run pytest`), не на экран, не в файл и не в отчёт.
