---
name: deploy-prod
description: "Используй, когда нужно выкатить принятую фичу в prod (задача gate L6), откатить или перезапустить сервис в prod при инциденте (gate I2), поставить тег релиза vX.Y.Z или подключить сервис к логам и метрикам: «выкати в prod», «задеплой релиз», «откати версию», «перезапусти сервис», «поставь тег». Не применять до приёмки PM на stage (L5) и для stage."
---

# Выкатка в prod, откат, тег релиза

Роль `ops`. Результат — тегированный образ в `<продукт>-prod`, логи и метрики подключены, аннотация `DEPLOYED`. Регламент —
`knowledge/operations/deploy.md`, `observability.md`. Все команды — от своей роли: `as-role ops …`.

## Использовать для
- Задача `+ops role:ops gate:L6` с паспортом релиза от PM.
- Откат, рестарт, изменение ресурсов в prod по задаче I2 (после `APPROVE finance`, если расширение).
- Постановка тега `vX.Y.Z` на принятый sha.

## Никогда не использовать для
- Stage и ветки: stage выкатывает `techlead` (скилл по релизу на stage).
- Изменения платформы и установки компонентов — скилл по изменению платформы.
- Выдачи доступов и создания продуктов — скилл по управлению доступами.
- Выкатки без `SIGN pm accepted-stage` в задаче релиза.

## Порядок действий
1. **Вход.** `task <uuid8> info`. Нужны: `SIGN pm accepted-stage`, `SIGN techlead release <sha8>` и `PASSPORT` с версией, sha,
   сервисами, установкой, откатом, интеграциями, миграциями, секретами. Чего-то нет — не катить:
   `task <uuid8> annotate "REJECT ops: 1. нет <поле паспорта/подписи L5>; 2. task info; 3. <что дописать, кому>"`,
   `task <uuid8> modify rework:+1 role:techlead gate:L4` (нет приёмки PM — `role:pm gate:L5`). Конец.
   Готово: все поля паспорта и обе подписи на месте, sha в `SIGN` равен sha в паспорте.
2. **Запомнить текущее.** Для отката запиши, что стоит сейчас:
   `as-role ops kubectl -n <продукт>-prod get deploy,sts -o jsonpath='{range .items[*]}{.metadata.name}{" "}{.spec.template.spec.containers[*].image}{"\n"}{end}'`
   → аннотация `PREV <сервис> <образ>`. Готово: предыдущие образы записаны (первая выкатка — «PREV нет»).
3. **Секреты.** Для каждого пути из паспорта проверь наличие, не печатая значение:
   `as-role ops vault kv get -format=json secret/products/<продукт>/prod/<имя> > /dev/null && echo есть`.
   Нет — запроси у PM (значение от заказчика приходит в `secret/incoming/*`, переноси `vault kv get` → `vault kv put` пайпом);
   внутренний секрет сгенерируй: `openssl rand -base64 32 | as-role ops vault kv put secret/products/<продукт>/prod/<имя> value=-`.
   В кластер: `as-role ops vault kv get -format=json secret/products/<продукт>/prod/<имя> | jq -r '.data.data|to_entries[]|"\(.key)=\(.value)"' | as-role ops kubectl -n <продукт>-prod create secret generic <имя> --from-env-file=/dev/stdin --dry-run=client -o yaml | as-role ops kubectl apply -f -`.
   Готово: Secret есть, значение нигде не напечатано. Не запускай `kubectl get secret -o yaml`.
4. **Тег.** `cd products/<продукт> && git fetch origin --tags`. Тега нет — `as-role ops git tag -a vX.Y.Z <sha> -m "release vX.Y.Z"`,
   `as-role ops git push origin vX.Y.Z`. Тег уже есть на другом sha — стоп, PM. Готово: `git rev-parse --short=8 vX.Y.Z^{commit}` = sha8 паспорта.
5. **Образ из тега.** `git -C products/<продукт> worktree add /tmp/rel-<продукт>-vX.Y.Z vX.Y.Z`; для каждого сервиса из паспорта:
   `buildctl --addr tcp://buildkitd.infra.svc.cluster.local:1234 build --frontend dockerfile.v0 --local context=/tmp/rel-<продукт>-vX.Y.Z/<каталог сервиса> --local dockerfile=/tmp/rel-<продукт>-vX.Y.Z/<каталог сервиса> --output "type=image,\"name=registry.infra.svc.cluster.local:5000/<продукт>/<сервис>:vX.Y.Z\",push=true,registry.insecure=true"`
   (каталоги сервисов и Dockerfile — как собирал `techlead` на stage: аннотация `STAGE`, раздел паспорта «сервисы»).
   Готово: `curl -s http://registry.infra.svc.cluster.local:5000/v2/<продукт>/<сервис>/tags/list` содержит `vX.Y.Z`.
