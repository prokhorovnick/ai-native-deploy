# Сообщения коммитов и карточка ревью

## Коммит

```
<type>(<scope>): <описание по-русски, повелительное или существительное, до 72 знаков>

<необязательное тело: что и почему, без пересказа diff>

Task: <uuid8>
```

| Тип | Когда | Версия релиза |
|---|---|---|
| `feat` | новая возможность | MINOR |
| `fix` | исправление дефекта | PATCH |
| `refactor`, `perf` | без смены поведения / ускорение | — |
| `test` | только тесты | — |
| `docs` | README, комментарии | — |
| `build`, `ci`, `chore` | сборка, Dockerfile, зависимости, служебное | — |
| `feat!` / `BREAKING CHANGE:` | ломающее; только если есть в принятом `adr.md` | MAJOR |

`scope` — компонент: `search-api`, `web`, `client-cli`, `etl-events`, `ml-ranker`, `e2e`, `deploy`.

Хорошо: `feat(search-api): фильтр по жанру в GET /api/v1/search`; `fix(web): пустой жанр не ломает форму поиска`.
Плохо: `правки`, `wip`, `fix`, `small fixes`, сообщение без `Task:`.

Команда: `as-role <роль> git -C $WT commit -m "feat(search-api): фильтр по жанру" -m "Task: 1a2b3c4d"`.

## Карточка ревью (аннотация при передаче на L2, одна строка)

```
task 1a2b3c4d annotate "Review: Задача 1a2b3c4d «Фильтр по жанру в API»; Описание: добавлен параметр genre в GET /api/v1/search, пустое значение игнорируется; QA Notes: GET /api/v1/search?genre=rock — было: параметр игнорировался, стало: фильтрует; DB Notes: миграция 0007 добавляет индекс ix_track_genre (COMMENT есть), обратима; Тесты: tests/unit/test_search_genre.py, make test зелёный"
```

Разделы: `Задача`, `Описание` (2–3 предложения), `QA Notes` (ручки или экраны «было → стало»), `DB Notes` («нет» — словом), `Тесты`.
Для web: ещё строка «нет /metrics (статика)». Для ETL: DB Notes — приёмник, DDL, объём. Для ML: QA Notes — метрика «было → стало».

## Передача на проверку

```
task 1a2b3c4d modify role:tester gate:L2
task 1a2b3c4d annotate "HANDOFF backend -> tester: ветка feature/filters-1a2b3c4d, sha 9f8e7d6c, карточка Review выше"
```
