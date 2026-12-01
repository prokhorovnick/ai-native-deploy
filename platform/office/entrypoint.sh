#!/bin/bash
# Точка входа контейнера офиса (root): данные на томе, сеть офиса, затем OpenChamber от пользователя openchamber.
# Пока OpenChamber работает, раз в 5 секунд применяет запрос на смену сети (подключение к инфраструктуре: net.sh).
set -euo pipefail

U=openchamber
H=/home/openchamber
DATA=/data

# Изменяемое — на томе /data; само приложение OpenChamber остаётся в образе и обновляется вместе с ним.
install -d -o "$U" -g "$U" "$DATA"
for d in .config .local .ssh .agents workspaces git .task; do
  install -d -o "$U" -g "$U" "${DATA}/${d}"
  if [ ! -L "${H}/${d}" ]; then
    rm -rf "${H:?}/${d}"
    ln -s "${DATA}/${d}" "${H}/${d}"
    chown -h "$U:$U" "${H}/${d}"
  fi
done
# Ключи ролей, meta, туннель — отдельный том; агентам закрыт правилами OpenCode.
install -d -o "$U" -g "$U" -m 700 /var/run/office
for d in roles roles/ssh roles/kube roles/vault roles/authelia meta net hosts wg; do
  install -d -o "$U" -g "$U" -m 700 "/var/run/office/${d}"
done

[ -f /run/office-resolv.orig ] || cp /etc/resolv.conf /run/office-resolv.orig
/opt/office/files/net.sh apply || echo "сеть офиса: подключение к инфраструктуре не применилось — см. выше" >&2

setpriv --reuid="$U" --regid="$U" --init-groups --inh-caps=-all \
  env HOME="$H" USER="$U" GIT_CONFIG_GLOBAL="${H}/.config/git/config" bash /opt/office/files/start.sh &
child=$!
trap 'kill -TERM "$child" 2>/dev/null' TERM INT

while kill -0 "$child" 2>/dev/null; do
  /opt/office/files/net.sh watch || true
  sleep 5 &
  wait $! || true
done
wait "$child"
