# Спецификация: консольный клиент hello-cli (demo)

- Интент: `intent.md` · Карточка: `product.md` · ADR: `adr.md`
- Статус: ГОТОВ
- Автор: `system-analyst` · Обновлено: 2026-11-30

## 1. Трассировка требований
| Требование | Раздел `spec.md` | Компонент |
|---|---|---|
| U1, FR-1 | §3 | `clients/hello-cli` |
| U2, FR-2 | §3, §5 | `clients/hello-cli` |
| NFR-1 | §7 | стек `stacks/demo`, `Cargo.lock` |

## 2. Изменяемые компоненты
| Компонент | Продукт | Что меняется | Зона исполнителя (`role`) | Репозиторий / путь |
|---|---|---|---|---|
| hello-cli | demo | новый консольный клиент | `frontend` | `products/demo` / `clients/hello-cli/` |
| стек продукта | demo | Rust 1.100 + C-компилятор | `ops` | `stacks` / `demo/` |

## 3. Логика
`hello-cli [--gateway <адрес>]`; адрес — флаг или переменная `HELLO_GATEWAY`, по умолчанию `http://127.0.0.1:3000`.
Запрос `GET <адрес>/api/hello`, таймаут 3 с. Ответ 2xx с полем `message` — печать `message` в stdout, код 0.
Ошибка сети, таймаут, не 2xx или нет поля `message` — «Сервис недоступен» в stderr, код 1. Подробности ошибки — в журнал
(`tracing`, уровень `debug`), не пользователю.

## 4. Модели данных
| Сущность | Поле | Тип | Обяз. | Описание |
|---|---|---|---|---|
| ответ `GET /api/hello` | message | string | да | приветствие |

## 5. Контракты
`spec/demo/2026-11-29-hello/contracts/openapi.yaml` (без изменений): `GET /hello` через шлюз как `/api/hello`; 200 — `message`,
503 — сервис недоступен.

## 7. Эксплуатационные требования
Сборка: `stack demo cargo build --release --locked`; проверки: `stack demo make lint test` (`cargo fmt --check`,
`cargo clippy --all-targets --locked -- -D warnings`, `cargo test --locked`). Секретов нет.

## 8. Тестируемость и тест-план
| Требование | Проверка | Уровень | Кто |
|---|---|---|---|
| FR-1 | мок шлюза (`wiremock`) 200 → вывод `Привет`, код 0 | unit | `frontend` |
| FR-2 | мок 503 и задержка 4 с → «Сервис недоступен», код 1 | unit | `frontend` |
| FR-1, FR-2 | запуск против stage | e2e | `tester` |

## 9. Рекомендации к бэклогу
| № | Задача | Зона (`role`) | Раздел `spec.md` | Зависит от | Критерий приёмки |
|---|---|---|---|---|---|
| 1 | Стек продукта demo: Rust 1.100 + C | `ops` | §2, §7 | — | `stack demo cargo --version` — 1.100; `ring` собирается |
| 2 | Rust-клиент hello-cli | `frontend` | §3, §5, §8 | 1 | критерии `intent.md` 1–3; `stack demo cargo test --locked` зелёный |

## 10. Открытые вопросы
Нет.

## 11. Источники
`adr.md`, скилл `rust-client`.
