# ADR: сквозная фича hello — сервис, событие, веб, выгрузка и модель (demo)

Дата: 2026-11-29 · Фича: `spec/demo/2026-11-29-hello/` · Taskwarrior: `a1412d85` (project `demo.hello`)

## 1. Статус и выбранное решение

**Статус:** ПРИНЯТО

Новый сервис `hello` (Python, скилл `python-service`) отвечает на GET /hello и через transactional outbox публикует
`HelloRequested` v1 в топик `hello.events`. Веб `web` (React) показывает ответ через шлюз. Пакетный ETL `hello-export`
раз в час читает топик и пишет почасовые JSONL на том. ML-конвейер `greeting` обучает классификатор формальности
приветствия на синтетике и упаковывает его в json. Всё — без новых серверов.

## 2. Лист согласований

| Роль | Предмет ревью | Вердикт | Условия / замечания | Задача, дата |
|---|---|---|---|---|
| `techlead` | реализуемость, стек, конвенции, декомпозиция | APPROVE | — | `b2523e96`, 2026-11-29 |
| `ops` | деплой, ресурсы, k3s/Istio, логи и мониторинг, порты, хранилища | APPROVE | — | `c3634fa7`, 2026-11-29 |
| `security` | данные и ПДн, границы доверия, идентичности, секреты, сеть, Kafka, угрозы | APPROVE | — | `d47450b8`, 2026-11-29 |
| `finance` | раздел 9 «Стоимость» | APPROVE | — | `e58561c9`, 2026-11-29 |

## 3. Контекст и проблема
Звенья demo не проверены вместе (`product.md`, «Проблема и ценность»).

| Показатель | Значение | Источник, дата |
|---|---|---|
| Компонентов в demo | 0 | `products/demo`, 2026-11-29 |

## 4. Требования
**Функциональные**

| Код | Требование | Откуда (`product.md`) |
|---|---|---|
| FR-1 | GET /hello → 200 `{"message": "Привет"}` | U1, UC1 |
| FR-2 | На каждый успешный запрос — одно событие `HelloRequested` v1 | U2 |
| FR-3 | Страница `/` показывает ответ API или «Сервис недоступен» | U3, UC2 |
| FR-4 | Раз в час события раскладываются в `<ГГГГ-ММ-ДД>/<ЧЧ>.jsonl` без дублей | U4, UC3 |
| FR-5 | Модель greeting: формальное / неформальное приветствие, ru и en | U5 |

**Нефункциональные**

| Код | Категория | Требование | Метрика и порог |
|---|---|---|---|
| NFR-1 | производительность | быстрый ответ API | p95 < 200 мс на stage |
| NFR-2 | надёжность | событие не теряется при недоступной Kafka | outbox; доставка ≤ 1 мин после восстановления |
| NFR-3 | наблюдаемость | логи, метрики, пробы | JSON-логи, `/metrics`, `/readyz`, `/startz`; итог прогона ETL |
| NFR-4 | качество модели | accuracy на отложенной выборке | ≥ 0,85, среднее по 3 `seed` |

## 5. Решение

### 5.1 Моделирование событий
| Событие (прошедшее время) | Команда | Актор | Политика | Агрегат |
|---|---|---|---|---|
| HelloRequested | SayHello | клиент | выгрузить в JSONL (hello-export) | hello |

### 5.2 Контекст (C1)
```mermaid
C4Context
  title C1: demo — hello
  Person(user, "Пользователь", "открывает страницу, вызывает API")
  Person(analyst, "Аналитик", "читает JSONL")
  System(demo, "demo", "hello, web, hello-export, greeting (в разработке)")
  Rel(user, demo, "страница и GET /api/hello", "HTTPS")
  Rel(analyst, demo, "почасовые JSONL")
```

