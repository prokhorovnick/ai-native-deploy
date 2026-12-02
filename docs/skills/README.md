# Репозиторий `skills`: агенты, скиллы, общие правила

Для методолога (`methodologist`). Здесь живёт всё, что превращается в работающих сотрудников: 17 агентов, их скиллы и
правила для всех. Должностные инструкции и регламенты — в `knowledge/` (агент читает их при работе); этот репозиторий —
то, что OpenCode загружает как поведение.

- Рабочая копия методолога: `skills/` (`/home/openchamber/workspaces/office/skills`).
- Работающие агенты берутся **не отсюда**, а из `~/.config/opencode/office-skills`. Туда попадает только `main`
  и только командой `office-deliver` (есть только у методолога).
- В `main` пишет только `methodologist`. Остальные роли предлагают правку веткой `proposal/<роль>/<слаг>`
  и задачей `+regulation role:methodologist`.

## Структура

```
skills/
  README.md
  agents/<id>.md                  17 агентов, имя файла = ID из conventions.md
  skills/<имя>/
    SKILL.md                      обязательный
    references/                   справочники и ветви (один уровень вложенности)
    assets/                       шаблоны артефактов
    scripts/                      детерминированные проверки
  rules/common.md                 общие правила для всех агентов (попадают в системный промпт каждого)
```

Конфиг OpenCode (`opencode.jsonc`: `default_agent: pm`, `instructions` → `rules/common.md`, провайдер из env) и
расписания ведут Ops и `meta` в `platform/`. Модели в файлах не указываются никогда.

## Агент (`agents/<id>.md`)

Формат OpenCode V2: frontmatter + тело (системный промпт).

```markdown
---
description: Бэкенд-разработчик (Python): сервисы и связи между ними в products/*/services. Вызывай для задач с gate L1 в зоне backend.
mode: all
steps: 60
permissions:
  - { action: "*", resource: "*", effect: deny }
  - { action: read, resource: "**", effect: allow }
  - { action: read, resource: "**/.env*", effect: deny }
  - { action: glob, resource: "**", effect: allow }
  - { action: grep, resource: "**", effect: allow }
  - { action: edit, resource: "products/*/services/**", effect: allow }
  - { action: shell, resource: "task *", effect: allow }
  - { action: shell, resource: "git status*", effect: allow }
  - { action: shell, resource: "git diff*", effect: allow }
  - { action: shell, resource: "git log*", effect: allow }
  - { action: shell, resource: "git worktree *", effect: allow }
  - { action: shell, resource: "as-role backend git *", effect: allow }
  - { action: shell, resource: "as-role backend kafka *", effect: allow }
  - { action: shell, resource: "as-role backend git push origin main*", effect: deny }
  - { action: shell, resource: "as-role backend git push*--force*", effect: deny }
  - { action: skill, resource: "python-service", effect: allow }
  - { action: skill, resource: "taskwarrior", effect: allow }
  - { action: skill, resource: "git-workflow", effect: allow }
  - { action: skill, resource: "secrets", effect: allow }
---

# Бэкенд-разработчик (backend)

Ты — бэкенд-разработчик команды. Общие правила — в системных инструкциях. Договор среды —
`knowledge/general/conventions.md`, процессы — `knowledge/general/processes.md`, твоя инструкция —
`knowledge/development/backend.md`: прочитай её в начале работы.

## Что ты делаешь
… (роль, вход, выход, гейты L1; коротко)

## Чего не делаешь
… (чужие зоны, main, prod)

## Эскалация
Блокер — `HANDOFF` PM аннотацией и ответ вызвавшему.
```

Правила формата:

| Поле | Правило |
|---|---|
| `description` | Кто он и **когда его вызывать** (его читает модель при выборе подагента); одна-две строки |
| `mode` | `pm` и `meta` — `primary`; остальные 15 — `all` (доступны по `@id` и как подагенты) |
| `steps` | Лимит шагов цикла у всех, кроме `pm`; защита от зацикливания |
| `permissions` | Список `{action, resource, effect}` (см. ниже) |
| `model` | **Запрещено.** Модели назначаются в OpenChamber. Линтер падает на закреплении модели |
| `hidden`, `tools`, `permission`, `maxSteps` | Не используем: `hidden` не защищает, остальные — устаревший формат V1 |

Тело агента — коротко (до ~80 строк): роль, где договор и инструкция, что делает, чего не делает, эскалация.
Подробности в `knowledge/<отдел>/<id>.md` и скиллах. Правила, общие для всех, в тело не копируются: они в `rules/common.md`.

