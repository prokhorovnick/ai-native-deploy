#!/bin/bash
# Точка входа контейнера офиса (root): данные на томе, каталоги пользователя — и OpenChamber от пользователя openchamber.
set -euo pipefail

U=openchamber
H=/home/openchamber
DATA=/data

# Изменяемое — на томе /data; само приложение OpenChamber остаётся в образе и обновляется вместе с ним.
install -d -o "$U" -g "$U" "$DATA"
for d in .config .local .ssh .agents workspaces projects; do
  install -d -o "$U" -g "$U" "${DATA}/${d}"
  if [ ! -L "${H}/${d}" ]; then
    rm -rf "${H:?}/${d}"
    ln -s "${DATA}/${d}" "${H}/${d}"
    chown -h "$U:$U" "${H}/${d}"
  fi
done

# Каталоги проектов: каждый проект — свой каталог с .opencode/ (агенты и скиллы из харнесса).
install -d -o "$U" -g "$U" "${DATA}/projects"
# Файлы диаграмм uml-mcp — на томе офиса, чтобы переживали пересборку образа.
install -d -o "$U" -g "$U" -m 755 "${DATA}/.diagrams"

# Ключ meta (доступ к серверу офиса) и known_hosts — отдельный том; агентам закрыт правилами OpenCode.
install -d -o "$U" -g "$U" -m 700 /var/run/office
install -d -o "$U" -g "$U" -m 700 /var/run/office/meta

# Kroki — шлюз отрисовки диаграмм: второй процесс в контейнере, слушает только 127.0.0.1:8000.
# Поднимаем до OpenChamber, чтобы к началу работы офиса отрисовка уже отвечала.
# Офис стартует и без Kroki: работающий офис с отказом отрисовки лучше, чем простой офис.
kroki_log=/var/run/office/kroki.log
setpriv --reuid="$U" --regid="$U" --init-groups --inh-caps=-all \
  env HOME="$H" USER="$U" /usr/bin/java -Xmx256m -XX:+DisableAttachMechanism \
    -Dlogback.configurationFile=/etc/kroki/logback.xml \
    -jar /usr/local/kroki/kroki-server.jar >"$kroki_log" 2>&1 &
kroki_pid=$!
for _ in $(seq 1 60); do
  if curl -fsS http://127.0.0.1:8000/health >/dev/null 2>&1; then break; fi
  if ! kill -0 "$kroki_pid" 2>/dev/null; then break; fi
  sleep 1
done
if curl -fsS http://127.0.0.1:8000/health >/dev/null 2>&1; then
  echo "Kroki готов: http://127.0.0.1:8000"
else
  echo "! Kroki не поднялся — диаграммы не рисуются; журнал: ${kroki_log}" >&2
  tail -n 20 "$kroki_log" >&2 || true
fi

# Компаньон BPMN: приложение bpmn-js с headless Chromium. Kroki делегирует ему тип bpmn (порт 8003).
# Chromium на старте прогревается, поэтому ждём дольше.
bpmn_log=/var/run/office/kroki-bpmn.log
setpriv --reuid="$U" --regid="$U" --init-groups --inh-caps=-all \
  env HOME="$H" USER="$U" /usr/local/bin/node /usr/local/kroki-bpmn/src/index.js >"$bpmn_log" 2>&1 &
bpmn_pid=$!
for _ in $(seq 1 60); do
  if (exec 3<>/dev/tcp/127.0.0.1/8003) 2>/dev/null; then break; fi
  if ! kill -0 "$bpmn_pid" 2>/dev/null; then break; fi
  sleep 1
done
if (exec 3<>/dev/tcp/127.0.0.1/8003) 2>/dev/null; then
  echo "Компаньон BPMN готов: 127.0.0.1:8003"
else
  echo "! Компаньон BPMN не поднялся — тип bpmn не рисуется; журнал: ${bpmn_log}" >&2
  tail -n 20 "$bpmn_log" >&2 || true
fi

exec setpriv --reuid="$U" --regid="$U" --init-groups --inh-caps=-all \
  env HOME="$H" USER="$U" GIT_CONFIG_GLOBAL="${H}/.config/git/config" bash /opt/office/files/start.sh
