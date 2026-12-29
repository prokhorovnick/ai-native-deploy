# Образ офиса: OpenChamber (OpenCode внутри). Только инструменты офиса — без агентов, скиллов и инфраструктуры.
# Агенты приходят из репозитория харнесса и ставятся в проект (см. README).
ARG OPENCHAMBER_IMAGE
FROM ${OPENCHAMBER_IMAGE}

ARG PLANTUML_VERSION
ARG PLANTUML_SHA256
ARG PLANTUML_EXT_REPO
ARG PLANTUML_EXT_REF

USER root
# Инструменты офиса: git (работа в проекте), jq, python3, ripgrep, mc (Midnight Commander),
# Java, Graphviz и шрифты (просмотр диаграмм PlantUML).
RUN apt-get update -qq \
 && DEBIAN_FRONTEND=noninteractive apt-get install -y -qq --no-install-recommends \
      curl git iproute2 jq less mc procps python3 ripgrep \
      default-jre-headless fonts-dejavu-core graphviz \
 && rm -rf /var/lib/apt/lists/*

# PlantUML: jar из релиза upstream; версия и sha256 закреплены в platform/versions.env.
RUN install -d -m 755 /usr/share/plantuml \
 && curl -fsSL -o /usr/share/plantuml/plantuml.jar \
      "https://github.com/plantuml/plantuml/releases/download/v${PLANTUML_VERSION}/plantuml-${PLANTUML_VERSION}.jar" \
 && echo "${PLANTUML_SHA256}  /usr/share/plantuml/plantuml.jar" | sha256sum -c - \
 && chmod 644 /usr/share/plantuml/plantuml.jar

# Расширение OpenChamber «PlantUML»: исходники на закреплённом коммите; собранные файлы лежат в репозитории.
RUN git init -q /opt/office/extensions/plantuml \
 && cd /opt/office/extensions/plantuml \
 && git remote add origin "${PLANTUML_EXT_REPO}" \
 && git fetch -q --depth 1 origin "${PLANTUML_EXT_REF}" \
 && git checkout -q FETCH_HEAD \
 && rm -rf .git \
 && chmod -R a+rX /opt/office/extensions

COPY platform/office/entrypoint.sh platform/office/start.sh /opt/office/files/
COPY platform/office/commands/office-hire.md /opt/office/files/commands/office-hire.md
COPY platform/office/bin/as-role platform/office/bin/host platform/office/bin/office-hire platform/office/bin/office-mcp platform/office/bin/plantuml platform/office/bin/java /opt/office/bin/
# Реестр публичных MCP-серверов и клиент проверки. Ничего не устанавливается и не подключается само.
COPY platform/office/mcp/registry.json platform/office/mcp/probe.py /opt/office/mcp/
RUN chmod 755 /opt/office/files/entrypoint.sh /opt/office/files/start.sh \
 && chmod 755 /opt/office/bin/as-role /opt/office/bin/host /opt/office/bin/office-hire /opt/office/bin/office-mcp /opt/office/bin/plantuml /opt/office/bin/java \
 && chmod 644 /opt/office/mcp/registry.json /opt/office/mcp/probe.py

ENV PATH=/opt/office/bin:/home/openchamber/.npm-global/bin:/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin \
    OPENCHAMBER_API_ONLY=true \
    OPENCHAMBER_HOST=0.0.0.0
EXPOSE 3000
ENTRYPOINT ["/opt/office/files/entrypoint.sh"]
