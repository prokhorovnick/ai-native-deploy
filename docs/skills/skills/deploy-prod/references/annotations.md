# Аннотации выкатки

Формат — `knowledge/general/taskwarrior.md`, раздел 6. Время — UTC. Значений секретов нет.

```
# перед выкаткой
task <uuid8> annotate "PREV search-api localhost:30500/search/search-api:v1.3.2"

# отказ на входе
task <uuid8> annotate "REJECT ops: 1. в PASSPORT нет плана отката; 2. task <uuid8> info, строка PASSPORT; 3. techlead дописывает «откат <команда>» и повторно подписывает L4"
task <uuid8> modify rework:+1 role:techlead gate:L4

# успех
task <uuid8> annotate "DEPLOYED v1.4.0 9f8e7d6c 2026-12-01T10:12Z: поды Ready, пробы 200, логи: _time:10m namespace:=\"search-prod\" | stats by (container) count() logs, метрики up=1, смоук GET /readyz 200"
task <uuid8> annotate "HANDOFF ops -> pm: выкатка завершена; нужны задачи L7 (monitoring) и O1 (architect, ops)"
task <uuid8> done

# откат
task <uuid8> annotate "HANDOFF ops -> pm: откат v1.4.0 → v1.3.2 в 2026-12-01T10:40Z, причина: 5xx 38% у search-api, запрос: <LogsQL/PromQL>"
task add project:search.incident +incident role:monitoring gate:I0 "Зарегистрировать инцидент: откат v1.4.0 search-api"
```
