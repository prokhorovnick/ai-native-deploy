# Образец конвейера `etl/events/`

```
etl/events/
  Dockerfile  Makefile  README.md  pyproject.toml  uv.lock
  sql/001_events_target.sql          DDL с COMMENT ON
  src/etl_events/{__main__.py, main.py, config.py, logging.py, extract.py, transform.py, load.py, state.py}
  tests/{test_transform.py, test_idempotency.py, test_state.py}
```
`logging.py` — тот же `JsonFormatter`, что у сервиса (`python-service/references/skeleton.md`).

## `main.py` — прогон окна
```python
import argparse
import logging
import time
from datetime import datetime, timezone

from .config import Settings
from .extract import read_chunks
from .load import upsert_chunk, save_rejects
from .state import get_watermark, set_watermark
from .transform import transform_chunk

log = logging.getLogger("etl")


def run(argv: list[str] | None = None) -> int:
    p = argparse.ArgumentParser()
    p.add_argument("command", choices=["run"])
    p.add_argument("--since")
    p.add_argument("--until")
    p.add_argument("--dry-run", action="store_true")
    args = p.parse_args(argv)
    cfg = Settings()
    started = time.monotonic()
    since = datetime.fromisoformat(args.since) if args.since else get_watermark(cfg)
    until = datetime.fromisoformat(args.until) if args.until else datetime.now(timezone.utc)
    read = written = rejected = 0
    for chunk in read_chunks(cfg, since, until):
        good, bad = transform_chunk(chunk)
        read += len(chunk)
        rejected += len(bad)
        if not args.dry_run:
            written += upsert_chunk(cfg, good)          # идемпотентно: ON CONFLICT (event_id) DO UPDATE
            save_rejects(cfg, bad)
            set_watermark(cfg, chunk[-1]["updated_at"])  # после успешной загрузки чанка
        else:
            written += len(good)
    ratio = rejected / read if read else 0.0
    log.info("etl_run_summary", extra={"read": read, "written": written, "rejected": rejected,
                                       "since": since.isoformat(), "until": until.isoformat(),
                                       "seconds": round(time.monotonic() - started, 1), "dry_run": args.dry_run})
    return 1 if ratio > cfg.max_reject_ratio else 0
```

## `transform.py` — чистая функция
```python
from pydantic import BaseModel, ValidationError


class Event(BaseModel):
    event_id: str
    user_ref: str          # псевдоним, не e-mail
    kind: str
    updated_at: str


def transform_chunk(rows: list[dict]) -> tuple[list[dict], list[dict]]:
    good, bad = [], []
    for row in rows:
        try:
            good.append(Event.model_validate(row).model_dump())
        except ValidationError as e:
            bad.append({"key": str(row.get("event_id")), "reason": e.errors()[0]["msg"]})
    return good, bad
```

## Тест идемпотентности
```python
def test_run_twice_same_window_gives_same_rows(sqlite_cfg, source_rows):
    assert run(["run", "--since", "2026-01-01T00:00:00+00:00", "--until", "2026-01-02T00:00:00+00:00"]) == 0
    first = dump_target(sqlite_cfg)
    assert run(["run", "--since", "2026-01-01T00:00:00+00:00", "--until", "2026-01-02T00:00:00+00:00"]) == 0
    assert dump_target(sqlite_cfg) == first
```

## `sql/001_events_target.sql`
```sql
CREATE TABLE IF NOT EXISTS events_target (
    event_id   text PRIMARY KEY,
    user_ref   text NOT NULL,
    kind       text NOT NULL,
    updated_at timestamptz NOT NULL
);
COMMENT ON TABLE events_target IS 'События из источника, загружены конвейером etl-events';
COMMENT ON COLUMN events_target.event_id IS 'Идентификатор события источника; ключ идемпотентной загрузки';
COMMENT ON COLUMN events_target.user_ref IS 'Псевдоним пользователя (не e-mail)';
COMMENT ON COLUMN events_target.kind IS 'Тип события';
COMMENT ON COLUMN events_target.updated_at IS 'Время изменения в источнике (UTC); по нему двигается watermark';
```

## Режимы запуска
- **CronJob** (batch): манифест в `deploy/base/etl-events/cronjob.yaml` (`deploy-templates.md` в скилле выкладки на stage) — пишет `techlead`; в `README.md` — `cron`, `activeDeadlineSeconds`, ресурсы.
- **Потребитель** (stream): `Deployment` с пробами и `/metrics`, как у сервиса; метрики `events_consumed_total`, `events_failed_total`, lag; commit offset после записи.
- `Makefile`: `test` — `uv run pytest --cov=src --cov-report=xml`; `lint` — `ruff format --check`, `ruff check`, `mypy src`; `build` — `uv build --wheel`.
