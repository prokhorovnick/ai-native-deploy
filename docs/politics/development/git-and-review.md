# Git и ревью в репозитории продукта

Владелец: `techlead` · Обновлено: 2026-11-29 · Применяется: `techlead`, `frontend`, `backend`, `data-engineer`, `ml-engineer`, `tester`

## Назначение
Единые ветки, worktree, коммиты, карточка ревью и слияние в `main` для кода продуктов (`products/<продукт>`).
Если здесь что-то расходится с `knowledge/general/conventions.md`, прав он.

## Правила

1. **Один репозиторий — один клон.** Клон `products/<продукт>` в рабочем месте один на всех; в нём стоит `main`, и
   им пользуется только `techlead` (слияние, релиз). Остальные в клоне **не переключают ветки**, а работают в worktree.
2. **Одна задача — одна ветка — один worktree.** Имя ветки заканчивается на `-<uuid8>` задачи Taskwarrior:

   | Ветка | Когда | Кто |
   |---|---|---|
   | `feature/<фича>-<uuid8>` | задача разработки (L1) | разработчик |
   | `bugfix/<слаг>-<uuid8>` | исправление бага (процесс «Баг») | разработчик |
   | `hotfix/<слаг>-<uuid8>` | исправление по инциденту | разработчик |
   | `feature/e2e-<слаг>-<uuid8>` | e2e-тесты и отчёты проверки задачи `<uuid8>` | `tester` |

   `<фича>` и `<слаг>` — латиница `a-z0-9-`, до 30 знаков, по смыслу («filters», «null-genre»). Не «fix», не «small-fixes».
3. **Worktree** лежит в `products/<продукт>/.worktrees/<ветка, «/» → «-»>`; каталог `.worktrees/` в `.gitignore`.
4. **Коммит** — Conventional Commits по-русски: `<type>(<scope>): <описание>`; типы `feat fix refactor perf test docs build ci chore`;
   `scope` — компонент (`search-api`, `web`, `etl-events`); `!` и `BREAKING CHANGE:` — только если это в принятом `adr.md`.
   Последняя строка — `Task: <uuid8>`. Один коммит — одна законченная мысль; «правки», «wip», «small fixes» недопустимы.
5. **Пуш** — только `as-role <моя-роль> git push …` и только своей ветки. Прямой `git push`, push в `main`, теги, удаление чужих
   веток запрещены. `main` — только `techlead` (gitolite проверяет ключ роли).
6. **Актуальность.** Перед передачей на L2 и перед каждой повторной передачей — `rebase` на свежий `origin/main`;
   после rebase пушь `--force-with-lease` **только свою ветку**. Новый коммит или rebase отменяет подпись `SIGN tester`
   (она привязана к `sha8`), поэтому rebase после подписи делает только разработчик по просьбе `techlead`.
7. **В diff — только эта задача и только путь своей роли:**
   `backend` — `services/**`; `frontend` — `web/**`, `clients/**`; `data-engineer` — `etl/**`; `ml-engineer` — `ml/**`;
   `tester` — `tests/e2e/**`; каркас репозитория, `deploy/**`, `.gitignore`, корневые `Makefile` и `README.md` — `techlead`.
8. **Секреты, ПДн, бинарники, `.env`, виртуальные окружения, `node_modules`, `target/` — не в git.**
9. **Карточка ревью** — аннотация к задаче при передаче на L2 (одна строка):

   ```
   task <uuid8> annotate "Review: Задача <uuid8> «<название>»; Описание: <2–3 предложения что и зачем>; QA Notes: <ручка или экран>: было → стало, <ещё>; DB Notes: <миграция, индексы, новая БД — или «нет»>; Тесты: <что добавлено, команда запуска>"
   ```
   Пустой раздел — основание не принимать (`REJECT`). «Нет» пишут словом.
10. **Слияние в `main`** — только `techlead`, `git merge --squash`, один коммит на задачу (откат задачи = `git revert <sha>`).
    Условия: `SIGN tester <sha8>` совпадает с HEAD ветки, чек-лист ревью закрыт, ветка не отстаёт либо сливается без конфликтов.
11. **Версии.** Тег `vX.Y.Z` ставит только `ops` на принятый sha. Версию считает `techlead` для паспорта по коммитам с прошлого тега:
    `feat` → MINOR, `fix` → PATCH, `!` → MAJOR. Тегов нет — считаем от `v0.0.0`.

