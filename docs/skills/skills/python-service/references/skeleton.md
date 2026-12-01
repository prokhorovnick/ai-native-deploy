# Образцы кода сервиса

Пакет `search_api` в `services/search-api/src/search_api/`. Версии библиотек закрепляет `uv.lock`; не ставь их вручную в текст.

## `config.py`
```python
from pydantic_settings import BaseSettings, SettingsConfigDict


class Settings(BaseSettings):
    model_config = SettingsConfigDict(extra="ignore")

    app_name: str = "search-api"
    env: str = "dev"
    log_level: str = "INFO"
    database_url: str            # из Secret, без умолчания
    kafka_bootstrap: str         # адрес брокера задаёт Ops, без умолчания
    kafka_topic_prefix: str = ""  # stage: "stage." — предложение до решения архитектора (один брокер на stage и prod)
```

## `logging.py` — JSON в stdout
```python
import json
import logging
import os
import sys
from datetime import datetime, timezone

_RESERVED = set(logging.LogRecord("", 0, "", 0, "", (), None).__dict__) | {"message", "asctime"}


class JsonFormatter(logging.Formatter):
    def format(self, record: logging.LogRecord) -> str:
        doc = {
            "time": datetime.fromtimestamp(record.created, timezone.utc).isoformat(timespec="milliseconds"),
            "level": record.levelname,
            "message": record.getMessage(),
            "app": os.environ.get("APP_NAME", "app"),
            "env": os.environ.get("BUILD_SHA", "dev"),
            "extra": {k: v for k, v in record.__dict__.items() if k not in _RESERVED},
        }
        if record.exc_info:
            doc["exception"] = self.formatException(record.exc_info)
        return json.dumps(doc, ensure_ascii=False, default=str)


def setup_logging(level: str = "INFO") -> None:
    handler = logging.StreamHandler(sys.stdout)
    handler.setFormatter(JsonFormatter())
    logging.getLogger().handlers[:] = [handler]
    logging.getLogger().setLevel(level)
```
Использование: `log.info("track_created", extra={"track_id": tid})` — `message` постоянный идентификатор события, параметры — в `extra`; секретов и ПДн в `extra` нет.

## `observability.py` — метрики, пробы на порту 9000, middleware
```python
import threading
import time
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
import logging

from fastapi import Request
from prometheus_client import CONTENT_TYPE_LATEST, Counter, Histogram, generate_latest

log = logging.getLogger("http")
REQUESTS = Counter("http_requests_total", "HTTP-запросы", ["method", "path", "status"])
LATENCY = Histogram("http_request_duration_seconds", "Длительность HTTP-запроса, с", ["method", "path"])


class Health:
    def __init__(self) -> None:
        self.started = False
        self.ok = False
        self.checked_at = 0.0

    def ready(self) -> bool:
        return self.started and self.ok and time.monotonic() - self.checked_at < 15


def start_ops_server(health: Health, port: int = 9000) -> ThreadingHTTPServer:
    class Handler(BaseHTTPRequestHandler):
        def do_GET(self) -> None:  # noqa: N802
            if self.path == "/metrics":
                self._send(200, generate_latest(), CONTENT_TYPE_LATEST)
            elif self.path == "/startz":
                self._send(200 if health.started else 503, b"ok" if health.started else b"starting")
            elif self.path == "/readyz":
                ready = health.ready()
                self._send(200 if ready else 503, b"ok" if ready else b"not ready")
            else:
                self._send(404, b"")

        def _send(self, code: int, body: bytes, ctype: str = "text/plain") -> None:
            self.send_response(code)
            self.send_header("Content-Type", ctype)
            self.send_header("Content-Length", str(len(body)))
            self.end_headers()
            self.wfile.write(body)

        def log_message(self, *args: object) -> None:
            return

    server = ThreadingHTTPServer(("0.0.0.0", port), Handler)
    threading.Thread(target=server.serve_forever, daemon=True).start()
    return server


async def metrics_middleware(request: Request, call_next):  # type: ignore[no-untyped-def]
    start = time.perf_counter()
    status = 500
    try:
        response = await call_next(request)
        status = response.status_code
        return response
    finally:
        route = request.scope.get("route")
        path = route.path if route else "unmatched"
        elapsed = time.perf_counter() - start
        REQUESTS.labels(request.method, path, str(status)).inc()
        LATENCY.labels(request.method, path).observe(elapsed)
        log.info("request_done", extra={"method": request.method, "path": path, "status": status, "elapsed_ms": round(elapsed * 1000, 1)})
```