### 5.3 Контейнеры (C2)
```mermaid
C4Container
  title C2: demo — hello
  Container(web, "web", "React, nginx", "страница приветствия (в разработке)")
  Container(api, "hello", "Python", "GET /hello, запись в outbox (в разработке)")
  Container(relay, "hello-relay", "Python", "outbox → Kafka (в разработке)")
  ContainerDb(outbox, "outbox", "SQLite на томе", "неотправленные события (хранилище)")
  ContainerQueue(topic, "hello.events", "Kafka", "HelloRequested v1")
  Container(etl, "hello-export", "Python, CronJob", "раз в час: топик → JSONL (в разработке)")
  ContainerDb(export, "hello-export", "том 1 ГиБ", "почасовые JSONL (хранилище)")
  Rel(web, api, "GET /api/hello через шлюз (новая)", "HTTP")
  Rel(api, outbox, "пишет (новая)")
  Rel(relay, topic, "публикует HelloRequested (новая)", "Kafka")
  Rel(etl, topic, "читает, группа demo-hello-export (новая)", "Kafka")
  Rel(etl, export, "пишет JSONL (новая)")
```
ML-конвейер `greeting` — офлайн-обучение в рабочем месте разработчика, в кластере не запускается.

### 5.4 Изменяемые компоненты
| Сервис / компонент | Изменение | Роль-исполнитель |
|---|---|---|
| `services/hello` (api и relay) | новый | `backend` |
| `web` | новый | `frontend` |
| `etl/hello-export` | новый | `data-engineer` |
| `ml/greeting` | новый | `ml-engineer` |
| `deploy/` манифесты | новый | `techlead` (stage), `ops` (prod) |
| топик `hello.events` | новый | `ops` |

### 5.5 Интеграционные потоки
| Источник | Получатель | Данные | HTTP / Kafka | Sync / Async |
|---|---|---|---|---|
| браузер | web | страница | HTTP через Istio Gateway | sync |
| web | hello | GET /api/hello | HTTP через Istio Gateway | sync |
| hello-relay | `hello.events` | `HelloRequested` v1 | Kafka | async |
| `hello.events` | hello-export | `HelloRequested` v1 | Kafka | async |

Схемы — `contracts/openapi.yaml`, `contracts/asyncapi.yaml` (пишет `system-analyst`).

### 5.6 Технический уровень
Python 3.13, React + Vite, nginx без root. На окружение: под `hello` (контейнеры `api` — порт 8080, пробы 8081, и `relay`,
один экземпляр, общий том 1 ГиБ под `outbox.db`); под `web` (порт 8080); CronJob `hello-export` (`5 * * * *`, том 1 ГиБ).
Топик `hello.events`: 1 партиция, retention 7 дней, ключ — `data.request_id`; группа потребителя `demo-hello-export`.
Шлюз: HTTPRoute `/` → `web:8080`, `/api/hello` → `hello:8080/hello` (префикс `/api` снимается). Namespaces `demo-stage`,
`demo-prod` (ambient mTLS Istio).

## 6. Безопасность и данные
1. ПДн, платёжных данных и секретов нет; событие содержит только `request_id`, JSONL — те же поля.
2. Вход снаружи только через Istio Gateway; прямого доступа к подам нет.
3. Сервисные учётки без прав в Kubernetes API.
4. Секретов нет; адрес Kafka — из ConfigMap.
5. Новые связи: relay → Kafka, hello-export → Kafka (внутри кластера); внешних интеграций нет.
6. Kafka: продюсер hello пишет только в `hello.events`; группа `demo-hello-export` только читает.
7. Зависимости закреплены (`uv.lock`, `package-lock.json`); артефакт модели — json, без `pickle`.
8. Остаточный риск: рост `outbox.db` и тома выгрузки — метрики у `monitoring`.
9. LLM не вызывается.
10. В логах: метод, путь, статус, длительность, `request_id`, итог прогона ETL; видят роли с доступом к VictoriaLogs.

