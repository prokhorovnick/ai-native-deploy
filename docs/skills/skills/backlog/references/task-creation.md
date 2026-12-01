# Создание задач бэклога

```
F=spec/search/2026-01-02-genre-filter; P=search.genre-filter
new() { task rc.verbose=new-uuid add "$@" | grep -oE '[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}' | head -1; }
D0=$(task project:$P gate:D0 export | jq -r '.[0].uuid')

T1=$(new project:$P +feature +delivery role:techlead gate:L0 feature:$F depends:$D0 priority:M "Добавить колонку genre в search-db (миграция)")
T2=$(new project:$P +feature +delivery role:techlead gate:L0 feature:$F depends:$T1 priority:M "Добавить параметр genre в GET /search")
T3=$(new project:$P +feature +delivery role:techlead gate:L0 feature:$F depends:$T2 priority:M "Добавить жанр в событие SearchQueried")
REL=$(new project:$P +feature +delivery role:techlead gate:L4 feature:$F depends:$T1,$T2,$T3 "Выпустить фичу на stage и передать PM")
# новый продукт:
OPS=$(new project:$P +ops role:ops gate:L0 feature:$F "product-create <продукт>")
for t in $T1 $T2 $T3 $REL; do echo "${t:0:8}"; done
```
Заметки:
- В описании задачи — результат и раздел: «… (spec.md §4.2)». Критерий приёмки — в `tasks.md`; в задаче `task <uuid8> annotate "Критерий: …"`.
- Одна задача — одна зона; разработчика назначает `techlead` (L0, `modify role:backend gate:L1`).
- Задачи `depends:$D0` не READY, пока D0 не закрыт подтверждением заказчика — Деливери стартует только после D0.
- Параллельные задачи: общий `depends:` только от общего предшественника.
- Приоритет `priority:H|M|L` — по ценности и риску; блокирующим — `H`.
- Проверка: `task project:$P +delivery export | jq -r '.[]|[.uuid[0:8],.role,.gate,(.depends // [] | tostring)]|@tsv'`.
