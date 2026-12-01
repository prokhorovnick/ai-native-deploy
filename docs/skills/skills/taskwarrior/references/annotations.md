# Аннотации: словарь и образцы

Префикс — в верхнем регистре, машинно ищется: `task <uuid8> info | grep SIGN`. Формат не меняй.

| Префикс | Кто | Формат |
|---|---|---|
| `HANDOFF` | любой | `HANDOFF <от> -> <кому>: <что и где>` |
| `ASSUMPTION` | `pm`, исполнители | `ASSUMPTION: <допущение>` |
| `SIGN` | владелец гейта | `SIGN <роль> <что> <sha8>: <факт, путь отчёта>` |
| `APPROVE` | согласующий | `APPROVE <роль>: <что проверено, ссылка>` |
| `APPROVE-WITH-CONDITIONS` | согласующий | `APPROVE-WITH-CONDITIONS <роль>: <условия по пунктам>` |
| `REJECT` | вернувший | `REJECT <роль>: <1. пункт DoD или критерий; 2. доказательство; 3. что исправить>` |
| `ADR-NOT-NEEDED` | `architect` | `ADR-NOT-NEEDED: <причина>` |
| `NO-REPLY` | `pm` | `NO-REPLY <роль>` |
| `CLOSE` | `pm`, `tester` | `CLOSE <код>: <комментарий>` |

## Образцы
```
# подпись гейта (sha8 — коммит артефакта в main)
task a1b2c3d4 annotate "SIGN business-analyst product-card 9f8e7d6c: разделы шаблона заполнены, ТЭО показано finance"
# согласие
task a1b2c3d4 annotate "APPROVE security: чек-лист ADR 1–10 пройден, секреты — secret/products/search/stage/db"
# согласие с условиями
task a1b2c3d4 annotate "APPROVE-WITH-CONDITIONS finance: 1. requests ОЗУ ≤ 512 МБ; 2. retention топика 7 дней"
# мотивированный отказ: три части
task a1b2c3d4 annotate "REJECT pm: 1. D1: раздел «ТЭО» без варианта «не делать»; 2. product.md@9f8e7d6c, раздел «ТЭО»; 3. добавить вариант и риски, BA"
# допущение
task a1b2c3d4 annotate "ASSUMPTION: фича только для web-клиента; заказчик может поправить в intent.md"
# решение «ADR не нужен»
task a1b2c3d4 annotate "ADR-NOT-NEEDED: новый тип события подключённого агрегата search_query, контракт расширен минором"
```

## Передача (две команды)
```
task a1b2c3d4 modify role:system-analyst gate:D3
task a1b2c3d4 annotate "HANDOFF architect -> system-analyst: adr.md@9f8e7d6c принят, 4 вердикта в задачах …"
```
После передачи верни результат вызвавшему (PM или техлид); следующего будит он.

## Секреты
В аннотациях — только пути Vault и `uuid8`: `secret/products/search/stage/db`, не значения.
