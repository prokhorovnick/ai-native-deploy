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

tools_missing="$(oc sh -c 'for t in git curl jq python3 ssh rg mc as-role host plantuml kroki; do command -v "$t" >/dev/null || printf "%s " "$t"; done' 2>/dev/null)"
[ -z "$tools_missing" ] && pass "инструменты офиса в PATH" || fail "нет инструментов: ${tools_missing}"

# Расширение «Kroki»: превью диаграмм в редакторе файлов (.bpmn).
oc sh -c 'test -s /opt/office/extensions/kroki/editor/main.js && test -s /opt/office/extensions/kroki/service/main.js' 2>/dev/null \
  && pass "расширение Kroki собрано" || fail "расширение Kroki не собрано"

# Kroki: шлюз отрисовки диаграмм — второй процесс в контейнере офиса, слушает только 127.0.0.1:8000.
oc sh -c 'curl -fsS http://127.0.0.1:8000/health >/dev/null' 2>/dev/null \
  && pass "Kroki отвечает (127.0.0.1:8000)" || fail "Kroki не отвечает на 127.0.0.1:8000"

# По одному представителю каждого обещанного типа диаграмм: PlantUML, C4, BPMN (деятельность),
# UX wireframe (salt), state, mindmap, ERD.
diagram() {  # diagram <тип> <исходник> — рисует через Kroki и печатает SVG
  printf '%s\n' "$2" | oc sh -c "kroki $1" 2>/dev/null
}
check_diagram() {  # check_diagram <имя> <тип> <исходник>
  case "$(diagram "$2" "$3")" in
    *"<svg"*) pass "Kroki рисует $1" ;;
    *) fail "Kroki не нарисовал $1" ;;
  esac
}
check_diagram "PlantUML" plantuml '@startuml
class Заказ {
  +номер: String
}
@enduml'
check_diagram "C4" structurizr 'workspace "Офис" {
  model {
    user = person "Агент"
    office = softwareSystem "Офис"
    user -> office "работает в"
  }
  views {
    systemContext office "Context" {
      include *
      autoLayout
    }
  }
}'
check_diagram "BPMN (деятельность PlantUML)" plantuml '@startuml
start
:Запрос;
if (Проверка?) then (да)
  :Обработка;
else (нет)
  :Отказ;
endif
stop
@enduml'
check_diagram "BPMN 2.0" bpmn '<?xml version="1.0" encoding="UTF-8"?>
<bpmn:definitions xmlns:bpmn="http://www.omg.org/spec/BPMN/20100524/MODEL" xmlns:bpmndi="http://www.omg.org/spec/BPMN/20100524/DI" xmlns:dc="http://www.omg.org/spec/DD/20100524/DC" xmlns:di="http://www.omg.org/spec/DD/20100524/DI" id="defs" targetNamespace="http://example.com/bpmn">
<bpmn:process id="proc" isExecutable="true">
<bpmn:startEvent id="start"><bpmn:outgoing>flow1</bpmn:outgoing></bpmn:startEvent>
<bpmn:task id="task" name="Обработка"><bpmn:incoming>flow1</bpmn:incoming><bpmn:outgoing>flow2</bpmn:outgoing></bpmn:task>
<bpmn:endEvent id="end"><bpmn:incoming>flow2</bpmn:incoming></bpmn:endEvent>
<bpmn:sequenceFlow id="flow1" sourceRef="start" targetRef="task" />
<bpmn:sequenceFlow id="flow2" sourceRef="task" targetRef="end" />
</bpmn:process>
<bpmndi:BPMNDiagram id="diagram">
<bpmndi:BPMNPlane id="plane" bpmnElement="proc">
<bpmndi:BPMNShape id="s_start" bpmnElement="start"><dc:Bounds x="150" y="80" width="36" height="36" /></bpmndi:BPMNShape>
<bpmndi:BPMNShape id="s_task" bpmnElement="task"><dc:Bounds x="240" y="63" width="100" height="70" /></bpmndi:BPMNShape>
<bpmndi:BPMNShape id="s_end" bpmnElement="end"><dc:Bounds x="400" y="80" width="36" height="36" /></bpmndi:BPMNShape>
<bpmndi:BPMNEdge id="e1" bpmnElement="flow1"><di:waypoint x="186" y="98" /><di:waypoint x="240" y="98" /></bpmndi:BPMNEdge>
<bpmndi:BPMNEdge id="e2" bpmnElement="flow2"><di:waypoint x="340" y="98" /><di:waypoint x="400" y="98" /></bpmndi:BPMNEdge>
</bpmndi:BPMNPlane>
</bpmndi:BPMNDiagram>
</bpmn:definitions>'
check_diagram "UX wireframe" plantuml '@startsalt
{
  Login | "user@host"
  Password | "***"
  [Sign in] | [ ]
}
@endsalt'
check_diagram "state" plantuml '@startuml
[*] --> Новый
Новый --> Готов
Готов --> [*]
@enduml'
check_diagram "mindmap" plantuml '@startmindmap
* Офис
** Диаграммы
** MCP
@endmindmap'
check_diagram "ERD" erd 'title {label: "Заказы"}

[user]
  *id {label: "идентификатор"}
  email {label: "почта"}

[order]
  *id {label: "номер"}
  user_id {label: "владелец"}

user 1--* order'
check_diagram "D2" d2 'a -> b: привет'

# uml-mcp ставится отдельно (office-mcp install uml-mcp) и живёт на томе офиса.
if oc sh -c 'test -x "$HOME/.local/share/office-mcp/uv/tools/uml-mcp/bin/uml-mcp"' 2>/dev/null; then
  verify="$(oc sh -c 'office-mcp verify uml-mcp' 2>/dev/null)"
  case "$verify" in
    *'"ok": true'*) pass "uml-mcp отвечает (проверка MCP)" ;;
    *) fail "uml-mcp не прошёл проверку" ;;
  esac
else
  pass "uml-mcp не установлен — office-mcp install uml-mcp"
fi

oc sh -c 'test -d /data/projects && test -w /data/projects' 2>/dev/null \
  && pass "каталог проектов готов (/data/projects)" || fail "нет каталога проектов"

oc sh -c 'test -s /var/run/office/meta/id_ed25519 && test -s /var/run/office/meta/known_hosts' 2>/dev/null \
  && pass "ключ meta и отпечаток сервера на месте" || fail "нет ключа meta или known_hosts"

oc sh -c 'printf "@startuml\nAlice -> Bob\n@enduml\n" | plantuml -pipe -tsvg 2>/dev/null | grep -q "<svg"' 2>/dev/null \
  && pass "PlantUML рисует диаграмму" || fail "PlantUML не рисует диаграмму"

[ "$fails" -eq 0 ] && echo "Офис: всё прошло" || { echo "Офис: не прошли проверки: ${fails}"; exit 1; }
