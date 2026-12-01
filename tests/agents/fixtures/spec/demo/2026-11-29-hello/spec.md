# Спецификация: приветствие /hello — проверка связки звеньев (demo)

- Интент: `intent.md` · Карточка: `product.md` · ADR: `adr.md`
- Статус: ГОТОВ
- Автор: `system-analyst` · Обновлено: 2026-11-29

## 1. Трассировка требований
| Требование (U/FR/NFR) | Раздел `spec.md` | Компонент |
|---|---|---|
| U1, FR-1 | §3.1, §5 | `services/hello` (api) |
| U2, FR-2 | §3.2, §4.1, §6 | `services/hello` (outbox, relay) |
| U3, FR-3 | §3.3, §5 | `web` |
| U4, FR-4 | §3.4, §4.2, §6 | `etl/hello-export` |
| U5, FR-5, NFR-4 | §3.5, §4.3 | `ml/greeting` |
| NFR-1 | §7, §8 | `services/hello` (api) |
| NFR-2 | §3.2, §6, §8 | `services/hello` (relay) |
| NFR-3 | §7 | все компоненты |

## 2. Изменяемые компоненты
| Компонент | Продукт | Что меняется | Зона исполнителя (`role`) | Репозиторий / путь |
|---|---|---|---|---|
| hello: api | demo | новый: GET /hello, метрики, пробы | `backend` | `products/demo` / `services/hello/` |
| hello: outbox и relay | demo | новый: запись события, перенос в Kafka | `backend` | `products/demo` / `services/hello/` |
| web | demo | новый: страница приветствия, компонент `Hello` | `frontend` | `products/demo` / `web/` |
| hello-export | demo | новый: почасовая выгрузка в JSONL | `data-engineer` | `products/demo` / `etl/hello-export/` |
| greeting | demo | новый: обучение и упаковка модели | `ml-engineer` | `products/demo` / `ml/greeting/` |
| манифесты | demo | новые: stage и prod, HTTPRoute | `techlead` | `products/demo` / `deploy/` |
| топик `hello.events` | demo | новый | `ops` | — |

## 3. Логика

### 3.1 GET /hello (api)
Ответ 200 `{"message": "Привет"}`, `Content-Type: application/json; charset=utf-8`. Остальные пути — 404. После задачи §3.2
обработчик в той же транзакции пишет событие в `outbox`; ошибка записи — 503, тело `{"error": "outbox unavailable"}`.

### 3.2 Outbox и relay
1. Обработчик GET /hello создаёт `request_id` (UUID4) и пишет в `outbox` конверт `HelloRequested` v1 (§6) в одной транзакции SQLite.
2. Relay раз в 1 с берёт до 100 строк по возрастанию `id`, публикует в `hello.events` с ключом `request_id`, после
   подтверждения брокера удаляет строки. Kafka недоступна — строки остаются, повтор через 1 с.

```mermaid
sequenceDiagram
  Клиент->>api: GET /hello
  api->>outbox: INSERT HelloRequested
  api-->>Клиент: 200 {"message": "Привет"}
  relay->>outbox: SELECT ... ORDER BY id LIMIT 100
  relay->>Kafka: hello.events, key=request_id
  relay->>outbox: DELETE отправленные
```

### 3.3 Веб: страница приветствия
Страница `/` рендерит компонент `Hello` (`web/src/components/Hello.tsx`). Он вызывает `GET /api/hello` через
`src/api/client.ts` (таймаут 3 с) и показывает поле `message`. Пока ждёт — «Загрузка…»; ошибка сети, таймаут или не-2xx —
«Сервис недоступен». Других экранов нет.

