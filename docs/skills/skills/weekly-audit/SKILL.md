---
name: weekly-audit
description: "Используй, когда наступило расписание финансиста (понедельник 03:00, «0 3 * * 1») или нужен внеплановый аудит расходов: ресурсы узла против requests подов, простаивающие ресурсы, расход токенов, рост за неделю; «проведи аудит», «сколько простаивает», «кто тратит впустую». Пишет отчёт в knowledge/finance/audits/ и ставит задачу PM. Роль finance, только чтение."
---

# Еженедельный аудит расходов

Роль `finance`. Результат — файл `knowledge/finance/audits/<ГГГГ-ММ-ДД>.md` (дата понедельника) и задача PM. Окно — 7 суток (метрики хранятся 14 дней).
Правила и пороги (стартовые) — `knowledge/finance/audit.md`, `budget-rules.md`. Аудит только читает: ресурсы не меняет.

## Использовать для
- Расписание `0 3 * * 1`; внеплановый аудит по просьбе PM или заказчика.
- Тревога по диску или ОЗУ узла — сокращённый аудит узла.

## Никогда не использовать для
- Согласования расширений и ADR — скилл по согласованию стоимости.
- Урезания ресурсов: сообщи PM, меняет `ops` после согласования.

## Порядок действий
Время записывай в UTC. Нет данных по пункту — «нет данных: <причина>», не оценивай.
1. **Подготовка.** `date -u`; последний аудит `ls knowledge/finance/audits | tail -1` — прочитай для сравнения. Готово: дата аудита и прошлый файл (или «первый аудит»).
2. **Узел.** `as-role finance kubectl describe node | sed -n '/Capacity/,/Events/p'` — ёмкость, allocatable, requests/limits суммой; `as-role finance kubectl top nodes`;
   диск: `curl -s http://victoria-metrics.observability.svc.cluster.local:8428/api/v1/query --data-urlencode 'query=max by (node) (((1 - container_fs_usage_bytes{id="/"} / container_fs_limit_bytes{id="/"}) * 100) and on (node, device) topk by (node) (1, container_fs_limit_bytes{id="/"}))'` — свободно, % по файловой системе наибольшей ёмкости (корневой диск; имя устройства не важно, на узле с несколькими дисками сверь `device`); ёмкость — `topk by (node) (1, container_fs_limit_bytes{id="/"})` (node-exporter в платформе нет, `node_filesystem_*` пусто);
   ОЗУ узла: ёмкость — `machine_memory_bytes` тем же запросом, факт — `kubectl top nodes`. Готово: ЦП, ОЗУ, диск — ёмкость, allocatable, requests, факт, %.
3. **Поды.** requests: `as-role finance kubectl get pods -A -o json | jq -r '.items[]|[.metadata.namespace,.metadata.name,([.spec.containers[].resources.requests.cpu // "0"]|join("+")),([.spec.containers[].resources.requests.memory // "0"]|join("+"))]|@tsv'`;
   факт сейчас: `as-role finance kubectl top pods -A --no-headers`; медиана и пик за 7 суток — PromQL по cAdvisor (скрейп есть), по контейнеру: ОЗУ `quantile_over_time(0.5, (max by (namespace,pod,container) (container_memory_working_set_bytes{container!=""}))[7d:5m])`, пик — `max_over_time(…)`;
   ЦП — то же с `rate(container_cpu_usage_seconds_total{container!=""}[5m])` (метрик нет — оставь срез `top` и пометь «только срез»). Серии не суммируй (`sum`): после рестарта старая и новая серии контейнера живут вместе несколько минут, и сумма удваивает пик; OOM: `as-role finance kubectl get pods -A -o json | jq -r '.items[]|select(any(.status.containerStatuses[]?;.lastState.terminated.reason=="OOMKilled"))|.metadata.name'`.
   Единицы: `m` — милли-ядра, `Mi`/`Gi` — мебибайты. Отклонения: факт < 30 % requests — кандидат на уменьшение; были OOM — requests не снижать, кандидат на рост. Готово: таблица подов-отклонений.
4. **Простой.** Поды без записей в логах: `curl -s http://victoria-logs.observability.svc.cluster.local:9428/select/logsql/query -d 'query=_time:7d | stats by (namespace, container) count() logs'` против `kubectl get pods -A`;
   тома: `as-role finance kubectl get pvc -A` — все тома `local-path` это каталоги на диске узла, `kubelet_volume_stats_*` у всех PVC показывает диск узла, а не размер тома: размер тома по нему не судить. Свой размер данных отдают только VictoriaMetrics (`sum by (pod) (vm_data_size_bytes)`) и VictoriaLogs (`sum by (pod) (vl_data_size_bytes)`); у registry и BuildKit своих метрик нет — «нет данных».
   namespaces продуктов без релизов: `git -C products/<продукт> tag --sort=-creatordate | head -1`. Готово: список «возможно простаивает» с основанием.
5. **Токены.** `llm-usage` — доля объёма подписки моделей (OpenCode Go) за окно 5 ч, неделю и месяц и время сброса; в деньги — по
   тарифу из `knowledge/finance/budget-rules.md` (нет тарифа — только проценты и пометка «тариф не подтверждён»). Разбивки по ролям, фичам
   и моделям у подписки нет — «нет данных». Прогноз: месячная доля к концу периода по темпу недели; выше 80 % — тревога PM. Готово: проценты с
   источником `llm-usage` и прогноз.
6. **Рост и прогноз.** Сравни с прошлым аудитом: изменение requests, диска, токенов; прогноз до предела — фактическая ёмкость узла: диск `topk by (node) (1, container_fs_limit_bytes{id="/"})`, ОЗУ `machine_memory_bytes`; токены — `llm-usage` (доля подписки, темп недели к концу месяца). Диск > 80 % или requests > 80 % allocatable — тревога. Готово: строка «рост за неделю» и прогноз.
7. **Отчёт** `knowledge/finance/audits/<ГГГГ-ММ-ДД>.md`, до одного экрана: (1) вывод 1–3 строки и что решить PM; (2) таблица узла; (3) таблица подов-отклонений (под · requests · факт медиана/пик · рекомендация); (4) простаивающее;
   (5) токены; (6) источники (запросы, команды) и ограничения. Пример заказчика: узел 4 ГБ при расходе 500 МБ — в вывод. Готово: у каждого числа источник.
8. **Передача.** `as-role finance git add knowledge/finance/audits && as-role finance git commit -m "docs(finance): аудит <дата>" -m "Task: <uuid8>"`, `as-role finance git push origin main` (перед этим `git pull --rebase`).
   `task add project:platform.audit +ops role:pm "Аудит расходов <дата>: <вывод>"`, аннотация со ссылкой на файл. Тревога (диск, OOM-риск) — `priority:H`. Расписанный запуск: ответ сессии — 2 строки.

## Проверь
- [ ] Узел, поды, простой, токены, рост — все пять блоков есть; нет данных — явная пометка.
- [ ] Каждое число с источником (запрос, команда); окно 7 суток указано.
- [ ] Не снижены requests по средней при наличии OOM.
- [ ] Файл закоммичен, задача PM заведена; ничего в кластере не менялось.

## Типичные ошибки
Рекомендация уменьшить по срезу `top` без пиков; «простаивает» по одному запросу; пропуск аудита из-за пустых метрик (нужна запись «нет данных» и задача `ops`); смешение единиц `m` и ядер;
оценка токенов без источника.
