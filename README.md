# Ядро (ai-native-deploy)

Ядро офиса AI-native разработки: ставит на сервер офиса **OpenCode и OpenChamber** и ничего больше.
Агентов в ядре нет — они ставятся в проект из репозитория харнесса.

## Что внутри

| Где | Что | Зачем |
|---|---|---|
| сервер офиса | Docker, контейнер `ai-native-office` (образ OpenChamber со встроенным OpenCode) | среда, в которой работают агенты проекта |
| сервер офиса | пользователь `meta` (вход по ключу, sudo без пароля) | агент `meta` обслуживает сервер офиса |
| том `ai-native-office-data` | `/data`: конфиг OpenCode и OpenChamber, рабочие каталоги, `/data/projects` | данные переживают переустановку |
| том `ai-native-office-run` | `/var/run/office/meta`: ключ meta и отпечаток сервера | доступ `meta` к серверу офиса |

Инфраструктуры проекта (git, задачи, Vault, реестр, сборка, логи, stage и prod) в ядре нет:
её разворачивает агент `ops` на серверах, которые даёт заказчик.

## Установка

Сервер: Debian 12 или 13, от 2 ГБ ОЗУ, 15 ГБ диска, root, доступ в интернет.

```bash
git clone https://github.com/prokhorovnick/ai-native-deploy && cd ai-native-deploy
sudo ./install.sh --domain opencode.example.com
```

