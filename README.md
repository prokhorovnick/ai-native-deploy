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

Флаги: `--password-file`, `--domain`, `--memory`, `--port`, `--non-interactive` (`./install.sh --help`).
С `--domain` вход идёт по HTTPS (Caddy, Let's Encrypt; A-запись домена — на этот сервер, порты 80 и 443),
порт OpenChamber тогда открыт только локально. Без домена — `http://<адрес>:3000`.

Повторный запуск ничего не стирает: сессии, настройки и каталоги проектов остаются.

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

## Проверка

```bash
./tests/stand/up.sh      # стенд в Docker: сервер офиса, внутри ставится ядро из этого репозитория
./tests/stand/down.sh    # остановить (данные остаются)
./tests/stand/destroy.sh # удалить
```

Проверка офиса на сервере: `bash tests/office-smoke.sh` (её же зовёт `install.sh`).