## Порядок действий

Переменные (дальше используются в командах): `P=<продукт> U8=<uuid8> R=<моя-роль> BR=feature/<фича>-$U8 WT=products/$P/.worktrees/${BR//\//-}`.

```
as-role $R git -C products/$P fetch origin --prune
git -C products/$P worktree add --no-track -b $BR $WT origin/main      # создать
git -C products/$P worktree list                                       # проверить: свой worktree на своей ветке
as-role $R git -C $WT add services/<сервис>                            # только свой путь
as-role $R git -C $WT commit -m "feat(search-api): фильтр по жанру" -m "Task: $U8"
as-role $R git -C $WT push -u origin $BR                               # первый пуш
as-role $R git -C $WT fetch origin && as-role $R git -C $WT rebase origin/main
as-role $R git -C $WT push --force-with-lease origin $BR               # после rebase
git -C products/$P worktree remove $WT                                 # когда задача закрыта (done)
```

Слияние (`techlead`, в клоне `products/$P` на `main`):

```
as-role techlead git -C products/$P fetch origin --prune && as-role techlead git -C products/$P pull --ff-only origin main
git -C products/$P rev-parse --short=8 origin/$BR                      # = sha8 в SIGN tester
git -C products/$P merge-base --is-ancestor origin/main origin/$BR || echo "ветка отстаёт: проверь merge-tree, иначе возврат"
as-role techlead git -C products/$P merge --squash origin/$BR
as-role techlead git -C products/$P commit -m "feat(search-api): фильтр по жанру" -m "Исполнитель: backend; ветка $BR @ <sha8>" -m "Task: $U8"
as-role techlead git -C products/$P push origin main
as-role techlead git -C products/$P push origin --delete $BR           # ветка слита — удалить
```

Тип squash-коммита — старший из типов в ветке (`feat` > `fix` > остальные). Тест-ветка `tester` (`feature/e2e-…`) сливается отдельным
коммитом `test(e2e): <что>` с тем же `Task:`.

## Чек-лист ревью (L3, `techlead`)

1. Ветка и коммиты по шаблону; в diff только эта задача и только путь роли (`git diff --stat origin/main...origin/$BR`).
2. Решение совпадает с `spec.md` и принятым `adr.md`; новые сервисы, топики, связи без ADR — отказ.
3. Критерии из `tasks.md` закрыты; постороннего в diff нет (форматирование чужих файлов, «заодно» правки).
4. Тесты: на каждое изменение есть автотест; для бага — регрессионный; тест падает при поломке кода (для бага: на `origin/main` падает, на ветке зелёный).
5. БД: миграция с `COMMENT` на таблицы и столбцы, без ручных шагов; `downgrade` или явная пометка «необратима».
6. Эксплуатация: JSON-логи в stdout, `/metrics`, `/readyz`, `/startz`, graceful shutdown; в логах нет секретов и ПДн.
7. Безопасность: сканер секретов и SAST без Critical/High (команды — `code-conventions.md`); версии зависимостей закреплены (lock-файл в diff).
8. События (если есть): outbox в одной транзакции, версии и типы по `contracts/asyncapi.yaml`, потребитель идемпотентен.
9. Карточка ревью полная; `SIGN tester` — на HEAD ветки; отчёт тестировщика есть.
10. Замечания — к коду, с файлом и строкой. Решение: `SIGN techlead merged <sha8>` либо `REJECT techlead` (три части: пункт, доказательство, что исправить).

Сроки: ревью задачи — в течение одной сессии техлида после `gate:L3`; задача не лежит в L3 дольше одного рабочего дня без аннотации причины.

## Исключения и эскалация
- Конфликт при слиянии или ветка отстаёт и пересекается с `main`: `REJECT techlead` с просьбой rebase (`rework:+1`), после rebase задача снова идёт на L2.
- Разработчику нужен файл вне его пути: `HANDOFF <роль> -> techlead: нужна правка <путь>`, не правь сам.
- Секрет попал в коммит: немедленно сообщи PM (SEV1: утечка); историю не переписывай без решения `security`.
- `rework` > 2 — вернувший заводит задачу методологу (`taskwarrior.md`, раздел 7).

## Источники
`processes.md` (L1–L3, чек-лист ревью), `conventions.md` (Git), `taskwarrior.md` (аннотации).