Флаги: `--password-file`, `--domain`, `--memory`, `--swap`, `--port`, `--non-interactive` (`./install.sh --help`).
С `--domain` вход идёт по HTTPS (Caddy, Let's Encrypt; A-запись домена — на этот сервер, порты 80 и 443),
порт OpenChamber тогда открыт только локально. Без домена — `http://<адрес>:3000`.

Память и подкачка контейнера:

- память по умолчанию — 3 ГБ на сервере от 3,6 ГБ ОЗУ, 2 ГБ от 2,6 ГБ, на меньшем сервере ОЗУ минус 512 МБ
  (`--memory` задаёт иначе);
- подкачка по умолчанию — 2 ГБ (`--swap`, `0` — без подкачки): контейнеру разрешено писать в подкачку,
  а не только в память;
- если активной подкачки на сервере меньше, чем запрошено, установщик создаёт файл `/swapfile` нужного
  размера, включает его (`swapon`) и записывает в `/etc/fstab`, чтобы подкачка пережила перезагрузку;
  если это не вышло — предупреждение, установка продолжается; существующая подкачка не уменьшается
  и не отключается.

Повторный запуск ничего не стирает: сессии, настройки и каталоги проектов остаются.
Смена памяти или подкачки пересоздаёт контейнер — тома с данными при этом сохраняются.

## Подключение

1. OpenChamber Desktop → Settings → Remote Instances → Other OpenChamber servers → **Add server** →
   `https://<домен офиса>` (или `http://<адрес>:3000`) и пароль.
2. В Desktop подключите провайдера моделей (например, OpenCode Go) и выберите модель — ключи на сервер не переносятся.

## Харнесс и наём агентов

Агенты и скиллы лежат в отдельном репозитории [`ai-native-harness`](https://github.com/prokhorovnick/ai-native-harness).
Ядро про него ничего не знает: харнесс ставится в проект по команде.

Внутри проекта (каталог с `.opencode/`) OpenCode читает:

```
<проект>/.opencode/agents/<роль>.md     — режимы (агенты)
<проект>/.opencode/skills/**            — скиллы
<проект>/.opencode/commands/*.md        — команды проекта
```

**Как это работает:**

1. Проект создаётся штатно: в OpenChamber Desktop кнопка создания проекта (папка с плюсом) — выбираете каталог
   на сервере офиса, например `/data/projects/<имя>`.
2. В проекте выполняете команду `/office-hire` — она скачивает харнесс (`main`) и кладёт агентов и скиллы в
   `.opencode/`. Версия харнесса — аргументом: `/office-hire v0.3`.
3. Команда доступна в любом проекте: её файл ставит ядро при старте офиса
   (`~/.config/opencode/commands/office-hire.md`).

Повторный `/office-hire` обновляет файлы харнесса (список — в `.opencode/harness.lock`), чужие файлы проекта не трогает.

## MCP-серверы

Публичные MCP-серверы для проектов офиса перечислены в реестре `platform/office/mcp/registry.json`;
управляет ими `office-mcp` (в образе офиса — `/opt/office/bin/office-mcp`).

| Сервер | Где работает | Версия | Что покрывает | Проверка |
|---|---|---|---|---|
| `openstack` — MCP-OpenStack-Ops (MIT) | офис | 5.2.1 | CloudCore и другие облака с OpenStack API: 72 инструмента чтения | проверен 2026-12-23 |
| `gitea` — gitea-mcp (MIT) | офис | 1.14.0 | Gitea и Forgejo: 28 инструментов чтения | проверен 2026-12-23 |
| `ssh` — ssh-mcp (MIT) | офис | 2.34.0 | Linux-стенды по SSH: 16 инструментов | проверен 2026-12-23 |
| `uml-mcp` — UML-MCP (MIT) | офис | 1.5.0 | диаграммы в чате: PlantUML, C4, BPMN, wireframes, state, mindmap, ERD | проверен 2026-12-29 |
| `windows` — Windows-MCP (MIT) | Windows-стенд | 0.9.1 | экран, ввод, команды, файлы, приложения | не проверялся |
| `ios-simulator` — ios-simulator-mcp (MIT) | macOS-стенд | 2.2.1 | симулятор iOS | не проверялся |
| `mobile` — mobile-mcp (Apache-2.0) | стенды Android и macOS | latest | iOS и Android: симуляторы, эмуляторы, устройства | не проверялся |

macOS-стенд: публичного MCP-сервера для управления стендом среди кандидатов нет; покрытие — собственный мост
харнесса `infra-stand-macos`. Пробелы каждого сервера перечислены в реестре (`office-mcp show <id>`).

Правила:

- глобальный конфиг OpenCode не меняется: `office-mcp apply` пишет только в `<проект>/opencode.json`;
- секреты лежат в `~/.config/office-mcp` (каталог 0700, файлы 0600) и в конфигурацию проекта не попадают;
- при старте офиса ничего не устанавливается и не подключается: сервер ставится явно — `office-mcp install <id>`.

Порядок подключения к проекту:

```bash
office-mcp show openstack                 # назначение, покрытие, пробелы
office-mcp install openstack              #среда выполнения в ~/.local/share/office-mcp
office-mcp configure openstack            # шаблон файла окружения и файлов секретов
office-mcp verify openstack               # запуск, авторизация, инструменты, операция, ошибка, переподключение
office-mcp apply openstack --project /data/projects/<имя>
```

CloudCore: `OS_AUTH_HOST=os-api.rocketcloud.ru`, `OS_AUTH_PORT=443/identity`, `OS_AUTH_PROTOCOL=https`,
`OS_ENDPOINT_SOURCE=catalog`, `OS_REGION_NAME` — регион из каталога (`ru-central`).

Проверка на стенде: `tests/mcp/README.md`.

## Диаграммы

В образе офиса — шлюз отрисовки **Kroki** (сервер и движки `erd`, `d2`): второй процесс в контейнере,
слушает только `127.0.0.1:8000`, наружу не публикуется. PlantUML и Graphviz Kroki зовёт из образа офиса.
Образ и версия — в `platform/versions.env` (`KROKI_IMAGE`, закреплён по digest).

Из командной строки:

```bash
kroki plantuml diagram.puml > diagram.svg     # тип, файл (или - для stdin), формат: svg|png|pdf|jpeg
kroki erd schema.puml                         # ERD
kroki structurizr c4.puml                     # C4
```

Через MCP-сервер `uml-mcp` то же самое умеет агент (диаграмма появляется в чате):

```bash
office-mcp install uml-mcp                    # ставится на том офиса, образ не меняется
office-mcp verify uml-mcp
office-mcp apply uml-mcp --project /data/projects/<имя>
```

Типы диаграмм и чем они рисуются:

| Тип | Чем | Примечание |
|---|---|---|
| PlantUML | `kroki plantuml` | класс, последовательность, диаграмма деятельности, развёртывание |
| C4 | `kroki structurizr`, `kroki c4plantuml` | C4-Context/Container/Component; `c4plantuml` требует `!include` и работает в safe-режиме Kroki |
| BPMN | `kroki bpmn` | настоящий BPMN 2.0 (XML): компаньон bpmn-js с headless Chromium |
| UX wireframes | `kroki plantuml` | PlantUML `salt` |
| State diagram | `kroki plantuml` | |
| Mindmap | `kroki plantuml` | PlantUML `@startmindmap` |
| ERD | `kroki erd` | |

Файлы диаграмм, которые сохраняет `uml-mcp`, лежат в `/data/.diagrams` на томе офиса.

Превью в редакторе файлов: расширение «Kroki» (`kroki-diagrams`, живёт в образе) открывает файлы
`*.bpmn` как диаграмму — с зумом и колесом. Остальные типы (`.mmd`, `.d2`, `.wavedrom`, `.svgbob`)
поддержаны службой расширения; манифест расширения — `platform/office/extensions/kroki/package.json`,
сборка — при сборке образа (bun, SDK закреплён в `bun.lock`).

## Проверка

```bash
./tests/stand/up.sh      # стенд в Docker: сервер офиса, внутри ставится ядро из этого репозитория
./tests/stand/down.sh    # остановить (данные остаются)
./tests/stand/destroy.sh # удалить
```

Проверка офиса на сервере: `bash tests/office-smoke.sh` (её же зовёт `install.sh`).
