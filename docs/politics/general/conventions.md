# Как устроена среда: роли, пути, команды

Общий договор для всех сотрудников-агентов и для платформы. Если регламент отдела противоречит этому
файлу, прав этот файл; противоречие — задача методологу.

## Роли и отделы

| ID агента | Роль | Отдел (папка в knowledge) |
|---|---|---|
| `pm` | проектный менеджер | `management` |
| `business-analyst` | бизнес-аналитик | `analysis` |
| `data-analyst` | дата-аналитик (продуктовый аналитик) | `analysis` |
| `system-analyst` | системный аналитик | `analysis` |
| `architect` | архитектор | `architecture` |
| `techlead` | техлид (тимлид разработки) | `development` |
| `frontend` | фронтенд-разработчик (React, Rust-клиенты) | `development` |
| `backend` | бэкенд-разработчик (Python) | `development` |
| `data-engineer` | data-инженер (ETL) | `development` |
| `ml-engineer` | ML-разработчик | `development` |
| `tester` | тестировщик | `qa` |
| `ops` | Ops | `operations` |
| `monitoring` | специалист мониторинга | `operations` |
| `security` | кибербез | `security` |
| `methodologist` | методолог | `methodology` |
| `finance` | финансист-экономист | `finance` |
| `meta` | настройка хоста и OpenCode | `meta` |

Бизнес-заказчик — человек. Он пишет PM, а любому сотруднику — напрямую через `@<id>`.

## Рабочее место

Проект OpenChamber `office` — каталог `/home/openchamber/workspaces/office`. Все пути ниже — от него.

Офис (OpenChamber с агентами) стоит на своём сервере отдельно от инфраструктуры. Где он сейчас — `office-env`:
- **`local`** — инфраструктуры ещё нет: репозитории и задачи живут в самом офисе (адреса и команды те же), а `kubectl`,
  `vault`, `kafka`, `product-create` недоступны. Работа по продуктам — только дискавери; первым делом — процесс
  «Подготовка среды» (`processes.md`, раздел 7);
- **`cluster`** — офис подключён к инфраструктуре туннелем: git, Taskwarrior, Vault, Kafka, логи, метрики и кластер —
  там, по адресам кластера (`*.svc.cluster.local`).

| Путь | Репозиторий | Что там |
|---|---|---|
| `spec/` | `spec` | заказы и карточки: `spec/<продукт>/product.md`, папки фич `spec/<продукт>/<ГГГГ-ММ-ДД>-<фича>/`, `spec/<продукт>/incidents/` |
| `arch/` | `arch` | актуальная архитектура: `arch/solution/<продукт>/` (C1–C3), `arch/ops/` (ops-архитектура) |
| `knowledge/` | `knowledge` | база знаний: `knowledge/general/` и папки отделов |
| `skills/` | `skills` | агенты, скиллы, общие правила — рабочая копия методолога |
| `platform/` | `platform` | манифесты и скрипты платформы (ведут Ops и meta) |
| `stacks/` | `stacks` | стеки продуктов: `stacks/<продукт>/pixi.toml` и `pixi.lock` (ведёт Ops) |
| `products/<продукт>/` | `products/<продукт>` | код продукта |

Работающие агенты и скиллы берутся не из `skills/`, а из развёрнутой копии
`~/.config/opencode/office-skills`. Туда они попадают только командой методолога `office-deliver`.

Временные файлы — только в `/tmp`. В репозиториях — только артефакты, без черновиков и мусора.

## Папка фичи в spec

`spec/<продукт>/<ГГГГ-ММ-ДД>-<фича>/` — дата заказа и короткое имя латиницей через дефис.

| Файл | Кто пишет | Что внутри |
|---|---|---|
| `intent.md` | `pm` | заказ своими словами заказчика, цель, затронутые продукты, ограничения, критерии приёмки |
| `product.md` | `business-analyst` (+ раздел данных от `data-analyst`) | карточка фичи: сценарии, истории, юз-кейсы, рынок, ценность, ТЭО |
| `adr.md` | `architect` | архитектурное решение с диаграммой C4 и таблицей согласования |
| `spec.md` | `system-analyst` | спецификация изменений компонентов, контракты, рекомендации к бэклогу |
| `contracts/` | `system-analyst` | OpenAPI и AsyncAPI, если меняются API или события |
| `tasks.md` | `pm` | бэклог: задачи со ссылками на Taskwarrior (короткий UUID) |
| `report.md` | `pm` | приёмка, согласования, отчёт заказчику |

Фича на несколько продуктов лежит в основном продукте; в `intent.md` — список остальных, а их
`product.md` ссылаются на фичу. Файлы, которых фиче не нужно (например, `adr.md` без изменений
архитектуры), не создаются.

## Git

Сервер — `git@git.office.svc.cluster.local` (gitolite). Репозитории: `spec`, `arch`, `knowledge`,
`skills`, `platform`, `stacks`, `products/<продукт>`.

- Читать, переключать ветки, коммитить локально можно обычным `git`.
- Коммит и пуш — только от своей роли: `as-role <моя-роль> git commit …`, `as-role <моя-роль> git push …`.
  Автор коммита и ключ подставляются ролью; прямой `git push` запрещён.
- Код продуктов: `main` сливает только `techlead`; разработчики пушат только свои ветки
  `feature/<фича>-<uuid8>`, `bugfix/<слаг>-<uuid8>`, `hotfix/<слаг>-<uuid8>`; теги релиза `vX.Y.Z` — `ops`.
