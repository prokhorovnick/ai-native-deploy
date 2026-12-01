ARG BASE_IMAGE
FROM ${BASE_IMAGE}

RUN apk add --no-cache bash git gitolite openssh-server openssh-client-default su-exec \
 && sed -i 's/^git::/git:*:/' /etc/shadow \
 && mkdir -p /var/lib/git /etc/ssh/hostkeys \
 && chown git:git /var/lib/git

COPY sshd_config /etc/ssh/sshd_config
COPY entrypoint.sh /usr/local/bin/entrypoint.sh
RUN chmod 0755 /usr/local/bin/entrypoint.sh

EXPOSE 22
ENTRYPOINT ["/usr/local/bin/entrypoint.sh"]
