# Тексты вердиктов L3

## Слито
```
task 1a2b3c4d annotate "SIGN techlead merged 5d4c3b2a: чек-лист 1–10 закрыт, squash в main (feature/filters-1a2b3c4d @ 9f8e7d6c), e2e-ветка влита отдельным коммитом"
task 1a2b3c4d done
```

## Отказ (мотивированный, три части)
```
n=$(task 1a2b3c4d export | jq '.[0].rework // 0')
task 1a2b3c4d annotate "REJECT techlead: 1. Чек-лист п.4 (тесты): регрессионный тест не падает на main; 2. services/search/tests/test_genre.py::test_empty_genre на origin/main зелёный (вывод: 1 passed); 3. тест должен проверять пустой параметр genre='' и падать без исправления — перепиши утверждение, добавь кейс; замечания по коду: services/search/src/search/api/routes.py:42 — параметр не валидируется"
task 1a2b3c4d modify rework:$((n+1)) role:backend gate:L1
```
Каждое замечание — `файл:строка` или команда; «улучшить», «переписать» без объяснения недопустимо.

## Подпись устарела
```
task 1a2b3c4d modify role:tester gate:L2
task 1a2b3c4d annotate "HANDOFF techlead -> tester: ветка изменилась после подписи (9f8e7d6c → 0a1b2c3d), нужна повторная проверка"
```

## Rework больше 2
```
task add project:search.filters +regulation role:methodologist gate:M0 feature:spec/search/2026-01-02-filters "Анализ доработок: задача 1a2b3c4d возвращена 3 раза, роль backend"
```
Перед созданием: `task +regulation role:methodologist status:pending export | jq -r '.[].description' | grep 1a2b3c4d` — уже есть, второй раз не заводи.
