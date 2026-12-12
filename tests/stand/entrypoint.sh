#!/bin/sh
# На настоящем Debian systemd делает корень shared сам. В контейнере /run и прочие tmpfs монтирует
# Docker с private-распространением — поэтому, как в kind, делаем все монтирования shared до запуска systemd.
mount --make-rshared /
exec /sbin/init "$@"
