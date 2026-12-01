---
name: react-web
description: "Используй, когда фронтенд-разработчику нужно сделать или изменить React-веб в products/<продукт>/web: «добавь экран», «подключи метод API шлюза», «исправь форму», «покрой тестами компонент», «Dockerfile для web». React + TypeScript + Vite, типы из openapi.yaml, обращение только к шлюзу, тесты Vitest и msw, nginx без root."
---

# React-веб: экран, API шлюза, тесты, образ

Веб-приложение — `products/<продукт>/web/`. Оно общается **только со шлюзом** по относительным адресам `/api/…`; контракт шлюза — `openapi.yaml` фичи.
Правила — `knowledge/development/code-conventions.md` (раздел React), структура — `service-template.md`. Образцы — `references/skeleton.md`.

## Использовать для
- нового экрана, компонента, формы, вызова метода API; исправления бага интерфейса (ветка `bugfix/…`, регрессионный тест);
- создания каркаса `web/` (первый экран продукта), `Dockerfile`, `nginx.conf`, `Makefile`.

## Никогда не использовать для
- Rust-клиентов (скилл Rust-клиента), серверных ручек и событий (скилл Python-сервиса);
- правки `contracts/openapi.yaml`: расхождение контракта и шлюза — `HANDOFF` техлиду, а не обход на клиенте;
- манифестов `deploy/` (их пишет техлид).

## Порядок действий
1. **Вход.** Раздел `spec.md`, `contracts/openapi.yaml`, критерий в `tasks.md`, тексты и макеты, если приложены. Готово, когда выписан список экранов, состояний и вызовов API задачи, и у каждого вызова есть операция в `openapi.yaml`.
2. **Каркас** (если нет `web/`): в worktree `npm create vite@latest web -- --template react-ts`; `.npmrc` с `save-exact=true`; dev-зависимости:
   `npm i -D vitest jsdom @testing-library/react @testing-library/user-event @testing-library/jest-dom msw eslint typescript-eslint eslint-plugin-react-hooks prettier openapi-typescript`.
   `package-lock.json` — в коммит; `tsconfig` — `strict: true`.
3. **Типы API.** `npx openapi-typescript /home/openchamber/workspaces/office/spec/<продукт>/<ГГГГ-ММ-ДД>-<фича>/contracts/openapi.yaml -o src/api/schema.d.ts`; первой строкой файла — комментарий `// generated: spec@<sha8> contracts/openapi.yaml` (`git -C spec rev-parse --short=8 HEAD`). Вручную типы ответа не пиши.
4. **Клиент.** Один модуль `src/api/client.ts` (образец в `references/skeleton.md`): база `/api`, таймаут, разбор ошибок в понятное сообщение. Прямых адресов сервисов, токенов и секретов нет.
5. **Экраны.** Функциональные компоненты и хуки; у каждого запроса есть состояния загрузки, ошибки и пустого результата; тексты — по-русски в одном месте (`src/i18n/ru.ts`); у полей `label`, у кнопок текст или `aria-label`.
6. **Тесты.** Vitest + Testing Library + `msw` (обработчики по `openapi.yaml`): на каждое изменение — тест от лица пользователя (роль, текст); ошибка шлюза (500, таймаут) и пустой результат — отдельные тесты; для бага — регрессионный, упавший до исправления.
7. **Проверки.** `make lint test build`: `eslint`, `prettier --check`, `tsc --noEmit`, `vitest --run`, `vite build` без предупреждений; `npm audit --audit-level=high` без находок.
8. **Образ.** `Dockerfile` (сборка → `nginxinc/nginx-unprivileged`), `nginx.conf` с JSON-логом доступа, `/readyz`, `/startz`, SPA-fallback — образец в `references/skeleton.md`. `/metrics` у статики нет: в `Review:` — «нет /metrics (статика)». Образ собирает `techlead`.
9. **Передача.** DoD L1 (`processes.md`), скилл ветки и коммитов: коммиты с `Task:`, `Review:` (QA Notes — экраны и действия «было → стало»), `HANDOFF` тестировщику.

## Типичные ошибки
- Инструмент вне базового стека (компилятор, другой язык или версия, системная библиотека) поставлен самостоятельно, а не задачей Ops: стек продукта — `stack <продукт> <команда>`, нет его — блокер PM.
- Адрес сервиса в коде вместо `/api/…`; `fetch` без таймаута и без обработки ошибок.
- Типы ответа написаны вручную и разошлись с `openapi.yaml`.
- Токен в `localStorage` или `VITE_*` (эти значения попадают в сборку и публичны).
- Тест проверяет внутреннее состояние компонента или снимок целиком, а не поведение пользователя.
- `any`, подавление `eslint` без причины, `dangerouslySetInnerHTML`.
- `package-lock.json` не закоммичен или версии с `^`.

## Проверь
- [ ] diff только в `web/**`; `package-lock.json` в коммите; нет `.env`, `node_modules`, `dist`;
- [ ] все вызовы API есть в `openapi.yaml`, типы сгенерированы, адреса относительные;
- [ ] состояния загрузки, ошибки и пустого результата реализованы и покрыты тестами;
- [ ] `make lint test build` зелёные, `npm audit --audit-level=high` чист;
- [ ] `Dockerfile` не от root, `/readyz` и `/startz` в `nginx.conf`, JSON-лог в stdout;
- [ ] в `Review:` есть QA Notes и пометка про `/metrics`.
