ARG BASE_IMAGE
FROM ${BASE_IMAGE}

# apt в rootless-сборке не может сменить группы пользователя _apt — работаем без песочницы apt.
RUN echo 'APT::Sandbox::User "root";' > /etc/apt/apt.conf.d/10sandbox \
 && apt-get update -qq \
 && DEBIAN_FRONTEND=noninteractive apt-get install -y -qq --no-install-recommends taskwarrior util-linux \
 && rm -rf /var/lib/apt/lists/* \
 && useradd --uid 1000 --home-dir /data --shell /bin/bash --no-create-home task

COPY stub.sh /usr/local/bin/stub.sh
RUN chmod 0755 /usr/local/bin/stub.sh

ENV LANG=C.UTF-8 LC_ALL=C.UTF-8
USER 1000:1000
ENTRYPOINT ["/usr/local/bin/stub.sh"]
