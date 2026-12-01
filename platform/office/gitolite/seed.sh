#!/bin/bash
# Начальное наполнение репозиториев офиса. Пустые — наполняются; наполненные — обновляются из установки по файлам,
# правки сотрудников не трогаются. Два режима:
#   задание git-seed в кластере (образ office/git): ключи и права в gitolite-admin, затем наполнение;
#     /keys — Secret gitolite-admin, /known — known_hosts git, /conf — gitolite.conf, /src — каталог установки;
#   SEED_LOCAL=<каталог> — офис до инфраструктуры: голые репозитории в каталоге, источник — SEED_SRC (снимок в образе).
set -euo pipefail

HOST="git@git.office.svc.cluster.local"
SRC="${SEED_SRC:-/src}"
export HOME=/tmp/seed-home-$$
mkdir -p "$HOME/.ssh" /tmp/work
export GIT_CONFIG_GLOBAL="$HOME/.gitconfig"
if [ -n "${SEED_LOCAL:-}" ]; then
  # Канонический адрес git ведёт в локальные репозитории офиса.
  git config --global url."${SEED_LOCAL}/".insteadOf "${HOST}:"
else
  cp /keys/id_ed25519 "$HOME/.ssh/id_ed25519"
  chmod 600 "$HOME/.ssh/id_ed25519"
  export GIT_SSH_COMMAND="ssh -i $HOME/.ssh/id_ed25519 -o IdentitiesOnly=yes -o BatchMode=yes -o StrictHostKeyChecking=yes -o UserKnownHostsFile=/known/known_hosts"
fi

git config --global user.name "Платформа"
git config --global user.email "platform@office.local"
git config --global init.defaultBranch main
git config --global --add safe.directory '*'

log() { printf '  %s\n' "$*"; }

# Снимок последней установки: по нему обновление отличает правки сотрудников от правок установки.
SEED_REF="refs/platform/seed"

wait_ssh() {
  local i
  for i in $(seq 1 60); do
    if ssh -i "$HOME/.ssh/id_ed25519" -o IdentitiesOnly=yes -o BatchMode=yes -o StrictHostKeyChecking=yes \
         -o UserKnownHostsFile=/known/known_hosts -o ConnectTimeout=5 "$HOST" info >/dev/null 2>&1; then
      return 0
    fi
    sleep 2
  done
  echo "git.office.svc.cluster.local не пускает ключ admin" >&2
  exit 1
}

