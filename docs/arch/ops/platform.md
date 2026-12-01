# Ops-архитектура платформы

Ведёт `ops`. Модель dg — `platform.hcl`, этот файл — пояснения к ней (порты, тома, пороги, доступы). Обновляется в день
выкатки или изменения инфраструктуры. Основание — ADR
`spec/platform/2026-11-29-razvertyvanie-sredy/adr.md`, договор `knowledge/general/conventions.md`.
Версии и образы — только в `platform/versions.env`; манифесты — `platform/k8s/*`, `platform/lib/*`; здесь ссылки, не копии.
С 2026-12-02 офис и инфраструктура — на разных серверах (ADR P23): офис (OpenChamber с агентами) ставит `install.sh`,
инфраструктуру — агент `meta` (`platform-install` → `platform/install-server.sh`), офис подключается к ней туннелем
WireGuard (`office-connect`).

## 1. Хост и кластер

| Что | Значение |
|---|---|
| Сервер офиса | Debian 12/13, от 2 ГБ ОЗУ; Docker, контейнер `ai-native-office` (образ `ai-native/office` — OpenChamber + инструменты агентов + снимок репозитория), память до 2 ГБ; тома `ai-native-office-data` (`/data`: `~/.config`, `~/.local`, `~/workspaces`, `~/git`, `~/.task`) и `ai-native-office-run` (`/var/run/office`: ключи ролей, meta, туннель); порт 3000 |
| Сервер инфраструктуры | Debian 13 minimal, от 8 ГБ ОЗУ, 4 vCPU, 60 ГБ диска; один узел; фаервол хоста — снаружи 22, 80, 443/tcp и 51820/udp |
| Связь офиса | WireGuard: инфраструктура `10.99.0.1` (служба `wg-quick@wg-office`), офис `10.99.0.2`; офису маршрутизируются сети подов `10.42.0.0/16` и сервисов `10.43.0.0/16`, имена `*.cluster.local` — через dnsmasq офиса в CoreDNS; Gateway ведёт `https://<домен>` на OpenChamber офиса (Service без селектора `office/openchamber` → `10.99.0.2:3000`) |
| Кластер | k3s (версия — `K3S_VERSION`), Traefik выключен, чарты ставит встроенный helm-controller; helm и istioctl на хосте не нужны |
| Сеть | Istio ambient без сайдкаров (`platform=k3s`, версия — `ISTIO_VERSION`), вход через Gateway API, distroless-образы |
| Gateway | `public` в `istio-ingress`: `:80` (HTTP, OpenChamber; на сервере с доменом — редирект на https), `:443` (apex `<домен>` и `*.<домен>`, TLS `gateway-tls`) |
| TLS | Let's Encrypt на Gateway — только на сервере с доменом (`install.sh --domain`) |
| Хосты | пользователь `meta` с sudo на обоих серверах; ключ meta — в томе офиса; `host` (сервер офиса) и `host -s <сервер>` — только роль `meta` |
| Локальный стенд | контейнеры `ai-native-office-host` (Docker внутри, офис до 2 ГБ; `127.0.0.1:3000`) и `ai-native-dev-1` (инфраструктура, `--lab`: домен `localtest.me`; `127.0.0.1:8443→443`, `8080→80`), сеть Docker `ai-native` |

## 2. Namespaces

| Namespace | Что внутри | Ambient |
|---|---|---|
| `office` | git (gitolite), Taskwarrior, Service `openchamber` (вход на офис через туннель) | да |
| `security` | Authelia, Vault | да |
| `infra` | Kafka, registry, BuildKit | да |
| `observability` | VictoriaLogs, VictoriaMetrics, Fluent Bit | да |
| `istio-system` | Istio | нет |
| `istio-ingress` | Gateway `public` | нет |
| `<продукт>-stage`, `<продукт>-prod` | продукт; создаёт `product-create <продукт>` (`ops`) | требование к `product-create` |

## 3. Компоненты

