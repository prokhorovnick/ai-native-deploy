---
name: release-stage
description: "Используй, когда техлиду нужно доставить фичу или багфикс на stage и закрыть релиз (gate L4), либо выкатить ветку на stage для проверки тестировщиком: «выкати на stage», «собери релиз», «сделай регресс и паспорт», «подпиши фичу в релиз», «отчёт PM о фиче». Сборка buildctl, деплой kustomize в <продукт>-stage через as-role techlead kubectl, смоук, паспорт релиза."
---

# L4: stage, паспорт релиза, отчёт PM

Релиз-задача (`+delivery`, `gate:L4`, `role:techlead`, `depends:` на все задачи фичи) стала `+READY`: все задачи слиты (L3 done).
Ты собираешь `main`, выкатываешь в `<продукт>-stage`, получаешь смоук `tester`, пишешь паспорт и передаёшь PM (`gate:L5`). В prod выкатывает `ops`.

## Использовать для
- L4: регресс, образы, деплой на stage, смоук, паспорт, `SIGN techlead release`;
- выкладки **ветки** на stage для проверки на L2 (раздел ниже);
- группового релиза нескольких багфиксов.

## Никогда не использовать для
- слияния веток в `main` (скилл ревью кода) и приёма пакета (скилл распределения задач);
- выкатки и тегов в prod, секретов prod — это `ops`; в паспорте их только описывают;
- создания секретов stage: их кладёт `ops` (нужен секрет — задача `+ops role:ops` через PM).

## Порядок действий
1. **Состав.** `task <rel> info`; `P`, `FEAT`. Все задачи слиты: `task project:<p>.<feat> +delivery status:pending export | jq -r '.[]|select(.uuid[0:8]!="<rel>")|.uuid[0:8]'` — пусто.
   `as-role techlead git -C products/$P fetch origin --tags --prune && as-role techlead git -C products/$P pull --ff-only origin main`; `git -C products/$P status -sb` чист.
2. **Манифесты.** Новый компонент или порт — `deploy/base/<компонент>/` и оверлеи по `references/deploy-templates.md` и `spec.md` §7 (ресурсы из `adr.md`); коммит
   `chore(deploy): <что>` с `Task: <rel>` в `main`, пуш. Только потом фиксируй `SHA8=$(git -C products/$P rev-parse --short=8 HEAD)`. Готово, когда `kubectl kustomize products/$P/deploy/overlays/stage` (через `as-role techlead kubectl kustomize …`) собирается без ошибок.
3. **Регресс.** `make -C products/$P test lint`. Новые и исправленные тесты — 100 %, общий набор ≥ 95 % (доля = passed / (passed + failed) по итогам компонентов); каждое падение объясни аннотацией.
   Красный регресс: найди задачу по `git log -S`/путям, верни её (`REJECT techlead` с тремя частями, `status:pending rework:+1 role:<разработчик> gate:L1`), релиз остановлен, `HANDOFF techlead -> pm`. Стоп.
4. **Версия** (для паспорта; тег ставит `ops`): `LAST=$(git -C products/$P describe --tags --abbrev=0 --match 'v[0-9]*' 2>/dev/null || echo v0.0.0)`;
   `git -C products/$P log --format=%s $LAST..HEAD` — есть `!:` → MAJOR; есть `feat` → MINOR; иначе PATCH.
5. **Образы** — по одной команде на компонент с `Dockerfile` (`services/*`, `web`, `etl/*`; клиенты и ML — только если `spec.md` требует публикацию):
   ```
   buildctl --addr tcp://buildkitd.infra.svc.cluster.local:1234 build --frontend dockerfile.v0 \
     --local context=products/$P/services/$C --local dockerfile=products/$P/services/$C \
     --opt build-arg:BUILD_SHA=$SHA8 \
     --output "type=image,\"name=registry.infra.svc.cluster.local:5000/$P/$C:$SHA8\",push=true,registry.insecure=true"
   ```
   Готово, когда команда завершилась кодом 0 для каждого компонента. Узел тянет образ как `localhost:30500/$P/$C:$SHA8`.
