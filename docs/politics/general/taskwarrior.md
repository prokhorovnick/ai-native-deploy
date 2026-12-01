# Taskwarrior: жизненный цикл задач

Taskwarrior — единственный источник правды о том, **кто что делает и на каком гейте**. Артефакты лежат в
репозиториях, состояние работ — здесь. Поля и теги — из `conventions.md`; процессы и гейты — `processes.md`.
Данные общие для всех ролей: чужие задачи не меняй, кроме передачи по правилам ниже.

## 1. Основные правила

1. Любая работа — задача. Нет задачи — нет работы (кроме ответа на вопрос).
2. Ссылайся на задачу только **коротким UUID** (`uuid8`, первые 8 символов). Числовые ID нестабильны: не
   используй их в аннотациях, коммитах, `tasks.md`.
3. Один исполнитель в `role:` в момент времени. Передача — смена `role:` и `gate:` (раздел 5).
4. Каждый коммит несёт `Task: <uuid8>` последней строкой. Ветка заканчивается на `-<uuid8>`.
5. В аннотациях и описаниях — никаких секретов, токенов, ПДн. Только пути в Vault и `uuid8`.
6. Не удаляй задачи. Закрывай `done` с аннотацией. Ошибочно созданную дубль-задачу можно `delete`, предварительно
   аннотировав причину.
7. Расширения договора — только те, что перечислены в разделе 2.

## 2. Поля

| Поле | Значения |
|---|---|
| `project` | `<продукт>.<фича>` (slug фичи без даты) или `<продукт>.incident`; баг вне известной фичи — `<продукт>.bugs` |
| теги договора | `+feature` `+bug` `+incident` `+discovery` `+delivery` `+ops` `+approval` `+regulation` |
| `role:` | ID исполнителя из таблицы ролей |
| `feature:` | путь папки фичи, например `spec/search/2026-01-02-filters`; у инцидента — путь файла postmortem, когда он есть |
| `gate:` | ID гейта (`D0`…`D4`, `L0`…`L7`, `O1`…`O4`, `B0`/`B1`, `I0`…`I5`, `M0`…`M3`) |
| `rework:` | число возвратов на доработку (если пусто — 0); **> 2 → задача методологу** |
| `sev:` | `SEV1`…`SEV4`, только у инцидентов |

Дополнения (не меняют договор; методолог подтверждает их в `conventions.md`): теги `+fix_later` (Minor/Normal дефект
оставлен по согласию PM), `+blocker` `+critical` `+normal` `+minor` (severity бага); встроенное поле `priority:`
`H|M|L` (приоритет назначает PM); `depends:` для порядка; `wait:` не используем.

`gate:` — гейт, который задача проходит сейчас. Задача создаётся на гейте, где ей нужен исполнитель. Закрыл гейт —
ставишь следующий. Слова вроде `signed` или `review` в `gate:` не пишем: подпись — аннотация (раздел 6).

## 3. Создать задачу и получить `uuid8`

```
U=$(task rc.verbose=new-uuid add project:search.filters +feature +delivery role:techlead gate:L0 \
      feature:spec/search/2026-01-02-filters "Фильтр по жанру в API" \
    | grep -oE '[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}' | head -1)
U8=${U:0:8}; echo $U8
```

Описание — одна строка по-русски, глагол в начале, до 80 символов, без секретов.
Порядок: `task add … depends:<полный UUID предыдущей>` (для `depends:` бери полный UUID:
`task <uuid8> export | jq -r '.[0].uuid'`). Готовые к работе (не заблокированные) задачи видит фильтр `+READY`.

## 4. Мои задачи и поиск

```
task role:<моя-роль> +READY export | jq -r '.[]|[.uuid[0:8],.gate,.project,.description]|@tsv'   # что делать
task <uuid8> info                                          # вся история: поля, аннотации
task project:search.filters export                         # состояние фичи
task +incident status:pending export                       # открытые инциденты
task +approval role:security +READY export                 # мои запросы на согласование
task rework.above:2 status:pending export                  # доработки > 2 (методолог)
task +bug +READY -tester export                            # баги в очереди (PM)
```

Начал работу — `task <uuid8> start`; закончил шаг — аннотация и передача (раздел 5) либо `task <uuid8> done`.

## 5. Передача задачи

Одна команда меняет исполнителя и гейт, вторая записывает, что передано и где лежит:

```
task <uuid8> modify role:tester gate:L2
task <uuid8> annotate "HANDOFF backend -> tester: ветка feature/filters-1a2b3c4d, sha 9f8e7d6c, карточка ревью выше"
```

