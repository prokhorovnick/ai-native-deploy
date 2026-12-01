---
name: platform-change
description: "Используй, когда нужно изменить платформу — манифесты k3s, Istio, Authelia, Vault, Kafka, наблюдаемости, registry, образы, версии в versions.env, роли и политики — через репозиторий platform и install.sh, а также когда методолог просит завести инфраструктуру новой роли: «обнови версию», «добавь компонент», «поправь манифест платформы», «подготовь инфраструктуру для роли». Роль ops."
---

# Изменение платформы через репозиторий `platform`

Роль `ops`. Результат — изменение в `platform` (`main`), применённое к кластеру, и обновлённая ops-архитектура. Платформа — это
`platform/k8s/*`, `platform/lib/*`, `platform/office/*`, `platform/versions.env`, `install.sh`. Хост правит только `meta`.

## Использовать для
- Смена версий и образов (`platform/versions.env`), ресурсов, портов, правил Istio и Gateway.
- Новый компонент или изменение компонента в `observability`, `infra`, `security`, `office`.
- Инфраструктура новой роли: ключ git, kubeconfig, политика Vault, учётка Authelia (по запросу `methodologist`).

## Никогда не использовать для
- Правки хоста (пакеты, sshd, k3s на хосте, диск, sudo): это `@meta` по просьбе заказчика.
- Выкатки продуктов — скилл по выкатке в prod; доступов точечно — скилл по управлению доступами.
- Решений об архитектуре: изменение состава платформы идёт через ADR (D2: «изменение платформы или хоста»).

## Порядок действий
1. **Основание.** Задача `+ops role:ops`; для нового компонента или смены стека — принятый `adr.md` (D2). Нет ADR — вопрос PM.
   Расширение ресурсов — `APPROVE finance`. Готово: основание названо в задаче.
2. **Правка в ветке.** `git -C platform switch -c feature/<слаг>-<uuid8>`; правь `platform/*`. Версии — только в `platform/versions.env`;
   манифест — не копия значения, а переменная. Секретов в файлах нет. Готово: `git diff` — только нужное.
3. **Проверка без применения.** `bash -n platform/lib/<файл>.sh` для скриптов, `shellcheck` — если установлен; манифесты —
   `git diff` и сверка с `knowledge/operations/*`. Манифесты `platform/k8s/*` — шаблоны: `${…}` и вычисляемые значения подставляет
   `install.sh`, его шаг и проверяет применение. Готово: diff — только нужное, скрипты без ошибок.
4. **Новая роль** (запрос `methodologist`): правки в трёх местах и согласование —
   `platform/office/bin/as-role` (таблица `ROLE_TABLE`: ID и название), `platform/office/gitolite/gitolite.conf` (`@roles`, нужные `@dept-*`),
   `platform/lib/security.sh` + `platform/k8s/30-security/vault-policies/role-<id>.hcl` (если роли нужен Vault; права строго по таблице `conventions.md`).
   ServiceAccount и kubeconfig роль получит от шага `roles` по `ROLE_TABLE`; ключ git — шаг `git`; учётка Authelia — шаг `security`. Права — `APPROVE security`. Готово: все три файла согласованы с `conventions.md`.
5. **Слияние.** `as-role ops git commit … -m "Task: <uuid8>"`; `main` репозитория `platform` — ops и meta: `as-role ops git switch main && as-role ops git merge --ff-only feature/<слаг>-<uuid8>`,
   `as-role ops git push origin main`. Готово: коммит в `main`.
6. **Применение — только `install.sh` на хосте.** Из пода манифесты `platform/k8s/*` не применяешь: прямой `kubectl apply` шаблона
   однажды оставил Kafka без образа; запись ролей в namespaces платформы отклоняет политика допуска `office-platform-readonly`. Аннотируй `HANDOFF ops -> pm: нужен install.sh --steps <шаги> на хосте; изменения platform@<sha8>;
   последствия: <простой>` — PM просит заказчика написать `@meta`. Остальные задачи не блокируй. Готово: запрос на хост передан.
7. **Проверка после установки.** `as-role ops kubectl get pods -A | grep -v Running`; затронутые компоненты Ready; логи и метрики приходят (запросы — `knowledge/operations/observability.md`).
   Сбой — откат: `git revert <sha>` и повторное применение; сообщи PM.
8. **Архитектура.** В тот же день обнови `arch/ops/platform.hcl`, `arch/ops/platform.md` (источник правды — модель dg: сначала она, потом текст), `dg fmt -C arch`, `dg check -C arch` без ошибок.
   Закрой: `task <uuid8> annotate "SIGN ops platform platform@<sha8>: применено <как>, проверено <чем>"`, `task <uuid8> done`.

## Проверь
- [ ] Есть основание (ADR, `APPROVE finance`, `APPROVE security` по ролям); версия — только в `versions.env`.
- [ ] Изменение в `main` репозитория `platform`; применение выполнено или передано PM → `@meta`.
- [ ] Затронутые компоненты Ready, логи и метрики идут.
- [ ] `arch/ops/platform.*` обновлены, `dg check` без ошибок.

## Типичные ошибки
`kubectl apply` шаблона `platform/k8s/*` из пода (компонент без образа, расхождение с репозиторием); версия внесена в манифест, а не в `versions.env`; забыт `@roles` в gitolite
или Vault-политика новой роли; попытка править хост через `kubectl`; изменение платформы без ADR.
