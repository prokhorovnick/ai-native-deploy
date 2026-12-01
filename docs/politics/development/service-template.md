# Структура репозитория продукта и шаблон компонента

Владелец: `techlead` · Обновлено: 2026-11-29 · Применяется: `techlead` (каркас, `deploy/`), разработчики (свои каталоги), `tester` (`tests/e2e/`), `ops` (prod-оверлей)

## Назначение
Одинаковое расположение файлов во всех продуктах: роль знает, где её каталог, ревью — что искать, Ops — как выкатывать.

## Структура `products/<продукт>/`

```
products/<продукт>/
  README.md                    назначение продукта, как запустить и проверить, ссылки на spec/ и arch/        techlead
  Makefile                     общий: test, lint, build по всем компонентам                                  techlead
  .gitignore                   .worktrees/ .venv/ node_modules/ target/ dist/ __pycache__/ .env*             techlead
  services/<сервис>/           Python-сервис                                                                 backend
  web/                         React-приложение                                                              frontend
  clients/<клиент>/            клиентское приложение на Rust                                                 frontend
  etl/<конвейер>/              ETL-конвейер                                                                  data-engineer
  ml/<модель>/                 обучение и артефакты модели                                                   ml-engineer
  tests/e2e/                   сквозные тесты и отчёты проверки                                              tester
    conftest.py  pyproject.toml  uv.lock  tests/  reports/<ГГГГ-ММ-ДД>-<uuid8>.md
  deploy/                      манифесты kustomize                                                           techlead (prod-оверлей — предложение Ops)
    base/<компонент>/          deployment.yaml  service.yaml  kustomization.yaml
    overlays/stage/            kustomization.yaml (namespace <продукт>-stage, images, patches)
    overlays/prod/             kustomization.yaml (namespace <продукт>-prod)
```

Нужных компоненту каталогов достаточно: нет ML — нет `ml/`. Пустых каталогов и «на вырост» не создаём. Первый пуш в пустой
репозиторий, каркас и `deploy/` делает `techlead` (скилл `task-breakdown`), код компонентов — разработчики в своих ветках.

## Единый интерфейс компонента

В каждом компоненте (`services/*`, `etl/*`, `ml/*`, `clients/*`, `web`) есть `Makefile` с целями:

| Цель | Что делает | Выход |
|---|---|---|
| `make test` | все автотесты компонента | код возврата, отчёт покрытия (`coverage.xml` для Python) |
| `make lint` | форматирование, линтеры, типы | код возврата |
| `make build` | сборка (образ — `docker build`-совместимый `Dockerfile` в каталоге) | артефакт |

Корневой `Makefile` (создаёт `techlead`) вызывает цели всех компонентов и не прерывается на первой ошибке:

```make
COMPONENTS := $(patsubst %/Makefile,%,$(wildcard services/*/Makefile etl/*/Makefile ml/*/Makefile clients/*/Makefile web/Makefile))
.PHONY: test lint build
test lint build:
	@fail=0; for c in $(COMPONENTS); do echo "== $$c: $@"; $(MAKE) -C $$c $@ || fail=1; done; exit $$fail
```

## Python-сервис `services/<сервис>/`

```
Dockerfile  Makefile  README.md  pyproject.toml  uv.lock
src/<пакет>/{main.py, config.py, logging.py, observability.py, api/, domain/, repo/, events/}
migrations/                    Alembic; COMMENT на таблицах и столбцах
tests/{unit, integration}/
```
`README.md` сервиса: назначение, порты, переменные окружения (имена, не значения), топики, ссылки на разделы `spec.md`.
Подробная процедура — скилл `python-service`.

Порты: `8000` — API, `9000` — служебный (`/metrics`, `/readyz`, `/startz`), оба в `Service`. Имя в `deploy/` = имя каталога; имя контейнера = имя компонента (по нему
логи и метрики ищут в VictoriaLogs/VictoriaMetrics, поле `container`), метка пода `app: <сервис>`, аннотации `prometheus.io/scrape|port|path` на поде, порт метрик объявлен в `ports` контейнера.
Секреты — `Secret` с именем последнего элемента пути Vault (`secret/products/<продукт>/<env>/<имя>`); ключи в Vault = имена переменных окружения сервиса.

