# Проверка среды из офиса (S4) — список для `ops`

Каждая проверка — команда и её вывод в аннотации `SIGN ops environment`. Красное — не подписывать.

| # | Что | Команда | Норма |
|---|---|---|---|
| 1 | Режим офиса | `office-env` | `режим: cluster`, сеть «connected» |
| 2 | Узел и поды | `as-role ops kubectl get nodes`; `as-role ops kubectl get pods -A --field-selector=status.phase!=Running,status.phase!=Succeeded` | узел Ready; не-Running подов нет |
| 3 | git | `as-role ops git ls-remote git@git.office.svc.cluster.local:skills HEAD` | один хэш |
| 4 | Задачи | `task project:platform.env export \| jq length` | задачи среды на месте |
| 5 | Vault | `as-role ops vault status` | `Sealed false` |
| 6 | Kafka | `as-role ops kafka topics --list` | команда отвечает (список может быть пустым) |
| 7 | Логи | `curl -s http://victoria-logs.observability.svc.cluster.local:9428/select/logsql/query -d 'query=_time:5m \| stats count()'` | число > 0 |
| 8 | Метрики | `curl -s http://victoria-metrics.observability.svc.cluster.local:8428/api/v1/query --data-urlencode 'query=up'` | все `"1"` |
| 9 | Реестр и сборка | `curl -s http://registry.infra.svc.cluster.local:5000/v2/` ; `buildctl --addr tcp://buildkitd.infra.svc.cluster.local:1234 debug workers` | `{}`; есть worker |
| 10 | Вход | `curl -s -o /dev/null -w '%{http_code}' https://auth.<домен>/`; OpenChamber — `https://<домен офиса>/` (у офиса свой домен) или `https://<домен>/` (без него). Стенд: `https://localtest.me` из офиса недоступен — пропусти | 200; у офиса свой домен — `https://<домен>/` отдаёт 404, это норма: вход OpenChamber там не публикуется |