После передачи верни результат тому, кто тебя вызвал (PM или техлид). Следующего будит PM (дискавери, Ops, инциденты)
или техлид (разработка, тест); сам других не вызывай.

## 6. Аннотации: словарь

Префикс в верхнем регистре — машинно ищется: `task <uuid8> info | grep '^ *.*SIGN'`. Не меняй формат.

| Префикс | Кто | Формат | Смысл |
|---|---|---|---|
| `HANDOFF` | любой | `HANDOFF <от> -> <кому>: <что и где>` | передача |
| `ASSUMPTION` | `pm`, исполнители | `ASSUMPTION: <допущение>` | работа по допущению без ответа заказчика |
| `Review:` | разработчик | `Review: Задача …; Описание …; QA Notes: …; DB Notes: …` | карточка ревью (L1) |
| `SIGN` | владелец гейта | `SIGN <роль> <что> <sha8>: <факт, путь отчёта>` | подпись, закрытие гейта |
| `APPROVE` | согласующий | `APPROVE <роль>: <что проверено, ссылка>` | согласие |
| `APPROVE-WITH-CONDITIONS` | согласующий | `APPROVE-WITH-CONDITIONS <роль>: <условия по пунктам>` | согласие с условиями |
| `REJECT` | вернувший | `REJECT <роль>: <1. пункт DoD или критерий; 2. доказательство; 3. что исправить>` | мотивированный отказ |
| `PASSPORT` | `techlead` | `PASSPORT v<X.Y.Z>; sha <sha8>; сервисы <…>; установка <команда>; откат <команда>; интеграции <…>; миграции <…>; секреты <пути Vault>; отв. techlead` | паспорт релиза (L4) |
| `DEPLOYED` | `ops` | `DEPLOYED v<X.Y.Z> <sha8> <время UTC>: <проверки>` | выкатка (L6) |
| `ADR-NOT-NEEDED` | `architect` | `ADR-NOT-NEEDED: <причина>` | решение «ADR не требуется» (D2) |
| `STAGE` | `techlead` | `STAGE <ветка> <sha8> <время>` | на stage стоит ветка для проверки |
| `COORD` | `monitoring`, `pm` | `COORD -> <роль>` | кто координирует инцидент |
| `CLOSE` | `pm`, `tester` | `CLOSE <код>: <комментарий>` | код закрытия: инцидент — `fixed` `workaround` `self-healed` `not-confirmed` `duplicate`; баг — `not-reproduced` `duplicate` `not-a-bug` `spec-gap` |
| `NO-REPLY` | `pm` | `NO-REPLY <роль>` | консультируемая роль не ответила после двух вызовов |

### Подпись тестировщика (L2)

```
# подписал: sha — HEAD ветки на момент проверки
task <uuid8> annotate "SIGN tester 9f8e7d6c: прогон зелёный, дефектов Blocker/Critical/Normal нет, отчёт products/search/tests/e2e/reports/2026-01-05-1a2b3c4d.md"
task <uuid8> modify role:techlead gate:L3

# не подписал
n=$(task <uuid8> export | jq '.[0].rework // 0')
task <uuid8> annotate "REJECT tester: 1. критерий «фильтр по жанру» из tasks.md не выполнен; 2. GET /search?genre=rock → 500, лог VictoriaLogs <запрос>; 3. обработать пустой жанр, добавить тест"
task <uuid8> modify rework:$((n+1)) role:backend gate:L1
```

Подпись относится к конкретному `sha8`; новый коммит в ветку отменяет её — техлид сверяет `git rev-parse --short=8 HEAD` ветки и `sha8` в `SIGN`.

### Подпись техлида (L3, L4)

```
# L3: после проверки diff и слияния
as-role techlead git merge --squash feature/filters-1a2b3c4d && as-role techlead git commit -m "feat(search): фильтр по жанру" -m "Task: 1a2b3c4d"
as-role techlead git push origin main
task <uuid8> annotate "SIGN techlead merged $(git rev-parse --short=8 HEAD): ревью закрыто, squash в main"
task <uuid8> done

# L4: подпись фичи в релиз и паспорт
task <релиз-uuid8> annotate "SIGN techlead release v1.4.0 <sha8>: регресс 100% новых, 97% общих; смоук tester подписал"
task <релиз-uuid8> annotate "PASSPORT v1.4.0; sha <sha8>; сервисы search-api; установка kubectl -n search-prod apply -k deploy/overlays/prod; откат kubectl -n search-prod rollout undo deploy/search-api; интеграции topic search.events; миграции нет; секреты secret/products/search/prod/db; отв. techlead"
task <релиз-uuid8> modify role:pm gate:L5
```

