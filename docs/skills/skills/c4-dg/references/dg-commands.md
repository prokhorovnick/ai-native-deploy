# Команды dg (из корня рабочего места office)

Каждая команда принимает `-C arch`. Версия dg закреплена в `platform/versions.env`.

```
dg vocabulary -C arch                       # виды узлов, связей, теги, виды-картинки (JSON)
dg fmt -C arch                              # форматирование HCL
dg check -C arch                            # проверка; «No matching files» для пустого проекта — нормально
dg export -C arch --view search-c2 --format png --scale 2 --out /tmp/search-c2.png   # нужен Chrome; картинку не коммитить
dg export -C arch --view search-c2 --format json                                       # frame и rel узлов
```

## Правки без ручной работы с файлами (`dg op --help`)
```
dg op create_node -C arch -kind app -id search-indexer -parent search -label $'search-indexer\nPython, ETL'
dg op connect -C arch -from search-indexer -to search-db -label SQL -id search-indexer-db
dg op rename_id -C arch -old search-ext-catalog -new search-ext-music-catalog -type node
dg op delete_node -C arch -id search-indexer
dg op create_view -C arch -id search-c2 -include node.search -include descendants.search -collapse node.search-api
dg op update_view -C arch -id search-c2 -direction right
dg op batch -C arch --file /tmp/ops.json    # список операций целиком или ничего
```
Точные флаги — `dg op <операция> --help`. Отмены нет: коммит перед крупной правкой.

## Именование
| Что | Идентификатор | Пример подписи |
|---|---|---|
| система | `<продукт>` | «Поиск» |
| сервис | `<продукт>-<сервис>` | `search-api\nPython, HTTP API` |
| компонент | `<продукт>-<сервис>-<компонент>` | `Controller\nFastAPI` |
| хранилище | `<продукт>-db` | `search-db\nPostgreSQL` |
| топик | `<продукт>-events` (несколько агрегатов — `<продукт>-<агрегат>-events`) | `search_query.events\nSearchQueried` |
| внешняя система | `<продукт>-ext-<имя>` | «Каталог\n(внешняя)» |
| рёбра | с префиксом продукта: `search-service-db` | «SQL», «ищет, HTTPS», `kind = "kafka"` — «SearchQueried» |

## Виды продукта
`<продукт>-c1` — collapse всех систем; `<продукт>-c2` — collapse сервисов и соседних систем; `<продукт>-c3-<сервис>` — `of = node.<сервис>`.
Правило размера: ≤ 15–20 элементов; больше — `include`, `exclude`, `collapse`.

## Порядок проверки перед коммитом
`git -C arch status` → `dg fmt -C arch` → `dg check -C arch` → (по возможности) экспорт видов в `/tmp` → коммит. Картинки удалить из `/tmp`
по завершении.
