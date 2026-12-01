# Mermaid C4 в ADR (только иллюстрация изменения)

Источник правды об архитектуре — модель dg в `arch`; Mermaid показывает, **что меняется** в этой фиче. Разрешены `C4Context`,
`C4Container`, `sequenceDiagram`, `stateDiagram-v2`. ≤ 15–20 элементов на диаграмму.

```mermaid
C4Context
  title C1: Поиск — фильтр по жанру
  Person(user, "Слушатель", "ищет треки")
  System(search, "Поиск", "выдача с фильтром по жанру (изменяется)")
  System_Ext(catalog, "Каталог", "жанры треков (внешняя)")
  System(reco, "Рекомендации", "потребляет события поиска")
  Rel(user, search, "ищет", "HTTPS")
  Rel(search, catalog, "читает жанры", "HTTP")
  Rel(search, reco, "SearchQueried", "Kafka")
```
```mermaid
C4Container
  title C2: Поиск — фильтр по жанру
  Container(api, "search-api", "Python", "добавляет параметр genre (изменяется)")
  ContainerDb(db, "search-db", "PostgreSQL", "колонка genre (изменяется)")
  ContainerQueue(topic, "search_query.events", "Kafka", "SearchQueried v1.1 (изменяется)")
  Rel(api, db, "читает и пишет", "SQL")
  Rel(api, topic, "публикует SearchQueried", "Kafka")
```
Пометки: `(в разработке)` — новое; `(изменяется)`; `(выводится)`; `(внешняя)`; `(хранилище)`. Связи: «новая», «удаляется».
Не пиши цвета и координаты; не используй другие типы диаграмм (рендер без внешних инструментов).
После выкатки C1–C3 переносятся в `arch` скиллом моделей dg; пометки «в разработке» в модель не попадают.
