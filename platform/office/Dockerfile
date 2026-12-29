# Образ офиса: OpenChamber (OpenCode внутри). Только инструменты офиса — без агентов, скиллов и инфраструктуры.
# Агенты приходят из репозитория харнесса и ставятся в проект (см. README).
ARG OPENCHAMBER_IMAGE
ARG KROKI_IMAGE
ARG KROKI_BPMN_IMAGE
# Kroki — шлюз отрисовки диаграмм. Из образа берём сервер и два движка (erd, d2).
FROM ${KROKI_IMAGE} AS kroki
# Компаньон Kroki для BPMN: приложение bpmn-js. Chromium ставим свой, node в образе уже есть.
FROM ${KROKI_BPMN_IMAGE} AS kroki-bpmn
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
      default-jre-headless fonts-dejavu-core graphviz chromium \
 && rm -rf /var/lib/apt/lists/*

# PlantUML: jar из релиза upstream; версия и sha256 закреплены в platform/versions.env.
RUN install -d -m 755 /usr/share/plantuml \
 && curl -fsSL -o /usr/share/plantuml/plantuml.jar \
      "https://github.com/plantuml/plantuml/releases/download/v${PLANTUML_VERSION}/plantuml-${PLANTUML_VERSION}.jar" \
 && echo "${PLANTUML_SHA256}  /usr/share/plantuml/plantuml.jar" | sha256sum -c - \
 && chmod 644 /usr/share/plantuml/plantuml.jar

# Kroki: сервер и движки диаграмм внутри образа офиса — второй процесс, слушает только 127.0.0.1:8000.
# PlantUML и Graphviz в образе уже есть, Kroki зовёт их через KROKI_*_BIN_PATH.
COPY --from=kroki /usr/local/kroki /usr/local/kroki
COPY --from=kroki /usr/bin/erd /usr/bin/erd
COPY --from=kroki /usr/bin/d2 /usr/bin/d2
COPY --from=kroki /etc/kroki /etc/kroki

# Компаньон BPMN: приложение bpmn-js из образа Kroki. Node и Chromium берём из образа офиса.
# Симлинк @kroki/browser-instance относительный (../../../lib/browser-instance) — из каталога
# node_modules/@kroki он ведёт в /usr/local/lib/browser-instance, туда и копируем библиотеку.
COPY --from=kroki-bpmn /usr/local/kroki/src /usr/local/kroki-bpmn/src
COPY --from=kroki-bpmn /usr/local/kroki/assets /usr/local/kroki-bpmn/assets
COPY --from=kroki-bpmn /usr/local/kroki/node_modules /usr/local/kroki-bpmn/node_modules
COPY --from=kroki-bpmn /usr/local/kroki/package.json /usr/local/kroki-bpmn/package.json
COPY --from=kroki-bpmn /usr/local/lib/browser-instance /usr/local/lib/browser-instance

# Расширение OpenChamber «PlantUML»: исходники на закреплённом коммите; собранные файлы лежат в репозитории.
RUN git init -q /opt/office/extensions/plantuml \
 && cd /opt/office/extensions/plantuml \
 && git remote add origin "${PLANTUML_EXT_REPO}" \
 && git fetch -q --depth 1 origin "${PLANTUML_EXT_REF}" \
 && git checkout -q FETCH_HEAD \
 && rm -rf .git \
 && chmod -R a+rX /opt/office/extensions

# Расширение OpenChamber «Kroki»: превью диаграмм (BPMN и другие) в редакторе файлов.
# Собираем при сборке образа: bun ставит SDK по bun.lock, на каждую часть — один бандл.
COPY platform/office/extensions/kroki /opt/office/extensions/kroki
RUN cd /opt/office/extensions/kroki \
 && bun install --frozen-lockfile \
 && bun build src/editor/main.js --target=browser --outfile editor/main.js \
 && bun build src/service/main.js --target=node --outfile service/main.js \
 && rm -rf node_modules src \
 && chmod -R a+rX /opt/office/extensions/kroki

COPY platform/office/entrypoint.sh platform/office/start.sh /opt/office/files/
COPY platform/office/commands/office-hire.md /opt/office/files/commands/office-hire.md
COPY platform/office/bin/as-role platform/office/bin/host platform/office/bin/office-hire platform/office/bin/office-mcp platform/office/bin/plantuml platform/office/bin/java platform/office/bin/kroki /opt/office/bin/
# Реестр публичных MCP-серверов и клиент проверки. Ничего не устанавливается и не подключается само.
COPY platform/office/mcp/registry.json platform/office/mcp/probe.py /opt/office/mcp/
RUN chmod 755 /opt/office/files/entrypoint.sh /opt/office/files/start.sh \
 && chmod 755 /opt/office/bin/as-role /opt/office/bin/host /opt/office/bin/office-hire /opt/office/bin/office-mcp /opt/office/bin/plantuml /opt/office/bin/java /opt/office/bin/kroki \
 && chmod 644 /opt/office/mcp/registry.json /opt/office/mcp/probe.py && chmod 755 /usr/local/kroki/kroki-server.jar /usr/bin/erd /usr/bin/d2

# Kroki: слушает только локальный адрес, наружу не публикуется. Движки: PlantUML и Graphviz в образе уже есть,
# erd и d2 — из образа Kroki. MCP-сервер uml-mcp и CLI-обёртка ходят сюда по KROKI_SERVER.
ENV KROKI_LISTEN=127.0.0.1:8000 \
    KROKI_PLANTUML_BIN_PATH=/opt/office/bin/plantuml \
    KROKI_DOT_BIN_PATH=/usr/bin/dot \
    KROKI_ERD_BIN_PATH=/usr/bin/erd \
    KROKI_D2_BIN_PATH=/usr/bin/d2 \
    KROKI_COMMAND_TIMEOUT=10s \
    KROKI_BPMN_HOST=127.0.0.1 \
    KROKI_BPMN_PORT=8003 \
    KROKI_SERVER=http://127.0.0.1:8000 \
    MCP_OUTPUT_DIR=/data/.diagrams

# Компаньон BPMN: приложение bpmn-js рисует в headless Chromium (--no-sandbox задан у Kroki).
ENV PUPPETEER_EXECUTABLE_PATH=/usr/bin/chromium \
    XDG_CONFIG_HOME=/tmp/config \
    XDG_CACHE_HOME=/tmp/cache \
    KROKI_BPMN_CONVERT_TIMEOUT=15000

ENV PATH=/opt/office/bin:/home/openchamber/.npm-global/bin:/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin \
    OPENCHAMBER_API_ONLY=true \
    OPENCHAMBER_HOST=0.0.0.0
EXPOSE 3000
ENTRYPOINT ["/opt/office/files/entrypoint.sh"]
