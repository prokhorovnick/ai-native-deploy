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

# Ключ meta (доступ к серверу офиса) и known_hosts — отдельный том; агентам закрыт правилами OpenCode.
install -d -o "$U" -g "$U" -m 700 /var/run/office
install -d -o "$U" -g "$U" -m 700 /var/run/office/meta

exec setpriv --reuid="$U" --regid="$U" --init-groups --inh-caps=-all \
  env HOME="$H" USER="$U" GIT_CONFIG_GLOBAL="${H}/.config/git/config" bash /opt/office/files/start.sh