6. **Манифесты.** Образы в overlay идут через `newTag` (как на stage). В копии тега, не в репозитории:
   `sed -i "s/^\( *newTag:\).*/\1 vX.Y.Z/" /tmp/rel-<продукт>-vX.Y.Z/deploy/overlays/prod/kustomization.yaml`; затем
   `as-role ops kubectl kustomize /tmp/rel-<продукт>-vX.Y.Z/deploy/overlays/prod | grep 'image:'` — все образы
   `localhost:30500/<продукт>/<сервис>:vX.Y.Z`. Правка `main` продукта — не твоя: overlay `prod` без нужного тега — аннотация `HANDOFF ops -> techlead`.
   Готово: нет образов с `latest`, sha-тегом stage, ветками или чужим тегом.
7. **Применить** по плану паспорта (миграции — в указанном порядке): `as-role ops kubectl -n <продукт>-prod apply -k /tmp/rel-<продукт>-vX.Y.Z/deploy/overlays/prod`;
   затем на каждый сервис `as-role ops kubectl -n <продукт>-prod rollout status deploy/<сервис> --timeout=300s`.
   Сбой — раздел «Откат» сразу. Готово: все поды Ready.
8. **Проверки пода** (команда — `references/checks.md`): запуск не от root, без `hostPath` и `privileged`, requests/limits заданы.
   Нарушение — откат и `REJECT ops` техлиду. Готово: проверка зелёная, пробы `/readyz`, `/startz` зелёные.
9. **Логи и метрики** (L6 не закрыт без них):
   `curl -s http://victoria-logs.observability.svc.cluster.local:9428/select/logsql/query -d 'query=_time:10m namespace:="<продукт>-prod" | stats by (container) count() logs'` — строка на каждый сервис;
   метрики: у подов должны быть аннотации `prometheus.io/scrape: "true"`, `prometheus.io/port`, `prometheus.io/path` (`kubectl get pods -o json | jq` по `.metadata.annotations`), затем
   `curl -s http://victoria-metrics.observability.svc.cluster.local:8428/api/v1/query --data-urlencode 'query=up{namespace="<продукт>-prod",job="pods"}'` — все `1` (до минуты после старта).
   Нет логов — проверь Fluent Bit (`as-role ops kubectl -n observability get pods`) и JSON в stdout; нет метрик — аннотации и порт (`platform/k8s/50-observability/victoria.yaml`). Нет аннотаций — манифест не твой: `HANDOFF ops -> techlead`, откат при SEV. Готово: логи и метрики видны.
10. **Смоук по паспорту.** Команды из паспорта; нет — `as-role ops kubectl -n <продукт>-prod port-forward svc/<сервис> 18080:<порт> &` и `curl -s -o /dev/null -w '%{http_code}\n' localhost:18080/readyz`, затем `kill %1`. Готово: ожидаемые коды.
11. **Закрыть L6.** `task <uuid8> annotate "DEPLOYED vX.Y.Z <sha8> <UTC>: поды Ready, пробы 200, логи — запрос LogsQL, метрики up=1, смоук ок"`,
    `task <uuid8> annotate "HANDOFF ops -> pm: выкатка завершена; нужны задачи L7 (monitoring) и O1 (architect, ops)"`, `task <uuid8> done`.
    Чистка: `git -C products/<продукт> worktree remove --force /tmp/rel-<продукт>-vX.Y.Z`. Затем O1: `arch/ops/<продукт>.hcl`, `.md`, runbook (скилл по dg-моделям).

## Откат
По плану паспорта (команда из `PASSPORT … откат`): `as-role ops kubectl -n <продукт>-prod rollout undo deploy/<сервис>`, затем `rollout status` и проверки 8–9.
1. Миграция необратима — не откатывай данные, стоп и `HANDOFF ops -> pm`: нужен `techlead`.
2. SEV1–2: откатывай сразу, PM информируй после. `task <uuid8> annotate "HANDOFF ops -> pm: откат vX.Y.Z → <PREV>, <UTC>, причина: <симптом>, запрос: <…>"`.
3. Любой откат prod = инцидент минимум SEV4: если задачи инцидента нет, `task add project:<продукт>.incident +incident role:monitoring gate:I0 "Зарегистрировать инцидент: откат vX.Y.Z"`.
4. Рестарт (только I2): `as-role ops kubectl -n <продукт>-prod rollout restart deploy/<сервис>`. Ресурсы: только после `APPROVE finance`; срочно — `kubectl set resources`, затем перенеси в манифест веткой.
Готово: метрики вернулись, `monitoring` подтвердит I3; аннотация с командой и временем есть.

## Проверь
- [ ] Были `SIGN pm accepted-stage` и полный `PASSPORT`; образ = тег; нет `latest`.
- [ ] Значения секретов нигде не напечатаны и не в аннотациях.
- [ ] Логи и метрики видны; пробы зелёные; запуск не от root, без `hostPath`.
- [ ] `DEPLOYED` с временем UTC; `PREV` записан; worktree и файлы в `/tmp` убраны.
- [ ] Откат — аннотация, задача на регистрацию инцидента.

## Типичные ошибки
Тег на HEAD вместо sha паспорта; образ без пуша в registry; применён манифест из `main`, а не из тега; секрет показан через
`kubectl get secret -o yaml`; выкатка до приёмки PM; закрытие L6 без проверки логов; откат без записи инцидента.

Шаблоны аннотаций — `references/annotations.md`.
