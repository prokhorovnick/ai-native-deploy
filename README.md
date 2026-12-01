# AI Native deploy

Офис AI-native разработки: команда из 17 агентов-сотрудников OpenCode работает в OpenChamber по процессам
заказчика (подготовка среды, дискавери → деливери → Ops, баги, инциденты, изменение регламентов). Заказчик
общается с проектным менеджером (PM) из OpenChamber Desktop и может обратиться к любому сотруднику через `@роль`.

Видение и правила — [docs/business-architecture.md](docs/business-architecture.md).

## Как это устроено

- **Офис** — сервер с OpenChamber (OpenCode внутри) и агентами. Ставится одной командой, ничего больше не требует.
- **Инфраструктура** — отдельный выделенный сервер (k3s, git, Taskwarrior, Vault, Authelia, Kafka, логи и метрики,
  сборка образов, stage и prod продуктов). Её ставят сами агенты: PM ведёт процесс «Подготовка среды», `@meta` ставит
  сервер и подключает к нему офис туннелем WireGuard.

## Установка офиса

Сервер: Debian 12/13, от 2 ГБ ОЗУ, 15 ГБ диска, root, доступ в интернет.

```bash
git clone https://github.com/prokhorovnick/ai-native-deploy && cd ai-native-deploy
sudo ./install.sh          # спросит пароль OpenChamber
```

Установка ставит Docker, собирает образ офиса и запускает его (память — до 2 ГБ, `--memory`), в конце проверяет офис.
Повторный запуск ничего не стирает: сессии, задачи и репозитории остаются. Флаги — `./install.sh --help`.

## Подключение и первая задача

1. OpenChamber Desktop → Settings → Remote Instances → Other OpenChamber servers → **Add server** →
   `http://<адрес сервера>:3000` и пароль. До готовой среды порт открыт без шифрования — подключайтесь через
   SSH-туннель (`ssh -L 3000:127.0.0.1:3000 root@<сервер>`, адрес `http://127.0.0.1:3000`) или из доверенной сети.
2. Подключите провайдера моделей (например, OpenCode Go) и выберите модель — в Desktop. Ключи на сервер руками не
   переносятся.
3. Напишите PM: «Подготовь среду для продакшна». Он спросит сервер инфраструктуры (от 4 vCPU, 8 ГБ, 60 ГБ, Debian 13,
   root по ключу) и домен, даст текст для `@meta`; meta покажет свой ключ — добавьте его на сервер. Дальше meta сам
   ставит инфраструктуру (20–40 минут) и подключает офис, PM проверяет среду с Ops и присылает адрес входа —
   `https://<домен>` (Desktop: Add server с тем же паролем).

Логины и токены для внешних систем передавайте PM в чате — он сразу кладёт их в Vault.

## Локальный стенд в Docker

```bash
./local/up.sh             # сервер офиса (Docker внутри, офис до 2 ГБ) и пустой сервер разработки ai-native-dev-1
./local/up.sh --dev-key   # добавить ключ meta на сервер разработки (то, что делает заказчик по просьбе meta)
./local/smoke.sh          # проверки инфраструктуры и офиса
./local/office.sh <cmd>   # команда в контейнере офиса
./local/down.sh           # остановить, данные остаются;  ./local/destroy.sh — удалить
```

Нужен `local/.env`: `OPENCHAMBER_PASSWORD` (создаётся сам) и для проверок агентов — `OPENCODE_GO_API_KEY`,
`LLM_DEFAULT_MODEL`. OpenChamber — `http://127.0.0.1:3000`, после подготовки среды — `https://localtest.me:8443`;
сервисы — `https://auth.localtest.me:8443`, `logs.`, `metrics.`, `vault.` (логин `customer`).

## Что внутри

| Где | Компонент | Зачем |
|---|---|---|
| офис | OpenChamber 2.8.1 (OpenCode 2.4), 17 агентов, 39 скиллов | команда и API для Desktop |
| офис | инструменты агентов (`tools.lock`, sha256), WireGuard | работа агентов, туннель к инфраструктуре |
| инфраструктура | k3s, Istio ambient, фаервол хоста | оркестрация, вход, снаружи только 22/80/443 и туннель |
| инфраструктура | git + gitolite, Taskwarrior | репозитории `spec`, `arch`, `knowledge`, `skills`, `platform`, `stacks`, `products/*`; задачи |
| инфраструктура | Vault, Authelia | секреты; учётки и вход людей и ролей |
| инфраструктура | Kafka, VictoriaLogs, VictoriaMetrics, Fluent Bit, registry, BuildKit | события, логи, метрики, образы |

Подробно — [docs/arch/ops/platform.md](docs/arch/ops/platform.md); процессы —
[docs/politics/general/processes.md](docs/politics/general/processes.md); договор среды для агентов —
[docs/politics/general/conventions.md](docs/politics/general/conventions.md).

## Структура репозитория

```
install.sh                    установка офиса
platform/install-server.sh    установка инфраструктуры (запускает meta: platform-install); шаги — platform/lib/*.sh
platform/office/              образ и обёртки офиса (as-role, task, host, platform-install, office-connect…)
platform/                     версии, манифесты k8s, образы git и Taskwarrior
local/                        стенд в Docker
docs/politics/   → knowledge  процессы, должностные инструкции, регламенты
docs/skills/     → skills     агенты, скиллы, общие правила
docs/spec/       → spec       шаблоны и первая фича (эта платформа)
docs/arch/       → arch       архитектура в dg
tests/                        проверки платформы, офиса и агентов
```

## Проверка

```bash
./local/smoke.sh                                         # инфраструктура (на её сервере) и офис
tests/agents/run.sh                                      # агенты: сценарии по ролям, скиллы, запреты (песочница)
tests/agents/run.sh --scenarios e2e.py --timeout 18000   # сквозной прогон фичи, до 5 ч
tests/agents/compare.py tests/results/agents-A tests/results/agents-B   # прогоны рядом и пороги качества
```

Итоги приёмки — [docs/acceptance.md](docs/acceptance.md).
