#!/bin/sh
# Процесс-заглушка: контейнер нужен как CLI для `kubectl exec … task`, данные — на томе.
mkdir -p "${TASKDATA:-/data/task}"
trap 'exit 0' TERM INT
while :; do
  sleep 3600 &
  wait $!
done
