#!/usr/bin/env bash
# Проверка офиса: контейнер жив, веб не отдаётся, вход паролем, пользовательских агентов нет, инструменты на месте.
# Запуск на сервере офиса (root): bash tests/office-smoke.sh (так делает install.sh).
#   OC_URL — адрес OpenChamber (по умолчанию http://127.0.0.1:3000); OFFICE_EXEC — как войти в контейнер офиса;
#   OC_PASSWORD — пароль (по умолчанию из /var/lib/ai-native/office/office.env).
set -uo pipefail
OC_URL="${OC_URL:-http://127.0.0.1:3000}"
OFFICE_EXEC="${OFFICE_EXEC:-docker exec -i -u openchamber -e HOME=/home/openchamber ai-native-office}"
# Штатные агенты OpenChamber: их создаёт сам OpenChamber (внутри только model и mode из интерфейса).
# Это не роли харнесса — в счёт не идут. Роли харнесса живут в <проект>/.opencode/agents/,
# глобальный каталог офиса ($HOME/.config/opencode/agents/) ядро не трогает.
# Набор штатных агентов — в одной переменной, фильтр grep -v собирается из неё:
# добавление нового штатного агента не должно ломать проверку молча.
built_in_agents="build explore general"
built_in_filter=""
for a in $built_in_agents; do
  built_in_filter+="${built_in_filter:+|}${a}"
done
built_in_filter="/(${built_in_filter})\.md$"
fails=0
pass() { printf '  ✓ %s\n' "$*"; }
fail() { printf '  ✗ %s\n' "$*"; fails=$((fails + 1)); }
oc() { $OFFICE_EXEC "$@"; }

oc true 2>/dev/null && pass "контейнер офиса работает" || fail "контейнер офиса не отвечает"

if curl -fsS "${OC_URL}/" 2>/dev/null | grep -q "API-only mode"; then
  pass "веб-интерфейс не отдаётся (API only)"
else
  fail "по ${OC_URL}/ нет страницы API-only — веб включён или вход недоступен"
fi

password="${OC_PASSWORD:-$(sed -n 's/^OPENCHAMBER_UI_PASSWORD=//p' /var/lib/ai-native/office/office.env 2>/dev/null | head -n1)}"
jar="$(mktemp)"; trap 'rm -f "$jar"' EXIT
code=$(printf '{"password":"not-the-password-0"}' | curl -s -o /dev/null -w '%{http_code}' \
  -H 'Content-Type: application/json' --data @- "${OC_URL}/auth/session")
[ "$code" = "401" ] && pass "чужой пароль отклонён" || fail "чужой пароль: ${code}, ждали 401"
code=$(python3 -c 'import json,sys; print(json.dumps({"password": sys.argv[1]}))' "$password" \
  | curl -s -c "$jar" -o /dev/null -w '%{http_code}' -H 'Content-Type: application/json' --data @- "${OC_URL}/auth/session")
[ "$code" = "200" ] && pass "вход паролем OpenChamber" || fail "вход паролем: ${code}"

# В ядре агентов нет: в глобальном каталоге — только штатные агенты OpenChamber (build, explore, general),
# они в счёт не идут. Пользовательских агентов в ядре быть не должно.
custom="$(oc sh -c 'ls "$HOME/.config/opencode/agents/"*.md 2>/dev/null | grep -vE "$1" | wc -l' _ "$built_in_filter" 2>/dev/null)"
[ "${custom:-0}" = "0" ] && pass "пользовательских агентов нет (ядро без харнесса)" || fail "в ядре есть агенты: ${custom}"

tools_missing="$(oc sh -c 'for t in git curl jq python3 ssh rg mc as-role host plantuml; do command -v "$t" >/dev/null || printf "%s " "$t"; done' 2>/dev/null)"
[ -z "$tools_missing" ] && pass "инструменты офиса в PATH" || fail "нет инструментов: ${tools_missing}"

oc sh -c 'test -d /data/projects && test -w /data/projects' 2>/dev/null \
  && pass "каталог проектов готов (/data/projects)" || fail "нет каталога проектов"

oc sh -c 'test -s /var/run/office/meta/id_ed25519 && test -s /var/run/office/meta/known_hosts' 2>/dev/null \
  && pass "ключ meta и отпечаток сервера на месте" || fail "нет ключа meta или known_hosts"

oc sh -c 'printf "@startuml\nAlice -> Bob\n@enduml\n" | plantuml -pipe -tsvg 2>/dev/null | grep -q "<svg"' 2>/dev/null \
  && pass "PlantUML рисует диаграмму" || fail "PlantUML не рисует диаграмму"

[ "$fails" -eq 0 ] && echo "Офис: всё прошло" || { echo "Офис: не прошли проверки: ${fails}"; exit 1; }
