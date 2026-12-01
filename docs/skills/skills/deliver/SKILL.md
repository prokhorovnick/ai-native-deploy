---
name: deliver
description: "Используй, когда изменения агентов, скиллов или общих правил в репозитории skills готовы к доставке в среду (gate M2–M3): «доставь скиллы», «слей proposal», «выполни office-deliver», «проверь эффект правки». Линтер, согласие security на права, слияние в main, office-deliver, контроль эффекта на следующих задачах роли. Роль methodologist."
---

# Доставка изменений в среду агентов (M2–M3)

Роль `methodologist`. Порядок: репозиторий → проверка → `main` → `office-deliver` → контроль. Агенты и скиллы работают только из
`~/.config/opencode/office-skills`, куда попадает `main` командой `office-deliver`. Напрямую файлы среды не правятся.

## Использовать для
- Свои правки в `skills/` после написания скилла или агента.
- Чужие ветки `proposal/<роль>/<слаг>`: проверка и слияние.
- Контроль эффекта после доставки.

## Никогда не использовать для
- Написания и проверки содержания скилла (скилл по написанию скиллов) и создания роли (скилл по проектированию роли).
- Доставки при красном линтере или без `APPROVE security` на расширение прав.
- Перезапуска OpenCode и хоста (`meta` по просьбе заказчика).

## Порядок действий
1. **Ветка.** `git -C skills fetch origin && git -C skills switch -c proposal/methodologist/<слаг> origin/main`; правки; `as-role methodologist git -C skills commit -am "<type>(<scope>): <что>" -m "Task: <uuid8>"`.
   Чужое предложение: `git -C skills fetch origin 'proposal/*'`, `git -C skills diff origin/main...origin/proposal/<роль>/<слаг>` — проверь целиком. Готово: diff прочитан, посторонних файлов нет.
2. **Проверки.**
   `python3 platform/office/lint_skills.py skills` — ошибок 0;
   `python3 skills/skills/skill-writer/scripts/check_skill.py skills/skills/<имя>` для каждого затронутого скилла;
   `git -C skills diff origin/main --stat`; `grep -rn '^model:' skills/agents` — пусто. Готово: все проверки зелёные; красная — правка, не доставка.
3. **Права.** Diff расширяет права (`knowledge/methodology/agents-and-skills.md`, п. 6: новые `allow` на `shell`, `edit`, `subagent`,
   веб, MCP, снятые `deny`; новое `allow` на `skill` — не расширение) — нужен `APPROVE security`:
   `task add project:platform.roles +regulation +approval role:security gate:M2 "Согласовать права: <что>"` + аннотация diff. Без письменного ответа не сливай (молчание не согласие).
   Новый запрет — проба в песочнице (агента просят сделать запрещённое; вердикт — файловая система и git); нет песочницы — запись «запрет не проверен пробой».
   Готово: `APPROVE security` в задаче или права не менялись.
4. **Слияние.** `git -C skills switch main && git -C skills pull --ff-only && git -C skills merge --squash proposal/methodologist/<слаг>`;
   `as-role methodologist git -C skills commit -m "<type>(<scope>): <что>" -m "Task: <uuid8>"`; `as-role methodologist git -C skills push origin main`.
   Готово: `git -C skills rev-parse --short=8 HEAD` — sha слияния.
5. **Доставка.** `office-deliver`. Ожидаемый вывод — «агентов доставлено: N», «skills <старый> → <новый>: доставлено». Ошибка линтера — ничего не разложено: исправь и повтори с шага 2.
   Готово: `git -C ~/.config/opencode/office-skills rev-parse --short=8 HEAD` равен sha слияния; `ls ~/.config/opencode/agents` содержит затронутые агенты.
6. **Модель заказчика.** Модели агентов переносятся из прежних файлов доставкой. Если после доставки у агента пропала назначенная заказчиком модель — сообщи PM для заказчика (не правь файл сам).
7. **Подпись.** `task <uuid8> annotate "SIGN methodologist delivered skills@<sha8>: lint ок, права <без изменений | APPROVE security>, затронуто: <агенты, скиллы>"`;
   `task <uuid8> annotate "HANDOFF methodologist -> pm: доставлено; проверить роль <id> на задаче <сценарий>; видимое заказчику изменение: <да/нет>"`.
8. **Контроль эффекта (M3).** Вызвать роль ты не можешь: PM даст ей следующие задачи. На каждом обходе смотри:
   `task role:<id> status:completed end.after:<дата доставки> export | jq -r '.[]|[.uuid[0:8],.gate,(.rework // 0)]|@tsv'`.
   Три задачи роли без повтора той же причины — `task <uuid8> done`. Повтор — новый цикл по скиллу анализа доработок с другой гипотезой (запись `Эффекта нет` в файле анализа).
   Готово: задача M3 закрыта с итогом или заведён новый M0.

## Проверь
- [ ] Линтер и `check_skill.py` зелёные; `model:` нет.
- [ ] Расширение прав — с `APPROVE security`; новые запреты — проба или запись «не проверено».
- [ ] В `main` слито твоей ролью, `office-deliver` отработал, версия доставки = sha `main`.
- [ ] Подпись `SIGN methodologist delivered skills@<sha8>` и информирование PM; контроль эффекта назначен.

## Типичные ошибки
Доставка при красном линтере; слияние чужой ветки без полного diff; расширение прав без `security`; правка `~/.config/opencode/agents` вручную; закрытие M3 сразу после доставки; видимое заказчику изменение без сообщения PM.
