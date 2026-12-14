#!/usr/bin/env bash
set -euo pipefail

tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
a=aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa
b=bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb

cat > "$tmp/deploy.sh" <<'STUB'
#!/usr/bin/env bash
printf '%s\n' "$FORGEJO_DEPLOY_SHA" >> "$TEST_CALLS"
[ "$FORGEJO_DEPLOY_SHA" != "$TEST_FAIL" ] || exit 3
printf '%s\n' "$FORGEJO_DEPLOY_SHA" > "$JOB_FINDER_POLL_STATE/job-finder.sha"
STUB
chmod +x "$tmp/deploy.sh"
mkdir "$tmp/state"
export JOB_FINDER_POLL_API="file://$tmp/runs.json" JOB_FINDER_POLL_STATE="$tmp/state" \
  JOB_FINDER_POLL_DEPLOY="$tmp/deploy.sh" TEST_CALLS="$tmp/calls" TEST_FAIL=$b
poll() { bash "$(dirname "$0")/poll.sh"; }
runs() { printf '{"workflow_runs":[{"head_sha":"%s"}]}' "$1" > "$tmp/runs.json"; }
calls() { cat "$tmp/calls" 2>/dev/null | wc -l; }

printf '{"workflow_runs":[]}' > "$tmp/runs.json"
if poll 2>/dev/null; then echo 'poll passed without a successful run' >&2; exit 1; fi

runs $a; poll; poll
[ "$(calls)" = 1 ] || { echo 'deployed SHA was deployed again' >&2; exit 1; }

runs $b
if poll 2>/dev/null; then echo 'failed deployment exited 0' >&2; exit 1; fi
[ "$(cat "$tmp/state/job-finder.failed")" = $b ]
poll >/dev/null
[ "$(calls)" = 2 ] || { echo 'failed SHA was retried' >&2; exit 1; }

c=cccccccccccccccccccccccccccccccccccccccc; runs $c; TEST_FAIL= poll
[ ! -e "$tmp/state/job-finder.failed" ] && [ "$(cat "$tmp/state/job-finder.sha")" = $c ]

echo "job-finder poll tests passed"