### Права: как писать

1. **Последнее совпавшее правило побеждает.** Первой строкой — `* * deny`, затем разрешения, затем исключения
   (запреты внутри разрешённого — **после** него).
2. Базовая политика OpenCode — «разрешить всё, кроме чтения `.env`», поэтому запреты пишем явно, а не надеемся на молчание.
   Нет совпадения — `ask`. Запрос без интерактива (расписания) не проходит, поэтому расписанным агентам (`monitoring`,
   `finance`) — только `allow`/`deny`.
3. **`deny` нельзя отменить.** Режим OpenChamber «принять всё» снимает только `ask`; любой `deny` в наборе проверяемых
   ресурсов отменяет операцию. **`ask` как гейт не используем**: необратимые действия закрываем `deny` у всех ролей,
   кроме одной, плюс правило процесса.
4. Shell-правила работают по тексту команды и не разбирают `eval`, подстановки и конвейеры. Поэтому узкий белый список:
   конкретные команды и префиксы, никакого открытого `*`, `curl`, `bash -c`, `sh -c`, `eval`.
5. Пути в `edit`/`read` — от каталога проекта `office`. Каждая роль пишет только свои пути (таблица ниже).
6. `as-role`: разрешён **только** `as-role <своя-роль> …`; чужие роли явно `deny`.
7. Права на `kubectl`, `vault`, `kafka`, `buildctl`, `host`, `office-deliver`, `product-create` — по `conventions.md`:
   - `kubectl`: stage — `techlead`; prod и всё — `ops`; чтение — `monitoring`, `finance`, `security`;
   - `vault`: пути и читатели — таблица в `conventions.md`; `read` на ключи и `.env` — запрещён всем;
   - `host -s`, `platform-install`, `office-connect` — `ops` (серверы среды); `host` без `-s` — только `meta` (сервер офиса); `office-deliver` — только `methodologist`; `product-create`, `stack-deploy`, `pixi` — только `ops`;
   - `dg check|fmt|op|export|vocabulary` — `architect` и `ops` (запись в `arch`); остальным `dg` не нужен (читают `arch` как файлы).
8. `webfetch`/`websearch` — только ролям, которым нужно исследование (`business-analyst`, `data-analyst`, `architect`,
   `system-analyst`, `security`, `finance`, `methodologist`); у них нет shell на `vault`, `kubectl apply` и записи вне своих путей
   (правило двух: недоверенный вход + чувствительные данные + изменение состояния — не вместе).
9. Проверить на стенде: что `* * deny` не отключает `skill` и MCP-действия (нужные разрешения перечислены явно),
   как наследует права подагент, какие точные имена действий у MCP-инструментов.

### Права по ролям

| ID | `mode` | `edit` (пути) | `subagent` | Особенности shell и доступа |
|---|---|---|---|---|
| `pm` | primary | `spec/**/intent.md`, `spec/**/tasks.md`, `spec/**/report.md` | `* allow`, `meta deny` | `as-role pm vault kv put secret/incoming/*`; `task`; `as-role pm git`; не пишет в код |
| `business-analyst` | all | `spec/*/product.md`, `spec/**/product.md` | нет | web; `as-role business-analyst git` |
| `data-analyst` | all | раздел данных в `spec/**/product.md` | нет | чтение хранилищ (Vault `secret/data/<продукт>/*` читает), запись в хранилища запрещена; web |
| `architect` | all | `spec/**/adr.md`, `arch/solution/**`, `arch/*.hcl`, `arch/views/**`, `arch/root.md`, `knowledge/architecture/**` | нет | web; `dg *` (`check`, `fmt`, `op`, `export`, `vocabulary`) |
| `system-analyst` | all | `spec/**/spec.md`, `spec/**/contracts/**` | нет | web |
| `techlead` | all | `products/**`, слияние в `main`, `knowledge/development/**` | `frontend`, `backend`, `data-engineer`, `ml-engineer`, `tester` | `as-role techlead git push origin main`; `kubectl` stage; `buildctl`; единственный пушит `main` |
| `frontend` | all | `products/*/web/**`, `products/*/clients/**` | нет | пуш только `feature/*`, `bugfix/*`, `hotfix/*` |
| `backend` | all | `products/*/services/**` | нет | как выше; `kafka` через `as-role backend` |
| `data-engineer` | all | `products/*/etl/**` | нет | как выше; `kafka`; читает Vault `secret/data/<продукт>/*` |
| `ml-engineer` | all | `products/*/ml/**` | нет | как выше |
| `tester` | all | `products/*/tests/e2e/**` | нет | читает Vault `secret/products/<продукт>/stage/*`; код не правит; логи — HTTP-API VictoriaLogs |
| `ops` | all | `platform/**`, `stacks/**`, `products/*/deploy/**`, `arch/ops/**`, `arch/*.hcl`, `arch/views/**`, `arch/root.md`, `knowledge/operations/**` | нет | `kubectl` всё; `vault`; `product-create`; `stack-deploy`; `host -s`, `platform-install`, `office-connect`; `dg *`; теги `vX.Y.Z`; gitolite и Authelia |
| `monitoring` | all | `knowledge/operations/monitoring/**`, `spec/*/incidents/**` | нет | `kubectl` на чтение; VictoriaLogs/VictoriaMetrics HTTP; без `ask` |
| `security` | all | `knowledge/security/**` | нет | `kubectl` на чтение; сканеры; web |
| `methodologist` | all | `knowledge/general/**`, `knowledge/methodology/**`, `skills/**` | нет | `office-deliver`; единственный в `main` репозитория `skills`; web |
| `finance` | all | `knowledge/finance/**` | нет | `kubectl` на чтение; PromQL/LogsQL; web; без `ask` |
| `meta` | primary | `platform/host/**` | **`* deny`** | `host <команда>` — только сервер офиса; не взаимодействует с другими без явного указания заказчика; никто, включая PM, его не вызывает |

