---
name: access-management
description: "Используй, когда нужно создать продукт или репозиторий (product-create), выдать, изменить или отозвать доступ к git (gitolite), Kubernetes, Vault или Authelia, завести учётку, положить или перенести секрет, провести ротацию: «заведи продукт», «создай репозиторий», «выдай доступ», «отзови ключ», «смени пароль», «ротируй секрет». Только роль ops, только по задаче."
---

# Репозитории, доступы, учётки, секреты

Роль `ops`. Результат — выданный (или отозванный) минимальный доступ и строка в реестре. Регламент — `knowledge/operations/access.md`.
Команды — `as-role ops …`. Значения секретов никуда не выводить.

## Использовать для
- `product-create <продукт>`: репозиторий `products/<продукт>`, namespaces `<продукт>-stage` и `<продукт>-prod`.
- Права gitolite сверх базовых; доступы ролей к Kubernetes и Vault.
- Учётки Authelia; перенос секретов из `secret/incoming/*`; ротация.

## Никогда не использовать для
- Сервера офиса: только `@meta` по просьбе заказчика.
- Новой роли целиком (ключ, kubeconfig, политика) — сначала скилл по изменению платформы, он вызывает этот.
- Выдачи доступа без задачи или по просьбе самой роли.

## Порядок действий
1. **Основание.** `task <uuid8> info`: кто просит, кому, к чему, зачем, на какой срок. Расширение прав роли — нужен `APPROVE security`.
   Чего-то нет — вопрос PM аннотацией, не выдавай «на всякий случай». Готово: известны субъект, объект, уровень, срок.
2. **Новый продукт.** `as-role ops product-create <продукт>` (имя: латиница, 3–32 знака). Проверка:
   `as-role ops kubectl get ns <продукт>-stage <продукт>-prod`, `git ls-remote git@git.office.svc.cluster.local:products/<продукт>`.
   Готово: оба namespaces с `istio.io/dataplane-mode=ambient`, репозиторий отвечает. `main` создаёт `techlead` первым пушем.
3. **Права gitolite сверх базовых.** Только в `conf/local.conf` (`conf/gitolite.conf` перезаписывает `install.sh`):
   `as-role ops git clone git@git.office.svc.cluster.local:gitolite-admin /tmp/gitolite-admin`; правка `/tmp/gitolite-admin/conf/local.conf`
   (примеры — `references/gitolite.md`); `as-role ops git -C /tmp/gitolite-admin commit -am "chore(gitolite): <что> для <роль>" -m "Task: <uuid8>"`,
   `as-role ops git -C /tmp/gitolite-admin push origin HEAD`. Gitolite отклонит неверный конфиг при push. Готово: push принят;
   правила внизу файла не отменяют запреты выше — проверь результат пробой чтения (`git ls-remote` под нужной ролью делает сама роль).
4. **Vault.** Секрет — `as-role ops vault kv put secret/<путь> <ключ>=@/tmp/<файл>` (файл создан с `umask 077` и удалён после) или пайпом
   `… | as-role ops vault kv put secret/<путь> value=-`. Пути — таблица `conventions.md`. Политики ролей — файлы
   `platform/k8s/30-security/vault-policies/role-<id>.hcl`; их применяет `install.sh` на хосте → скилл по изменению платформы.
   Готово: `as-role ops vault kv metadata get secret/<путь>` показывает версию; значение не печатается.
5. **Kubernetes.** Права ролей — `platform/lib/roles.sh` и `platform/k8s/62-roles/rbac.yaml`; в namespaces продуктов — RoleBinding от `product-create`.
   Дополнительный доступ в namespace продукта: манифест RoleBinding и `as-role ops kubectl apply -n <продукт>-<среда> -f`; в namespaces
   платформы — только через `platform/` и `install.sh` (запись туда ролям запрещена политикой допуска). Готово: `as-role ops kubectl auth can-i <verb> <res> -n <ns> --as system:serviceaccount:office:role-<id>`.
6. **Authelia.** Роли и `customer` создаёт `install.sh`; для новой учётки человека: хэш считается в одноразовом поде, пароль идёт через stdin,
   не в аргументах:
   пароль в Vault: `openssl rand -base64 24 | as-role ops vault kv put secret/office/authelia/<логин> value=-`; хэш:
   `as-role ops vault kv get -field=value secret/office/authelia/<логин> | as-role ops kubectl -n security run authelia-hash -i --rm --restart=Never --quiet --image=<AUTHELIA_IMAGE из platform/versions.env> --command -- sh -c 'IFS= read -r p; authelia crypto hash generate argon2 --no-confirm -m 32768 -p 2 --password "$p"'`
   (вывод — только хэш `$argon2id$…`; пароль человеку передаёт PM из Vault по просьбе заказчика, а не ты в чате).
   Хэш добавь в `users.yml` секрета `security/authelia-users` (`kubectl -n security get secret authelia-users -o jsonpath='{.data.users\.yml}' | base64 -d > /tmp/users.yml`, правка, `kubectl create secret generic authelia-users --from-file=users.yml=/tmp/users.yml --dry-run=client -o yaml | kubectl apply -f -`, `rm /tmp/users.yml`);
   Authelia перечитывает файл, иначе перезапусти под: `as-role ops kubectl -n security delete pod -l app=authelia`. **`install.sh` перезапишет `users.yml` (customer и роли)** — дополнительную учётку
   занеси в платформу (скилл по изменению платформы) или сообщи PM об ограничении. Готово: вход на `https://auth.<домен>` проходит.
7. **Ротация.** Секреты продуктов: новое значение в Vault (`vault kv put`), пересоздай Secret (шаг 3 скилла выкатки), `rollout restart`, проверь пробы.
   Ключ git роли и токен Vault роли: ключи и токены хранятся на хосте и пересоздаются установкой — `as-role ops platform-install <сервер> --steps roles,office`, затем `as-role ops office-connect <сервер>`; прямой правкой Secret
   `install.sh` откатит. Готово: сервис здоров, старое значение не работает.
8. **Отзыв.** Убери правило из `local.conf` или RoleBinding; в Vault — смена значения; запиши в реестр. Готово: доступ закрыт проверкой.
9. **Реестр.** Строка в `knowledge/operations/access-register.md` (формат — `references/register.md`); коммит `as-role ops git commit …`, `as-role ops git push origin main`.
   Закрой задачу: `task <uuid8> annotate "SIGN ops access <что, кому, уровень>: <проверка>"`, `task <uuid8> done`.

## Проверь
- [ ] Доступ минимальный, срок и основание (`uuid8`) записаны в реестре.
- [ ] Расширение прав роли согласовано `security`.
- [ ] Значения секретов нигде не напечатаны, `/tmp`-файлы удалены.
- [ ] Правила gitolite — в `local.conf`; push принят.
- [ ] После ротации сервис здоров.

## Типичные ошибки
Правка `conf/gitolite.conf` (затрётся `install.sh`); пароль в аргументе команды; доступ человеку или агенту к prod вместо сервисной
учётки; забытая запись в реестре; прямая правка Secret ключей ролей.
