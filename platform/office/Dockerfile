# Образ офиса: OpenChamber (OpenCode внутри) + инструменты агентов + снимок репозитория установки.
# Контекст сборки — снимок репозитория (git archive), без local/ и результатов тестов. Собирает install.sh.
ARG OPENCHAMBER_IMAGE
FROM ${OPENCHAMBER_IMAGE}

USER root
# WireGuard и dnsmasq — подключение к инфраструктуре; procps — для проверок.
RUN apt-get update -qq \
 && DEBIAN_FRONTEND=noninteractive apt-get install -y -qq --no-install-recommends \
      wireguard-tools iproute2 dnsmasq-base procps \
 && rm -rf /var/lib/apt/lists/*

# Инструменты агентов по tools.lock (sha256) — отдельным слоем: меняется редко.
COPY platform/office/install-tools.py platform/office/tools.lock /opt/office/files/
RUN TOOLS_DIR=/opt/tools/bin TOOLS_STAMPS=/opt/tools/stamps python3 /opt/office/files/install-tools.py /opt/office/files/tools.lock

# Снимок репозитория: регламенты, агенты и скиллы для первого наполнения офиса, платформа — для установки
# инфраструктуры агентами (meta, platform-install).
COPY . /opt/ai-native
RUN install -d /opt/office/bin \
 && install -m 755 /opt/ai-native/platform/office/bin/* /opt/office/bin/ \
 && install -m 644 /opt/ai-native/platform/office/bootstrap.sh /opt/ai-native/platform/office/render_config.py \
      /opt/ai-native/platform/office/lint_skills.py /opt/office/files/ \
 && install -m 755 /opt/ai-native/platform/office/entrypoint.sh /opt/ai-native/platform/office/net.sh \
      /opt/ai-native/platform/office/start.sh /opt/office/files/ \
 && install -m 644 /opt/ai-native/platform/k8s/61-taskwarrior/taskrc /opt/office/files/taskrc \
 && install -d /usr/share/taskwarrior && : > /usr/share/taskwarrior/default.theme

ENV PATH=/opt/office/bin:/opt/tools/bin:/home/openchamber/.npm-global/bin:/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin \
    OFFICE_FILES=/opt/office/files \
    OFFICE_SRC=/opt/ai-native \
    OPENCHAMBER_API_ONLY=true \
    OPENCHAMBER_HOST=0.0.0.0
EXPOSE 3000
ENTRYPOINT ["/opt/office/files/entrypoint.sh"]