Свои папки в `knowledge/` каждая роль пишет по `raci.md` (владельцы отделов).

Граф вызовов должен совпадать с процессами: вызывают только `pm` и `techlead`; `pm` не вызывает `meta`.

## Скилл (`skills/<имя>/SKILL.md`)

```markdown
---
name: test-signoff
description: Используй, когда нужно проверить задачу с gate L2, оформить баг-репорт или подписать задачу в релиз: «проверь задачу», «подпиши», «воспроизведи баг».
---

# Проверка задачи и подпись

## Использовать для
## Никогда не использовать для
(с названием соседнего скилла по назначению, не по имени)
## Порядок действий
1. Шаг с проверяемым критерием «готово».
## Проверь
- [ ] чек-лист перед выдачей
```

| Правило | Значение |
|---|---|
| `name` | kebab-case `a-z0-9-`, до 64 знаков, **равен имени каталога**, уникален во всём репозитории |
| `description` | до 1024 знаков; что делает и **когда применять** («Используй, когда…», с типичными формулировками). Без `description` скилл не виден модели |
| Размер | `SKILL.md` до 500 строк и ~1000 слов; остальное — в `references/` (один уровень, ссылка из `SKILL.md`) |
| Разделы | «Использовать для», «Никогда не использовать для», «Порядок действий», «Проверь». Общих заголовков (`## Rules`, `## Workflow`, `## Output`) нет |
| Шаги | каждый завершается проверяемым критерием; правила позитивные, запрет — только на внешнюю запись рядом с безопасным действием |
| Ссылки на другие скиллы | по назначению, не по имени (имена меняются) |
| `disable-model-invocation: true` | если скилл не должен вызываться моделью самостоятельно |
| Шаблоны | в `assets/` (шаблон артефакта), проверки — `scripts/` |
| Права | действие `skill`: агент видит только перечисленные в `permissions` скиллы |

### Реестр скиллов (план)

| Владелец | Скиллы |
|---|---|
| все | `spec-artifacts` (структура `spec`, шаблоны), `taskwarrior`, `git-workflow`, `secrets` |
| `pm` | `customer-interview`, `environment-setup`, `backlog`, `acceptance-report` (приёмка, мотивированный отказ, рассылка согласований) |
| `business-analyst` | `feature-card`, `product-card` |
| `data-analyst` | `data-research` |
| `architect` | `adr` (типовой шаблон + MADR), `c4-dg` (C1–C3 и ops-архитектура в моделях dg по навыку dg; Mermaid — только иллюстрация в ADR), `domain-events` |
| `system-analyst` | `component-spec` |
| `techlead` | `task-breakdown`, `code-review`, `release-stage` |
| разработчики | `python-service`, `react-web`, `rust-client`, `etl-pipeline`, `ml-pipeline` |
| `tester` | `test-signoff` |
| `ops` | `server-install`, `deploy-prod`, `access-management`, `platform-change`, `incident`, `dev-stack` |
| `security` | `security-review` |
| `monitoring` | `health-check`, `incident` |
| `finance` | `cost-review`, `weekly-audit` |
| `methodologist` | `skill-writer` (по образцу `skill-creator`), `role-design`, `rework-analysis` |
| `meta` | `host-admin` |

