# Наблюдаемость: что обязан дать сервис и как смотрит мониторинг

Владелец: `ops` (обход и пороги — `monitoring`) · Обновлено: 2026-11-29 · Применяется: `ops` (подключение), `monitoring` (обход)

## Назначение
Единые требования к логам, метрикам и пробам; как Ops подключает сервис к наблюдению; что и по каким порогам проверяет обход.

## Требования к сервису (проверяют `techlead` на ревью и `ops` на выкатке)
| Что | Требование |
|---|---|
| Логи | JSON в stdout/stderr; поля `level` (UPPER), `message`, `extra`, `env` (sha); без секретов и ПДн |
| Метрики | `/metrics`: latency (histogram), requests (counter с label `status`), ошибки |
| Пробы | `/readyz`, `/startz` на отдельном порту; таймаут 1 с, период 10 с, 3 неудачи |
| Остановка | SIGTERM → корректное завершение |
| Метки в логах | Fluent Bit кладёт в поток `namespace`, `pod`, `container`; JSON сервиса остаётся в `_msg` — поля (`level`, `message`) достаются `\| unpack_json`. Имя сервиса в запросах — `container`. Ops проверяет в смоуке |
| Скрейп метрик | у пода аннотации `prometheus.io/scrape: "true"`, `prometheus.io/port`, `prometheus.io/path`; без них `/metrics` не собирается. Порт из аннотации объявлен в `ports` контейнера (если порты объявлены вообще), иначе цель отбрасывается. В метриках — метки `namespace`, `pod`, `container` |

## Адреса
- Логи (LogsQL): `http://victoria-logs.observability.svc.cluster.local:9428`; метрики (PromQL): `http://victoria-metrics.observability.svc.cluster.local:8428`.
- Хранение логов и метрик — 14 дней: всё нужное для postmortem копируется в файл инцидента.

## Подключение сервиса (Ops, L6)
1. Поды Ready: `as-role ops kubectl -n <продукт>-prod get pods`.
2. Логи пришли: `curl -s http://victoria-logs.observability.svc.cluster.local:9428/select/logsql/query -d 'query=_time:10m namespace:="<продукт>-prod" | stats by (container) count() logs'` — строка на каждый сервис.
3. Формат: `... -d 'query=_time:10m namespace:="<продукт>-prod" | unpack_json | limit 3'` — видны `pod`, `container`, `level`, `message`; уровни не пустые.
4. Метрики: аннотации на подах (`as-role ops kubectl -n <продукт>-prod get pods -o json | jq -c '.items[]|{n:.metadata.name,scrape:.metadata.annotations["prometheus.io/scrape"],port:.metadata.annotations["prometheus.io/port"]}'`); затем `curl -s http://victoria-metrics.observability.svc.cluster.local:8428/api/v1/query --data-urlencode 'query=up{namespace="<продукт>-prod",job="pods"}'` — все цели `1` (скрейп — `platform/k8s/50-observability/victoria.yaml`, интервал 30 с, ждать до минуты).
5. Сервис добавлен в таблицу сервисов `arch/ops/<продукт>.md` — по ней монитор ищет молчащие.
6. Для каждого алерта и сервиса есть runbook `arch/ops/runbooks/<сервис>.md`.

## Что смотрит обход (каждые 3 часа, prod и stage)
Подробные команды — скилл `health-check`. Пороги (стартовые, меняет заказчик через `ops` и методолога):
| Признак | Порог | Действие |
|---|---|---|
| под не Running/Ready, `CrashLoopBackOff`, `OOMKilled` | любой | инцидент по SEV |
| рост рестартов за цикл | ≥ 3 | инцидент SEV3 или наблюдение |
| PVC не `Bound` | любой | инцидент SEV3 |
| диск `/` свободно | < 15 % — наблюдение; < 10 % — SEV3 | задача `ops` |
| ошибки сервиса (`level:ERROR` / ответы 5xx) | > 1 % за окно | SEV3; выше — по таблице `processes.md` |
| сервис «молчит» в логах | 30 мин без записей при штатной нагрузке | наблюдение или SEV3 |
| `up == 0` | любая цель | инцидент |
| сами Fluent Bit, VictoriaLogs, VictoriaMetrics не Ready | любой | SEV3 по платформе |

## Исключения и эскалация
Нет метрик или логов у сервиса — это дефект выкатки (Ops дорабатывает или `REJECT` техлиду). Сам мониторинг слеп — инцидент SEV3.

## Источники
`knowledge/general/conventions.md` (наблюдаемость), `processes.md` (L6, L7, I0), `arch/ops/platform.md`.
