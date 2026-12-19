# Образ офиса: OpenChamber (OpenCode внутри). Только инструменты офиса — без агентов, скиллов и инфраструктуры.
# Агенты приходят из репозитория харнесса и ставятся в проект (см. README).
ARG OPENCHAMBER_IMAGE
FROM ${OPENCHAMBER_IMAGE}

USER root
# Инструменты офиса: git (работа в проекте), jq, python3, ripgrep.
RUN apt-get update -qq \
 && DEBIAN_FRONTEND=noninteractive apt-get install -y -qq --no-install-recommends \
      curl git iproute2 jq less procps python3 ripgrep \
 && rm -rf /var/lib/apt/lists/*

COPY platform/office/entrypoint.sh platform/office/start.sh /opt/office/files/
COPY platform/office/commands/office-hire.md /opt/office/files/commands/office-hire.md
COPY platform/office/bin/as-role platform/office/bin/host platform/office/bin/office-hire /opt/office/bin/
RUN chmod 755 /opt/office/files/entrypoint.sh /opt/office/files/start.sh \
 && chmod 755 /opt/office/bin/as-role /opt/office/bin/host /opt/office/bin/office-hire

ENV PATH=/opt/office/bin:/home/openchamber/.npm-global/bin:/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin \
    OPENCHAMBER_API_ONLY=true \
    OPENCHAMBER_HOST=0.0.0.0
EXPOSE 3000
ENTRYPOINT ["/opt/office/files/entrypoint.sh"]
