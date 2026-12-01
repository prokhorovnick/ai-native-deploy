# Метрики фичи для report.md §6

Источник — Taskwarrior и git. Проект: `P=<продукт>.<фича>`.

```
# все задачи фичи
task project:$P export > /tmp/p.json

# First Pass Yield: доля задач без доработки
jq '. as $all | [.[]|select((.rework // 0|tonumber)==0)] | (length / ($all|length) * 100 | floor)' /tmp/p.json

# число доработок и задачи с rework > 2
jq '[.[]|(.rework // 0|tonumber)]|add' /tmp/p.json
jq -r '.[]|select((.rework // 0|tonumber)>2)|[.uuid[0:8],.rework,.role,.description]|@tsv' /tmp/p.json

# время жизни закрытых задач (часы) для Cycle Time
jq -r '.[]|select(.end)|[.uuid[0:8],.gate,(((.end|strptime("%Y%m%dT%H%M%SZ")|mktime)-(.entry|strptime("%Y%m%dT%H%M%SZ")|mktime))/3600|floor)]|@tsv' /tmp/p.json
```
Cycle Time этапа — медиана и P85 часов по группам `gate` (D, L, O); сквозной — от `entry` D0 до `end` O3. Считай по закрытым задачам.
Ресурсы (план/факт) и токены — из аннотаций `finance` и `ops` (`finance` даёт AI Cost per Accepted Result); нет данных — «нет данных».
Результат — таблица §6 `report.md`; `rm -f /tmp/p.json`.
