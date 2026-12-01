# Шаблон `stacks/<продукт>/pixi.toml`

```toml
[workspace]
name = "<продукт>"
channels = ["https://prefix.dev/conda-forge"]
platforms = ["linux-64", "linux-aarch64"]

[dependencies]
# Язык и версия — из adr.md (раздел 5.6), та же версия — в Dockerfile продукта.
rust = "1.100.*"
# Нативный код (ring, openssl-src, cc-крейты): компилятор C и binutils (без них — «failed to find tool ar»).
c-compiler = "*"
binutils = "*"
make = "*"
```

Другие стеки — те же поля, другие пакеты conda-forge: Go — `go = "1.27.*"`; Java — `openjdk = "25.*"`, `maven` или `gradle`;
C/C++ — `c-compiler`, `cxx-compiler`, `cmake`, `ninja`, `pkg-config`; системные библиотеки — по имени пакета (`openssl`, `libpq`).
Наличие и версии пакета: `as-role ops pixi search <пакет>`.

Проверено на стенде 2026-11-29: Rust 1.100 + `c-compiler` + `binutils` + `make` — `pixi lock` 3 с, `stack-deploy` 43 с, окружение 1,5 ГБ,
`cargo build` крейта с `rustls` (ring) проходит; `cargo fmt` и `cargo clippy` входят в пакет `rust`.