# 1. Ключи и правила
setup_admin() {
  local ga=/tmp/work/gitolite-admin
  git clone -q "${HOST}:gitolite-admin" "$ga"
  mkdir -p "$ga/keydir" "$ga/conf"
  local f
  for f in /keys/*.pub; do cp -L "$f" "$ga/keydir/$(basename "$f")"; done
  cp -L /conf/gitolite.conf "$ga/conf/gitolite.conf"
  [ -f "$ga/conf/local.conf" ] || printf '# Свои правила Ops: репозитории и права сверх основного gitolite.conf\n' > "$ga/conf/local.conf"
  git -C "$ga" add -A
  if git -C "$ga" diff --cached --quiet; then
    log "gitolite-admin: ключи и правила без изменений"
  else
    git -C "$ga" commit -q -m "chore: ключи ролей и правила доступа из install.sh"
    git -C "$ga" push -q origin HEAD
    log "gitolite-admin: ключи и правила обновлены"
  fi
}

# 2. Начальное наполнение: seed_repo <репозиторий> <каталог с содержимым>
seed_repo() {
  local repo="$1" dir="$2" refs
  refs="$(git ls-remote "${HOST}:${repo}")" || { echo "не прочитался ${repo}" >&2; exit 1; }
  if [ -n "$refs" ]; then
    seed_update "$repo" "$dir"
    return 0
  fi
  # Офис работал до инфраструктуры со своими репозиториями: переносим их целиком, с историей (связка из офиса).
  local bundle="${SRC}/.seed-bundles/${repo//\//-}.bundle"
  if [ -s "$bundle" ]; then
    local b="/tmp/work/bundle-${repo//\//-}"
    rm -rf "$b"
    # clone сам проверяет связку (verify вне репозитория git не выполняет).
    git clone -q --mirror "$bundle" "$b" || { echo "связка ${bundle} не читается" >&2; exit 1; }
    git -C "$b" push -q --mirror "${HOST}:${repo}"
    log "${repo}: перенесён из офиса ($(git -C "$b" rev-list --count main 2>/dev/null || echo ?) коммитов в main)"
    return 0
  fi
  if [ -z "$(find "$dir" -type f -print -quit 2>/dev/null)" ]; then
    log "${repo}: источник пуст — репозиторий остаётся пустым"
    return 0
  fi
  local w="/tmp/work/seed-${repo//\//-}"
  rm -rf "$w"; mkdir -p "$w"
  cp -a "$dir/." "$w/"
  git -C "$w" init -q
  git -C "$w" add -A
  git -C "$w" commit -q -m "chore: начальное наполнение из install.sh"
  git -C "$w" push -q "${HOST}:${repo}" HEAD:refs/heads/main HEAD:${SEED_REF}
  log "${repo}: наполнен ($(git -C "$w" ls-files | wc -l) файлов)"
}

# Репозиторий уже наполнен. Обновление из установки — по файлам, трёхсторонне: снимок прошлой установки хранится в
# ${SEED_REF}. Файл, изменившийся в установке, переносится в main, если сотрудники его не меняли (в main он такой же,
# как в прошлом снимке); файлы, которые меняли обе стороны, не трогаем и перечисляем — их переносит методолог или Ops.
# Файл, который сотрудники уже привели к версии установки, — не конфликт.
seed_update() {
  local repo="$1" dir="$2" w="/tmp/work/upd-${1//\//-}" old new f a b c applied=0 kept=()
  rm -rf "$w"
  git clone -q "${HOST}:${repo}" "$w" || { echo "не склонировался ${repo}" >&2; exit 1; }
  if git -C "$w" fetch -q origin "+${SEED_REF}:${SEED_REF}" 2>/dev/null; then
    old="$(git -C "$w" rev-parse "${SEED_REF}^{tree}")"
  else
    # Снимка ещё нет (репозиторий наполнен прежней версией): прошлая установка — последний коммит платформы
    # до первого коммита сотрудника.
    old="$(git -C "$w" log --reverse --format='%H %ae' main | awk '$2 != "platform@office.local" {exit} {c = $1} END {print c}')"
    [ -n "$old" ] || { log "${repo}: нет коммитов платформы — не трогаю"; return 0; }
    old="$(git -C "$w" rev-parse "${old}^{tree}")"
  fi
  # Новый снимок установки — дерево в объектах этого клона.
  new="$(GIT_INDEX_FILE="/tmp/work/idx-${repo//\//-}" sh -c 'rm -f "$GIT_INDEX_FILE"; git -C "$1" --work-tree="$2" add -A && git -C "$1" write-tree' _ "$w" "$dir")"
  while IFS= read -r f; do
    a="$(git -C "$w" rev-parse -q --verify "main:${f}" 2>/dev/null || true)"
    b="$(git -C "$w" rev-parse -q --verify "${old}:${f}" 2>/dev/null || true)"
    c="$(git -C "$w" rev-parse -q --verify "${new}:${f}" 2>/dev/null || true)"
    [ "$a" = "$c" ] && continue
    if [ "$a" != "$b" ]; then kept+=("$f"); continue; fi
    if [ -n "$c" ]; then
      git -C "$w" checkout -q "$new" -- "$f"
    else
      git -C "$w" rm -q -- "$f"
    fi
    applied=$((applied + 1))
  done < <(git -C "$w" diff-tree -r --name-only "$old" "$new")
  if [ "$applied" -gt 0 ]; then
    git -C "$w" commit -q -m "chore: обновление из install.sh (${applied} файлов)"
    git -C "$w" push -q origin HEAD:refs/heads/main
  fi
  if [ "$old" != "$new" ]; then
    git -C "$w" push -q origin "+$(git -C "$w" commit-tree "$new" -m "seed: снимок установки"):${SEED_REF}"
  fi
  if [ "$applied" -eq 0 ] && [ "${#kept[@]}" -eq 0 ]; then
    log "${repo}: совпадает с установкой"
  else
    log "${repo}: из установки перенесено файлов: ${applied}$([ "${#kept[@]}" -gt 0 ] && printf '; оставлены правки сотрудников (перенести вручную): %s' "${kept[*]}")"
  fi
}

# platform: HEAD репозитория установки (без неотслеживаемого: local/.env, kubeconfig стенда)
platform_tree() {
  local d=/tmp/work/platform-tree
  rm -rf "$d"; mkdir -p "$d"
  if git -C "$SRC" rev-parse --git-dir >/dev/null 2>&1 && git -C "$SRC" rev-parse --verify -q HEAD >/dev/null; then
    git -C "$SRC" archive --format=tar HEAD | tar -x -C "$d"
  else
    tar -C "$SRC" --exclude=.git --exclude=.seed-bundles --exclude=local/.env --exclude=local/.kube --exclude=.slim --exclude=.tmp -cf - . | tar -x -C "$d"
  fi
  echo "$d"
}

if [ -n "${SEED_LOCAL:-}" ]; then
  for r in knowledge skills spec arch stacks platform; do
    [ -d "${SEED_LOCAL}/${r}.git" ] || git init -q --bare -b main "${SEED_LOCAL}/${r}.git"
  done
else
  wait_ssh
  setup_admin
  wait_ssh
fi
seed_repo knowledge "${SRC}/docs/politics"
seed_repo skills "${SRC}/docs/skills"
seed_repo spec "${SRC}/docs/spec"
seed_repo arch "${SRC}/docs/arch"
seed_repo stacks "${SRC}/docs/stacks"
seed_repo platform "$(platform_tree)"
rm -rf "$HOME"
