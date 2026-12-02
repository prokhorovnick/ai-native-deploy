#!/usr/bin/env bash
# Проверка офиса: контейнер жив, веб не отдаётся, вход паролем, агенты, инструменты, рабочая копия; в режиме cluster —
# туннель к инфраструктуре. Запуск на сервере офиса (root): bash tests/office-smoke.sh (так делает install.sh).
#   OC_URL — адрес OpenChamber (по умолчанию http://127.0.0.1:3000); OFFICE_EXEC — как войти в контейнер офиса;
#   OC_PASSWORD — пароль (по умолчанию из /var/lib/ai-native/office/office.env).
set -uo pipefail
OC_URL="${OC_URL:-http://127.0.0.1:3000}"
OFFICE_EXEC="${OFFICE_EXEC:-docker exec -i -u openchamber -e HOME=/home/openchamber ai-native-office}"
fails=0
pass() { printf '  ✓ %s\n' "$*"; }
fail() { printf '  ✗ %s\n' "$*"; fails=$((fails + 1)); }
oc() { $OFFICE_EXEC "$@"; }

oc true 2>/dev/null && pass "контейнер офиса работает" || fail "контейнер офиса не отвечает"
mode="$(oc sh -c 'cat /var/run/office/mode 2>/dev/null || echo local' 2>/dev/null)"
pass "режим офиса: ${mode}"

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

agents_list() { curl -s -b "$jar" "${OC_URL}/api/agent" | python3 -c '
import json, sys
try:
    data = json.load(sys.stdin)
except Exception:
    sys.exit(0)
items = data.get("data", data) if isinstance(data, dict) else data
print(" ".join(sorted(a.get("id") or a.get("name", "") for a in items if isinstance(a, dict))))'; }
# После перезапуска пода OpenCode ещё читает конфиг — даём ему до минуты.
for _ in $(seq 1 12); do agents="$(agents_list)"; case " $agents " in *" pm "*) break ;; esac; sleep 5; done
missing=""
for id in pm business-analyst data-analyst system-analyst architect techlead frontend backend data-engineer \
          ml-engineer tester ops monitoring security methodologist finance meta; do
  case " $agents " in *" $id "*) ;; *) missing="$missing $id" ;; esac
done
[ -z "$missing" ] && pass "17 агентов офиса видны через API" || fail "нет агентов:${missing}"

tools_missing="$(oc sh -c 'for t in kubectl buildctl jq yq uv dg curl make pixi git ssh python3 taskwarrior wg as-role task vault kafka host product-create stack stack-deploy llm-usage office-deliver office-env platform-install office-connect; do command -v "$t" >/dev/null || printf "%s " "$t"; done' 2>/dev/null)"
[ -z "$tools_missing" ] && pass "инструменты агентов в PATH" || fail "нет инструментов: ${tools_missing}"

out="$(oc stack smoke-nostack --check 2>&1 || true)"
case "$out" in *"не развёрнут"*"задача Ops"*) pass "stack без стека продукта отказывает и отправляет к Ops" ;;
  *) fail "stack без стека: ${out}" ;; esac

repos_missing="$(oc sh -c 'for r in spec arch knowledge skills platform stacks; do [ -d "$HOME/workspaces/office/$r/.git" ] || printf "%s " "$r"; done' 2>/dev/null)"
[ -z "$repos_missing" ] && pass "рабочая копия office: spec, arch, knowledge, skills, platform, stacks" || fail "нет клонов: ${repos_missing}"

oc sh -c 'test -s "$HOME/.config/opencode/office-skills.version" && test -s "$HOME/.config/opencode/AGENTS.md"' 2>/dev/null \
  && pass "агенты и общие правила доставлены (office-deliver)" || fail "office-deliver не отработал"

oc task rc.verbose=nothing count >/dev/null 2>&1 && pass "задачи (task) отвечают" || fail "task не отвечает"

if [ "$mode" = cluster ]; then
  if oc sh -c 'ls "$HOME/.agents/loops/monitoring-check.md" "$HOME/.agents/loops/finance-audit.md"' >/dev/null 2>&1; then
    pass "расписания мониторинга и финансиста на месте"
  elif oc sh -c 'test -z "${LLM_DEFAULT_MODEL:-}" && ! grep -q "\"model\"" "$HOME/.config/opencode/opencode.jsonc"' 2>/dev/null; then
    pass "расписаний нет: модель выбрана только в OpenChamber — расписания включаются там (render_config их не создаёт)"
  else
    fail "нет расписаний в ~/.agents/loops"
  fi
  oc as-role ops kubectl get nodes >/dev/null 2>&1 && pass "кластер инфраструктуры отвечает через туннель" || fail "кластер через туннель не отвечает"
  oc as-role ops git ls-remote git@git.office.svc.cluster.local:skills HEAD >/dev/null 2>&1 \
    && pass "git инфраструктуры: ключ роли ops пускает" || fail "git инфраструктуры не отвечает"
else
  out="$(oc as-role ops vault status 2>&1 || true)"
  case "$out" in *"инфраструктуры ещё нет"*) pass "до инфраструктуры vault честно отказывает" ;; *) fail "vault в режиме local: ${out}" ;; esac
  oc sh -c 'ls "$HOME/.agents/loops/"*.md' >/dev/null 2>&1 && fail "расписания созданы до инфраструктуры" || pass "расписаний до инфраструктуры нет"
fi

[ "$fails" -eq 0 ] && echo "Офис: всё прошло" || { echo "Офис: не прошли проверки: ${fails}"; exit 1; }