| Компонент | Namespace | Реализация | Состояние данных | Как пользуются агенты |
|---|---|---|---|---|
| OpenChamber | сервер офиса | образ `ai-native/office` на `OPENCHAMBER_IMAGE`, `OPENCHAMBER_API_ONLY=true`, пароль из `install.sh`, агент по умолчанию `pm`; режим `local` (до инфраструктуры: git в `~/git`, задачи в `~/.task`) или `cluster` | тома офиса | Desktop → Add server; проект `office` |
| CLI агентов | сервер офиса | в образе, закреплённые бинарники с sha256 (`tools.lock`) в `/opt/tools/bin`: `kubectl`, `buildctl`, `jq`, `yq`, `uv`, `dg`, `curl`, `make`, `pixi`, `taskwarrior` | образ | PATH |
| git | `office` | Alpine + git + sshd + gitolite, StatefulSet; ключ на роль, права по веткам и путям | том репозиториев | `git` по SSH: `git@git.office.svc.cluster.local`; запись — `as-role` |
| Стеки продуктов | сервер офиса | `stacks/<продукт>/pixi.toml` + `pixi.lock` (conda-forge, sha256), `stack-deploy` (Ops) ставит в `~/.local/stacks/<продукт>` | том `~/.local` (~1,5 ГБ на стек Rust + C) | `stack <продукт> <команда>` |
| Taskwarrior | `office` | `debian:forky-slim` + taskwarrior 3.5, отдельный контейнер | том данных | обёртка `task` → `kubectl exec` (kubeconfig офиса через туннель) |
| Vault | `security` | официальный чарт, raft на томе; автоанзил ключом из Secret, смонтированным только в сайдкар | том raft | обёртка `vault` → `kubectl exec`; UI `vault.<домен>` за Authelia |
| Authelia | `security` | файл пользователей + SQLite; учётки заказчика и ролей; ext_authz Istio | том | веб-входы: stage продуктов, vmui, Vault UI |
| Kafka | `infra` | apache/kafka, KRaft, один брокер, свои манифесты | том | обёртка `kafka` → `kubectl exec` |
| registry | `infra` | `registry:3` | том образов | `registry.infra.svc.cluster.local:5000`; узел тянет `localhost:30500/...` |
| BuildKit | `infra` | rootless | кэш (чистится после сборки) | `buildctl --addr tcp://buildkitd.infra.svc.cluster.local:1234` |
| VictoriaLogs | `observability` | одиночный сервер, хранение 14 дней | том | LogsQL: `http://victoria-logs.observability.svc.cluster.local:9428`; UI `logs.<домен>` |
| Fluent Bit | `observability` | DaemonSet → VictoriaLogs | — | сбор stdout всех подов |
| VictoriaMetrics | `observability` | одиночный сервер, хранение 14 дней | том | PromQL: `http://victoria-metrics.observability.svc.cluster.local:8428`; UI `metrics.<домен>` |

Расписания (scheduled tasks OpenChamber, файлы в `~/.agents/loops/`): `monitoring` — `0 */3 * * *`, `finance` — `0 3 * * 1`.
Работают, пока запущен сервер OpenChamber; в файле расписания нужна модель — её указывает Ops, это не файл агента.

## 4. Потоки

Состав, вложенность и связи — в модели dg `platform.hcl` (источник правды; при изменении состава правится сначала она,
потом этот текст). Виды `arch/views.hcl`:

| Вид | Что показывает |
|---|---|
| `ops-platform` | сервер → k3s → namespaces (часть свёрнута) и компоненты |
| `ops-platform-flows` | потоки между компонентами, заказчиком, моделями и Let's Encrypt (без томов) |
| `ops-platform-storage` | компоненты с данными и их тома |

Проверка и картинка: `dg check -C arch`; `dg export -C arch --view ops-platform-flows --format png --out /tmp/flows.png`
(нужен Chrome; картинки не коммитятся). У рабочих нагрузок в модели есть свойства `ports` и `image_var` (имя переменной образа
в `platform/versions.env`) — данные для людей и инструментов, на картинку не влияют.

Потоки по ролям:
- Агент → git: ключ gitolite роли через `as-role`; `main` продуктов — только ключ `techlead`; теги `vX.Y.Z` — `ops`.
- Агент → Kubernetes: kubeconfig роли через `as-role`: stage — `techlead`, всё — `ops`, чтение — `monitoring`, `finance`, `security`.
- Агент → Vault: токен роли; пути и читатели — `conventions.md`.
- Сервис продукта → логи: JSON в stdout → Fluent Bit → VictoriaLogs (контракт полей: `namespace`, `app`, `pod`, `level` — проверяет Ops в смоуке).
- Сервис продукта → метрики: `/metrics`; пробы `/readyz`, `/startz` на отдельном порту.
- Платформа → модели: HTTPS наружу, провайдер `LLM_*`; входит только text.