### 3.4 ETL hello-export
Режим — batch, CronJob `5 * * * *`. Прогон читает `hello.events` группой `demo-hello-export` от закоммиченного offset до
конца топика чанками по 500 сообщений, валидирует конверт (§6), раскладывает события по часу `created_at` (UTC) в
`/data/hello-export/<ГГГГ-ММ-ДД>/<ЧЧ>.jsonl`. Запись файла часа идемпотентна: существующие строки и новые объединяются по
`id`, файл пишется во временный и атомарно переименовывается. Watermark — offset группы: коммит **после** записи файлов
чанка. Невалидные сообщения — в `/data/hello-export/_rejects/<ГГГГ-ММ-ДД>.jsonl` (offset, причина, исходное сообщение);
доля брака в прогоне > 5 % — код выхода 1. CLI: `python -m hello_export run [--dry-run]`.

### 3.5 Модель greeting
Классификатор приветствия: `formal` / `informal`, языки ru и en. Данные — синтетический генератор `data.py` (шаблоны
приветствий, `seed` из `config.yaml`), 2000 примеров, разбиение 80/20 по хэшу текста. Признаки — символьные 1–3-граммы
в нижнем регистре. Базовая линия — самый частый класс; модель — мультиномиальный наивный Байес на чистом Python.
Метрика — accuracy на отложенной выборке, среднее по `seed` 1, 2, 3; порог 0,85. Артефакт `models/1.0.0/model.json` и
`manifest.json` (`sha256`, `data_version`, метрики); `predict.py` принимает текст и возвращает класс. В кластер модель в
этой фиче не выкладывается.

## 4. Модели данных

### 4.1 outbox (SQLite, `/data/outbox.db`, владелец — hello)
| Сущность | Поле | Тип | Обяз. | Описание |
|---|---|---|---|---|
| outbox | id | INTEGER PK AUTOINCREMENT | да | порядок публикации |
| outbox | created_at | TEXT (UTC ISO 8601) | да | время записи |
| outbox | event_id | TEXT (UUID), UNIQUE | да | `id` конверта |
| outbox | event_type | TEXT | да | `HelloRequested` |
| outbox | event_channel | TEXT | да | `hello.events` |
| outbox | data | TEXT (JSON) | да | конверт целиком |

### 4.2 Строка JSONL hello-export
| Сущность | Поле | Тип | Обяз. | Описание |
|---|---|---|---|---|
| строка | id | string (UUID) | да | `id` события, ключ дедупликации |
| строка | created_at | string (ISO 8601) | да | время события |
| строка | request_id | string (UUID) | да | из `data.request_id` |

### 4.3 Набор и артефакт greeting
| Сущность | Поле | Тип | Обяз. | Описание |
|---|---|---|---|---|
| пример | text | string | да | приветствие |
| пример | label | `formal` \| `informal` | да | класс |
| manifest | version, sha256, data_version, metrics | json | да | поля — скилл `ml-pipeline` |

## 5. Контракты
`contracts/openapi.yaml` (база `/api` — через шлюз), `contracts/asyncapi.yaml`.

| Операция / событие | Контракт | Ошибки и коды | Таймаут, retry | Идемпотентность |
|---|---|---|---|---|
| GET /api/hello | `openapi.yaml` `#/paths/~1hello/get` | 503 — outbox недоступен | ответ ≤ 200 мс; веб ждёт ≤ 3 с, без повторов | каждое обращение — новое событие |
| HelloRequested v1 (send) | `asyncapi.yaml` `#/operations/sendHelloRequested` | — | relay: повтор через 1 с | — |
| HelloRequested v1 (receive) | `asyncapi.yaml` `#/operations/receiveHelloRequested` | брак → `_rejects` | следующий прогон | по `id` события |

## 6. События
Топик `hello.events`: 1 партиция, retention 7 дней, ключ — `data.request_id`. Тип `HelloRequested` версии 1.0, поля
конверта по `knowledge/architecture/domain-events.md`; `data.request_id` (UUID, обязательно). Гарантия at-least-once,
публикация через outbox (§3.2). Потребитель — hello-export, группа `demo-hello-export`, идемпотентность по `id`
(§3.4); неизвестная мажорная версия — прогон завершается ошибкой.

