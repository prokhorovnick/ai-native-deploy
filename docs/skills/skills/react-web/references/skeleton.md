# Образцы для `web/`

## `src/api/client.ts` — единственная точка обращения к шлюзу
```ts
import type { paths } from "./schema";

const BASE = "/api";
const TIMEOUT_MS = 10_000;

export class ApiError extends Error {
  constructor(public status: number, message: string) {
    super(message);
  }
}

export async function apiGet<P extends keyof paths>(
  path: P,
  query?: Record<string, string | number | undefined>,
): Promise<unknown> {
  const url = new URL(BASE + String(path), window.location.origin);
  for (const [k, v] of Object.entries(query ?? {})) {
    if (v !== undefined && v !== "") url.searchParams.set(k, String(v));
  }
  const ctrl = new AbortController();
  const timer = setTimeout(() => ctrl.abort(), TIMEOUT_MS);
  try {
    const res = await fetch(url, { signal: ctrl.signal, credentials: "same-origin" });
    if (!res.ok) throw new ApiError(res.status, `Ошибка шлюза: ${res.status}`);
    return await res.json();
  } catch (e) {
    if (e instanceof ApiError) throw e;
    throw new ApiError(0, "Нет ответа от сервера, попробуйте позже");
  } finally {
    clearTimeout(timer);
  }
}
```
Типы ответа — из `components["schemas"]` файла `schema.d.ts`; приведение результата к схеме — в слое запросов (`src/api/search.ts`), не в компонентах.

## Тест с msw
```ts
import { render, screen } from "@testing-library/react";
import userEvent from "@testing-library/user-event";
import { http, HttpResponse } from "msw";
import { setupServer } from "msw/node";
import { afterAll, afterEach, beforeAll, expect, test } from "vitest";
import { SearchPage } from "./SearchPage";

const server = setupServer(
  http.get("/api/v1/search", ({ request }) =>
    new URL(request.url).searchParams.get("genre") === "rock"
      ? HttpResponse.json({ items: [{ id: "1", title: "Track" }] })
      : HttpResponse.json({ items: [] }),
  ),
);
beforeAll(() => server.listen({ onUnhandledRequest: "error" }));
afterEach(() => server.resetHandlers());
afterAll(() => server.close());

test("фильтр по жанру показывает найденные треки", async () => {
  render(<SearchPage />);
  await userEvent.type(screen.getByLabelText("Жанр"), "rock");
  await userEvent.click(screen.getByRole("button", { name: "Найти" }));
  expect(await screen.findByText("Track")).toBeInTheDocument();
});

test("ошибка шлюза показывается пользователю", async () => {
  server.use(http.get("/api/v1/search", () => new HttpResponse(null, { status: 500 })));
  render(<SearchPage />);
  await userEvent.click(screen.getByRole("button", { name: "Найти" }));
  expect(await screen.findByRole("alert")).toHaveTextContent("Ошибка шлюза");
});
```

## `Dockerfile`
```dockerfile
FROM node:24-bookworm-slim AS build
WORKDIR /app
COPY package.json package-lock.json ./
RUN npm ci
COPY . .
RUN npm run build

FROM nginxinc/nginx-unprivileged:1.27-alpine
COPY nginx.conf /etc/nginx/conf.d/default.conf
COPY --from=build /app/dist /usr/share/nginx/html
EXPOSE 8080
```
Версию Node закрепи по `node --version` пода (мажор) и `.nvmrc`.

## `nginx.conf` — JSON-лог, пробы, SPA
```nginx
log_format json escape=json '{"time":"$time_iso8601","level":"INFO","message":"request_done","app":"web","extra":{"method":"$request_method","path":"$uri","status":$status,"elapsed_s":$request_time}}';

server {
  listen 8080;
  access_log /dev/stdout json;
  root /usr/share/nginx/html;

  location = /readyz { default_type text/plain; return 200 "ok"; }
  location = /startz { default_type text/plain; return 200 "ok"; }
  location /assets/ { expires 1y; add_header Cache-Control "public, immutable"; }
  location / { try_files $uri /index.html; }
}
```

## `Makefile`
```make
.PHONY: test lint build
test:
	npm ci && npm test -- --run
lint:
	npm ci && npx eslint . && npx prettier --check . && npx tsc --noEmit
build:
	npm ci && npm run build
```