## 7. Рассмотренные альтернативы
| № | Альтернатива | Плюсы | Минусы | Статус | Причина, критерий возврата |
|---|---|---|---|---|---|
| A0 | **Не делать** | нет затрат | звенья проверятся на продуктовой фиче | Отклонена | риск дороже затрат |
| A1 | Публикация из обработчика напрямую в Kafka | проще | потеря события при сбое, нарушает регламент событий | Отклонена | — |
| A2 | Потоковый ETL вместо CronJob | меньше задержка | постоянный под, ресурсы | Отложена | вернуться, если аналитикам нужна задержка < 1 ч |
| A3 | Outbox в SQLite + relay, ETL по расписанию | надёжно, без новых серверов | второй процесс, тома | Выбрана | — |

## 8. Обеспечение требований
| Код | Как обеспечено | Как проверяем |
|---|---|---|
| FR-1 | ручка `GET /hello` | unit-тест; e2e на stage |
| FR-2 | запись в `outbox` + relay | integration-тест; событие в `hello.events` на stage |
| FR-3 | компонент `Hello` | тесты компонента; e2e на stage |
| FR-4 | ETL с дедупликацией по `id` | тест идемпотентности: два прогона окна дают одно и то же |
| FR-5 | наивный Байес на символьных n-граммах | `evaluate.py` по 3 `seed` |
| NFR-1 | лёгкая ручка без внешних вызовов | гистограмма latency, p95 < 200 мс |
| NFR-2 | outbox, повтор relay | e2e: Kafka остановлена → `outbox_pending` > 0 → 0 после старта |
| NFR-3 | шаблоны скиллов | пробы зелёные, `/metrics`, `etl_run_summary` в логе |
| NFR-4 | фиксированное разбиение, `seed` | метрика в `MODEL_CARD.md` |

## 9. Стоимость (для `finance`)
| Статья | Разово | В месяц | Класс | Источник / допущение |
|---|---|---|---|---|
| Новые компоненты: requests ЦП | — | 190m × 2 окружения | OPEX | api 50m, relay 20m, web 20m, ETL 100m (на время прогона) |
| Новые компоненты: requests ОЗУ | — | 256 МиБ × 2 окружения | OPEX | api 64, relay 32, web 32, ETL 128 МиБ |
| Диск, тома, образы, логи (хранение 14 дней) | образы ~200 МБ | тома 4 × 1 ГиБ, логи < 200 МБ | OPEX | оценка по шаблонам |
| Ожидаемый расход токенов | ~6 млн | 0 | OPEX | оценка PM, `product.md` «ТЭО» |
| Лицензии, подписки, внешние сервисы | 0 | 0 | OPEX | — |

- Запас узла (8 ГБ ОЗУ, 4 vCPU, 60 ГБ): фича добавляет 380m CPU и 512 МиБ requests, диск +4,2 ГиБ — порог 80 % не достигается.
- Расширение узла или бюджета: нет.
- Альтернативы по цене — раздел 7; ТЭО — `product.md`, раздел «ТЭО».

## 10. Риски
| Факт | Следствие | Смягчение / выход |
|---|---|---|
| Kafka недоступна долго | растёт `outbox.db` | алерт на `outbox_pending`, том 1 ГиБ |
| Один экземпляр relay | задержка событий при перезапуске | доставка ≤ 1 мин после старта |
| Том выгрузки заполняется | прогон ETL падает | retention файлов 30 дней, алерт на заполнение |

## 11. План реализации
| Этап | Что | Исполнитель | Состояние |
|---|---|---|---|
| 1 | Сервис hello: GET /hello | `backend` | не начат |
| 2 | Outbox и relay HelloRequested | `backend` | не начат |
| 3 | Веб-страница приветствия | `frontend` | не начат |
| 4 | ETL hello-export | `data-engineer` | не начат |
| 5 | Модель greeting | `ml-engineer` | не начат |
| 6 | Топик `hello.events` | `ops` | не начат |
| 7 | Выкладка stage → prod | `techlead`, `ops` | не начат |

После выкатки: перенос в `arch/solution/demo/` (O1), запись «внедрено ГГГГ-ММ-ДД, arch@<sha8>».

## 12. Источники
`product.md`, `knowledge/architecture/domain-events.md`, скиллы `python-service`, `react-web`, `etl-pipeline`,
`ml-pipeline`, 2026-11-29.
