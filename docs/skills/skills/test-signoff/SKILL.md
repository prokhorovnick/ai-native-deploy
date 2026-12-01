---
name: test-signoff
description: "Используй, когда тестировщику нужно проверить задачу с gate L2 и подписать её в релиз или вернуть на доработку, перепроверить исправление, сделать смоук stage (L4) или проверить тестируемость спецификации (D3): «проверь задачу», «подпиши», «верни с отказом», «смоук на stage», «проверь spec.md». Критерии, автотесты, e2e, отчёт, SIGN tester или REJECT tester с rework."
---

# L2: проверка задачи и подпись в релиз

Задача пришла от разработчика (`role:tester gate:L2`) с веткой, `sha8` и карточкой `Review:`. Ты проверяешь её по критериям, пишешь отчёт и либо подписываешь (`SIGN tester <sha8>`), либо возвращаешь с мотивированным отказом.
DoD и severity — `knowledge/qa/testing.md`; отчёт — `references/report-template.md`; запросы к логам — `references/queries.md`. Код продукта не правишь.

## Использовать для
- L2: первичная проверка задачи и перепроверка после `REJECT` или исправления бага;
- L4: смоук stage по просьбе `techlead`; D3: проверка тестируемости `spec.md` (задача `+approval`).

## Никогда не использовать для
- воспроизведения нового бага и баг-репорта (скилл баг-репорта);
- ревью кода и слияния (техлид), выкатки на stage (техлид);
- правок кода или `spec.md`: найденное оформляется дефектом.

## Порядок действий
1. **Контекст.** `task <uuid8> info`: `HANDOFF` (ветка `BR`, `sha8`), `Review:`, предыдущие `REJECT` (каждый пункт проверь отдельно), `rework`. Прочитай раздел `spec.md` и критерий в `tasks.md`. Открытые дефект-задачи по этой задаче:
   `task +bug status:pending export | jq -r '.[]|select(.annotations[]?.description|test("discovered while testing <uuid8>"))|.uuid[0:8]'`. Готово, когда выписан список критериев (каждый — проверяемое утверждение).
2. **Ветка.** `as-role tester git -C products/$P fetch origin --prune`; `SHA8=$(git -C products/$P rev-parse --short=8 origin/$BR)` = `sha8` из `HANDOFF`, иначе возьми актуальный и запиши в отчёте.
   `git -C products/$P merge-base --is-ancestor origin/main origin/$BR` — не предок и `git merge-tree --write-tree origin/main origin/$BR` с конфликтами → отказ «ветка отстаёт и конфликтует».
3. **Копии.** Исходники — только чтение: `git -C products/$P worktree add --detach .worktrees/qa-$U8-src origin/$BR`. Тесты и отчёт — своя ветка:
   `git -C products/$P worktree add --no-track -b feature/e2e-<слаг>-$U8 .worktrees/feature-e2e-<слаг>-$U8 origin/main` (скилл ветки и коммитов).
4. **Автотесты разработчика.** `make -C .worktrees/qa-$U8-src/<компонент> test lint` — зелёные. Новые и изменённые строки покрыты на 100 %:
   `uvx diff-cover coverage.xml --compare-branch=origin/main --fail-under=100` (Python); для web и Rust — каждая ручка или экран из QA Notes имеет тест. Для бага: регрессионный тест красный на `origin/main` и зелёный на ветке.
5. **Окружение.** Критерии проверяются в процессе (ASGI-тесты, моки) — песочница, этого достаточно. Нужны БД, Kafka, ингресс или другие сервисы — stage: ждёшь `STAGE $BR <sha8>` от `techlead`
   (`HANDOFF tester -> techlead: нужен stage для <uuid8>`, остальные задачи проверяй). Образ на stage = `SHA8`:
   `as-role tester kubectl -n $P-stage get deploy -o jsonpath='{range .items[*]}{.metadata.name}={.spec.template.spec.containers[0].image}{"\n"}{end}'`.
6. **e2e.** На каждый критерий — минимум один тест в `tests/e2e/tests/<сервис>/test_*.py` (имя содержит критерий); адрес — `BASE_URL=http://<сервис>.$P-stage.svc.cluster.local:8000`, учётные данные —
   из Vault stage (значение только в переменную). Запуск: `cd .worktrees/feature-e2e-…/tests/e2e && BASE_URL=… uv run pytest -m regress`. Созданные тестом сущности удаляются.