Если не слил: `REJECT techlead: …`, `rework:+1`, `role:` разработчика, `gate:L1`.

### Вердикт согласующего (D2, D3, O2)

```
task <uuid8> annotate "APPROVE security: чек-лист ADR 1–10 пройден, секреты в Vault secret/products/search/stage/db"
task <uuid8> done
# отказ — задача остаётся, возвращается автору артефакта
n=$(task <uuid8> export | jq '.[0].rework // 0')
task <uuid8> annotate "REJECT finance: 1. в adr.md нет раздела стоимости; 2. разделы «Решение», «Риски» без цифр; 3. добавить requests ЦП/ОЗУ/диск и расход токенов"
task <uuid8> modify rework:$((n+1)) role:architect
# автор исправил → возвращает согласующему
task <uuid8> annotate "HANDOFF architect -> finance: раздел стоимости добавлен, adr.md@<sha8>"
task <uuid8> modify role:finance
```

## 7. Rework

- `rework` растёт на **той задаче**, которую вернули. Возвращает тот, кто стоит на гейте и отказывает:
  `tester` (L2), `techlead` (L3, L0), `pm` (L5, O3, D1, D4), согласующий (D2, D3, O2), заказчик через PM (O4).
- Закрытую задачу возвращай так: `task <uuid8> modify status:pending role:<исполнитель> gate:<ID> rework:<n+1>`.
- Увеличил до **3 и больше** — в ту же минуту заведи задачу методологу (если на этот `uuid8` её ещё нет:
  `task +regulation role:methodologist status:pending export | jq -r '.[].description' | grep <uuid8>`):

```
task add project:search.filters +regulation role:methodologist gate:M0 feature:spec/search/2026-01-02-filters \
  "Анализ доработок: задача <uuid8> возвращена $((n+1)) раз, роль backend"
```

  Работу по исходной задаче не останавливай. PM при обходе проверяет `task rework.above:2 status:pending`.
- `rework` не сбрасывается. Метрики First Pass Yield и число доработок считаются по нему.

## 8. Жизненный цикл по процессам: кто заводит и что

PM заводит задачи на каждом шаге, кроме отмеченных. `depends:` — порядок. Все примеры — с `feature:` фичи.

### Дискавери

| Задача | Теги | Заводит | `role:` / `gate:` | Закрывает |
|---|---|---|---|---|
| Подтверждение intent | `+feature +discovery` | `pm` | `pm` / D0 | `pm` после фразы заказчика |
| Карточка фичи | `+feature +discovery` | `pm` | `business-analyst` / D1 | `business-analyst` |
| Раздел «Данные» | `+feature +discovery` | `pm` | `data-analyst` / D1 | `data-analyst` |
| Консультация по ТЭО (необязательная) | `+discovery +approval` | `pm` | `finance` / D1 | `finance` |
| ADR | `+feature +discovery` | `pm` | `architect` / D2 | `architect` после 4 согласований |
| Согласование ADR ×4 | `+discovery +approval` | `architect` | `techlead`, `ops`, `security`, `finance` / D2 | согласующий (`APPROVE…`) |
| Спецификация | `+feature +discovery` | `pm` | `system-analyst` / D3 | `system-analyst` |
| Проверка спецификации ×2 | `+discovery +approval` | `system-analyst` | `tester` (тестируемость), `architect` (соответствие ADR) / D3 | они |
| Бэклог | `+feature +discovery` | `pm` | `pm` / D4 | `pm` |

Пример (PM, после интервью): D1 → D2 → D3 → D4 заведены сразу с `depends:`; D0 не блокирует D1 (работа по допущениям).

### Деливери

| Задача | Теги | Заводит | `role:` / `gate:` | Закрывает |
|---|---|---|---|---|
| Задача разработки (из `tasks.md`) | `+feature +delivery` | `pm` (D4) | `techlead` / L0 → разработчик / L1 → `tester` / L2 → `techlead` / L3 | `techlead` после слияния |
| Релиз фичи | `+feature +delivery` | `pm` (D4), `depends:` все задачи разработки | `techlead` / L4 → `pm` / L5 | `pm` после приёмки |
| Новый продукт | `+ops` | `pm` (D4) | `ops` / L0 | `ops` |
| Стек продукта (тулчейн вне базового, по ADR §5.6) | `+ops` | `pm` (D4) | `ops` / L0 | `ops` после `SIGN ops stack` |

