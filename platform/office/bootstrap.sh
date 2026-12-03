#!/usr/bin/env bash
# Старт офиса (start.sh): рабочая копия офиса, доставка агентов, конфиг OpenCode, проект в OpenChamber, расписания.
# Ничего из того, что уже есть, не перезаписывает — это данные заказчика (кроме доставки агентов, которая сохраняет
# назначенные модели). Режим офиса — /var/run/office/mode:
#   local   — до инфраструктуры: репозитории и задачи в самом офисе (~/git, ~/.task); канонический адрес git
#             ведёт в ~/git; при старте репозитории обновляются из снимка установки в образе;
#   cluster — офис подключён к инфраструктуре (office-connect): git и задачи там, ключи ролей — в /var/run/office.
set -euo pipefail

FILES=/opt/office/files
OFFICE="${HOME}/workspaces/office"
GIT_HOST=git.office.svc.cluster.local
KEYS=/var/run/office/roles/ssh
export PATH="/opt/office/bin:/opt/tools/bin:${HOME}/.local/tools/bin:${PATH}"
MODE="$(cat /var/run/office/mode 2>/dev/null || echo local)"
LOCAL_GIT="${HOME}/git"

mkdir -p "$OFFICE" "${HOME}/.config/git" "${HOME}/.config/opencode" "${HOME}/.agents/loops"

git config --global init.defaultBranch main
git config --global pull.ff only
git config --global user.name "office"
git config --global user.email "office@office.local"
if [ "$MODE" = local ]; then
  git config --global url."${LOCAL_GIT}/".insteadOf "git@${GIT_HOST}:"
else
  git config --global --unset-all url."${LOCAL_GIT}/".insteadOf 2>/dev/null || true
fi

# Рабочая копия офиса: клонировать недостающее; main подтягивать, если в копии нет незакоммиченного — она общая для
# всех агентов.
office_pull() {
  local repo before after i
  # ConnectTimeout охватывает и приветствие SSH: перегруженный git инфраструктуры не должен держать нас минутами.
  [ "$MODE" = local ] || export GIT_SSH_COMMAND="ssh -i ${KEYS}/office -o IdentitiesOnly=yes -o UserKnownHostsFile=${KEYS}/known_hosts -o StrictHostKeyChecking=yes -o BatchMode=yes -o ConnectTimeout=15 -o ServerAliveInterval=10 -o ServerAliveCountMax=3"
  # После перезапуска git (или туннеля) поднимается не сразу — ждём его до двух минут.
  for i in $(seq 1 8); do
    timeout 30 git ls-remote -q "git@${GIT_HOST}:skills" HEAD >/dev/null 2>&1 && break
    sleep 5
  done
  for repo in spec arch knowledge skills platform stacks; do
    if [ ! -d "${OFFICE}/${repo}/.git" ]; then
      git clone -q "git@${GIT_HOST}:${repo}" "${OFFICE}/${repo}" && echo "клон ${repo}" \
        || echo "не склонировался ${repo}" >&2
    elif [ "$(git -C "${OFFICE}/${repo}" branch --show-current)" = main ] && [ -z "$(git -C "${OFFICE}/${repo}" status --porcelain)" ]; then
      before="$(git -C "${OFFICE}/${repo}" rev-parse --short=8 HEAD)"
      if ! git -C "${OFFICE}/${repo}" fetch -q 2>/dev/null; then
        echo "${repo}: git недоступен — рабочая копия не обновлена" >&2
      elif git -C "${OFFICE}/${repo}" merge -q --ff-only '@{u}' 2>/dev/null; then
        after="$(git -C "${OFFICE}/${repo}" rev-parse --short=8 HEAD)"
        [ "$before" = "$after" ] || echo "${repo}: ${before} → ${after}"
      else
        echo "${repo}: не подтянулся (расходится с main) — оставлен как есть" >&2
      fi
    else
      echo "${repo}: не подтянут — в рабочей копии незакоммиченное или не main" >&2
    fi
  done
  unset GIT_SSH_COMMAND
}

# --pull: рабочая копия и доставка агентов — install.sh зовёт после обновления репозиториев, когда под не
# перезапускался (иначе правки skills из установки дошли бы до агентов только при следующем старте пода).
if [ "${1:-}" = "--pull" ]; then
  if [ "$MODE" = local ] || [ -r "${KEYS}/office" ]; then
    office_pull
    office-deliver | tail -1 || echo "агенты не доставлены — см. выше" >&2
  fi
  exit 0
fi

if [ "$MODE" = local ]; then
  # Репозитории офиса — здесь же; снимок установки в образе их наполняет и обновляет (правки сотрудников целы).
  mkdir -p "$LOCAL_GIT"
  SEED_LOCAL="$LOCAL_GIT" SEED_SRC="${OFFICE_SRC:-/opt/ai-native}" bash "${OFFICE_SRC:-/opt/ai-native}/platform/office/gitolite/seed.sh" \
    || echo "репозитории офиса не наполнены — см. выше" >&2
  # Задачи — тоже здесь, до переезда в Taskwarrior инфраструктуры.
  mkdir -p "${HOME}/.task"
  office_pull
  office-deliver --bootstrap || echo "агенты не доставлены — см. выше" >&2
elif [ -r "${KEYS}/office" ]; then
  # Инфраструктура может тормозить или не отвечать: офис её не ждёт. OpenChamber стартует сразу на том, что уже есть
  # в томе данных (рабочая копия, агенты, конфиг), а синхронизация с git идёт в фоне и подтянет новое, когда git ответит.
  (
    office_pull
    office-deliver --bootstrap || echo "агенты не доставлены — см. выше" >&2
    python3 "${FILES}/render_config.py" || true
    echo "синхронизация с инфраструктурой закончена"
  ) &
else
  echo "режим cluster, но нет ключа office: рабочая копия и агенты пропущены" >&2
fi

python3 "${FILES}/render_config.py"
