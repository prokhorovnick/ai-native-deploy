# Локальный «сервер»: Debian 13 minimal с systemd. Внутри запускается тот же install.sh, что и на
# настоящем сервере (как node-образ kind: systemd в привилегированном контейнере).
FROM debian:trixie-slim

ENV container=docker DEBIAN_FRONTEND=noninteractive

RUN apt-get update \
 && apt-get install -y --no-install-recommends systemd systemd-sysv dbus openssh-server sudo iproute2 kmod \
 && rm -rf /var/lib/apt/lists/* \
 && systemctl mask getty.target console-getty.service systemd-firstboot.service \
      systemd-udevd.service systemd-modules-load.service sys-kernel-config.mount \
 && systemctl enable ssh

COPY entrypoint.sh /usr/local/sbin/entrypoint.sh
RUN chmod 755 /usr/local/sbin/entrypoint.sh

STOPSIGNAL SIGRTMIN+3
ENTRYPOINT ["/usr/local/sbin/entrypoint.sh"]