Дефект при проверке — не отдельный процесс: тестировщик заводит `+bug` задачи на каждый дефект
(`discovered while testing <uuid8>`), `REJECT` ставит на самой задаче.

### Баг

| Задача | Теги | Заводит | `role:` / `gate:` | Закрывает |
|---|---|---|---|---|
| Баг | `+bug +delivery` + severity | `tester` (после воспроизведения) | `techlead` / B1 → разработчик / L1 → `tester` / L2 → `techlead` / L3 → … | `techlead` после L3; приёмка и выкатка — релиз-задачей |
| Релиз бага | `+bug +delivery` | `techlead` (L4, может объединить несколько) | `pm` / L5 | `pm` |

### Ops

| Задача | Теги | Заводит | `role:` / `gate:` | Закрывает |
|---|---|---|---|---|
| Выкатка | `+feature +ops` | `pm` (после L5) | `ops` / L6 | `ops` после `DEPLOYED` |
| Пост-деплой проверка | `+feature +ops` | `pm` (после `DEPLOYED`) | `monitoring` / L7 | `monitoring` после `SIGN monitoring healthy` |
| Перенос в `arch` | `+feature +ops` | `pm` (параллельно L7) | `architect` / O1 и `ops` / O1 | исполнитель |
| Согласование ×5 | `+feature +ops +approval` | `pm` (после L7 и O1) | `architect`, `security`, `ops`, `monitoring`, `finance` / O2 | согласующий |
| Итоговая приёмка и отчёт | `+feature +ops` | `pm` | `pm` / O3 → O4 | `pm` после фразы заказчика |

### Инцидент

| Задача | Теги | Заводит | `role:` / `gate:` | Закрывает |
|---|---|---|---|---|
| Инцидент | `+incident`, `sev:SEV<N>`, project `<продукт>.incident` | `monitoring` (после I0) | `pm` / I1 | `pm` с `CLOSE <код>` |
| Восстановление | `+incident +ops` | `pm` | `ops` / I2 | `ops` |
| Хотфикс | `+incident +bug +delivery` | `pm` | `techlead` / B1 → L1 … | как в «Баге» |
| Подтверждение восстановления | `+incident` | `pm` | `monitoring` / I3 | `monitoring` |
| Postmortem | `+incident` | `monitoring` | `monitoring` / I4 (подзадача `ops`) | `pm` после проверки |
| Меры | `+incident +delivery`/`+ops` | `pm` | исполнитель / L1 или L6 | исполнитель |

Пример (монитор, обход):

```
task add project:search.incident +incident sev:SEV2 role:pm gate:I1 feature:spec/search/incidents "search-api: 5xx 38% с 14:05 UTC, prod"
task <uuid8> annotate "Время начала 14:05 UTC; сервис search-api, prod; влияние: 38% 5xx за 5 мин против 0.2% неделей раньше; запрос VM: …; последний релиз v1.4.0 (13:50 UTC)"
```

### Изменение регламентов

| Задача | Теги | Заводит | `role:` / `gate:` | Закрывает |
|---|---|---|---|---|
| Анализ доработок | `+regulation` | вернувший задачу (rework ≥ 3), `pm`, любая роль при противоречии регламентов | `methodologist` / M0 | `methodologist` |
| Обновление регламента | `+regulation` | `methodologist` | роль-владелец / M1 | роль-владелец |
| Изменение агента, скилла, прав | `+regulation` | `methodologist` | `methodologist` / M2 → M3 | `methodologist` после доставки |

### Финансы и доступы

| Задача | Теги | Заводит | `role:` / `gate:` | Закрывает |
|---|---|---|---|---|
| Расширение ресурсов | `+ops +approval` | `pm` | `finance` → после согласования `ops` | `ops` |
| Результат аудита | `+ops` | `finance` (после записи `knowledge/finance/audits/<дата>.md`) | `pm` | `pm` |
| Наблюдение без влияния | `+ops` | `monitoring` | `pm` | `pm` |
| Доступ, репозиторий, учётка | `+ops` | `pm` | `ops` | `ops` |

## 9. Проверить на стенде (этап приёмки платформы)

Команды написаны по документации Taskwarrior 3.x и не прогонялись на стенде: `rc.verbose=new-uuid`, фильтры
`+READY`, `rework.above:2`, возврат закрытой задачи `modify status:pending`, `depends:` с полным UUID. Расхождение с
обёрткой `task` — задача методологу, не повод обходить правила.