## 5. Порты

| Что | Порт | Доступ | Источник |
|---|---|---|---|
| Gateway HTTP | 80 | внешний; локально `127.0.0.1:3000` | `platform/k8s/20-gateway.yaml`, `local/up.sh` |
| Gateway HTTPS | 443 | внешний; локально `127.0.0.1:8443` | то же |
| k3s API | 6443 | локально `127.0.0.1:6443`; на сервере наружу не публиковать | `local/up.sh` |
| git (sshd) | 22 | только внутри кластера: `git.office.svc.cluster.local` | `conventions.md` |
| registry | 5000 внутри; `localhost:30500` для узла | внутри кластера и узел | `conventions.md` |
| BuildKit | 1234 | внутри кластера | `conventions.md` |
| VictoriaLogs | 9428 | внутри кластера; людям — `logs.<домен>` за Authelia | `conventions.md` |
| VictoriaMetrics | 8428 | внутри кластера; людям — `metrics.<домен>` за Authelia | `conventions.md` |
| OpenChamber, Authelia, Vault, Kafka | порты по умолчанию образов (3000, 9091, 8200, 9092/9093) | внутри кластера; веб-входы через Gateway | план: сверить с манифестами `platform/k8s/*` после выкатки |

Адреса для людей (всё по HTTPS через Gateway, за Authelia): `auth.<домен>`, `logs.<домен>`, `metrics.<домен>`,
`vault.<домен>`, stage продуктов — `<продукт>-stage.<домен>`. OpenChamber — на apex `<домен>` (локально `http://127.0.0.1:3000`).

## 6. Хранилища

| Что | Где | Состояние |
|---|---|---|
| Репозитории | том git | постоянный; бэкапов нет (решение заказчика) |
| Данные Taskwarrior | том Taskwarrior | постоянный |
| Vault | raft на томе; ключ автоанзила в Secret (только сайдкар) | постоянный |
| Authelia | файл пользователей + SQLite на томе | постоянный |
| Kafka | KRaft на томе | постоянный; один брокер |
| Образы | том registry | кэш BuildKit чистится после сборки |
| Логи, метрики | тома VictoriaLogs и VictoriaMetrics | хранение 14 дней: **всё нужное postmortem копируется в файл инцидента** |
| OpenChamber | тома `~/.config`, `~/.local`, `~/.ssh`, `~/workspaces` | постоянные; весь HOME не монтируется |
| Локальный стенд | тома `ai-native-rancher`, `ai-native-kubelet`, `ai-native-state` | постоянные; `destroy.sh` — отдельной командой |

Повторный `install.sh` ничего не стирает; удаление — отдельной командой с подтверждением, тома — только с явным флагом.

## 7. Ресурсы и пороги

Фактические requests и limits — в манифестах `platform/k8s/*` (источник правды); значения определяются замерами смоука.

| Что | Значение |
|---|---|
| Узел | 8 ГБ ОЗУ, 4 vCPU, 60 ГБ диска (минимум); запас на продукты — `finance` проверяет еженедельно |
| Бюджет локального стенда | ≤ 8–9 ГБ диска Mac; стоп при < 6 ГБ свободных |
| Пороги аудита (стартовые, утверждает заказчик) | факт < 30 % от requests за окно — кандидат на уменьшение; requests > 80 % `allocatable` — риск; диск > 80 % — тревога |
| Порог обхода мониторинга | диск `/` свободно < 15 % — наблюдение; ошибки сервиса > 1 % — инцидент по таблице SEV |
| Продукты | одна реплика на stage допустима; для prod число реплик решает ADR (на узле 8 ГБ «минимум 2» Звука — не по умолчанию) |

Расширение ресурсов (узел, requests, токены) — только после письменного согласования `finance`; выполняет `ops`.

## 8. Доступы