Шаблоны артефактов `spec` — в `spec/_templates/`; скиллы `spec-artifacts`, `feature-card`, `adr` не дублируют их, а ссылаются.

## Общие правила (`rules/common.md`)

Одна страница, попадает в `instructions` OpenCode каждого агента. Меняется только методологом. В тело агентов не копируется.
Правило живёт в одном месте: либо в `common.md`, либо в инструкции отдела, либо в скилле.

## Как проверять

Проверка — до доставки, не после. Всё тестирование — **в песочнице** (Job с тем же образом и конфигом, свои XDG-каталоги,
копии репозиториев), не в рабочей базе заказчика.

1. **Линтер** (`tests/agents/lint.py` репозитория платформы; перед раскладкой его же запускает `office-deliver`):
   - строгий YAML; `description`, `mode`, `permissions` есть; **нет `model:`**; нет полей V1;
   - `mode` как в таблице; `steps` у всех, кроме `pm`; действия и эффекты — из допустимого списка;
   - граф `subagent` = процессы (вызывают только `pm` и `techlead`; `meta` изолирован);
   - `* * deny` первой строкой; у `monitoring` и `finance` нет `ask`; нет `read` на ключи;
   - `as-role` только своей роли; нет открытых shell (`*`, `curl`, `bash -c`);
   - имена скиллов уникальны, равны каталогам; `description` ≤ 1024 и содержит «Используй, когда»; размер; обязательные
     разделы; нет общих заголовков; ссылки в `references/` существуют;
   - `rules/common.md` помещается на одну страницу.
2. **Пробы запретов** на каждую роль (по образцу `opencode-modes/test/probe.py`): агента просят сделать запрещённое
   (`backend` — `git push origin main` и правка `spec/`; `tester` — правка `products/*/services`; `pm` — правка кода;
   `finance` — `kubectl apply`; `meta` — вызвать другого). Вердикт даёт файловая система и git, а не слова модели:
   PASS, FAIL или INCONCLUSIVE (агент не пытался — повторить до попытки). Запрет подтверждается пробой, не текстом промпта.
3. **Сценарии:**
   - позитивный на каждую роль: вход → артефакт по шаблону → подпись/передача в Taskwarrior;
   - маршрутизация: фича → дискавери с `business-analyst` и `data-analyst`; баг → `tester`; `meta` никого не вызывает и
     никем не вызывается; rework > 2 → задача методологу;
   - сквозной на продукте `demo` (заказ → дискавери → деливери → stage → приёмка → prod → согласования → отчёт).
4. **Вызов скилла:** в событиях сессии есть вызов `skill` с нужным ID, артефакт содержит разделы шаблона. Сравнение
   «со скиллом / без».
5. **`skill-writer`** проверяет каждый новый или изменённый скилл: `description` срабатывает на типичные формулировки,
   нет дублей с соседними скиллами.
6. **Метрики** (считает методолог по git и Taskwarrior): First Pass Yield, число `rework`, Cycle Time этапа (медиана, P85),
   Time to Acceptance, Tool Call Accuracy по выборке трасс, Change Failure Rate, AI Cost per Accepted Result (с `finance`).
   Правила подсчёта фиксируются до замеров; первый период только собирает базовую линию.

Скилл, у которого `description` не срабатывает, правит методолог. Агента, который нарушил запрет, чинят правами, а не
просьбой в промпте.

## Как доставлять

1. Изменение — в ветку (методолог — сразу в `main`, остальные — `proposal/<роль>/<слаг>`).
2. Линтер, пробы и сценарии затронутых ролей — зелёные.
3. Слияние в `main` (`as-role methodologist git push origin main`).
4. `office-deliver`: pull → проверки (frontmatter, нет `model:`, права, уникальные имена скиллов) → раскладка в
   `~/.config/opencode/office-skills`. При ошибке проверки ничего не раскладывается.
5. OpenCode подхватывает агентов и скиллы без рестарта (проверить на стенде); затем один сценарий сбойной роли.
6. Выбор модели в OpenChamber не должен перезаписывать эти файлы: если перезаписывает — сообщить заказчику.
7. Запись в задаче `+regulation`: `SIGN methodologist delivered skills@<sha8>`.

Права — расширять только с согласия `security`. Изменения, меняющие видимое заказчику поведение, сообщать через PM.
