---
name: python-service
description: "Используй, когда бэкенд-разработчику нужно создать или изменить Python-сервис в products/<продукт>/services: «сделай сервис», «добавь ручку», «добавь миграцию», «подключи Kafka / outbox», «покрой тестами», «Dockerfile для сервиса». FastAPI, pytest, JSON-логи, /metrics, /readyz, /startz, миграции с COMMENT, доменные события через outbox."
---

# Python-сервис: структура, тесты, события, образ

Сервис живёт в `products/<продукт>/services/<сервис>/`, собирается `uv`, тестируется `pytest`, пишет JSON-логи и отдаёт метрики и пробы на служебном порту.
Структура репозитория — `knowledge/development/service-template.md`, правила кода — `code-conventions.md`. Код-образцы — `references/skeleton.md`, события — `references/outbox.md`.

## Использовать для
- нового сервиса или компонента (`relay`, потребитель событий) и изменения существующего: ручки, модели, миграции, события;
- автотестов к ним и подготовки `Dockerfile`, `Makefile`, `README.md` сервиса.

## Никогда не использовать для
- ETL-конвейеров (`etl/`) и обучения моделей (`ml/`) — скиллы ETL и ML;
- веб-интерфейса и Rust-клиентов; манифестов `deploy/` (их пишет техлид);
- создания новых топиков, сервисов и связей, которых нет в принятом `adr.md` и `spec.md`.

## Порядок действий
1. **Вход.** Раздел `spec.md` (логика, §4 модели данных, §5 контракты, §6 события, §7 эксплуатация), `contracts/openapi.yaml` и `asyncapi.yaml`, критерий в `tasks.md`.
   Ты в своём worktree и ветке (скилл ветки и коммитов). Готово, когда перечень ручек, таблиц и событий задачи выписан в заметку (`/tmp`) и сверен со `spec.md`.
2. **Каркас** (нового сервиса): `uv init --package <сервис>` в `services/<сервис>/`, затем
   `uv add fastapi "uvicorn[standard]" pydantic-settings sqlalchemy[asyncio] asyncpg alembic aiokafka prometheus-client httpx`,
   `uv add --dev pytest pytest-asyncio pytest-cov aiosqlite ruff mypy`. `uv.lock` — в коммит. Слои — `src/<пакет>/{main.py, config.py, logging.py, observability.py, api/, domain/, repo/, events/}`.
3. **Эксплуатация** (`references/skeleton.md`): `logging.py` (JSON в stdout), `observability.py` (`/metrics`, `/readyz`, `/startz` на порту 9000), middleware метрик и лога запроса, остановка по SIGTERM. Готово, когда `curl` в тесте на порт 9000 отдаёт три ответа.
4. **Конфигурация.** Только `pydantic-settings` из переменных окружения; секретов и адресов в коде нет; значения без умолчаний (`DATABASE_URL`, `KAFKA_BOOTSTRAP`) — обязательные. Имена переменных — те же, что ключи секрета в Vault (`secret/products/<продукт>/<env>/<сервис>`); перечень имён — в `README.md` сервиса.
5. **API.** Ручки и модели строго по `openapi.yaml` (путь, метод, поля, коды ошибок); бизнес-логика — в `domain/`, SQL — в `repo/`; исходящие вызовы с таймаутом (`httpx.AsyncClient(timeout=5)`).
6. **Миграции.** `uv run alembic revision -m "<что>"`; `comment=` на таблице и каждом столбце (`op.create_table(..., comment=…)`, `sa.Column(..., comment=…)`), именованные индексы, `downgrade()` либо строка «необратима» в шапке. Готово, когда `uv run alembic upgrade head --sql` формирует `COMMENT`.
7. **События** (если `spec.md` §6 их требует): `references/outbox.md` и скилл доменных событий: запись в `outbox` в одной транзакции, `relay` отдельным компонентом (одна реплика), потребитель идемпотентен. Топик и типы — только из `asyncapi.yaml`.
8. **Тесты.** `tests/unit` (домен, ручки через `httpx.ASGITransport`, без сети) и `tests/integration` (БД через фикстуру; без Postgres в поде — SQLite через `aiosqlite` для запросов без диалектных особенностей, остальное закрывает e2e тестировщика);
   на каждое изменение — тест; для бага — регрессионный, упавший до исправления. Событие: тест «запись в outbox откатывается вместе с транзакцией». Готово: `make test` зелёный, `uvx diff-cover coverage.xml --compare-branch=origin/main --fail-under=100`.
9. **Dockerfile** (`references/skeleton.md`): версия базового образа закреплена, пользователь `10001`, `ARG BUILD_SHA`, порты 8000 и 9000. Собирает образ `techlead`; ты проверяешь `Dockerfile` чтением и `uv sync --locked`.
10. **Makefile и README.** Цели `test`, `lint`, `build`; `README.md`: назначение, порты, переменные окружения (имена), топики, ссылки на разделы `spec.md`.
11. **Самопроверка по DoD L1** (`processes.md`) и передача: скилл ветки и коммитов → `Review:` → `HANDOFF` тестировщику.

## Типичные ошибки
- Инструмент вне базового стека (компилятор, другой язык или версия, системная библиотека) поставлен самостоятельно, а не задачей Ops: стек продукта — `stack <продукт> <команда>`, нет его — блокер PM.
- Миграция без `comment=`; `downgrade` не отражает `upgrade`; данные пользователей внутри миграции.
- Событие отправлено из обработчика ручки напрямую в Kafka, а не через `outbox` (потеря при сбое).
- `/readyz` всегда 200: проверка зависимостей не подключена; пробы на основном порту.
- Лог через `print` или f-строка в `message`: группировка ошибок ломается — `message` постоянный, параметры в `extra`.
- Секрет в `config.py`, `.env` в git, токен в тесте.
- Версии зависимостей не закреплены (`uv.lock` не закоммичен).
- Новый топик «по ходу дела» без ADR — отказ на L3.

## Проверь
- [ ] diff только в `services/<сервис>/**`; `uv.lock` в коммите;
- [ ] `make lint test` зелёные, покрытие новых строк 100 %;
- [ ] ручки совпадают с `openapi.yaml`; события — с `asyncapi.yaml`;
- [ ] миграции с `comment=`; нет секретов, `print`, ПДн в логах;
- [ ] `/metrics`, `/readyz`, `/startz` на порту 9000; SIGTERM завершает сервис за ≤ 30 с;
- [ ] `Dockerfile` не от root, базовый образ с версией; `README.md` заполнен.
