---
name: rust-client
description: "Используй, когда фронтенд-разработчику нужно сделать или изменить клиентское приложение на Rust в products/<продукт>/clients: «сделай клиент на Rust», «CLI для шлюза», «добавь команду», «исправь клиент». Тулчейн — из стека продукта (stack <продукт> cargo …), cargo fmt/clippy/test, reqwest к шлюзу, wiremock-тесты, артефакт-образ."
---

# Rust-клиент: тулчейн, код, тесты, сборка

Клиентское приложение — `products/<продукт>/clients/<клиент>/`; общается **только со шлюзом** по адресу из конфигурации; контракт — `openapi.yaml` фичи.
Правила — `code-conventions.md` (раздел Rust).

## Использовать для
- нового Rust-клиента (CLI или библиотека + CLI), новой команды или вызова API шлюза, исправления бага клиента (регрессионный тест);
- установки и закрепления тулчейна; `Makefile`, `README.md` клиента.

## Никогда не использовать для
- React-веба (скилл React-веба) и серверного кода (скилл Python-сервиса);
- публикации артефактов и релизов: образ-хранилище собирает `techlead` (скилл выкладки на stage), версию `vX.Y.Z` ставит `ops`.

## Порядок действий
1. **Вход.** Раздел `spec.md`, `contracts/openapi.yaml`, критерий в `tasks.md`; тип клиента (CLI, десктоп) — из `spec.md`. Готово, когда выписаны команды или экраны и вызовы API с операциями из `openapi.yaml`.
2. **Тулчейн — стек продукта.** `stack <продукт> --check`: в стеке есть `rust`, `c-compiler`, `binutils`. Все команды Rust — через него:
   `stack <продукт> cargo …` (из своего worktree). Стека нет или в нём не хватает инструмента — **не ставь сам** (`rustup`, `curl`, `pixi`):
   `task <uuid8> annotate "HANDOFF frontend -> pm: блокер: нужен стек <продукт> (Rust <версия> по adr.md) — задача Ops"`, стоп.
   Версия Rust — из стека (её закрепляет Ops в `stacks/<продукт>/pixi.lock`); `rust-toolchain.toml` не нужен. Готово, когда
   `stack <продукт> cargo --version` и `stack <продукт> cargo clippy --version` отвечают.
3. **Каркас.** `cargo new --bin clients/<клиент>` (в worktree); библиотечная часть в `src/lib.rs`, `main.rs` тонкий. Зависимости: `cargo add tokio -F rt-multi-thread,macros`, `cargo add reqwest --no-default-features -F json,rustls-tls`,
   `cargo add serde -F derive`, `cargo add serde_json clap -F derive`, `cargo add thiserror anyhow tracing`, `cargo add tracing-subscriber -F json,env-filter`, `cargo add --dev wiremock`. `Cargo.lock` — в коммит.
   Имя feature для rustls у `reqwest` зависит от версии (`rustls-tls` или `rustls`): сверь с `cargo add reqwest --help` и документацией выбранной версии; главное — без OpenSSL.
4. **Код.** Модули `config.rs` (шлюз и таймауты из окружения или файла конфигурации), `api.rs` (запросы к шлюзу, типы `serde` по `openapi.yaml`), `error.rs` (`thiserror`), `main.rs` (`clap`, `anyhow`).
   Таймаут клиента (`reqwest::Client::builder().timeout(..)`) обязателен; `unwrap()`/`expect()` вне тестов нет; секретов и адресов боевых стендов в репозитории нет; токены — из окружения или пользовательского файла.
5. **Логи.** `tracing`; флаг `--log-format json` для сервисных режимов; ошибки пользователю — по-русски, без стека.
6. **Тесты.** `cargo test --locked`: разбор примеров ответов из `openapi.yaml`, вызовы API против `wiremock` (успех, 4xx, 5xx, таймаут), аргументы `clap`; на каждое изменение — тест; для бага — регрессионный.
7. **Проверки.** `stack <продукт> make lint test build`: `cargo fmt --check`, `cargo clippy --all-targets --locked -- -D warnings`, `cargo test --locked`, `cargo build --release --locked`.
8. **Артефакт** (только если `spec.md` требует публикацию в реестр): `Dockerfile` — стадия `rust:<версия из стека>-bookworm` собирает `cargo build --release --locked`, финальная `FROM scratch` копирует бинарь; это хранилище артефакта, а не сервис.
9. **Уборка места.** После задачи `stack <продукт> cargo clean` в worktree: каталог `target/` большой, диск узла ограничен; `target/` в `.gitignore`.
10. **Передача.** DoD L1 (`processes.md`), скилл ветки и коммитов, `Review:` (QA Notes — команды «было → стало»), `HANDOFF` тестировщику.

## Типичные ошибки
- `cargo` вызван не через `stack <продукт>` — «command not found» или чужая версия.
- Тулчейн поставлен самостоятельно (`rustup`, `curl | sh`) вместо задачи Ops: у тестировщика, техлида и на сервере его нет.
- Типы запросов написаны «на глаз», а не по `openapi.yaml`; клиент подгоняет баг шлюза молча.
- `reqwest` с OpenSSL: в образе нет библиотеки; нужен `rustls-tls`.
- `unwrap()` на сетевом ответе; бесконечное ожидание без таймаута.
- `target/` или бинарь в коммите.

## Проверь
- [ ] diff только в `clients/<клиент>/**`; `Cargo.lock` в коммите; все команды Rust — через `stack <продукт>`;
- [ ] `cargo fmt --check` и `cargo clippy -D warnings` без замечаний; `cargo test --locked` зелёный;
- [ ] таймаут на всех HTTP-вызовах; нет `unwrap()` вне тестов; нет секретов;
- [ ] все вызовы есть в `openapi.yaml`; тесты на ошибки шлюза;
- [ ] `target/` не в git, `cargo clean` выполнен; `README.md` клиента описывает запуск и конфигурацию.
