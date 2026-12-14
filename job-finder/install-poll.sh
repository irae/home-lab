#!/usr/bin/env bash
set -euo pipefail

stack=/data/stacks/job-finder
unit_dir=$HOME/.config/systemd/user

git -C "$stack/app" remote set-url origin https://github.com/irae/job-finder.git
git -C "$stack/app" fetch --prune origin main

install -d -m 0700 /data/volumes/forgejo-deploy/state "$unit_dir"
for unit in job-finder-poll.service job-finder-poll.timer; do
  install -m 0644 "$stack/$unit" "$unit_dir/$unit"
  systemd-analyze --user verify "$unit_dir/$unit"
done
systemctl --user daemon-reload
systemctl --user enable --now job-finder-poll.timer

manage=/data/stacks/host/forgejo-deploy/manage-app.sh
apps=$("$manage" list)
if grep -qx job-finder <<<"$(cut -f1 <<<"$apps")"; then "$manage" remove job-finder; fi

systemctl --user list-timers job-finder-poll.timer --no-pager
