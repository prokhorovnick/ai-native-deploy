# Шаблоны вердиктов кибербеза

Формат аннотаций — `knowledge/general/taskwarrior.md`, раздел 6.

```
# согласие
task <uuid8> annotate "APPROVE security: чек-лист ADR 1–10 пройден, секреты — secret/products/search/prod/db, входы через Gateway + Authelia"
task <uuid8> done

# согласие с условиями
task <uuid8> annotate "APPROVE-WITH-CONDITIONS security: 1. в adr.md раздел 6 п. 6 добавить права консьюмеров топика search.events; 2. зафиксировать версию образа X; срок 3 рабочих дня"

# отказ (D2): возврат архитектору
n=$(task <uuid8> export | jq '.[0].rework // 0')
task <uuid8> annotate "REJECT security: 1. п. 2 чек-листа — на C2 есть прямой вход в сервис мимо Gateway; 2. adr.md §5.3, связь api→ext; 3. провести вход через Gateway, добавить Authelia ext_authz"
task <uuid8> modify rework:$((n+1)) role:architect gate:D2

# блокирующий отказ (O2)
task <uuid8> annotate "REJECT security [блокирующий]: 1. п. 3 приёмки — под search-api от root; 2. kubectl get pods -o json → root:false; 3. runAsNonRoot: true, повторная выкатка; решение об откате — pm, ops"
```

Файл развёрнутых замечаний `knowledge/security/reviews/<продукт>/<ГГГГ-ММ-ДД>-<фича>.md`: предмет, проверенные пункты (таблица: пункт · статус · доказательство),
находки (серьёзность, срок), условия, источники. Секретов в файле нет.