- `skills`: в `main` пишет только `methodologist`, остальные предлагают изменения веткой
  `proposal/<роль>/<слаг>`.
- `spec`, `arch`, `knowledge`: правки сразу в `main`, каждый в своих файлах и папке своего отдела.
- `stacks`: в `main` пишет только `ops`.
- Сообщение коммита — Conventional Commits по-русски, последней строкой `Task: <uuid8>`.

## Действовать от имени роли: as-role

`as-role <роль> <команда …>` подставляет ключ git роли, автора коммита, доступ к Kubernetes и токен
Vault этой роли. Сотрудник вызывает только `as-role <своя-роль> …` — чужие роли запрещены правилами.

```
as-role backend git push origin feature/search-filters-1a2b3c4d
as-role techlead git push origin main
as-role ops kubectl -n search-prod apply -k deploy/overlays/prod
as-role pm vault kv put secret/incoming/github-token value=@/tmp/value
```

## Таск-трекер: Taskwarrior

Команда `task` — обёртка над Taskwarrior в отдельном контейнере; данные общие для всех.

| Поле | Значения |
|---|---|
| `project` | `<продукт>.<фича>` или `<продукт>.incident` |
| теги | `+feature` `+bug` `+incident` `+discovery` `+delivery` `+ops` `+approval` `+regulation` |
| `role:` | ID исполнителя из таблицы ролей |
| `feature:` | путь папки фичи в spec |
| `gate:` | гейт процесса, к которому относится задача (см. `processes.md`) |
| `rework:` | сколько раз задачу возвращали на доработку; больше 2 — задача методологу |
| `sev:` | `SEV1`…`SEV4` для инцидентов |

```
task add project:search.filters +feature +delivery role:backend feature:spec/search/2026-01-02-filters "Фильтр по жанру в API"
task role:backend status:pending export        # мои задачи в JSON
task <uuid> start                              # взял в работу
task <uuid> annotate "подписано: tester"       # подпись, результат, ссылка
task <uuid> done
```

## Секреты: Vault

Команда `vault` работает через Vault кластера; токен подставляет `as-role`.

| Путь | Кто пишет | Кто читает |
|---|---|---|
| `secret/incoming/*` | `pm` (то, что прислал заказчик) | `ops` |
| `secret/office/*` | `ops` | `ops` |
| `secret/products/<продукт>/stage/*` | `ops` | `ops`, `techlead`, `tester` |
| `secret/products/<продукт>/prod/*` | `ops` | `ops` |
| `secret/data/<продукт>/*` | `ops` | `ops`, `data-analyst`, `data-engineer` |

Секрет никогда не печатается в чат, не попадает в репозитории и в аннотации задач.

## Другие команды

- `kafka <инструмент> <аргументы>` — инструменты Kafka (`topics`, `console-producer`, `console-consumer`)
  внутри брокера: `as-role backend kafka topics --list`.
- `kubectl` — через `as-role`, у каждой роли свои права (stage — `techlead`, всё — `ops`, чтение — `monitoring`, `finance`, `security`).
- `buildctl --addr tcp://buildkitd.infra.svc.cluster.local:1234` — сборка образов в реестр
  `registry.infra.svc.cluster.local:5000` (узел тянет их как `localhost:30500/...`).
- `product-create <продукт>` — `ops`: репозиторий `products/<продукт>` и namespaces `<продукт>-stage`, `<продукт>-prod`.
- `stack <продукт> <команда>` — любая роль: команда в стеке продукта (тулчейн вне базового: Rust, Go, Java…), из своей
  рабочей копии; `stack <продукт> --check` — что развёрнуто. Сам тулчейн не ставится: нет стека — блокер PM.
- `stack-deploy <продукт>` — `ops`: развернуть стек из `main` репозитория `stacks` (`<продукт>/pixi.toml`, `pixi.lock`).
- `host` — серверы по SSH. `ops`: `host -s <сервер> <команда>` — на сервере среды; `host key` — публичный ключ офиса для
  серверов; `host add <имя> <адрес> [польз.] [--password-file <файл формы>]` — записать сервер (с паролем — сначала
  положить ключ офиса, файл удаляется). `meta`: `host <команда>` — на сервере офиса.
- `platform-install <сервер> [--domain <домен>] [--office-domain <домен офиса>]` и `platform-install status <сервер>` —
  `ops`: поставить или обновить инфраструктуру на сервере (в фоне) и посмотреть ход.
- `office-connect <сервер>` — `ops`: подключить офис к готовой инфраструктуре (туннель, ключи ролей, перенос задач, офис
  переходит в режим `cluster`).
- `office-env` — любая роль: режим офиса и сервер инфраструктуры (без секретов).
- `llm-usage` — расход подписки моделей (OpenCode Go): доли окна 5 ч, недели и месяца; для аудита и согласований.
- `office-deliver` — только `methodologist`: развернуть `main` репозитория `skills` в среду агентов.

## Наблюдаемость

- Логи всех подов — VictoriaLogs: `http://victoria-logs.observability.svc.cluster.local:9428` (LogsQL).
- Метрики — VictoriaMetrics: `http://victoria-metrics.observability.svc.cluster.local:8428` (PromQL).
- Сервисы пишут JSON-логи в stdout, отдают `/metrics`, пробы `/readyz` и `/startz`.

## Адреса для людей

Через вход кластера по HTTPS, за Authelia: `auth.<домен>`, `logs.<домен>`, `metrics.<домен>`,
`vault.<домен>`, stage продуктов — `<продукт>-stage.<домен>`. Локальный стенд: домен `localtest.me`,
порт 8443.