## `main.py`
```python
import asyncio
import time
from contextlib import asynccontextmanager

import uvicorn
from fastapi import FastAPI
from sqlalchemy import text
from sqlalchemy.ext.asyncio import async_sessionmaker, create_async_engine

from .config import Settings
from .logging import setup_logging
from .observability import Health, metrics_middleware, start_ops_server


async def watch_dependencies(health: Health, sessions: async_sessionmaker) -> None:
    while True:
        try:
            async with sessions() as s:
                await s.execute(text("select 1"))
            health.ok = True
        except Exception:  # noqa: BLE001 — любая ошибка зависимости = не готов
            health.ok = False
        health.checked_at = time.monotonic()
        await asyncio.sleep(5)


def create_app(settings: Settings | None = None) -> FastAPI:
    settings = settings or Settings()
    setup_logging(settings.log_level)
    engine = create_async_engine(settings.database_url)
    sessions = async_sessionmaker(engine, expire_on_commit=False)
    health = Health()

    @asynccontextmanager
    async def lifespan(app: FastAPI):
        ops = start_ops_server(health)
        watcher = asyncio.create_task(watch_dependencies(health, sessions))
        health.started = True
        yield
        health.ok = False          # readiness падает — трафик уходит до остановки
        watcher.cancel()
        ops.shutdown()
        await engine.dispose()

    app = FastAPI(lifespan=lifespan)
    app.state.sessions = sessions
    app.middleware("http")(metrics_middleware)
    # app.include_router(...)  — роутеры из api/
    return app


def run() -> None:
    uvicorn.run(create_app(), host="0.0.0.0", port=8000, log_config=None, access_log=False, timeout_graceful_shutdown=25)
```
`__main__.py`: `from .main import run; run()` — так `python -m search_api` запускает сервис. Тест пробы: `/readyz` отвечает 503, пока `watch_dependencies` не отработал.

## Тест ручки (без сети)
```python
import httpx
import pytest

from search_api.main import create_app


@pytest.mark.asyncio
async def test_search_empty_genre_returns_all(settings_sqlite):
    app = create_app(settings_sqlite)
    async with httpx.AsyncClient(transport=httpx.ASGITransport(app=app), base_url="http://t") as c:
        r = await c.get("/api/v1/search", params={"genre": ""})
    assert r.status_code == 200
```

## `Dockerfile`
```dockerfile
FROM python:3.12-slim-bookworm AS build
RUN pip install --no-cache-dir uv==0.13.10
WORKDIR /app
COPY pyproject.toml uv.lock ./
RUN uv sync --locked --no-dev --no-install-project
COPY src ./src
COPY migrations ./migrations
COPY alembic.ini ./
RUN uv sync --locked --no-dev

FROM python:3.12-slim-bookworm
RUN useradd --uid 10001 --no-create-home --shell /usr/sbin/nologin app
WORKDIR /app
COPY --from=build /app /app
ARG BUILD_SHA=dev
ENV PATH=/app/.venv/bin:$PATH BUILD_SHA=$BUILD_SHA APP_NAME=search-api PYTHONUNBUFFERED=1
USER 10001
EXPOSE 8000 9000
CMD ["python", "-m", "search_api"]
```

## `Makefile`
```make
.PHONY: test lint build
test:
	uv run pytest --cov=src --cov-report=xml --cov-report=term-missing
lint:
	uv run ruff format --check . && uv run ruff check . && uv run mypy src
build:
	uv build --wheel
```
