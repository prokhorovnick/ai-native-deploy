---
name: git-workflow
description: "Используй, когда нужно начать работу над задачей в репозитории продукта, закоммитить, запушить, обновить ветку или слить: «создай ветку», «заведи worktree», «закоммить и запушь», «rebase на main», «передай на проверку». Ветки feature/bugfix/hotfix с uuid8, worktree на задачу, Conventional Commits с Task, пуш через as-role."
---

# Git: ветка, worktree, коммит, пуш

Один клон `products/<продукт>` на всех; `main` в нём — только у `techlead`. Всё остальное — в worktree на задачу.
Полный регламент — `knowledge/development/git-and-review.md`.

## Использовать для
- старт задачи (L1, L2 у тестировщика, B1-исправление): ветка и worktree;
- коммиты, пуш своей ветки, обновление ветки поверх `main`;
- слияние в `main` (только `techlead`) и уборка веток и worktree после него.

## Никогда не использовать для
- ревью и решения о слиянии (чек-лист и вердикт — скилл ревью кода техлида);
- выкатки на stage и версий релиза (скилл выкладки на stage);
- правок репозиториев `spec`, `arch`, `knowledge`, `skills`: там правки идут в `main` своей папки, ветки не нужны.

## Порядок действий
1. **Переменные.** `P=<продукт>`, `R=<моя-роль>`, `U8=<uuid8 задачи>`, `BR=<тип>/<слаг>-$U8`, `WT=products/$P/.worktrees/${BR//\//-}`.
   Тип: `feature` (L1), `bugfix` (баг), `hotfix` (инцидент); у `tester` — `feature/e2e-<слаг>-$U8`. Слаг — латиница `a-z0-9-`, до 30 знаков.
   Готово, когда ветка заканчивается на `-$U8`, а `$U8` — `task <uuid8> info` отвечает.
2. **Клон есть?** `ls products/$P/.git`. Нет — это работа `techlead` (`as-role techlead git clone git@git.office.svc.cluster.local:products/$P products/$P`); остальные пишут `HANDOFF $R -> techlead: нет клона`.
3. **Свежие данные:** `as-role $R git -C products/$P fetch origin --prune`. Готово, когда `git -C products/$P rev-parse origin/main` отвечает.
4. **Worktree и ветка:** `git -C products/$P worktree add --no-track -b $BR $WT origin/main`.
   Проверь: `git -C products/$P worktree list` показывает `$WT` на `$BR`. Дальше все команды — с `-C $WT`; клон `products/$P` на `main` не трогай.
5. **Правки и коммит.** Меняй файлы только в своём пути (`services/`, `web/`+`clients/`, `etl/`, `ml/`, `tests/e2e/`).
   `as-role $R git -C $WT add <свой путь>` и
   `as-role $R git -C $WT commit -m "<type>(<scope>): <описание по-русски>" -m "Task: $U8"`.
   Проверь: `git -C $WT log -1 --format=%B` — последняя строка `Task: <uuid8>`; `git -C $WT diff --stat origin/main...HEAD` — только свой путь.
6. **Пуш:** `as-role $R git -C $WT push -u origin $BR`. Готово, когда `git -C $WT status -sb` без «ahead».
7. **Обновление поверх `main`** (перед передачей на L2 и по просьбе `techlead`):
   `as-role $R git -C $WT fetch origin && as-role $R git -C $WT rebase origin/main`, затем тесты, затем
   `as-role $R git -C $WT push --force-with-lease origin $BR`. Конфликт разреши в своих файлах; чужие разделы не затирай.
   После rebase `sha` изменился: в `HANDOFF` укажи новый `sha8` (`git -C $WT rev-parse --short=8 HEAD`).
8. **Передача:** `task <uuid8> annotate "HANDOFF $R -> <кому>: ветка $BR, sha <sha8>, …"` вместе с `modify role: gate:` (шаблон — скилл Taskwarrior).
9. **Уборка.** После `task done`: `git -C products/$P worktree remove $WT`. Ветку на сервере удаляет `techlead` при слиянии.
10. **Слияние в `main` (`techlead`):** `fetch`, `pull --ff-only origin main`, сверка `sha8` с `SIGN tester`, `merge --squash origin/$BR`, коммит с `Task:`,
    `as-role techlead git -C products/$P push origin main` (подробно — скилл ревью кода).

## Шаблоны
`references/commit-messages.md` — типы, scope, примеры, `Review:`-карточка.

## Типичные ошибки
- Правка в клоне `products/$P` вместо worktree — ломает `main` техлида: перенеси изменения в worktree и верни клон `git -C products/$P status` чистым.
- Имя ветки без `-<uuid8>` или с «fix», «small-fixes»; коммит без `Task:`.
- `git push` без `as-role` (запрещён) или `as-role <чужая роль>`.
- `rebase` после подписи тестировщика без просьбы: подпись привязана к `sha8` и теряет силу.
- `git add -A` в worktree: цепляет чужое, `.env`, артефакты сборки.

## Проверь
- [ ] ветка `<тип>/<слаг>-<uuid8>`, worktree в `.worktrees/`, клон на `main` не тронут;
- [ ] в diff только свой путь; нет секретов, `.env`, бинарников, `node_modules`, `target/`;
- [ ] каждый коммит по Conventional Commits, последняя строка `Task: <uuid8>`;
- [ ] пуш сделан через `as-role <моя-роль>`, `main` не затронут;
- [ ] `sha8` в `HANDOFF` = `git rev-parse --short=8 HEAD` ветки.
