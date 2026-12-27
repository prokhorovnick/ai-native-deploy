#!/usr/bin/env bash
# Проверка установщика office-hire на временном проекте: состав, lock, повторный запуск, чужие файлы.
# Запуск: bash tests/office-hire-smoke.sh [путь или URL репозитория харнесса]
# Без аргумента харнесс берётся из OFFICE_HARNESS_URL (по умолчанию — публичный репозиторий).
# Офис не затрагивается: установка идёт во временный каталог, который удаляется после проверки.
set -uo pipefail

HERE="$(cd "$(dirname "$0")" && pwd)"
HIRE="${HERE}/../platform/office/bin/office-hire"
HARNESS="${1:-${OFFICE_HARNESS_URL:-https://github.com/prokhorovnick/ai-native-harness}}"
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT
fails=0
pass() { printf '  ✓ %s\n' "$*"; }
fail() { printf '  ✗ %s\n' "$*"; fails=$((fails + 1)); }
hire() { OFFICE_HARNESS_URL="$HARNESS" OFFICE_PROJECT_DIR="$project" bash "$HIRE" > "$1" 2>&1; }

[ -f "$HIRE" ] || { printf '  ✗ нет установщика %s\n' "$HIRE"; exit 1; }
command -v git >/dev/null || { printf '  ✗ нужен git\n'; exit 1; }

project="$work/project"
mkdir -p "$project/.opencode/skills/custom"
printf 'custom\n' > "$project/.opencode/skills/custom/SKILL.md"
printf 'readme\n' > "$project/README.md"

git clone -q --depth 1 "$HARNESS" "$work/harness" 2>/dev/null || { printf '  ✗ харнесс не клонирован: %s\n' "$HARNESS"; exit 1; }
expected="$(cd "$work/harness" && find agents skills automation -type f | sort)"

if hire "$work/run1.log"; then pass "первая установка"; else fail "первая установка: $(tail -n 2 "$work/run1.log" | tr '\n' ' ')"; fi
expected_agents="$(ls -1 "$work/harness/agents"/*.md 2>/dev/null | wc -l)"
[ "$(ls -1 "$project/.opencode/agents"/*.md 2>/dev/null | wc -l)" = "$expected_agents" ] && pass "карточки ролей установлены: $expected_agents" || fail "ролей: $(ls -1 "$project/.opencode/agents"/*.md 2>/dev/null | wc -l) вместо $expected_agents"
[ -f "$project/.opencode/skills/office/office-project/scripts/project.py" ] && pass "скилл office-project установлен" || fail "скилла office-project нет"
[ -f "$project/.opencode/automation/contract.py" ] && pass "общая CLI установлена" || fail "общей CLI нет"
[ -f "$project/.opencode/harness.lock" ] && pass "lock создан" || fail "lock не создан"
if [ "$(cat "$project/.opencode/harness.lock" 2>/dev/null)" = "$expected" ]; then pass "lock совпадает с составом харнесса"; else fail "lock расходится с составом харнесса"; fi
installed="$(cd "$project/.opencode" && find agents skills automation -type f | sort | grep -v '^skills/custom/' | grep -v '^harness.lock$')"
[ "$installed" = "$expected" ] && pass "состав установленного совпадает с харнессом" || fail "состав установленного расходится"
[ "$(cat "$project/.opencode/skills/custom/SKILL.md" 2>/dev/null)" = "custom" ] && pass "чужой скилл не тронут" || fail "чужой скилл изменён"
[ "$(cat "$project/README.md" 2>/dev/null)" = "readme" ] && pass "файл проекта не тронут" || fail "файл проекта изменён"

if hire "$work/run2.log"; then pass "повторная установка"; else fail "повторная установка: $(tail -n 2 "$work/run2.log" | tr '\n' ' ')"; fi
grep -q "изменённых файлов" "$work/run2.log" && fail "повторная установка изменила файлы" || pass "повторная установка без изменений"

# Устаревший файл харнесса: есть в lock и в проекте, нет в харнессе — должен быть удалён.
printf 'skills/office/office-old/SKILL.md\n' >> "$project/.opencode/harness.lock"
mkdir -p "$project/.opencode/skills/office/office-old"
printf 'old\n' > "$project/.opencode/skills/office/office-old/SKILL.md"
if hire "$work/run3.log"; then pass "установка после устаревания"; else fail "установка после устаревания: $(tail -n 2 "$work/run3.log" | tr '\n' ' ')"; fi
[ ! -e "$project/.opencode/skills/office/office-old/SKILL.md" ] && pass "устаревший файл удалён" || fail "устаревший файл остался"
grep -q "office-old" "$project/.opencode/harness.lock" && fail "устаревший файл остался в lock" || pass "lock очищен"

if command -v python3 >/dev/null; then
  python3 -B "$project/.opencode/skills/office/office-project/scripts/project.py" detect --root "$project" > "$work/detect.json" 2>"$work/detect.err" \
    && pass "установленный office-project отвечает" || fail "office-project: $(tail -n 1 "$work/detect.err")"
  python3 -B "$project/.opencode/skills/methodologist/methodologist-harness-guard/scripts/check_skills.py" --root "$project/.opencode" > "$work/skills.log" 2>&1 \
    && pass "установленное дерево скиллов согласовано с манифестом" || fail "check_skills: $(tail -n 1 "$work/skills.log")"
else
  printf '  – python3 не найден: проверки установленного дерева пропущены\n'
fi

printf 'office-hire-smoke: нарушений %s\n' "$fails"
[ "$fails" = "0" ]
