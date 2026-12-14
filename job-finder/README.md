# Job Finder

[Compose](compose.yaml) builds the app from the ignored checkout at
`/data/stacks/job-finder/app`. Check out a Job Finder revision that includes
the Dockerfile before the first build. The container runs as UID/GID 1000
and keeps its SQLite database, Job Pages, and Profile files in
`/data/volumes/job-finder`.

## First start

Create the data directory once as root if it does not exist:

```bash
install -d -m 0700 -o 1000 -g 1000 /data/volumes/job-finder
```

For Judgments, set `TYPESAFE_API_KEY` in the stack's ignored `.env` (mode
0600). The app starts without it. If bringing an existing database, stop
its writer and copy the whole data directory before starting this stack.
Make sure UID/GID 1000 can read the imported files and write to the
database and data directory. Startup applies pending migrations.

As `irae`:

```bash
cd /data/stacks/job-finder
docker compose up -d --build --wait
curl --fail http://127.0.0.1:5007/api/status
```

The UI and Intake API listen on host loopback at `http://127.0.0.1:5007/`.
The app has no login. Tailscale Serve publishes it on the tailnet at
`https://<sheeta-tailnet-name>:5007/`. Set up the forward once, as the
Tailscale operator or root:

```bash
tailscale serve --bg --https=5007 http://127.0.0.1:5007
```

## Automated verification and deployment

GitHub Actions verifies every push to `main` of the public
`irae/job-finder` repository. Nothing on GitHub can reach this host, so the
host polls instead: the `job-finder-poll.timer` user timer runs
[`poll.sh`](poll.sh) every 5 minutes. It asks GitHub's public API, without a
token, for the newest successful `Verify` run on a `main` push, and calls
[`deploy.sh`](deploy.sh) with that commit SHA when it differs from the one in
`/data/volumes/forgejo-deploy/state/job-finder.sha`. A SHA whose deployment
failed is written to `job-finder.failed` and skipped until a newer one passes;
delete that file to retry it. A failed deployment also resets the app checkout
to the deployed revision, so the nightly image rebuild keeps building it.

[`deploy.sh`](deploy.sh) accepts only the current `origin/main`, builds the
new image before downtime, takes a stopped data backup, starts the exact tested
revision, and restores the previous image and data if the health check fails.
If `main` has moved past the verified SHA, it waits for the next poll. If the
newest `main` commit fails verification, nothing deploys until a later commit
passes. Backups are private under `/data/volumes/job-finder-backups`, with the
latest three retained. The lock and state files still live under
`/data/volumes/forgejo-deploy`.

Install or update the timer as `irae` after pulling this checkout. It points
the app checkout at GitHub, installs and enables the user units, and removes
Job Finder from the [Forgejo deploy service](../host/forgejo-deploy/README.md):

```bash
/data/stacks/job-finder/install-poll.sh
```

Checks and tests. Read the log by identifier, not with `-u`: journald can
drop the unit from the last lines of short-lived scripts, including the
deploy result.

```bash
systemctl --user list-timers job-finder-poll.timer
journalctl --user -t job-finder-poll -n 100
bash /data/stacks/job-finder/poll.test.sh
```

## Manual update

The [host image timer](../host/README.md#image-update-workflow) rebuilds the
current checkout nightly to refresh the base image; it does not pull app
changes. To deploy a revision by hand as `irae`:

```bash
cd /data/stacks/job-finder
git -C app pull --ff-only
docker compose up -d --build --wait
```

The data directory stays in place.
