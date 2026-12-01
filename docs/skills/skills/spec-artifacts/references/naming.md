# Имена в spec

| Что | Правило | Хорошо | Плохо |
|---|---|---|---|
| Продукт | slug: `a-z0-9-`, существительное; существующие: `search`, `collection`, `recommendations`, `billing`, `platform` | `search` | `Поиск`, `search_v2` |
| Папка фичи | `<ГГГГ-ММ-ДД>-<фича>`, дата — день заказа (`date +%F`) | `2026-01-02-genre-filter` | `genre-filter`, `2026-1-2-фильтр` |
| Фича (slug) | 2–4 слова, результат, без номера версии | `genre-filter`, `razvertyvanie-sredy` | `feature1`, `new-search-big-refactoring` |
| Project в Taskwarrior | `<продукт>.<фича>` без даты | `search.genre-filter` | `search/2026-01-02-genre-filter` |
| `feature:` в Taskwarrior | путь папки | `spec/search/2026-01-02-genre-filter` | `genre-filter` |
| Контракты | `contracts/openapi.yaml`, `contracts/asyncapi.yaml` | | `api-v2-final.yaml` |
| Postmortem | `spec/<продукт>/incidents/<ГГГГ-ММ-ДД>-<slug>.md` | | |

Транслитерация: фича по-русски → слаг латиницей по смыслу (`фильтр по жанру` → `genre-filter`); не буквальный транслит, если
есть короткий английский термин; имя согласуй с заказчиком в `intent.md` (PM).

Коммит в `spec`: `docs(spec): <что сделано>` или `feat(spec): …`; последняя строка `Task: <uuid8>`. Автор подставляется `as-role`.
