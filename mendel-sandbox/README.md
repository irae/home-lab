# Mendel sandbox

Ephemeral Node 26 image for running Mendel tests over SSH. Outbound internet
is normal Docker bridge NAT, with no destination allowlist.

## Image

- `node:26` (Debian, with git, bash, python3, make, and g++).
- Chromium at `CHROME_BIN=/usr/bin/chromium` for the Karma test in Mendel's full example. The wrapper adds `--no-sandbox` because Docker blocks Chromium's sandbox. `/dev/shm` stays the small default tmpfs; Debian's wrapper sends Chromium to `/tmp` on disk when that is too small.
- `pnpm@11.11.0`, matching Mendel's `packageManager`. Node 25+ does not bundle corepack.
- `zstd`.
- Pi, via `npm install -g --ignore-scripts @earendil-works/pi-coding-agent@${PI_VERSION}`. Compose passes `PI_VERSION` and defaults to `latest`. The [image timer](../host/README.md#image-update-workflow) sets the current npm version; `latest` alone does not bust the Docker cache.
- OpenSSH copies [`ssh/sshd-run.sh`](../ssh/sshd-run.sh), [`ssh/root-shell-warning.sh`](../ssh/root-shell-warning.sh), and `/home/irae/.ssh/authorized_keys`.

## Access

Host port `2204` is published on all IPv4 interfaces. The container listens on port 22.
Password authentication and root SSH are disabled.

```bash
ssh -p 2204 node@sheeta
```

sshd is the main process and runs as root, so plain `docker exec` is root.
Tests and other work use the existing `node` account:

```bash
docker exec -it --user node --env HOME=/home/node mendel-sandbox bash
```

Interactive root Bash is maintenance only and prints a warning. Use the commands above.

## Disk

Nothing is bind-mounted from this directory, and the workspace is not a tmpfs.
The container writable layer on disk holds checkouts, installs, and caches.
`docker compose restart` keeps that layer. To erase it and start clean:

```bash
cd /data/stacks/mendel-sandbox
./reset.sh
```

The script stops the stack, removes the container, and starts a new one. SSH
host keys are recreated with the container. A reset does not rebuild the image.
After changing the host allowlist or the Dockerfile, run
`docker compose up -d --build`. Restarting alone does not refresh keys.
To pick up a new Pi release by hand:

```bash
PI_VERSION="$(npm view @earendil-works/pi-coding-agent version)" docker compose up -d --build
```

That also discards the writable layer.

The [host image timer](../host/README.md#image-update-workflow) discovers this
directory. When a rebuild changes the image, `up -d` recreates the container
and discards the writable layer.