| Что | Кто |
|---|---|
| `kubectl` stage | `techlead` |
| `kubectl` всё, тегирование `vX.Y.Z`, `product-create` | `ops` |
| `kubectl` чтение | `monitoring`, `finance`, `security` |
| Vault | пути и читатели — `conventions.md`; ключ автоанзила — только сайдкар Vault |
| Authelia | учётки заказчика и ролей ведёт `ops` |
| `host` | только `meta`; по прямому поручению заказчика |
| `office-deliver` | только `methodologist` |

## 9. Наблюдаемость и обход

Обход `monitoring` каждые 3 часа читает: ноды и поды (не Running, Warning-события, PVC не Bound, рестарты), `kubectl top`,
метрики VictoriaMetrics (`up == 0`, ошибки и p95 сервисов), логи VictoriaLogs (доля `level:ERROR` по `namespace`, `app`;
«молчащие» сервисы сверяются с таблицами сервисов в `ops/<продукт>.md`, а для платформы — с разделом 3). Платформа сама под наблюдением: поды Fluent Bit, VictoriaLogs и
VictoriaMetrics Ready, `stats` возвращает свежие данные. В план входит проверка, нужны ли `metrics-server`, kube-state-metrics,
node-exporter и даёт ли ambient без waypoint L7-метрики.

## 10. Runbook (шаблон `ops/runbooks/<сервис>.md`)

1. **Сведения:** сервис, namespace, владелец, версия, зависимости.
2. **Симптом и влияние:** как проявляется, кого затрагивает.
3. **Первые проверки:** запросы LogsQL и PromQL, `kubectl` на чтение.
4. **Восстановление:** шаги с командами `as-role ops …`.
5. **Откат и эскалация:** откат по плану из паспорта релиза; когда звать PM и `techlead`.
6. **Проверка восстановления:** метрики и пробы, которые подтверждают.
7. **Поддержка:** когда обновлён, кто.
У каждого алерта и сервиса из таблиц `ops/<продукт>.md` runbook с тем же именем.

## 11. Границы v1 и известные ограничения

- Все агенты в одном процессе OpenCode; изоляция — deny-правила, ключи gitolite и kubeconfig по ролям (ADR P15).
- Глубина вызова субагентов — 2 (`experimental.subagent_depth`): PM → техлид → разработчики; глубже цепочек в процессах нет.
- OpenChamber, под тестов агентов и BuildKit — вне ambient-сетки (`istio.io/dataplane-mode: none`): им нужны внешние
  реестры пакетов, а ztunnel при недоступном адресе сбрасывает принятое соединение, и клиент не пробует другие адреса.
- Namespaces платформы — только чтение для ролей агентов (политика допуска `office-platform-readonly`, ADR P21):
  меняет их `install.sh`; ролям — удаление пода (рестарт), учётки Authelia (ops), политика шлюза `<продукт>-<среда>-*`.
- Vault: автоанзил ключом из Secret на одном сервере — компромисс; доступ к хосту = доступ к Vault.
- Один брокер Kafka, одна реплика большинства компонентов, бэкапов нет; веб OpenChamber/OpenCode, Grafana, CI-сервер, sync-сервер
  Taskwarrior не развёрнуты (по решению заказчика).
- Расписания работают только пока запущен OpenChamber.
- Перезапуск узла: поды, поднятые раньше сетки ambient, остаются без перехвата (через шлюз — 503). Служба хоста
  `ai-native-mesh-heal` один раз после старта k3s перезапускает их (`platform/host/mesh-heal.sh`); OpenChamber доступен
  примерно через 7 минут после старта узла. Повторить вручную: удалить `/var/lib/ai-native/mesh-heal.boot` и запустить
  `sudo /usr/local/sbin/ai-native-mesh-heal`.
- Нехватка места на узле может повредить файлы данных при записи (найдено на стенде: контрольная точка Kafka) —
  восстановление по `runbooks/kafka.md`; порог тревоги по диску — 80 %.
- k3s + Istio ambient внутри Docker Desktop (локальный стенд) — как kind; если ambient не поднимется — сообщить заказчику.

## История
| Дата | Что изменилось | Основание |
|---|---|---|
| 2026-11-29 | документ создан по ADR платформы и договору среды | `adr.md` платформы |
| 2026-11-29 | служба `ai-native-mesh-heal`, runbook Kafka | сбой стенда: нехватка места на Mac, перезапуск узла |
