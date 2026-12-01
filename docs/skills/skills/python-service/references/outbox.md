# Доменные события: outbox, relay, потребитель

Правила: событие — факт об агрегате; топик `<агрегат>.events` (с префиксом окружения `KAFKA_TOPIC_PREFIX`); конверт `id, source, type, version, created_at, data`;
ключ сообщения — id агрегата (порядок событий одного агрегата); JSON ≤ 64 КБ; гарантия at-least-once; тип — причастие прошедшего времени (`TrackCreated`);
версия `MAJOR.MINOR` (расширение полей — минор, ломающее — новый мажор с параллельной публикацией). Типы, версии и поля — только из `contracts/asyncapi.yaml`.

## Таблицы (Alembic)
```python
def upgrade() -> None:
    op.create_table(
        "outbox",
        sa.Column("id", sa.BigInteger, sa.Identity(), primary_key=True, comment="Порядковый номер, определяет порядок отправки"),
        sa.Column("created_at", sa.DateTime(timezone=True), server_default=sa.func.now(), nullable=False, comment="Когда событие записано"),
        sa.Column("event_id", sa.Uuid, nullable=False, unique=True, comment="Идентификатор события (id в конверте)"),
        sa.Column("event_type", sa.Text, nullable=False, comment="Тип события, например TrackCreated"),
        sa.Column("event_channel", sa.Text, nullable=False, comment="Топик Kafka"),
        sa.Column("event_key", sa.Text, nullable=False, comment="Ключ сообщения: id агрегата"),
        sa.Column("data", sa.JSON().with_variant(postgresql.JSONB(), "postgresql"), nullable=False, comment="Конверт события целиком"),
        comment="Исходящие доменные события (transactional outbox)",
    )
    op.create_table(
        "processed_events",
        sa.Column("event_id", sa.Uuid, primary_key=True, comment="Идентификатор обработанного события"),
        sa.Column("processed_at", sa.DateTime(timezone=True), server_default=sa.func.now(), nullable=False, comment="Когда обработано"),
        comment="Обработанные входящие события (идемпотентность потребителя)",
    )
```

## Запись события в одной транзакции с изменением
```python
async def publish(session: AsyncSession, *, source: str, type_: str, version: str, topic: str,
                  aggregate_id: str, data: dict, prefix: str = "") -> None:
    event_id = uuid.uuid4()
    envelope = {"id": str(event_id), "source": source, "type": type_, "version": version,
                "created_at": datetime.now(timezone.utc).isoformat(), "data": data}
    session.add(Outbox(event_id=event_id, event_type=type_, event_channel=f"{prefix}{topic}",
                       event_key=aggregate_id, data=envelope))


async def create_track(sessions, cmd):
    async with sessions() as session, session.begin():         # одна транзакция
        track = await repo.add(session, cmd)
        await publish(session, source="search", type_="TrackCreated", version="1.0",
                      topic="track.events", aggregate_id=str(track.id), data=track.as_event_data())
```
Обработчик ручки Kafka не вызывает. Откат транзакции откатывает и событие.

## Relay (отдельный компонент, одна реплика)
```python
async def relay_forever(sessions, producer: AIOKafkaProducer, batch: int = 100, idle: float = 1.0) -> None:
    while True:
        sent = 0
        async with sessions() as session, session.begin():
            rows = (await session.execute(select(Outbox).order_by(Outbox.id).limit(batch).with_for_update())).scalars().all()
            for row in rows:
                await producer.send_and_wait(row.event_channel, json.dumps(row.data).encode(), key=row.event_key.encode())
                await session.delete(row)
                sent += 1
        OUTBOX_SENT.inc(sent)
        OUTBOX_PENDING.set(await count_pending(sessions))
        if not rows:
            await asyncio.sleep(idle)

producer = AIOKafkaProducer(bootstrap_servers=settings.kafka_bootstrap, acks="all", enable_idempotence=True)
```
Метрики: `outbox_sent_total`, `outbox_pending` (Gauge). Kafka недоступна — события копятся в `outbox`, relay повторяет попытки; `/readyz` relay зелёный, пока доступна БД.
Сбой между отправкой и коммитом даёт дубль — поэтому потребитель идемпотентен.

## Потребитель
```python
consumer = AIOKafkaConsumer("track.events", bootstrap_servers=..., group_id="search-api", enable_auto_commit=False, auto_offset_reset="earliest")

async def consume(consumer, sessions, handlers: dict[tuple[str, int], Callable]) -> None:
    async for msg in consumer:
        ev = json.loads(msg.value)
        key = (ev["type"], int(ev["version"].split(".")[0]))
        handler = handlers.get(key)
        if handler is None:
            if ev["type"] in KNOWN_TYPES:
                log.error("event_unknown_major", extra={"type": ev["type"], "version": ev["version"]})
                raise RuntimeError("неизвестная мажорная версия события")   # падение = инцидент, не пропуск
            await consumer.commit()                                         # тип не наш — пропускаем
            continue
        async with sessions() as session, session.begin():
            if await session.get(Processed, uuid.UUID(ev["id"])) is None:
                await handler(session, ev["data"])
                session.add(Processed(event_id=uuid.UUID(ev["id"])))
        await consumer.commit()                                             # только после сохранения
        CONSUMED.labels(msg.topic, ev["type"]).inc()
```
Подписка — только на нужные топики и типы. Метрики: `events_consumed_total{topic,type}`, `events_failed_total`, lag — по `consumer-groups --describe` (`as-role backend kafka consumer-groups --describe --group <группа>`).
Данных агрегата в событии нет (потребитель не знает агрегат) — запрос актуального состояния по API источника.

## Тесты
- запись события откатывается вместе с транзакцией (исключение после `publish` — в `outbox` пусто);
- relay: два события одного агрегата уходят в порядке `id`; сбой отправки не удаляет строку (фейковый producer);
- потребитель: повтор того же `event_id` не вызывает обработчик второй раз; неизвестная мажорная версия — исключение и лог `event_unknown_major`;
- формат конверта совпадает со схемой `asyncapi.yaml` (проверка `jsonschema` на примере).