6. **Деплой на stage.** Сначала секреты: `Secret`-ы из `envFrom` манифестов есть в namespace (`as-role techlead kubectl -n $P-stage get secret` — только имена; значения не читай и не печатай).
   Нет нужного — `task add project:<p>.<feat> +ops role:ops "Секрет <имя> в <продукт>-stage (путь Vault secret/products/<p>/stage/<имя>)"`, `HANDOFF techlead -> pm`, остальное продолжай.
   Метка подставляется во временной копии, `main` не меняется:
   ```
   T=/tmp/stage-$P-$SHA8; rm -rf $T; mkdir -p $T && cp -r products/$P/deploy $T/
   sed -i "s/^\( *newTag:\).*/\1 $SHA8/" $T/deploy/overlays/stage/kustomization.yaml
   as-role techlead kubectl -n $P-stage apply -k $T/deploy/overlays/stage
   as-role techlead kubectl -n $P-stage wait --for=condition=Available deploy --all --timeout=300s
   as-role techlead kubectl -n $P-stage get pods
   rm -rf $T
   ```
   Миграции БД идут по `README.md` сервиса (Job или init-контейнер в манифесте). ETL по расписанию (`CronJob`) запусти один раз вручную:
   `as-role techlead kubectl -n $P-stage create job etl-$SHA8 --from=cronjob/<имя>` и дождись `kubectl -n $P-stage wait --for=condition=Complete job/etl-$SHA8 --timeout=600s`.
   Готово: все поды `Ready`, `READY n/n`, нет `CrashLoopBackOff`/`ImagePullBackOff`; `get events` без новых `Warning`; Job завершён.
7. **Логи.** Запросы из `references/queries.md`: за 10 минут после выкатки нет нового фона `level:ERROR` по `namespace:"$P-stage"`. Новый фон — разбор, возврат задач как в п. 3.
8. **Смоук.** `task <rel> annotate "STAGE main $SHA8 $(date -u +%H:%MZ)"`; вызови `tester` (`subagent`): «смоук stage <продукт>, sha8 $SHA8, релиз <rel>». Ждёшь `SIGN tester smoke $SHA8`; `REJECT tester smoke` — как в п. 3.
9. **Паспорт и подпись.** Одной аннотацией (формат — скилл Taskwarrior, шаблон — `references/passport.md`):
   `PASSPORT v<X.Y.Z>; sha <SHA8>; сервисы …; установка …; откат …; интеграции …; миграции …; секреты …; отв. techlead`,
   затем `SIGN techlead release v<X.Y.Z> <SHA8>: регресс <новые 100%, общие NN%>, смоук tester подписал`.
10. **Отчёт PM.** `task <rel> modify role:pm gate:L5`; `task <rel> annotate "HANDOFF techlead -> pm: фича на stage <продукт>-stage, v<X.Y.Z> @ <SHA8>; сделано: <задачи uuid8>; результат регресса и смоука; адрес stage; риски и долги: <…>"`. Ответь вызвавшему блоками Сделано/Где/Дальше.

## Ветка на stage для проверки (по запросу `tester`, L2)
Сначала посмотри, что стоит: `as-role techlead kubectl -n $P-stage get deploy -o jsonpath='{range .items[*]}{.metadata.name}={.spec.template.spec.containers[0].image}{"\n"}{end}'`. Занято другой проверяемой веткой — `HANDOFF techlead -> tester: stage занят <ветка>, проверяй в песочнице`.
Свободно: worktree ветки (`git -C products/$P worktree add --detach .worktrees/stage-$U8 origin/$BR`), `BSHA=$(git -C products/$P rev-parse --short=8 origin/$BR)`, сборка и деплой как в пп. 5–6 из этого worktree,
`task <uuid8> annotate "STAGE $BR $BSHA $(date -u +%H:%MZ)"`, вызов `tester`. Проверка кончилась — следующий L4 вернёт на stage `main`; worktree убери.

## Типичные ошибки
- Образ собран из ветки разработчика, а не из `main` (на L4 всегда `main` после слияния).
- Метка `unset` не заменена: `ImagePullBackOff`; проверь `kubectl kustomize` на копии.
- Паспорт без плана отката или без пути секретов Vault; секреты — значениями.
- Подписан релиз при красном смоуке или без нового `sha8`.
- `kubectl` в чужой namespace (`*-prod`): запрещён правилами и kubeconfig, не пытайся.

## Проверь
- [ ] все задачи фичи `done`, релиз собран из `main` на `SHA8`, клон чист;
- [ ] регресс: новые 100 %, общий ≥ 95 %, падения объяснены;
- [ ] образы в реестре, поды `Ready`, пробы зелёные, нового `ERROR` в логах нет;
- [ ] `SIGN tester smoke <SHA8>` есть; паспорт полный; `SIGN techlead release` поставлен;
- [ ] релиз-задача: `role:pm gate:L5`, `HANDOFF` с отчётом; временные файлы в `/tmp` удалены.
