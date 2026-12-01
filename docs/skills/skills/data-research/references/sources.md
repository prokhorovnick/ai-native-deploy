# Источники данных и запросы (только чтение)

## VictoriaLogs (логи, 14 дней)
`http://victoria-logs.observability.svc.cluster.local:9428`; язык LogsQL.
```
# число ошибок поиска за час по приложению
curl -sG 'http://victoria-logs.observability.svc.cluster.local:9428/select/logsql/query' \
  --data-urlencode 'query=_time:1h namespace:search-prod level:ERROR | stats by (app) count()' --data-urlencode 'limit=20'
# запросы с параметром genre за сутки
curl -sG '…/select/logsql/query' --data-urlencode 'query=_time:1d app:search-api "genre" | stats count()'
```
Логи — JSON из stdout. Не выводи поля с пользовательскими идентификаторами: считай `stats`, не `limit` строк.

## VictoriaMetrics (метрики)
`http://victoria-metrics.observability.svc.cluster.local:8428`; PromQL.
```
curl -sG 'http://victoria-metrics.observability.svc.cluster.local:8428/api/v1/query' \
  --data-urlencode 'query=sum(rate(http_requests_total{namespace="search-prod",status=~"5.."}[5m]))'
curl -sG '…/api/v1/query_range' --data-urlencode 'query=…' --data-urlencode 'start=2026-01-01T00:00:00Z' \
  --data-urlencode 'end=2026-01-02T00:00:00Z' --data-urlencode 'step=1h'
```

## Kafka (события, чтение)
```
as-role data-analyst kafka console-consumer --topic search_query.events --from-beginning --max-messages 100 --timeout-ms 10000
as-role data-analyst kafka topics --describe --topic search_query.events
```
Запрещено: `console-producer`, `topics --create|--delete|--alter`, смена групп потребителей. Читай выборку и считай агрегаты;
тело события с ПДн в файлы не копируй.

## БД продукта (только чтение)
Учётка — Vault `secret/data/<продукт>/*` (скилл секретов); адрес — `arch/ops/<продукт>.md`.
```
PGPASSWORD="$(cat /tmp/da-<имя>)" psql "host=<хост> user=<ro-роль> dbname=<бд> options='-c default_transaction_read_only=on'" \
  -c "BEGIN READ ONLY; SELECT genre, count(*) FROM tracks GROUP BY genre ORDER BY 2 DESC LIMIT 20; ROLLBACK;"
```
Перед тяжёлым запросом — `EXPLAIN` (без `ANALYZE` на боевой БД); всегда `LIMIT`/период; агрегаты вместо строк.
Нет `psql` или доступа — блокер PM → `ops`.

## Что фиксировать
Запрос целиком (без секретов), источник и адрес, период (UTC), время выполнения, размер выборки, версия данных/схемы.
