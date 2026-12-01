---
name: code-review
description: "Используй, когда техлиду нужно проверить ветку задачи и слить её в main (gate L3): «проверь ветку», «ревью», «слей в main», «подписанная задача от тестировщика». Чек-лист ревью, сверка подписи tester с sha ветки, squash-слияние, мотивированный отказ с rework."
---

# L3: ревью и слияние в `main`

Задача пришла от тестировщика с `SIGN tester <sha8>` и стоит у тебя на `gate:L3`. Слить в `main` может только `techlead`: один коммит на задачу (squash).
Чек-лист — `knowledge/development/git-and-review.md`, раздел «Чек-лист ревью».

## Использовать для
- проверки diff ветки `feature|bugfix|hotfix/…` по чек-листу и слияния подписанной задачи;
- вердикта `SIGN techlead merged` или мотивированного `REJECT techlead` с возвратом разработчику.

## Никогда не использовать для
- первичной проверки функциональности и подписи «в релиз» — это скилл проверки задачи тестировщика;
- выкладки на stage, регресса и паспорта релиза — скилл выкладки на stage;
- правки кода разработчика «чтобы быстрее»: замечание уходит автору.

## Порядок действий
1. **Задача и подпись.** `task <uuid8> info`: `gate:L3`, последняя `SIGN tester <sha8>` (`task <uuid8> export | jq -r '.[0].annotations[].description' | grep '^SIGN tester' | tail -1`), ветка и роль разработчика — из `HANDOFF`.
   `as-role techlead git -C products/$P fetch origin --prune`; `HEAD8=$(git -C products/$P rev-parse --short=8 origin/$BR)`.
   `HEAD8` ≠ `sha8` в подписи — ветка менялась после проверки: слияние запрещено; `task <uuid8> modify role:tester gate:L2` и `HANDOFF techlead -> tester: ветка изменилась <sha8> → <HEAD8>, нужна повторная проверка`. Стоп.
2. **Рабочая копия для проверки:** `git -C products/$P worktree add --detach .worktrees/techlead-$U8 origin/$BR`. Клон на `main` не трогай.
3. **Diff по чек-листу** (команды — `references/commands.md`): зона роли, коммиты по шаблону, соответствие `spec.md`/`adr.md`/`contracts/`, критерии `tasks.md`, тесты (на каждое изменение; для бага — красный на `origin/main`, зелёный на ветке), миграции с `COMMENT`,
   логи/метрики/пробы, события, секреты и SAST, закреплённые зависимости, карточка `Review:`. Готово, когда на каждый из 10 пунктов есть «да» или замечание `файл:строка`.
4. **Прогон:** `make -C .worktrees/techlead-$U8/<компонент> lint test` — зелёный. Красный — замечание в отказ (с выводом последних строк).
5. **Актуальность.** `git -C products/$P merge-base --is-ancestor origin/main origin/$BR`. Не предок: `git -C products/$P merge-tree --write-tree origin/main origin/$BR` без конфликтов — слияние допустимо;
   с конфликтами — отказ «ветка отстаёт и конфликтует: rebase на `origin/main`», после чего проверка L2 повторяется.
6. **Тест-ветка тестировщика** (`feature/e2e-…-<uuid8>`): `git diff --name-only origin/main...origin/<e2e-ветка>` — только `tests/e2e/**`; сливается вторым коммитом `test(e2e): <что>` с тем же `Task:`.
7. **Вердикт — слить.** В клоне `products/$P` на `main`:
   `as-role techlead git -C products/$P pull --ff-only origin main`,
   `as-role techlead git -C products/$P merge --squash origin/$BR`,
   `as-role techlead git -C products/$P commit -m "<type>(<scope>): <описание>" -m "Исполнитель: <роль>; ветка $BR @ $HEAD8" -m "Task: $U8"`,
   тест-ветка — тем же способом, `test(e2e): …`; `as-role techlead git -C products/$P push origin main`.
   Затем `task <uuid8> annotate "SIGN techlead merged $(git -C products/$P rev-parse --short=8 HEAD): чек-лист 1–10 закрыт, squash в main"`, `task <uuid8> done`.
   Уборка: `git -C products/$P worktree remove --force .worktrees/techlead-$U8`; `as-role techlead git -C products/$P push origin --delete $BR` (и e2e-ветку); `git -C products/$P status` чист.
8. **Вердикт — отказ.** Мотивированный: пункт чек-листа, доказательство (команда, вывод, `файл:строка`), что исправить.
   `n=$(task <uuid8> export | jq '.[0].rework // 0')`; `task <uuid8> annotate "REJECT techlead: 1. <пункт>; 2. <доказательство>; 3. <что исправить>"`;
   `task <uuid8> modify rework:$((n+1)) role:<разработчик> gate:L1`. `n+1` > 2 — в ту же минуту `task add project:<p>.<feat> +regulation role:methodologist gate:M0 feature:<feat> "Анализ доработок: задача <uuid8> возвращена <n+1> раз, роль <роль>"` (если на этот `uuid8` её ещё нет).
9. **Передача.** После слияния следующая задача по `tasks.md`; когда все задачи фичи `done`, релиз-задача (`gate:L4`) становится `+READY` — скилл выкладки на stage. Ответь вызвавшему блоками Сделано/Где/Дальше.

## Шаблоны
`references/commands.md` — команды проверки; `references/verdicts.md` — тексты `SIGN` и `REJECT`.

## Типичные ошибки
- Слияние по подписи без сверки `sha8`: подпись относится к конкретному коммиту.
- Отказ без трёх частей или без `rework:+1`; отказ «в целом плохо» вместо `файл:строка`.
- Правка кода разработчика в ветке ради скорости: подпись тестировщика теряет силу, а зона роли нарушена.
- Слияние без закрытого пункта «тест падает при поломке»: регрессионный тест не доказывает ничего, если зелёный и на старом коде.
- `git merge` вместо `--squash` (в `main` попадает чужая история).

## Проверь
- [ ] `sha8` подписи = `origin/<ветка>`; зона роли соблюдена; чек-лист 1–10 закрыт;
- [ ] `make lint test` зелёный в worktree проверки;
- [ ] в `main` один squash-коммит (плюс отдельный `test(e2e)`), последняя строка `Task: <uuid8>`, пуш прошёл;
- [ ] аннотация `SIGN techlead merged <sha8 main>` и `task done`, либо `REJECT techlead` с тремя частями и `rework`;
- [ ] ветка удалена на сервере, worktree убран, клон на `main` чист.