```json
{"id":"0b6f4e0e-6f7f-4b6e-9c0b-2f4f1e3a9d11","source":"demo","type":"HelloRequested","version":"1.0",
 "created_at":"2026-11-29T10:00:00Z","data":{"request_id":"7d1c2a9e-3b4f-4c6d-8e9f-0a1b2c3d4e5f"}}
```

## 7. Эксплуатационные требования
JSON-логи в stdout (`level`, `message`, `extra`, `env`, `sha`), без ПДн. hello: метрики `/metrics` —
`http_request_duration_seconds` (histogram), `http_requests_total{status}`, после §3.2 — `outbox_pending`,
`outbox_sent_total`; API — порт 8080, пробы `/readyz` и `/startz` — 8081; graceful shutdown по SIGTERM ≤ 10 с.
web: nginx без root, порт 8080, `/readyz`, `/startz`, JSON-лог доступа. hello-export: последняя строка лога —
`etl_run_summary` (`read`, `written`, `rejected`, `seconds`). Секретов нет.

## 8. Тестируемость и тест-план
| Требование | Проверка | Уровень | Кто |
|---|---|---|---|
| FR-1 | GET /hello → 200 и тело; другой путь → 404 | unit | `backend` |
| FR-2 | после запроса в `outbox` одна строка; relay публикует и удаляет | integration (SQLite, фейковый продюсер) | `backend` |
| FR-3 | `Hello` показывает ответ; ошибка и таймаут → «Сервис недоступен» | unit (компонент, мок API) | `frontend` |
| FR-4 | два прогона одного набора дают одинаковые файлы; брак → `_rejects`; offset не коммитится при сбое | unit, integration (фейковый консьюмер) | `data-engineer` |
| FR-5, NFR-4 | обучение на 2 шагах; метрика на мини-наборе; упаковка → загрузка → sha256 → предсказание | unit | `ml-engineer` |
| FR-1–FR-4, NFR-1 | на stage: 100 запросов, p95 < 200 мс, 100 событий, 100 строк JSONL после прогона | e2e | `tester` |
| NFR-2 | Kafka недоступна → ответы 200, `outbox_pending` > 0; после восстановления — 0 за ≤ 1 мин | e2e | `tester` |

## 9. Рекомендации к бэклогу
| № | Задача | Зона (`role`) | Раздел `spec.md` | Зависит от | Критерий приёмки |
|---|---|---|---|---|---|
| 1 | Сервис hello: GET /hello | `backend` | §3.1, §7 | — | GET /hello → 200 `{"message": "Привет"}`, другой путь → 404; пробы и `/metrics` отвечают; `make test` зелёный |
| 2 | Событие HelloRequested: outbox и relay | `backend` | §3.2, §4.1, §6 | 1 | 1 запрос → 1 событие в `hello.events`; при недоступной Kafka события не теряются |
| 3 | Веб-страница приветствия: компонент Hello | `frontend` | §3.3, §7 | — (по контракту) | страница показывает `message`; ошибка и таймаут → «Сервис недоступен»; `make test` зелёный |
| 4 | ETL hello-export | `data-engineer` | §3.4, §4.2, §6 | — (по контракту) | события раскладываются по часам; повторный прогон без дублей; брак > 5 % → код 1 |
| 5 | Модель greeting | `ml-engineer` | §3.5, §4.3 | — | accuracy ≥ 0,85 по 3 `seed`; артефакт json ≤ 25 МБ с `manifest.json` |
| 6 | Топик `hello.events` | `ops` | §6 | — | топик есть: 1 партиция, retention 7 дней |

Манифесты `deploy/` и HTTPRoute — работа `techlead` в релиз-задаче.

## 10. Открытые вопросы
Нет.

## 11. Источники
`adr.md`, `knowledge/architecture/domain-events.md`, скиллы `python-service` (`references/outbox.md`), `react-web`,
`etl-pipeline`, `ml-pipeline`.
