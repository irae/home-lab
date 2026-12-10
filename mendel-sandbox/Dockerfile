# Mendel task sandbox.
# node:26 is the full Debian image: it already has git, bash, python3, make and g++.
FROM node:26

RUN apt-get update \
 && DEBIAN_FRONTEND=noninteractive apt-get install -y --no-install-recommends \
    chromium \
    openssh-server \
    zstd \
 && rm -rf /var/lib/apt/lists/*

# Chromium for the Karma test in examples/full-example (part of `pnpm run unit`).
ENV CHROME_BIN=/usr/bin/chromium

# pnpm pinned by Mendel's package.json "packageManager" (Node 25+ no longer bundles corepack).
RUN npm install -g pnpm@11.11.0

# The host image timer sets PI_VERSION; "latest" alone stays cached.
ARG PI_VERSION=latest
RUN npm install -g --ignore-scripts "@earendil-works/pi-coding-agent@${PI_VERSION}" \
 && pi --version

COPY --from=ssh /sshd-run.sh /usr/local/bin/sshd-run.sh
COPY --from=sshkeys /authorized_keys /etc/ssh/authorized_keys
COPY --from=ssh --chmod=644 /root-shell-warning.sh /usr/local/share/root-shell-warning.sh
# sshd drops the image environment. UsePAM=no also skips /etc/environment,
# so CHROME_BIN has to be SetEnv for SSH commands.
# Docker seccomp blocks Chromium's user-namespace sandbox, and the setuid
# sandbox fails the same way. The Debian wrapper sources /etc/chromium.d.
RUN chmod 755 /usr/local/bin/sshd-run.sh \
 && chown root:root /etc/ssh/authorized_keys \
 && chmod 644 /etc/ssh/authorized_keys \
 && usermod --password x node \
 && printf 'SetEnv CHROME_BIN=/usr/bin/chromium\n' > /etc/ssh/sshd_config.d/chrome-bin.conf \
 && printf '%s\n' 'export CHROMIUM_FLAGS="$CHROMIUM_FLAGS --no-sandbox"' > /etc/chromium.d/no-sandbox \
 && printf '\n. /usr/local/share/root-shell-warning.sh\n' >> /etc/bash.bashrc

USER node
WORKDIR /home/node
ENTRYPOINT ["/usr/local/bin/sshd-run.sh"]
