# Структура spec и авторы

```
spec/
  _templates/                              шаблоны (меняет методолог)
  <продукт>/
    product.md                             карточка продукта        business-analyst
    <ГГГГ-ММ-ДД>-<фича>/
      intent.md                            заказ                    pm              D0
      product.md                           карточка фичи            business-analyst (+ «Данные»: data-analyst)   D1
      adr.md                               ADR                      architect       D2 (если меняются сервисы или связи)
      spec.md                              спецификация             system-analyst  D3
      contracts/openapi.yaml, asyncapi.yaml                         system-analyst  D3 (если меняются API или события)
      tasks.md                             бэклог                   pm              D4
      report.md                            приёмка и отчёт          pm              L5, O2–O4
    incidents/<ГГГГ-ММ-ДД>-<slug>.md       postmortem               monitoring, ops
```

## Статусы
| Артефакт | Статусы | Меняет |
|---|---|---|
| `intent.md` | ЧЕРНОВИК → ПОДТВЕРЖДЁН (D0) | `pm` |
| `product.md` фичи | ЧЕРНОВИК → ГОТОВ (D1) | `business-analyst` |
| `adr.md` | ЧЕРНОВИК → НА РАССМОТРЕНИИ → ПРИНЯТО / НЕ ПРИНЯТО / УСТАРЕЛО / ЗАМЕНЕНО | `architect` |
| `spec.md` | ЧЕРНОВИК → ГОТОВ (D3) | `system-analyst` |
| `tasks.md` | ЧЕРНОВИК → ПРИНЯТ ТЕХЛИДОМ (L0) | `pm` (по подписи техлида) |
| `report.md` | В РАБОТЕ → ПРИНЯТО / ОТКАЗ (O3) → ПОДТВЕРЖДЕНО ЗАКАЗЧИКОМ (O4) | `pm` |

## Шаблоны
`spec/_templates/product.md`, `spec/_templates/feature/{intent,product,adr,spec,tasks,report}.md`.

## Связь с Taskwarrior
- project задач: `<продукт>.<фича>` (фича без даты); поле `feature:` — путь папки фичи.
- В файлах статус задач не дублируется: `task project:<продукт>.<фича> export`.

## Реестр ADR
Это сами файлы `adr.md` в папках фич; отдельного индекса нет. Найти все: `ls spec/*/*/adr.md`.
