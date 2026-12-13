# Forgejo

Private Git hosting on `sheeta`, using the official rootless Forgejo 15 LTS
image and SQLite. Git works over HTTP and Forgejo's built-in SSH. Actions use
an instance-level Forgejo Runner with Docker-in-Docker job isolation;
self-registration is disabled. Anonymous visitors can browse public repositories;
new repositories
default to private.

## Deploy and access

On the host, as `irae`:

```bash
cd /data/stacks/forgejo
install -d -m 0700 /data/volumes/forgejo
(set -eu -o noclobber; umask 077
  printf 'FORGEJO_ROOT_URL=http://%s.local:5005/\n' "$(hostname -s)" > .env)
docker compose up -d --wait
```

Create `.env` only on first setup. Its `FORGEJO_ROOT_URL` is the canonical web
URL. Docker publishes plain HTTP on all host interfaces (`5005` → container
`3000`); use `http://sheeta.local:5005/` on the LAN. There is no Tailscale
Serve HTTPS forward for Forgejo.

Git SSH is separate. Docker publishes it on loopback only (`127.0.0.1:2203`
→ container `22`). Publish it on the tailnet once, as the Tailscale operator
or root:

```bash
tailscale serve --bg --tcp=2203 tcp://127.0.0.1:2203
tailscale serve status
```

Forgejo advertises SSH clone URLs as `git@forgejo:<owner>/<repo>.git`. Set
`Host forgejo` in the client's SSH config to reach `sheeta` as `git` on port
`2203`, then test with `ssh -T git@forgejo`. Docker still maps host port `2203`
to container port `22`. This endpoint is for Git, not shell access.

For a fresh database, create the first admin once from a private terminal:

```bash
docker compose exec forgejo forgejo admin user create --username irae \
  --email irae@sheeta.invalid --admin --random-password \
  --random-password-length 32 --must-change-password
```

Change the temporary password on first login and replace the placeholder email.

## Actions runner

The `runner` service is registered globally so repositories on this instance can
use `runs-on: generic`. The one-shot `runner-image` service builds that job image
inside `docker-in-docker`; it includes Node 26, Python, common shell/build tools,
Docker CLI and Compose, Playwright CLI, and Chromium. Job containers can build
and run their own Dockerfiles against Docker-in-Docker without receiving the
host Docker socket.

Runner state and its Actions cache live in `/data/volumes/forgejo-runner`; the
registration token and generated `config.yml` are private runtime files there.
If `config.yml` is regenerated, keep these settings so jobs reach the isolated
daemon rather than the host:

```yaml
runner:
  labels:
    - generic:docker://forgejo-runner:generic
container:
  network: host
  options: >-
    --cpus=4 --memory=4g --pids-limit=1024
    --volume /certs/client:/certs/client:ro
    --env DOCKER_HOST=tcp://127.0.0.1:2376
    --env DOCKER_TLS_VERIFY=1 --env DOCKER_CERT_PATH=/certs/client
  valid_volumes:
    - /certs/client
  docker_host: "-"
```

Job containers run inside `docker-in-docker` on its host network, so
`127.0.0.1:2376` is that daemon and `/certs/client` is its TLS client
certificate directory. Rebuild the job image after editing its Dockerfile with
`docker compose up --force-recreate runner-image`.
Production deployment requests go directly to the keyed host HTTP service
documented in [`host/forgejo-deploy`](../host/forgejo-deploy/README.md).

Check the runner after updates:

```bash
docker compose ps
docker compose logs --tail=100 runner runner-image docker-in-docker
```

## Sync SSH keys

Forgejo stores SSH keys on the `irae` Forgejo account, not in the image. On
first setup and after changing `/home/irae/.ssh/authorized_keys`, create a
temporary **All (public, private, and limited)** access token scoped to
`write:user` under **Settings → Applications**. Run this on `sheeta` from the
stack directory and enter the token at the prompt:

```bash
python3 sync-ssh-keys.py --prune http://127.0.0.1:5005/
```

Revoke the token afterward. The script adds missing keys and removes only stale
keys previously added by the script; it preserves separately enrolled keys.
If a revoked key was also enrolled separately, remove it in **Settings → SSH /
GPG Keys**. The sync accepts plain public keys and rejects OpenSSH lines with
per-key options, since Forgejo cannot enforce those restrictions.

## Updates and backups

The host image timer picks up updates within the Forgejo 15 LTS series. To apply
one manually, run `docker compose pull && docker compose up -d --wait` from this
directory. Review the [release notes](https://forgejo.org/releases/) before
changing the LTS series.

For a consistent filesystem backup, stop Forgejo with `docker compose stop`,
back up all of `/data/volumes/forgejo` (including SQLite, repositories, and
`custom/conf/app.ini` with its secrets), and start it again with
`docker compose up -d --wait`. Keep the backup private.
