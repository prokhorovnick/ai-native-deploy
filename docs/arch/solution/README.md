# Solution-архитектура: как архитектор ведёт C1–C3 в dg

Для `architect`. Принципы — `knowledge/architecture/principles.md`; процесс — `knowledge/general/processes.md` (гейты D2, O1);
шаблон ADR — `spec/_templates/feature/adr.md`; общие правила репозитория — `arch/README.md`. Здесь — **что и как** лежит в
`arch/solution/<продукт>/` и как переносить принятое из `adr.md`.

Справочник dg: `dg vocabulary -C arch` (виды, связи, теги, виды-картинки проекта), навык dg
(<https://raw.githubusercontent.com/nvcnvn/dg/main/skills/dg/SKILL.md>), документация <https://nvcnvn.github.io/dg/docs/>.

## Состав по продукту

| Файл | Что |
|---|---|
| `model.hcl` | модель продукта: система (`system`), сервисы (`app`), компоненты (`component`), хранилища (`database`), топики Kafka (`topic`), связи; внешние системы (`external`), люди (`person`) |
| `domain.md` | bounded context, агрегаты, сущности, границы, язык |
| `events.md` | реестр доменных событий продукта |

Виды продукта — в общем `arch/views.hcl`:

| Вид | Что показывает | Как задан |
|---|---|---|
| `<продукт>-c1` | C1: система, пользователи, внешние системы, соседние продукты | `collapse` всех систем |
| `<продукт>-c2` | C2: сервисы, хранилища, топики, интерфейсы | `collapse` сервисов (`app`) и соседних систем |
| `<продукт>-c3-<сервис>` | C3: компоненты внутри одного сервиса; только для сложных сервисов | `of = node.<продукт>-<сервис>` |

Продукт = один bounded context. Фича на несколько продуктов отражается в каждом затронутом продукте своими узлами; связи
между продуктами — обычные рёбра (чаще всего `kafka` от топика к потребителю).

## Когда и как обновлять

1. **До ADR:** посмотри текущее состояние: `dg export -C arch --view <продукт>-c2 --format png --out /tmp/c2.png` (если есть
   Chrome) и чтение `model.hcl`. В `adr.md` изменение показывай Mermaid-иллюстрацией (`C4Context`, `C4Container`); новые элементы
   — пометка `(в разработке)`, удаляемые — `(выводится)`, связи — «новая» и «удаляется». В `arch` планы не попадают.
2. **После выкатки (O1):** `pm` ставит задачу `gate:O1`. Условие: L6 и L7 пройдены, ADR — ПРИНЯТО.
   1. Открой `adr.md` §5 и `report.md` §2 (что выкачено и в какой версии).
   2. Внеси изменения в `model.hcl`: новые узлы и связи, снятые (выведенные) — удали; метку `(в разработке)` из ADR в модель
      не переносишь. Для правок существующего используй `dg op` (см. ниже).
   3. Добавь или обнови виды в `arch/views.hcl` (`<продукт>-c1`, `-c2`, `-c3-<сервис>`).
   4. Обнови `domain.md` и `events.md`, если менялись агрегаты и события.
   5. `dg fmt -C arch` → `dg check -C arch` (ошибок нет). Если есть Chrome — экспорт видов в `/tmp` и проверка глазами:
      нет ли налезающих подписей и крючков у стрелок. Картинки не коммитим.
   6. Запиши строки в `arch/root.md`.
   7. Коммит: `as-role architect git commit -m "docs(arch): <продукт> C2 по ADR <фича>" -m "Task: <uuid8>"`, push в `main`.
   8. В `adr.md` добавь датированный блок «Обновление: внедрено ГГГГ-ММ-ДД, arch@<sha8>».
   9. Расхождения реальности с ADR — задача техдолга: `task add … +delivery role:techlead gate:L0 "Техдолг: <что>"`
      (приоритет решает PM). Подпись: `SIGN architect arch-updated arch@<sha8>`.
3. Без ADR правятся только опечатки, подписи и раскладка. Новый сервис, связь, топик, смена sync/async — только через ADR.
4. Вывод из эксплуатации — отдельный ADR; после выкатки снимаешь узлы из `model.hcl`, виды из `views.hcl`, строки из `events.md`
   и `root.md` (`dg op delete_node --id <узел>` удаляет и связи).

## Правила модели

- В модели — только вид узла (`kind`), подпись, вложенность (`parent`), теги, связи. Цвета, формы, координаты, пути — нет.
- Вложенность: `system` → `app` → `component`. Хранилище и топик — дети системы. Кросс-продуктовые связи: `from` и `to` —
  узлы разных систем.
- Связи рисуй между самыми детальными элементами (компонент → компонент, компонент → хранилище); на C2 и C1 dg поднимет их сам
  и склеит одинаковые.
- Идентификаторы — по `arch/README.md` (правило 4). Подпись узла: имя и технология через `\n`, например `"search-api\nPython, HTTP API"`.
- Подпись связи — глагол и протокол: `"ищет, HTTPS"`, `"SQL"`, `"SearchQueried"`; Kafka — `kind = "kafka"`.
- Внешняя система — `external`, в подписи `(внешняя)`; решено вывести — тег `deprecated`.
- Один вид — не больше 15–20 элементов.

## Шаблон: `solution/<продукт>/model.hcl`

Проверено `dg check` (dg v0.1.3). Подставь продукт; пример — продукт `search` и его сосед `recommendations`.

```hcl
node "listener" {
  kind  = "person"
  label = "Слушатель"
}

node "search" {
  kind  = "system"
  label = "Поиск"
}

node "search-api" {
  kind   = "app"
  parent = node.search
  label  = "search-api\nPython, HTTP API"
}

node "search-api-controller" {
  kind   = "component"
  parent = node.search-api
  label  = "Controller\nFastAPI"
}

node "search-api-service" {
  kind   = "component"
  parent = node.search-api
  label  = "SearchService\nлогика поиска"
}

node "search-api-outbox" {
  kind   = "component"
  parent = node.search-api
  label  = "Outbox relay\nпубликует события"
}

node "search-db" {
  kind   = "database"
  parent = node.search
  label  = "search-db\nPostgreSQL"
}

node "search-events" {
  kind   = "topic"
  parent = node.search
  label  = "search.events\nSearchQueried"
}

node "search-ext-catalog" {
  kind  = "external"
  label = "Каталог\n(внешняя)"
}

node "recommendations" {
  kind  = "system"
  label = "Рекомендации"
}

node "recommendations-consumer" {
  kind   = "app"
  parent = node.recommendations
  label  = "recommendations-consumer\nPython"
}

edge "listener-search-api" {
  from  = node.listener
  to    = node.search-api-controller
  label = "ищет, HTTPS"
}

edge "controller-service" {
  from = node.search-api-controller
  to   = node.search-api-service
}

edge "service-db" {
  from  = node.search-api-service
  to    = node.search-db
  label = "SQL"
}

edge "service-outbox" {
  from  = node.search-api-service
  to    = node.search-api-outbox
  label = "в одной транзакции"
}

edge "outbox-topic" {
  from  = node.search-api-outbox
  to    = node.search-events
  kind  = "kafka"
  label = "SearchQueried"
}

edge "service-catalog" {
  from  = node.search-api-service
  to    = node.search-ext-catalog
  label = "HTTP"
}

edge "topic-consumer" {
  from  = node.search-events
  to    = node.recommendations-consumer
  kind  = "kafka"
  label = "SearchQueried"
}
```

(В реальной модели имена рёбер тоже получают префикс продукта: `search-listener-api`, `search-service-db` — идентификаторы общие на
весь проект.)

## Шаблон: виды в `arch/views.hcl`

```hcl
view "search-c1" {
  title    = "C1: Поиск — контекст"
  include  = [node.search, descendants.search, node.listener, node.search-ext-catalog, node.recommendations, descendants.recommendations]
  collapse = [node.search, node.recommendations]
}

view "search-c2" {
  title    = "C2: Поиск — контейнеры"
  include  = [node.search, descendants.search, node.listener, node.search-ext-catalog, node.recommendations, descendants.recommendations]
  collapse = [node.search-api, node.recommendations]
}

view "search-c3-api" {
  title = "C3: search-api — компоненты"
  of    = node.search-api
}
```

`dg op` без правки файлов руками:

```
dg op create_node -C arch -kind app -id search-indexer -parent search -label $'search-indexer\nPython, ETL'
dg op connect -C arch -from search-indexer -to search-db -label SQL -id search-indexer-db
dg op rename_id -C arch -old search-ext-catalog -new search-ext-music-catalog -type node
dg op delete_node -C arch -id search-indexer
dg op create_view -C arch -id search-c2 -include node.search -include descendants.search -collapse node.search-api
```
Точные флаги — `dg op <операция> --help`. Перед крупной правкой — коммит (у `dg op` нет отмены).

## `domain.md`

Продуктовый домен в терминах DDD, текстом (dg рисует структуру систем, а не семантику агрегатов).

```markdown
# Домен: <продукт>

Обновлено: ГГГГ-ММ-ДД · Основание: `adr.md` фичи · Модель: `model.hcl`

- **Контекст (bounded context):** …
- **Язык:** термины и их значения (единый язык контекста).
- **Вне границы:** …

## Агрегаты
| Агрегат | Корень | Сущности и объекты значений | Инварианты | События |
|---|---|---|---|---|

## Жизненный цикл агрегата
| Состояние | Переход (команда) | Следующее состояние |
|---|---|---|

## Связи с другими контекстами
| Контекст | Тип связи (события / API) | Что получаем и отдаём |
|---|---|---|
```

Сущностей не больше 15–20; отношения — глаголами; на чужие агрегаты ссылаться только через корень.

## `events.md`

```markdown
# Реестр доменных событий: <продукт>

| Агрегат | Топик | Источник (сервис) | Тип события | Версия | Потребители | Контракт | Статус |
|---|---|---|---|---|---|---|---|
| Search | `search.events` | search-api | `SearchQueried` | 1.0 | recommendations | `spec/<продукт>/<ГГГГ-ММ-ДД>-<фича>/contracts/asyncapi.yaml` | выкачено |
```

Правила: конверт `id`, `source`, `type` (причастие прошедшего времени), `version` (MAJOR.MINOR), `created_at`, `data`; топик
`<агрегат>.events` в snake_case, один на агрегат, ключ — id агрегата; расширение полей — минор, ломающее — мажор с параллельной
публикацией двух мажоров. Новый топик или потребитель — только через ADR. Топик в модели — узел `topic`, потребитель — ребро
`kafka`.

## Проверь перед коммитом

- [ ] изменение вытекает из принятого ADR и выкаченной версии (или это опечатка, помечено в коммите);
- [ ] в модели нет выдуманных элементов и меток `(в разработке)`; выведенное снято;
- [ ] `dg fmt -C arch` выполнен, `dg check -C arch` без ошибок;
- [ ] у каждого вида `title`; видов ≤ 20 элементов; C1, C2 (и C3, если сервис сложный) есть;
- [ ] `events.md` и `domain.md` согласованы с моделью (топики, потребители, агрегаты);
- [ ] `root.md` обновлён; в `adr.md` отметка «внедрено»;
- [ ] нет секретов, адресов людей, паролей, картинок экспорта;
- [ ] отклонения от ADR заведены задачами.
