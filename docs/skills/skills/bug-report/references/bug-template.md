# Баг-репорт: задача и аннотации

Название — «Что? Где? При каких обстоятельствах?», одна строка до 80 знаков, глагол или состояние в начале.

```
U=$(task rc.verbose=new-uuid add project:search.filters +bug +delivery +normal role:techlead gate:B1 \
      feature:spec/search/2026-01-02-filters "GET /api/v1/search падает 500 при пустом жанре" \
    | grep -oE '[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}' | head -1)
U8=${U:0:8}
task $U8 annotate "Environment: stage search-stage, образ <sha8>, версия prod v1.3.2 (stage = prod)"
task $U8 annotate "Preconditions: в каталоге есть хотя бы один трек; пользователь e2e-user"
task $U8 annotate "Steps: 1. GET /api/v1/search?genre= (пустой параметр); 2. посмотреть код ответа"
task $U8 annotate "Actual: 500, тело {\"detail\":\"Internal Server Error\"}; лог VictoriaLogs: _time:10m namespace:\"search-stage\" level:ERROR — шаблон «genre filter failed»"
task $U8 annotate "Expected: 200 и полный список (spec.md §3.1: пустой жанр не фильтрует)"
task $U8 annotate "Attachments: запрос curl и ответ выше; окно логов 14:05–14:07 UTC; отчёт products/search/tests/e2e/reports/2026-01-05-1a2b3c4d.md"
task $U8 annotate "Frequency: Always (3 из 3)"
task $U8 annotate "Found: regress"
task $U8 annotate "Repro on stage: да"
task $U8 annotate "discovered while testing 1a2b3c4d"
```

| Поле | Значения |
|---|---|
| severity (тег) | `+blocker` `+critical` `+normal` `+minor` (таблица в `testing.md`) |
| `Found` | `feature` (при проверке задачи) · `regress` · `prod` · `dev` · `customer` (сообщил заказчик) |
| `Frequency` | `Always` (3 из 3) · `Sometimes n/3` · `Once` |
| связь | `discovered while testing <uuid8>` или `known bug <uuid8>` |
| `project` | проект фичи, к которой относится; иначе `<продукт>.bugs` |

В аннотациях — только факты и пути; значения секретов и ПДн не пишем. Логи — выжимка (числа, шаблон ошибки), не выгрузка.

## Закрытие кодом
```
task <uuid8> annotate "CLOSE duplicate: см. <uuid8 основной задачи>"          # дубль
task <uuid8> annotate "CLOSE not-a-bug: поведение соответствует spec.md §3.2 «<цитата>»"
task <uuid8> annotate "CLOSE spec-gap: spec.md не описывает <что>; задача system-analyst <uuid8>"
task <uuid8> annotate "CLOSE not-reproduced: 3 попытки по шагам клиента, версии <…>, данные запрошены у PM дважды"
task <uuid8> done
```
