# Репозиторий `spec`: заказы и карточки

Заказы заказчика и их карточки. Рабочее место — `spec/` (`/home/openchamber/workspaces/office/spec`). Источник правды о том,
**что и зачем** делаем. Источник правды о том, **кто и когда**, — Taskwarrior. Процессы — `knowledge/general/processes.md`.

## Структура

```
spec/
  README.md
  _templates/                          шаблоны артефактов (это не продукт)
    product.md                         карточка продукта
    feature/{intent,product,adr,spec,tasks,report}.md
  <продукт>/                           slug латиницей: search, collection, recommendations, billing, platform…
    product.md                         общая карточка продукта (business-analyst)
    <ГГГГ-ММ-ДД>-<фича>/               папка фичи: дата заказа и короткое имя через дефис
      intent.md                        заказ                         pm
      product.md                       карточка фичи                 business-analyst (+ раздел «Данные» data-analyst)
      adr.md                           архитектурное решение         architect (если меняются сервисы или связи)
      spec.md                          спецификация                  system-analyst
      contracts/                       openapi.yaml, asyncapi.yaml   system-analyst (если меняются API или события)
      tasks.md                         бэклог                        pm
      report.md                        приёмка, отчёт                pm
    incidents/<ГГГГ-ММ-ДД>-<slug>.md   инциденты и postmortem        monitoring, ops
```

Файл, который фиче не нужен (например `adr.md` без изменения архитектуры), **не создаётся**.
Реестр ADR — сами файлы `adr.md` в папках фич.

## Правила

1. **Один автор на файл** (таблица выше). Чужой файл не правится: замечание — аннотацией в задаче или задачей автору.
   Исключение: `product.md` фичи — два автора по разделам (BA пишет всё, кроме раздела «Данные»; DA — только его).
2. **Источник правды — файлы, не чат.** Любое изменение требований начинается с правки `intent.md`/`product.md`/`spec.md`
   и повторного прохождения затронутого гейта.
3. **Фича на несколько продуктов** лежит в основном продукте. В `intent.md` — список остальных, их `product.md` ссылаются
   на фичу.
4. **Содержимое — по-русски, имена папок и файлов — латиницей.** Дата в имени папки — день заказа.
5. **Обязательные поля шаблонов не удаляются.** Не относится к фиче — пиши «не требуется» и причину. Пустой раздел —
   повод для мотивированного отказа.
6. **Каждая цифра и факт — с источником** (ссылка, файл, запрос, дата). Нет данных — «нет данных».
7. **Задачи** — ссылками `uuid8`: `tasks.md`, `adr.md`, `report.md` не дублируют статус, он в Taskwarrior
   (`task project:<продукт>.<фича> export`).
8. Секреты, токены, ПДн — никогда. Только пути Vault.
9. Правки — в `main` сразу, `as-role <роль> git push origin main`, `git pull --rebase` перед правкой; коммит —
   Conventional Commits по-русски и `Task: <uuid8>`.
10. Диаграммы в `adr.md` и `spec.md` — Mermaid (`C4Context`, `C4Container`, `sequenceDiagram`, `stateDiagram-v2`) как иллюстрация
    изменения. Актуальная архитектура C1–C3 и ops — модели dg в репозитории `arch`, не здесь.

## Статусы

| Артефакт | Статусы |
|---|---|
| `intent.md` | ЧЕРНОВИК → ПОДТВЕРЖДЁН (D0) |
| `product.md` фичи | ЧЕРНОВИК → ГОТОВ (D1) |
| `adr.md` | ЧЕРНОВИК → НА РАССМОТРЕНИИ → ПРИНЯТО / НЕ ПРИНЯТО / УСТАРЕЛО / ЗАМЕНЕНО (D2) |
| `spec.md` | ЧЕРНОВИК → ГОТОВ (D3) |
| `tasks.md` | ЧЕРНОВИК → ПРИНЯТ ТЕХЛИДОМ (L0) |
| `report.md` | В РАБОТЕ → ПРИНЯТО / ОТКАЗ (O3) → ПОДТВЕРЖДЕНО ЗАКАЗЧИКОМ (O4) |

## Как начать фичу (PM)

```
mkdir -p spec/<продукт>/<ГГГГ-ММ-ДД>-<фича>
cp spec/_templates/feature/intent.md spec/<продукт>/<ГГГГ-ММ-ДД>-<фича>/intent.md
```
Новый продукт: сначала `spec/<продукт>/product.md` из `_templates/product.md` (создаёт `business-analyst` в D1) и задача
`ops` на `product-create <продукт>`.

## Шаблоны

| Шаблон | Автор | Гейт |
|---|---|---|
| `_templates/product.md` | `business-analyst` | при создании продукта, обновляется в D1 |
| `_templates/feature/intent.md` | `pm` | D0 |
| `_templates/feature/product.md` | `business-analyst`, `data-analyst` | D1 |
| `_templates/feature/adr.md` | `architect` | D2 |
| `_templates/feature/spec.md` | `system-analyst` | D3 |
| `_templates/feature/tasks.md` | `pm` | D4 |
| `_templates/feature/report.md` | `pm` | L5, O2–O4 |

Первая фича — `platform/2026-11-29-razvertyvanie-sredy/` (развёртывание этой среды) — заполнена по тем же шаблонам и
служит образцом.
