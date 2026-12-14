#!/usr/bin/env bash
set -euo pipefail

api=${JOB_FINDER_POLL_API:-https://api.github.com/repos/irae/job-finder/actions/workflows/verify.yml/runs?branch=main&event=push&status=success&per_page=1}
state=${JOB_FINDER_POLL_STATE:-/data/volumes/forgejo-deploy/state}
deploy=${JOB_FINDER_POLL_DEPLOY:-/data/stacks/job-finder/deploy.sh}

sha=$(curl --fail --silent --show-error --max-time 30 "$api" | jq -r '.workflow_runs[0].head_sha // empty')
[[ $sha =~ ^[0-9a-f]{40}$ ]] || { echo "no successful Verify run on main" >&2; exit 1; }

[ "$sha" != "$(cat "$state/job-finder.sha" 2>/dev/null)" ] || exit 0
if [ "$sha" = "$(cat "$state/job-finder.failed" 2>/dev/null)" ]; then
  echo "skipping $sha: its deployment already failed"
  exit 0
fi

if FORGEJO_DEPLOY_SHA=$sha "$deploy"; then
  rm -f "$state/job-finder.failed"
else
  code=$?
  printf '%s\n' "$sha" > "$state/job-finder.failed"
  exit "$code"
fi
