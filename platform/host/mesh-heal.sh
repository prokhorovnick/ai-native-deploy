#!/usr/bin/env bash
# После перезапуска узла kubelet поднимает поды одновременно с istio-cni и ztunnel. Под, чья сетевая среда
# (sandbox) создана раньше, чем сетка готова, остаётся без перехвата ambient: входящие соединения к нему
# отклоняются, через шлюз — 503. Скрипт ждёт сетку и перезапускает такие поды (их пересоздаёт контроллер).
# Один раз на старт узла; при обновлении Istio без перезапуска узла ничего не делает.
# Запускается службой ai-native-mesh-heal при старте хоста и шагом istio установщика.
set -euo pipefail

kc() { k3s kubectl "$@"; }
to_s() { date -u -d "$1" +%s; }
ready_at() {  # время, когда под агента сетки стал Ready
  kc -n istio-system get pods -l "$1" -o jsonpath='{.items[0].status.conditions[?(@.type=="Ready")].lastTransitionTime}' 2>/dev/null || true
}
pods() {  # <ns>: имя, владелец, время создания сетевой среды (у ещё не созданной — пусто); поды вне сетки не берём
  kc -n "$1" get pods -l 'istio.io/dataplane-mode!=none' -o jsonpath='{range .items[*]}{.metadata.name} {.metadata.ownerReferences[0].kind} {.status.phase} {.status.conditions[?(@.type=="PodReadyToStartContainers")].lastTransitionTime}{"\n"}{end}' 2>/dev/null
}

# Старт узла — запуск службы k3s (условие Ready узла на одном сервере при перезапуске не меняется).
boot="$(systemctl show k3s -p ActiveEnterTimestamp --value 2>/dev/null || true)"
if [ -n "$boot" ]; then
  boot_s="$(to_s "$boot")"
else
  boot_s=$(( $(date +%s) - $(cut -d. -f1 /proc/uptime) ))
fi
STAMP=/var/lib/ai-native/mesh-heal.boot
done_for_boot() { mkdir -p "$(dirname "$STAMP")" && printf '%s\n' "$boot_s" > "$STAMP"; }
if [ "$(cat "$STAMP" 2>/dev/null)" = "$boot_s" ]; then
  echo "mesh-heal: для этого старта узла уже выполнено"
  exit 0
fi

# 1. Сетка готова после старта узла: оба агента стали Ready уже после него.
ready_s=0
for _ in $(seq 1 120); do
  z="$(ready_at app=ztunnel)"; c="$(ready_at app.kubernetes.io/name=istio-cni)"
  if [ -n "$z" ] && [ -n "$c" ] &&
     kc -n istio-system rollout status daemonset/ztunnel --timeout=5s >/dev/null 2>&1 &&
     kc -n istio-system rollout status daemonset/istio-cni-node --timeout=5s >/dev/null 2>&1; then
    ready_s="$(to_s "$z")"; [ "$(to_s "$c")" -gt "$ready_s" ] && ready_s="$(to_s "$c")"
    [ "$ready_s" -ge "$boot_s" ] && break
  fi
  sleep 5
done
if [ "$ready_s" -lt "$boot_s" ]; then
  echo "mesh-heal: сетка не поднялась после старта узла — проверьте istio-system"
  exit 1
fi
if [ $((ready_s - boot_s)) -gt 900 ]; then
  echo "mesh-heal: сетка перезапускалась не при старте узла — поды не трогаю"
  done_for_boot
  exit 0
fi

AMBIENT_NS="$(kc get ns -l istio.io/dataplane-mode=ambient -o jsonpath='{.items[*].metadata.name}') istio-ingress"

# 2. Все поды получили сетевую среду после старта узла (иначе в статусах видны прежние).
for _ in $(seq 1 60); do
  waiting=0
  for ns in $AMBIENT_NS; do
    while read -r _ _ phase sandbox; do
      case "$phase" in Succeeded|Failed) continue ;; esac
      if [ -z "$sandbox" ] || [ "$(to_s "$sandbox")" -lt "$boot_s" ]; then waiting=$((waiting + 1)); fi
    done < <(pods "$ns")
  done
  [ "$waiting" -eq 0 ] && break
  sleep 5
done

# 3. Перезапуск подов, чья сетевая среда создана при старте узла до готовности сетки (+10 с запаса).
hi=$((ready_s + 10)); healed=0
for ns in $AMBIENT_NS; do
  while read -r name owner phase sandbox; do
    case "$phase" in Succeeded|Failed) continue ;; esac
    [ -n "$owner" ] && [ -n "$sandbox" ] || continue
    s="$(to_s "$sandbox")"
    if [ "$s" -ge "$boot_s" ] && [ "$s" -le "$hi" ]; then
      kc -n "$ns" delete pod "$name" --wait=false >/dev/null && healed=$((healed + 1))
      echo "mesh-heal: перезапущен ${ns}/${name} (сетевая среда ${sandbox})"
    fi
  done < <(pods "$ns")
done
done_for_boot
echo "mesh-heal: перезапущено подов: ${healed}"