7. **Ручные проверки** критериев, которые не автоматизируются: `curl` к сервису stage (адрес буквально), пустые, граничные и ошибочные входы; результат — строка в отчёте.
8. **Логи и метрики.** Запросы из `references/queries.md`: окно проверки против окна «до»; новый шаблон `level:ERROR` или рост 5xx — дефект. События — `as-role tester kafka console-consumer --topic <топик> --from-beginning --max-messages 5 --timeout-ms 10000`: цепочка «действие → топик → результат» совпадает с `asyncapi.yaml`.
9. **Дефекты.** Каждый — задача `+bug` (шаблон — скилл баг-репорта, поля те же):
   `task add project:<p>.<feat> +bug +delivery +<blocker|critical|normal|minor> role:tester gate:L2 feature:<feat> "<Что? Где? При каких обстоятельствах?>"`, аннотации `Steps/Actual/Expected/Attachments`, `discovered while testing <uuid8>`. Дефект вне задачи — `known bug <uuid8>`.
10. **Отчёт.** Файл `tests/e2e/reports/$(date -u +%F)-$U8.md` в ветке тестов по `references/report-template.md`; коммит `test(e2e): отчёт проверки <uuid8>` с `Task: <uuid8>`; пуш `as-role tester git -C <worktree> push -u origin feature/e2e-<слаг>-$U8`. Без токенов и ПДн.
11. **Решение по DoD L2** (8 пунктов из `testing.md`).
    Подпись: `task <uuid8> annotate "SIGN tester $SHA8: прогон зелёный, дефектов Blocker/Critical/Normal нет, отчёт products/$P/tests/e2e/reports/<файл> (ветка feature/e2e-<слаг>-$U8 @ <sha8 тестов>)"`; `task <uuid8> modify role:techlead gate:L3`;
    закрой свои дефект-задачи с `+fix_later`/Minor по согласию (`task <d> annotate …`), остальные — `done` с `перепроверено $SHA8`.
    Отказ: `n=$(task <uuid8> export | jq '.[0].rework // 0')`; `task <uuid8> annotate "REJECT tester: 1. <критерий или пункт DoD>; 2. <команда, вывод, дефект uuid8>; 3. <что исправить>"`;
    `task <uuid8> modify rework:$((n+1)) role:<разработчик> gate:L1`; `n+1` > 2 — сразу `task add … +regulation role:methodologist gate:M0 "Анализ доработок: задача <uuid8> возвращена <n+1> раз, роль <роль>"`.
12. **Уборка.** `git -C products/$P worktree remove --force .worktrees/qa-$U8-src`; свой worktree тестов убери после подписи. Ответь вызвавшему блоками Сделано/Где/Дальше.

## Смоук stage (L4)
Вызов `techlead`: `sha8`, релиз. Образ на stage = `sha8` (п. 5); `kubectl -n $P-stage get pods`: все `Ready`, `RESTARTS` не растут. Из свежего `origin/main`: `uv run pytest -m smoke` (до 5 минут, один сквозной сценарий на сервис, одно событие в Kafka по ключевому сценарию, нет нового фона `ERROR`).
`task <rel> annotate "SIGN tester smoke <sha8>: <что прогнано, результат>"` либо `REJECT tester smoke: 1…; 2…; 3…` и дефекты `+bug`. Пуш отчёта — по просьбе `techlead`.

## D3: тестируемость спецификации
Для каждого требования `spec.md`: есть критерий в числах или состоянии, данные и окружение, ожидаемые ошибки; события и контракты проверяемы. `task <uuid8> annotate "APPROVE tester: <что проверено>"` + `done`,
либо `REJECT tester: 1. требование без критерия <§>; 2. цитата; 3. добавить …`, `rework:+1`, `role:system-analyst`.

## Типичные ошибки
- Подпись на `sha8`, который не равен HEAD ветки; подпись после нового коммита разработчика.
- «Тесты зелёные» принято за проверку критериев: нужна трассировка критерий → тест.
- Регрессионный тест не запускался на `origin/main`: не доказано, что он ловит баг.
- Отказ без трёх частей; дефект без шагов воспроизведения; секрет или ПДн в отчёте.

## Проверь
- [ ] `SHA8` ветки = `sha8` в `SIGN`; ветка не отстаёт либо без конфликтов;
- [ ] каждый критерий трассирован на тест или ручную проверку с результатом;
- [ ] `make test lint` зелёные, покрытие новых строк 100 %, регрессионный тест красный на `main`;
- [ ] логи и события проверены, нового `ERROR` нет;
- [ ] отчёт в ветке тестов и запушен; дефекты заведены; `SIGN` или `REJECT` по формату; `rework` и `role/gate` обновлены;
- [ ] временные файлы убраны, worktree удалены, секреты нигде не напечатаны.
