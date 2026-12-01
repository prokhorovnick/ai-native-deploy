---
name: health-check
description: "Используй, когда нужно сделать обход мониторинга — по расписанию раз в 3 часа, после выкатки в prod (gate L7) или по сигналу «проверь состояние»: узел, поды, рестарты, PVC и диск, ошибки в VictoriaLogs за 3 часа, метрики VictoriaMetrics. Даёт отчёт и решение, заводить ли инцидент. Роль monitoring, только чтение."
---

# Обход мониторинга (health-check)

Роль `monitoring`. Результат — краткий отчёт обхода и решение: чисто / наблюдение / инцидент. Только чтение: ничего не чини.
Пороги — `knowledge/operations/observability.md` (стартовые). Расписание — `0 */3 * * *`; проверяются prod и stage.

## Использовать для
- Плановый обход (расписание), пост-деплой (L7) сразу после `DEPLOYED` и в первом плановом обходе.
- Проверка по сигналу PM, `ops`, заказчика: «что с сервисом X».

## Никогда не использовать для
- Регистрации инцидента, уровня SEV и postmortem — скилл по инцидентам (вызывай его, когда порог превышен).
- Починки, отката, рестарта (зона `ops`).

## Порядок действий
Адреса: `VL=http://victoria-logs.observability.svc.cluster.local:9428`, `VM=http://victoria-metrics.observability.svc.cluster.local:8428`
(в командах пиши адреса целиком). Запомни время начала обхода (UTC) — оно идёт в отчёт.

1. **Узел и поды.**
   `as-role monitoring kubectl get nodes`;
   `as-role monitoring kubectl get pods -A --field-selector=status.phase!=Running,status.phase!=Succeeded`;
   `as-role monitoring kubectl get events -A --field-selector type=Warning --sort-by=.lastTimestamp | tail -30`;
   `as-role monitoring kubectl get pvc -A | grep -v Bound`.
   Готово: нет не-Ready узлов, `CrashLoopBackOff`, `OOMKilled`, `Pending`, PVC не `Bound`; Warning-события объяснены.
2. **Рестарты и задания.**
   `as-role monitoring kubectl get pods -A -o json | jq -r '.items[]|select(any(.status.containerStatuses[]?;.restartCount>0))|[.metadata.namespace,.metadata.name,(.status.containerStatuses|map(.restartCount)|add)]|@tsv'`
   — сравни с прошлым обходом (держи в сессии); рост ≥ 3 — признак. `as-role monitoring kubectl get jobs,cronjobs -A` — упавшие и не запускавшиеся.
3. **Ресурсы и диск.** `as-role monitoring kubectl top nodes`; `as-role monitoring kubectl top pods -A --sort-by=memory | head`;
   диск узла — VictoriaMetrics (node-exporter в платформе нет): `curl -s http://victoria-metrics.observability.svc.cluster.local:8428/api/v1/query --data-urlencode 'query=max by (node) (((1 - container_fs_usage_bytes{id="/"} / container_fs_limit_bytes{id="/"}) * 100) and on (node, device) topk by (node) (1, container_fs_limit_bytes{id="/"}))'` — свободно, %. `topk` берёт файловую систему наибольшей ёмкости (корневой диск), поэтому имя устройства (`vda`, `sda`, `nvme0n1p1`) не важно; на узле с несколькими дисками сверь `device` в ответе. Ёмкость — `topk by (node) (1, container_fs_limit_bytes{id="/"})`, занято — `container_fs_usage_bytes{id="/"} and on (node, device) topk by (node) (1, container_fs_limit_bytes{id="/"})`;
   тома: `as-role monitoring kubectl get pvc -A | grep -v Bound`. Все тома `local-path` — каталоги на диске узла, поэтому `kubelet_volume_stats_*` у всех PVC показывает диск узла, а не размер тома; свой размер данных отдают только VictoriaMetrics (`sum by (pod) (vm_data_size_bytes)`) и VictoriaLogs (`sum by (pod) (vl_data_size_bytes)`). Свободно < 15 % — наблюдение, < 10 % — SEV3.
