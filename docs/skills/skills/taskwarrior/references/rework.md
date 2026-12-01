# Rework

- `rework` растёт на **той задаче**, которую вернули. Возвращает тот, кто стоит на гейте и отказывает:
  `tester` (L2), `techlead` (L3, L0), `pm` (L5, O3, D1, D4), согласующий (D2, D3, O2), заказчик через PM (O4).
- Счётчик не сбрасывается и не перезаписывается числом наугад: читай текущее значение.

```
n=$(task <uuid8> export | jq '.[0].rework // 0')
task <uuid8> annotate "REJECT pm: 1. …; 2. …; 3. …"
task <uuid8> modify rework:$((n+1)) role:business-analyst gate:D1
# закрытую задачу вернуть:
task <uuid8> modify status:pending role:business-analyst gate:D1 rework:$((n+1))
```

## Больше двух → методологу
Новое значение ≥ 3 → в ту же минуту (если на этот `uuid8` задачи ещё нет):
```
task +regulation role:methodologist status:pending export | jq -r '.[].description' | grep <uuid8> || \
task add project:<продукт>.<фича> +regulation role:methodologist gate:M0 feature:spec/<продукт>/<ГГГГ-ММ-ДД>-<фича> \
  "Анализ доработок: задача <uuid8> возвращена $((n+1)) раз, роль <роль>"
```
Работу по исходной задаче не останавливай. PM при обходе проверяет `task rework.above:2 status:pending export`.

## Автор после возврата
Исправь по пунктам отказа; в `HANDOFF` перечисли, что исправлено по каждому пункту. Не согласен — ответь доказательством в аннотации;
спор решает PM.
