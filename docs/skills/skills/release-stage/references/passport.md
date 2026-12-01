# Паспорт релиза (аннотация `PASSPORT`)

Одна аннотация, поля через `;`. Читает `ops` на L6: всё, что нужно для выкатки и отката, должно быть внутри. Секреты — только пути Vault.

```
task <rel> annotate "PASSPORT v1.4.0; sha 5d4c3b2a; сервисы search-api (каталог services/search-api, localhost:30500/search/search-api), web (каталог web, localhost:30500/search/web); установка образы из тега v1.4.0, метки в newTag оверлея prod, kubectl -n search-prod apply -k deploy/overlays/prod, миграция 0007 перед выкаткой search-api, проверки Ops: GET :9000/readyz у svc/search-api; откат kubectl -n search-prod rollout undo deploy/search-api deploy/web; интеграции топик track.events v1.1 (новый тип TrackIndexed), GET /api/v1/search?genre; миграции 0007 add ix_track_genre, обратима (alembic downgrade -1); секреты secret/products/search/prod/search-api, secret/products/search/prod/kafka; отв. techlead"
```

| Поле | Что писать | Откуда |
|---|---|---|
| версия | `vX.Y.Z` по правилу из `release-stage` (п. 4) | `git log` с прошлого тега |
| sha | `sha8` `main`, из которого собраны образы | `git rev-parse --short=8 HEAD` |
| сервисы | компонент, **каталог с `Dockerfile`** (по нему Ops собирает образ из тега) и образ; тег prod = версия | `deploy/base/*`, `services/*`, `web` |
| установка | порядок для prod: миграции, `apply -k deploy/overlays/prod`; метку образа `vX.Y.Z` подставляет `ops` в `newTag` оверлея prod из тега; порт проб (`9000`) | `deploy/overlays/prod` |
| откат | команда возврата на прошлую версию; для миграций — шаг отката или «необратима: <как восстанавливаться>» | `rollout undo`, `alembic downgrade` |
| интеграции | топики и версии событий, изменённые ручки, потребители, которых затрагивает | `contracts/`, `spec.md` §5–6 |
| миграции | номера, что делают, обратимость | `migrations/` |
| секреты | пути Vault prod, которые должны существовать (значений нет) | `spec.md` §7, `README.md` сервисов |
| ответственный | `techlead` | — |

Бэкфлипы данных, одноразовые Job, окна, особые условия — в конец поля «установка».
