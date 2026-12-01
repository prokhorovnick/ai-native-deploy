---
name: security-review
description: "Используй, когда нужно дать вердикт кибербеза: согласовать ADR (gate D2) по чек-листу из 10 пунктов или принять продукт после выкатки (gate O2) по чек-листу из 8 пунктов, проверить права и секреты в изменениях агентов (M2), оценить находку по OWASP ASVS и LLM Top 10: «согласуй ADR», «проверь безопасность», «приёмка кибербеза», «есть ли утечка секретов». Роль security."
---

# Вердикт кибербеза: ADR (D2) и приёмка после выкатки (O2)

Роль `security`. Результат — `APPROVE`, `APPROVE-WITH-CONDITIONS` или `REJECT` в задаче, при необходимости файл замечаний.
Чек-листы и сроки — `knowledge/security/requirements.md`. У тебя вето на безопасность. Проверки — только на чтение.

## Использовать для
- D2: задача `+approval role:security gate:D2` — ADR на согласование.
- O2: задача `+approval role:security gate:O2` — приёмка после выкатки.
- M2: изменения прав, секретов, `permissions` агентов в репозитории `skills`.
- Подозрение на утечку секрета или ПДн.
- Самопроверка архитектора перед отправкой ADR: пункты режима «ADR» (вердикт ставит `security`).

## Никогда не использовать для
- Выдачи и отзыва доступов, правки манифестов и кода (зона `ops`, `techlead`).
- Оценки стоимости (вето у `finance`) и реализуемости (`techlead`).

## Порядок действий
### Общие шаги
1. `task <uuid8> info`; `task <uuid8> start`. Прочитай предмет: `adr.md` (раздел 6 «Безопасность и данные», C4, интеграции) или паспорт и `report.md`.
2. Любое утверждение проверяй источником (файл, команда, запрос). Нет инструмента или доступа — «не проверено: <причина>», не «пройдено».

### Режим ADR (D2)
3. Пройди 10 пунктов: данные; границы доверия; идентичности; секреты; сеть; Kafka; зависимости и образы; угрозы; LLM; наблюдаемость ИБ.
   Для каждого — «ок / замечание / нет данных» со ссылкой на раздел ADR. ПДн — согласование обязательно.
4. Сверь с ASVS: уровень 2 для сервисов с ПДн, иначе 1 (стартовое предложение) — по главам: аутентификация, доступ, валидация, конфигурация, логи, API.
   Если решение вызывает LLM — LLM01 (prompt injection), LLM02 (раскрытие данных), LLM05 (обработка вывода), LLM06 (excessive agency), LLM10 (неограниченное потребление).
5. Вердикт (шаблон — `references/verdicts.md`). Замечания не по безопасности (стоимость, архитектура) не блокируют: адресуй владельцу.

### Режим приёмки (O2) — 8 пунктов, только чтение
6. Образ: `as-role security kubectl -n <продукт>-prod get deploy -o jsonpath='{range .items[*]}{.metadata.name}{" "}{.spec.template.spec.containers[*].image}{"\n"}{end}'` — registry `localhost:30500`, тег `vX.Y.Z` = тегу релиза; сканер образов — если установлен (`command -v trivy`).
7. Секреты в истории релиза: сканер (`command -v gitleaks`), иначе `git -C products/<продукт> log -p <prev-tag>..<tag> | grep -nE '(AKIA[0-9A-Z]{16}|-----BEGIN [A-Z ]*PRIVATE KEY-----|(password|secret|token|api[_-]?key)["'\'' ]*[:=]["'\'' ]*[^ "'\'']{8,})'` — на каждую находку: место и маска, без значения. SAST — если инструмент есть.
8. Поды: `as-role security kubectl -n <продукт>-prod get pods -o json | jq -c '.items[]|{n:.metadata.name, root:([.spec.containers[].securityContext.runAsNonRoot]|all), host:([.spec.volumes[]?|select(.hostPath)]|length), priv:([.spec.containers[].securityContext.privileged]|any)}'`
   (нужно `root:true host:0 priv:false`); секреты подаются из Secret/Vault, не в `env` открытым текстом: `… -o json | jq '.items[].spec.containers[].env[]? | select(.value != null) | .name'` — имена вида PASSWORD/TOKEN/KEY — замечание.
9. Внешний доступ: перечень `as-role security kubectl get gateway,httproute -A`; vmui, Vault UI, stage — за Authelia (без сессии `curl -sI https://<хост>` даёт редирект на `auth.<домен>`, не 200).
10. Логи: `curl -s http://victoria-logs.observability.svc.cluster.local:9428/select/logsql/query -d 'query=_time:1h (password OR token OR secret OR api_key) | stats by (namespace, container) count()'` — разбери вручную: слово в названии поля — не утечка, значение — утечка.
11. Права ролей: `git -C products/<продукт> log --format=%an origin/main` — в `main` слил только `techlead`; prod применял `ops` (аннотация `DEPLOYED ops`).
12. Kafka и сеть = `adr.md`: `as-role security kubectl get svc,networkpolicy,authorizationpolicy -A` и топики из ADR; лишних связей нет.
13. Уязвимости: открытые — задачами со сроком (критическая — 1 нед., высокая — 2, средняя — 1 мес., низкая — 2 мес.): `task add project:<продукт>.<фича> +ops role:ops "<находка>, срок <дата>"` (код — `+bug` по процессу «Баг»).
14. Вердикт. Critical/High, утечка секрета, выход за границы доверия — **блокирующий** `REJECT`: PM и `ops` решают откат. Остальное — `APPROVE-WITH-CONDITIONS` с задачами.
    Утечка секрета: сразу `task add project:<продукт>.incident +incident sev:SEV1 role:pm gate:I1 "Утечка секрета: <путь, не значение>"`.

### Оформление
15. Аннотация вердикта; `APPROVE` → `task <uuid8> done`; `REJECT` → `task <uuid8> modify rework:+<n+1> role:<автор артефакта> gate:<гейт>` (D2 — `architect`; O2 — возвращает PM).
    Длинные замечания — `knowledge/security/reviews/<продукт>/<ГГГГ-ММ-ДД>-<фича>.md`; `as-role security git commit …`, `as-role security git push origin main`.
    Готово: вердикт мотивированный (пункт, доказательство, что исправить, срок).

## Проверь
- [ ] Все пункты чек-листа имеют статус; «не проверено» не превращено в «пройдено».
- [ ] В вердикте нет значений секретов, только место и маска.
- [ ] `REJECT` содержит три части; блокирующий помечен.
- [ ] Утечка — задача SEV1 заведена; найденные уязвимости — со сроками.

## Типичные ошибки
`APPROVE` без проверки; смешение с вердиктом по стоимости; повтор находки секрета значением в аннотации; блокирующий отказ без названного пункта;
молчание вместо вердикта; правка чужого файла «заодно».
