# Команды проверки ветки

Переменные: `P` — продукт, `BR` — ветка, `U8` — `uuid8`, `ROLE` — роль разработчика, `WT=products/$P/.worktrees/techlead-$U8` (detached на `origin/$BR`).

## 1. Зона и состав diff
```
git -C products/$P diff --stat origin/main...origin/$BR
git -C products/$P diff --name-only origin/main...origin/$BR
```
Допустимые пути: `backend` — `services/`; `frontend` — `web/`, `clients/`; `data-engineer` — `etl/`; `ml-engineer` — `ml/`; `tester` — `tests/e2e/`.
Лишнее (по `grep -vE '^(services|web|clients|etl|ml)/'` для разработчика) — отказ; `Makefile`/`deploy/` разработчика — отказ.

## 2. Коммиты
```
git -C products/$P log --format='%h %s' origin/main..origin/$BR
git -C products/$P log --format='%B' origin/main..origin/$BR | grep -c "^Task: $U8$"
git -C products/$P log --format='%s' origin/main..origin/$BR | grep -vE '^(feat|fix|refactor|perf|test|docs|build|ci|chore)(\([a-z0-9-]+\))?!?: .+'
```
Последняя команда должна быть пустой; число строк `Task:` равно числу коммитов.

## 3. Тесты и качество (в worktree проверки)
```
git -C products/$P worktree add --detach $WT origin/$BR
make -C $WT/services/<сервис> lint test            # Python; аналогично web/, clients/<клиент>, etl/<конвейер>, ml/<модель>
```
Регрессионный тест бага должен падать без исправления:
```
git -C products/$P worktree add --detach .worktrees/techlead-$U8-base origin/main
cp <файл теста> .worktrees/techlead-$U8-base/<тот же путь> && make -C .worktrees/techlead-$U8-base/services/<сервис> test   # ожидаем красный
git -C products/$P worktree remove --force .worktrees/techlead-$U8-base
```

## 4. Миграции, эксплуатация
```
git -C products/$P diff --name-only origin/main...origin/$BR | grep 'migrations/' | xargs -r -I{} grep -LE 'COMMENT ON|comment=' $WT/{}   # пусто
grep -rnE '/metrics|/readyz|/startz' $WT/services/<сервис>/src | head
grep -rniE '(password|secret|token|api[_-]?key)\s*=\s*["'"'"'][^"'"'"']+' $WT --include='*.py' --include='*.ts' --include='*.rs' --include='*.yaml' | head
```

## 5. Безопасность
```
(cd $WT/services/<сервис> && uvx bandit -q -r src -lll)                 # Python SAST: пусто
(cd $WT && uvx detect-secrets scan --all-files | jq '.results | length')  # 0 или каждая находка объяснена
(cd $WT/web && npm ci && npm audit --audit-level=high)                  # web
git -C products/$P diff origin/main...origin/$BR -- '*.lock' '*lock.json' | head                  # lock-файлы в diff
```

## 6. Контракты
Пути и модели ответов кода совпадают с `spec/<продукт>/<фича>/contracts/openapi.yaml` (`yq '.paths | keys' <файл>` против роутеров); события — с `asyncapi.yaml` (топик, `type`, `version`).

## 7. Слияние отстающей ветки
```
git -C products/$P merge-base --is-ancestor origin/main origin/$BR && echo "актуальна"
git -C products/$P merge-tree --write-tree origin/main origin/$BR >/dev/null && echo "без конфликтов"
```
