# Запросы к логам и метрикам stage

Адреса: VictoriaLogs `http://victoria-logs.observability.svc.cluster.local:9428`, VictoriaMetrics `http://victoria-metrics.observability.svc.cluster.local:8428`.
Адрес пиши в команде **буквально** (правила разрешают `curl` только с этими адресами; переменные вместо адреса правило не пропустит).
Договорённость с Ops (`knowledge/operations/observability.md`): Fluent Bit кладёт в поток `namespace`, `pod`, `container`; JSON сервиса остаётся в `_msg`, его поля (`level`, `message`) достаются `| unpack_json`;
имя сервиса в запросах — `container` (= имя контейнера = имя компонента). В метриках те же метки `namespace`, `pod`, `container`. На стенде запросы не проверялись: не совпало с фактом — `HANDOFF techlead -> pm` для Ops, не подгоняй.
Ниже `search-stage` — пример: подставь `<продукт>-stage`.

```
curl -s http://victoria-logs.observability.svc.cluster.local:9428/select/logsql/query -d 'query=_time:10m namespace:="search-stage" | unpack_json | filter level:ERROR | stats by (container) count() errors'
curl -s http://victoria-logs.observability.svc.cluster.local:9428/select/logsql/query -d 'query=_time:10m namespace:="search-stage" | unpack_json | filter level:ERROR | top 5 by (message)'
curl -s http://victoria-logs.observability.svc.cluster.local:9428/select/logsql/query -d 'query=_time:10m namespace:="search-stage" | stats by (container) count() logs'
curl -s http://victoria-logs.observability.svc.cluster.local:9428/select/logsql/hits -d 'query=namespace:="search-stage" ERROR' -d 'start=1h' -d 'end=now' -d 'step=10m'
```
Первый — ошибки по сервисам; второй — их шаблоны (`message` — постоянный идентификатор события); третий — сервис не «молчит» (строка на каждый контейнер); четвёртый — динамика: фон до выкатки против фона после.
Новый шаблон `ERROR`, которого не было в окне «до» (`_time:2h offset 1h`), — «новый фон».

Метрики (PromQL):
```
curl -s http://victoria-metrics.observability.svc.cluster.local:8428/api/v1/query --data-urlencode 'query=sum by (container) (rate(http_requests_total{namespace="search-stage",status=~"5.."}[5m]))'
curl -s http://victoria-metrics.observability.svc.cluster.local:8428/api/v1/query --data-urlencode 'query=up{namespace="search-stage",job="pods"} == 0'
```
Секреты и ПДн из результатов не копируй: в аннотации — числа и суть.
