# Шаблоны вердиктов финансиста

```
# ADR: согласие
task <uuid8> annotate "APPROVE finance: adr.md §9 заполнен; requests +250m ЦП/+512Mi ОЗУ, запас после: ОЗУ 61% allocatable (порог 80%); токены оценены; OPEX"
task <uuid8> done

# ADR: возврат (нет раздела)
n=$(task <uuid8> export | jq '.[0].rework // 0')
task <uuid8> annotate "REJECT finance: 1. в adr.md нет раздела 9 «Стоимость»; 2. grep '^## 9' adr.md пусто; 3. добавить requests ЦП/ОЗУ/диск, расход токенов, класс OPEX/CAPEX, запас узла до/после"
task <uuid8> modify rework:$((n+1)) role:architect

# расширение: согласие с условиями
task <uuid8> annotate "APPROVE-WITH-CONDITIONS finance: узел +4 ГБ ОЗУ, OPEX; условия: 1. выполнить после аудита <дата>; 2. пересмотреть requests сервиса X (факт 18% от requests)"
task <uuid8> annotate "HANDOFF finance -> pm: согласовано +4 ГБ ОЗУ, срок до <дата>; выполняет ops; платит заказчик"

# расширение: отказ
task <uuid8> annotate "REJECT finance: 1. нет подтверждённого спроса: requests 41% allocatable, факт 22%; 2. kubectl describe node, аудит <дата>; 3. уменьшить requests сервиса X на 50%, повторить запрос с замером пика"

# O2: вердикт
task <uuid8> annotate "APPROVE finance: план/факт requests ОЗУ 512Mi/430Mi, ЦП 250m/90m; токены: нет данных (нет учёта); отклонений > 20% нет"
task <uuid8> annotate "REJECT finance [блокирующий]: 1. requests ОЗУ факт 1.4 ГБ против согласованных 512Mi; 2. kubectl top pods -n search-prod; 3. вернуть к согласованному или подать запрос на расширение"
```
