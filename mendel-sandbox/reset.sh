#!/bin/bash
# Compose has no wipe-on-restart. down removes the container writable layer
# (no named volume and no tmpfs); up creates a new one.
set -euo pipefail
cd "$(dirname "$0")"
docker compose down --volumes --remove-orphans
docker compose up -d --wait
