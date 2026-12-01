# Чек-лист гейта L0 (приём пакета D0–D4)

Пути — от `spec/<продукт>/<ГГГГ-ММ-ДД>-<фича>/` (`FEAT`). Все проверки читают файлы, статус задач — из Taskwarrior.

| № | Что проверить | Команда или признак | Если нет |
|---|---|---|---|
| 1 | D0: заказчик подтвердил `intent.md` | `grep -A3 'Подтверждение заказчика' $FEAT/intent.md` — дата и дословная фраза; статус ПОДТВЕРЖДЁН; допущение PM (`ASSUMPTION`) — не подтверждение | `REJECT` → `pm` (D0) |
| 2 | D1: карточка фичи готова | `$FEAT/product.md`, статус ГОТОВ | `REJECT` → `pm` |
| 3 | D2: `adr.md` принят **или** «ADR не требуется» с причиной | статус ПРИНЯТО, нет `REJECT` в таблице согласования; иначе `ADR-NOT-NEEDED` в `spec.md` | `REJECT` → `pm` (`architect`) |
| 4 | D3: `spec.md` готов, каждому требованию `product.md` есть раздел, решение = `adr.md` | статус ГОТОВ, §1 трассировка без пустых строк; `contracts/` есть, если меняются API или события | `REJECT` → `pm` (`system-analyst`) |
| 5 | D3: `tester` подтвердил тестируемость | в задаче D3 `APPROVE tester` | `REJECT` → `pm` |
| 6 | D4: `tasks.md` — у каждой задачи `uuid8`, зона, раздел `spec.md`, критерий, зависимости; очерёдность и группы релиза | `$FEAT/tasks.md`, раздел «Проверка D4» | `REJECT` → `pm` (D4, `rework:+1`) |
| 7 | Задачи в Taskwarrior совпадают с `tasks.md` | `task project:<p>.<feat> +delivery export \| jq -r '.[]\|[.uuid[0:8],.role,.gate,.description]\|@tsv'` | замечание `pm` |
| 8 | Зоны соответствуют путям ролей (шаг 5 скилла) | `spec.md` §2: путь → роль | разделить задачу |
| 9 | Репозиторий `products/<продукт>` существует | `as-role techlead git ls-remote git@git.office.svc.cluster.local:products/<p>` | `HANDOFF techlead -> pm`: задача `ops` на `product-create` |
| 9а | Стек продукта развёрнут, если ADR требует тулчейн вне базового (Rust, Go, Java, C…) | `stack <p> --check` — версии как в `adr.md` §5.6 | `HANDOFF techlead -> pm`: задача `ops` «стек продукта» (скилл `dev-stack`) |
| 10 | Реализуемо в стеке и ресурсах | Python/React/Rust, Kafka по `adr.md`; requests и расход токенов в `adr.md` | `REJECT` с причиной; ADR — через `architect` |
| 11 | Критерии приёмки проверяемы | в `tasks.md` каждый критерий — измеримое утверждение | замечание `pm` |

Итог: `SIGN techlead L0 <spec-sha8>` по каждой задаче или один мотивированный `REJECT` (пункт из таблицы, доказательство — цитата или команда, что исправить и кому).
