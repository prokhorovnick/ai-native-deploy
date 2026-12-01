# Пути Vault и права (из `conventions.md`)

| Путь | Кто пишет | Кто читает |
|---|---|---|
| `secret/incoming/*` | `pm` (то, что прислал заказчик) | `ops` |
| `secret/office/*` | `ops` | `ops` |
| `secret/products/<продукт>/stage/*` | `ops` | `ops`, `techlead`, `tester` |
| `secret/products/<продукт>/prod/*` | `ops` | `ops` |
| `secret/data/<продукт>/*` | `ops` | `ops`, `data-analyst`, `data-engineer` |

Путь CLI в таблице = путь в `vault kv`; kv-v2 сам добавляет `data/` в API. Токен роли подставляет `as-role`.
Остальные роли (в т.ч. `business-analyst`, `system-analyst`, `architect`) к Vault не обращаются.

## Команды
```
# pm: положить
as-role pm vault kv put secret/incoming/github-token value=@/tmp/secret-github-token
# data-analyst: список и чтение поля в файл (не в чат)
as-role data-analyst vault kv list secret/data/search
as-role data-analyst vault kv get -field=password secret/data/search/readonly > /tmp/da-search-readonly
```
Несколько полей (логин, пароль, адрес) — отдельные `-field=…`, каждое в свой файл. `vault kv put` с несколькими полями:
`vault kv put secret/incoming/<имя> login=@/tmp/a password=@/tmp/b`.

## Использование прочитанной учётки (`data-analyst`)
```
# PostgreSQL: пароль из файла, только чтение, без вывода в чат
PGPASSWORD="$(cat /tmp/da-search-readonly)" psql "host=<хост из arch/ops/search.md> user=<роль только на чтение> dbname=<бд> options='-c default_transaction_read_only=on'" -c "…"
rm -f /tmp/da-search-readonly
```
Нет клиента БД или доступа с узла — блокер: `HANDOFF data-analyst -> pm`, PM ставит `+ops role:ops` (выдать доступ только на
чтение или клиента).

## Если секрет утёк
`HANDOFF <я> -> pm: утечка секрета <путь/имя>, где: <файл, коммит, лог>` — без значения. SEV1; ротация — `ops`.
