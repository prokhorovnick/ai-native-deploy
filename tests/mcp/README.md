# Проверка MCP-серверов на стенде

Сценарий проверки — на отдельной машине, не на рабочем сервере офиса. В офисный образ файлы попадают
из `platform/office/mcp/` и `platform/office/bin/office-mcp`; на стенде их кладут так же:

```
/opt/office/bin/office-mcp
/opt/office/mcp/registry.json
/opt/office/mcp/probe.py
```

## Что проверяется

`office-mcp verify <id>` — один прогон на сервер, шесть проверок:

1. запуск процесса и рукопожатие `initialize`;
2. авторизация — минимальная полезная операция (`get_flavors`, `get_me`, `read-command uname -a`);
3. список инструментов и отсутствие инструментов записи (`probe.forbidden`);
4. обработка ошибки — вызов с неверными данными;
5. ошибка авторизации — сеанс с неверным паролем, токеном или ключом;
6. повторное подключение — новый процесс, тот же список инструментов и та же операция.

`tests/mcp/opencode_mcp_check.py` — подключение в OpenCode: конфигурация проекта, статус `connected`
при старте, отключение и повторное подключение без перезапуска.

## Как запустить

```bash
office-mcp install openstack
office-mcp install gitea
office-mcp install ssh
office-mcp configure <id>                 # заполнить файлы в ~/.config/office-mcp
office-mcp verify <id>

mkdir -p ~/mcp-project
for id in openstack gitea ssh; do office-mcp apply "$id" --project ~/mcp-project; done
python3 tests/mcp/opencode_mcp_check.py --project ~/mcp-project --servers openstack,gitea,ssh
```

Для `gitea` нужен доступный экземпляр Gitea и токен в `~/.config/office-mcp/gitea.token` (0600).
Для `ssh` — профили в `~/.config/office-mcp/ssh-mcp.toml` (0600) и ключ с доступом к стенду.

## Прогон 2026-12-23

Стенд: CloudCore, `mcptest-vm-01` (Debian 12, 2 vCPU, 2 ГБ), OpenCode CLI 2.6.6, Gitea 28.5.0 на `127.0.0.1:3000`.

| Сервер | Инструментов | Протокол | Ошибка | Авторизация | Переподключение | OpenCode |
|---|---|---|---|---|---|---|
| `openstack` 5.2.1 | 72, без `set_*` | ок | ок | ок | ок | ок (`protocol: legacy`) |
| `gitea` 1.14.0 | 28, без `*_write` | ок | ок | ок | ок | ок |
| `ssh` 2.34.0 | 16 | ок | ок | ок | ок | ок |

Что выяснилось по ходу:

- `ssh-mcp` принимает путь конфигурации только как `--config=<путь>`.
- `MCP-OpenStack-Ops` не понимает `OS_AUTH_URL` с путём: для CloudCore порт задаётся строкой `443/identity`.
- Регион в `openrc` CloudCore (`eu-west2`) не совпадает с регионом каталога (`ru-central`); openstacksdk ищет адрес строго по региону.
- OpenCode 2.6.6 в режиме `auto` не подключает `MCP-OpenStack-Ops`; в конфигурации проекта нужен `protocol: legacy` или `2026-07-28`.
- `MCP-OpenStack-Ops` возвращает ошибки обычным текстом «Error: …» без `isError`; признаки ошибки заданы в реестре (`probe.failure_prefixes`).