### Доменные события (outbox)
Событие пишется в таблицу `outbox` **в той же транзакции**, что и изменение агрегата; публикует его отдельный компонент `relay`
(`<сервис>-relay`, одна реплика) в топик `<агрегат>.events`, ключ сообщения — id агрегата, формат — по `contracts/asyncapi.yaml`.
Потребитель хранит обработанные `event_id`, подтверждает чтение после сохранения, на неизвестной мажорной версии падает с `ERROR`.
Новый топик, агрегат или связь «потребитель ↔ источник» без принятого `adr.md` — отказ на L3.

## `web/` (React)
`package.json`, `package-lock.json`, `vite.config.ts`, `Dockerfile` (сборка → nginx без root), `nginx.conf` (JSON-лог, `/readyz`, `/startz`; запросы `/api/…` идут на шлюз,
который стоит перед приложением), `src/{api,components,pages,hooks}/`, `src/**/*.test.tsx`. Подробно — скилл `react-web`.

## `clients/<клиент>/` (Rust)
`Cargo.toml`, `Cargo.lock`, `src/`, `tests/`, `Makefile` (тулчейн — стек продукта `stacks/<продукт>`, команды через `stack <продукт>`); образ-хранилище артефакта (`FROM scratch` + бинарь) — только
если `spec.md` требует публикацию в реестр. Подробно — скилл `rust-client`.

## `etl/<конвейер>/` и `ml/<модель>/`
Каркас как у Python-сервиса без API: `src/<пакет>/`, `tests/`, `Dockerfile`, `Makefile`, `README.md`. Для ETL — `sql/` (DDL с `COMMENT`) и режим
запуска (`CronJob` или постоянный потребитель) в `README.md`; для ML — `config.yaml`, `MODEL_CARD.md`, `models/<версия>/` с `manifest.json`.
Скиллы `etl-pipeline` и `ml-pipeline`.

## `deploy/`
- `base/<компонент>/` — `Deployment` (метка `app`, пробы на порт `9000`, `requests/limits` из `adr.md`/`spec.md`, `runAsNonRoot`,
  `readOnlyRootFilesystem`, переменные из `Secret`), `Service`, `kustomization.yaml`; для ETL по расписанию — `CronJob`
  (`concurrencyPolicy: Forbid`, `activeDeadlineSeconds`, `successfulJobsHistoryLimit: 3`).
- `overlays/stage/` — `namespace: <продукт>-stage`, `images:` с `newName: localhost:30500/<продукт>/<компонент>` и меткой-заглушкой
  `newTag: unset` (настоящую метку `<sha8>` подставляет `techlead` при выкатке, скилл `release-stage`).
- `overlays/prod/` — `namespace: <продукт>-prod`; изменения вносит `ops` веткой, сливает `techlead`; метку `vX.Y.Z` ставит Ops при выкатке.
- Секреты в манифестах — только ссылки на `Secret` по имени; значения кладёт Ops из Vault (`secret/products/<продукт>/<stage|prod>/*`).
- Образцы манифестов — скилл `release-stage`, `references/deploy-templates.md`.

## Порядок действий (новый продукт или компонент)
1. `ops` создал репозиторий (`product-create`); `techlead` клонирует и (если `main` пуст) пушит каркас: `README.md`, `.gitignore`, `Makefile`, `deploy/`.
2. Разработчик в своей ветке добавляет каталог компонента по этому шаблону.
3. Ревью (L3) проверяет: структура, `Makefile`, `Dockerfile` (не root, версия базового образа закреплена), `README.md` компонента, пробы, метрики.

## Исключения и эскалация
Компонент, который не укладывается в шаблон (другой язык, нестандартный порт, sidecar), — только с `adr.md`; иначе `HANDOFF <роль> -> techlead`.

## Источники
`conventions.md` (структура, наблюдаемость), `processes.md` (L1, L3), `eda-domain-events.md`, `code-conventions.md`.
