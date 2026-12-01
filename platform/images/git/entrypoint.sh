#!/bin/bash
# Сервер git: sshd + gitolite. Данные (репозитории, ключи, настройки gitolite) — на томе /var/lib/git.
# Ключ хоста — из Secret (/etc/ssh/hostkeys), публичный ключ администратора — из Secret (/keys/admin.pub).
set -euo pipefail

H=/var/lib/git
export HOME="$H"

chown git:git "$H"
chmod 0750 "$H"

as_git() { su-exec git env HOME="$H" "$@"; }

# Ветка по умолчанию в новых репозиториях — main (договор: main у products, spec, arch, knowledge, skills, platform).
as_git git config --global init.defaultBranch main
as_git git config --global advice.defaultBranchName false

if [ ! -d "${H}/repositories/gitolite-admin.git" ]; then
  [ -r /keys/admin.pub ] || { echo "нет /keys/admin.pub" >&2; exit 1; }
  as_git gitolite setup -pk /keys/admin.pub
else
  as_git gitolite setup
fi

# Репозитории, созданные до смены ветки по умолчанию: HEAD → main, если там есть main, а master нет.
find "${H}/repositories" -name '*.git' -type d -prune 2>/dev/null | while read -r r; do
  if [ "$(as_git git --git-dir="$r" symbolic-ref -q HEAD || true)" = "refs/heads/master" ] \
     && ! as_git git --git-dir="$r" show-ref -q --verify refs/heads/master \
     && as_git git --git-dir="$r" show-ref -q --verify refs/heads/main; then
    as_git git --git-dir="$r" symbolic-ref HEAD refs/heads/main
  fi
done || true

# Ограничения прав для sshd: каталог ~/.ssh принадлежит git и закрыт для остальных.
chmod 0700 "${H}/.ssh"
chmod 0600 "${H}/.ssh/authorized_keys"

exec /usr/sbin/sshd -D -e -f /etc/ssh/sshd_config
