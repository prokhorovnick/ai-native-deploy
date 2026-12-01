# gitolite: примеры для `conf/local.conf`

Файл подключается в конце `conf/gitolite.conf` (`include "local.conf"`). Базовые правила — `platform/office/gitolite/gitolite.conf`:
не повторяй их и не пытайся отменить запреты выше. Имя пользователя gitolite = ID роли.

```
# дополнительный репозиторий (создаётся при первом обращении по правилу C)
repo spike/.*
    C                                       =   ops
    R                                       =   @readers
    RW  refs/heads/main$                    =   techlead
    RW+ refs/heads/feature/                 =   @dev

# дать роли чтение закрытого репозитория (пример)
repo secret-repo
    R                                       =   security
```

Проверка: `git push` в `gitolite-admin` отклонит синтаксическую ошибку. Права проверяет сама роль:
`as-role <роль> git ls-remote git@git.office.svc.cluster.local:<репозиторий>` (ops за другие роли не проверяет).
