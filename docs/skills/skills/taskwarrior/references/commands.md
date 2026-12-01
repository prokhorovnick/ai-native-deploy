# Команды Taskwarrior

## Поля
| Поле | Значения |
|---|---|
| `project` | `<продукт>.<фича>`, `<продукт>.incident`, `<продукт>.bugs` |
| теги | `+feature +bug +incident +discovery +delivery +ops +approval +regulation` |
| `role:` | ID роли исполнителя |
| `feature:` | путь папки фичи, например `spec/search/2026-01-02-filters` |
| `gate:` | `D0`–`D4`, `L0`–`L7`, `O1`–`O4`, `B0`–`B1`, `I0`–`I5`, `M0`–`M3` |
| `rework:` | число возвратов; > 2 → методологу |
| `sev:` | `SEV1`–`SEV4` (инциденты) |
| `priority:` | `H`, `M`, `L` (назначает PM) |
| `depends:` | полный UUID предыдущей задачи |

## Завести и получить uuid8
```
U=$(task rc.verbose=new-uuid add project:search.filters +feature +discovery role:business-analyst gate:D1 \
      feature:spec/search/2026-01-02-filters "Составить карточку фичи" \
    | grep -oE '[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}' | head -1)
U8=${U:0:8}; echo $U8
```
Полный UUID задачи для `depends:`: `task <uuid8> export | jq -r '.[0].uuid'`.
Порядок: `task add … depends:<полный UUID предыдущей>`.

## Поиск
```
task role:<роль> +READY export | jq -r '.[]|[.uuid[0:8],.gate,.project,.description]|@tsv'   # мои
task <uuid8> info                                    # поля и вся история
task project:search.filters export                   # состояние фичи
task +incident status:pending export                 # открытые инциденты
task +approval role:security +READY export           # запросы на согласование
task rework.above:2 status:pending export            # доработки > 2
```

## Жизненный цикл
```
task <uuid8> start
task <uuid8> modify role:tester gate:L2
task <uuid8> annotate "HANDOFF backend -> tester: ветка …, sha …"
task <uuid8> done
task <uuid8> modify status:pending role:backend gate:L1 rework:2     # вернуть закрытую задачу (rework = было + 1)
```
Задачи не удаляются; ошибочный дубль: `annotate "дубль <uuid8>"`, затем `task <uuid8> delete`.

## Заготовки по процессам (кто заводит и с чем)
| Задача | Теги | Заводит | `role:` / `gate:` |
|---|---|---|---|
| Подтверждение intent | `+feature +discovery` | `pm` | `pm` / D0 |
| Карточка фичи; раздел «Данные» | `+feature +discovery` | `pm` | `business-analyst` / D1; `data-analyst` / D1 |
| ADR | `+feature +discovery` | `pm` | `architect` / D2 |
| Согласование ADR ×4 | `+discovery +approval` | `architect` | `techlead`, `ops`, `security`, `finance` / D2 |
| Спецификация | `+feature +discovery` | `pm` | `system-analyst` / D3 |
| Проверка спецификации ×2 | `+discovery +approval` | `system-analyst` | `tester`, `architect` / D3 |
| Бэклог | `+feature +discovery` | `pm` | `pm` / D4 |
| Разработка | `+feature +delivery` | `pm` | `techlead` / L0 |
| Релиз фичи | `+feature +delivery` | `pm` | `techlead` / L4 → `pm` / L5 |
| Выкатка; пост-деплой; перенос в arch | `+feature +ops` | `pm` | `ops` / L6; `monitoring` / L7; `architect`, `ops` / O1 |
| Согласование ×5 | `+feature +ops +approval` | `pm` | `architect`, `security`, `ops`, `monitoring`, `finance` / O2 |
| Итог | `+feature +ops` | `pm` | `pm` / O3 → O4 |
| Техдолг | `+delivery` | `architect` | `techlead` / L0 |
| Регламент | `+regulation` | вернувший, `pm`, любая роль | `methodologist` / M0 |