4. **Метрики.** `curl -s http://victoria-metrics.observability.svc.cluster.local:8428/health`;
   `curl -s http://victoria-metrics.observability.svc.cluster.local:8428/api/v1/query --data-urlencode 'query=up == 0'` — мёртвые цели;
   ошибки: `--data-urlencode 'query=sum by (namespace, container) (rate(http_requests_total{status=~"5.."}[5m])) / sum by (namespace, container) (rate(http_requests_total[5m]))'`.
   Метрики идут только от подов с аннотацией `prometheus.io/scrape`; метки — `namespace`, `pod`, `container`. Имя `http_requests_total` — договорённость для сервисов:
   нет такой метрики — посмотри, что отдают (`curl … /api/v1/label/__name__/values`), и запиши в отчёт. kube-state-metrics нет: состояние подов — из `kubectl`.
5. **Логи за 3 часа.**
   В потоке есть `namespace`, `pod`, `container`; JSON сервиса лежит в `_msg`, поэтому поля достаём `| unpack_json`.
   доля ошибок: `curl -s http://victoria-logs.observability.svc.cluster.local:9428/select/logsql/query -d 'query=_time:3h | unpack_json | stats by (namespace, container) count() logs, count() if (level:i(error)) errors | math errors / logs as error_rate | filter error_rate:>0.01'`;
   топ ошибок: `… -d 'query=_time:3h | unpack_json | filter level:i(error) | collapse_nums | top 10 by (message)'` (нет поля `message` — `_msg`);
   динамика: `curl -s http://victoria-logs.observability.svc.cluster.local:9428/select/logsql/hits -d 'query=_time:3h | unpack_json | filter level:i(error)' -d 'start=3h' -d 'end=now' -d 'step=15m'`;
   молчащие: `… -d 'query=_time:30m | stats by (namespace, container) count() logs'` — сверь со списком сервисов в `arch/ops/<продукт>.md` и `arch/ops/platform.md` §3.
   Запросы не проверены на стенде: ошибка синтаксиса LogsQL — упрости (`_time:3h ERROR | stats by (namespace, container) count()`) и запиши ограничение.
   Новый шаблон `level:ERROR` относительно прошлого обхода — признак. Готово: ошибки по сервисам < 1 %, ни один сервис не молчит.
6. **Сами агенты наблюдения.** Поды `fluent-bit`, `victoria-logs`, `victoria-metrics` в `observability` Ready (`as-role monitoring kubectl -n observability get pods`),
   `stats` логов свежий. Иначе обход слеп — это SEV3 по платформе.
7. **Решение.**
   - Всё в норме → отчёт-строка (ниже), задач и файлов нет.
   - Порог превышен, влияние есть → вызови скилл по инцидентам (уровень SEV, задача).
   - Риск без влияния (диск 10–15 %, рост рестартов 1–2, один новый шаблон ошибки) → `task add project:platform.ops +ops role:pm "Наблюдение: <что>, <число>"` с аннотацией запроса.
   - Нет данных, чтобы проверить пункт — запиши «не проверено: <причина>», не «норма».
   Если после выкатки (L7): чисто → `task <uuid8> annotate "SIGN monitoring healthy <UTC>: <проверки>"`, `task <uuid8> done`; иначе инцидент.

## Формат отчёта
```
Обход <UTC>, окружения: prod, stage
Узел: <Ready, ЦП/ОЗУ/диск %>. Поды: <число, не Ready>. Рестарты: <рост>. PVC: <ок>.
Ошибки (3 ч): <сервисы выше 1 % или «нет»>. Молчащие: <нет>. Метрики: up==0 — <нет>.
Не проверено: <что и почему>.
Решение: чисто | наблюдение <uuid8> | инцидент <uuid8> SEV<N>
```

## Проверь
- [ ] Прошёл все 6 блоков; каждый вывод — с запросом и числом.
- [ ] Сравнил с прошлым обходом (рестарты, новые шаблоны ошибок).
- [ ] Перед заведением задачи проверил дубли (`task +incident status:pending export`).
- [ ] Чистый обход ничего не записал в репозитории; секретов в отчёте нет.

## Типичные ошибки
Считать «молчание» нормой, не сверив с таблицей сервисов; брать порог по одному запросу без подтверждения вторым; заводить
инцидент на единичный рестарт без роста; чинить самому; терять доказательства (логи живут 14 дней — копируй в postmortem).
