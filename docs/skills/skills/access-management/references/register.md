# Реестр доступов `knowledge/operations/access-register.md`

Секретов, паролей и ключей в файле нет. Одна строка — одно изменение.

```markdown
| Дата | Что | Кому / чему | Уровень | Основание | Срок / ротация |
|---|---|---|---|---|---|
| 2026-12-01 | продукт `search`: репозиторий, namespaces | техлид, ops | repo `products/search`, ns `search-stage`/`search-prod` | `1a2b3c4d` | — |
| 2026-12-01 | секрет `secret/products/search/prod/db` | сервис search-api | Secret в `search-prod` | `1a2b3c4d` | ротация 90 дней, до 2027-03-01 |
| 2026-12-05 | отзыв правила gitolite | роль `backend`, repo `spike/x` | — | `5e6f7a8b` | — |
```
