#!/bin/bash
# Update compose projects under /data/stacks, except Job Finder.
#
# For each directory that contains a compose.yaml, run three commands in
# order, as separate steps (not chained):
#   1. docker compose build --pull
#   2. docker compose pull --ignore-buildable
#   3. docker compose up -d
#
# build --pull refreshes base images and rebuilds local images. pull skips
# images that have a build section, so a local tag is not pulled from a
# registry. up -d recreates a container only when its image or service
# configuration changed.
#
# This script is the worker for stacks-image-update.service. systemd runs it
# as root. irae is in group docker, but this is a system timer so it does not
# depend on a user session.
#
# Failures: if one stack fails, log it and continue to the next stack so a
# broken project does not block other projects. The script exits 1 if any
# stack failed, so the systemd unit records a failure. A failed build or
# registry pull skips up -d for that stack only.
#
# Before the loop, the script looks up current npm versions once and exports
# them, for example PI_VERSION. A compose file opts in with a build argument
# such as PI_VERSION: ${PI_VERSION:-latest}. Docker caches layers by their
# build-argument values, so a new version rebuilds from the matching ARG on,
# while an unchanged one reuses the cache. Stacks that do not reference a
# variable ignore it. A failed lookup leaves the variable unset (compose falls
# back to its default), logs an error, and makes the run exit 1.
#
# There is no retry loop. There is no "already up to date" shortcut.
# An optional first argument overrides the stacks root for tests.

STACKS_ROOT="/data/stacks"
if [ -n "${1:-}" ]
then
    STACKS_ROOT="$1"
fi
failed=0
did_any=0

echo "stacks-image-update: start $(date --iso-8601=seconds)"
echo "stacks-image-update: root ${STACKS_ROOT}"

if [ ! -d "${STACKS_ROOT}" ]
then
    echo "stacks-image-update: ERROR stacks root is not a directory"
    exit 1
fi

resolve_npm_version()
{
    var_name="$1"
    package="$2"
    unset "${var_name}"

    version="$(curl -fsS --max-time 30 "https://registry.npmjs.org/${package}/latest" | jq -r '.version')"
    if [[ ! "${version}" =~ ^[0-9]+\.[0-9]+\.[0-9]+([-+][0-9A-Za-z.+-]+)?$ ]]
    then
        echo "stacks-image-update: ERROR cannot resolve ${package} version; ${var_name} left unset"
        failed=1
        return
    fi

    export "${var_name}=${version}"
    echo "stacks-image-update: ${var_name}=${version} (${package})"
}

resolve_npm_version PI_VERSION @earendil-works/pi-coding-agent

for entry in "${STACKS_ROOT}"/*
do
    if [ ! -d "${entry}" ]
    then
        continue
    fi

    compose_file="${entry}/compose.yaml"
    if [ ! -f "${compose_file}" ]
    then
        echo "stacks-image-update: skip $(basename "${entry}") (no compose.yaml)"
        continue
    fi

    stack_name="$(basename "${entry}")"
    did_any=1
    if [ "${stack_name}" = job-finder ]
    then
        echo "stacks-image-update: skip job-finder (manual updates)"
        continue
    fi
    echo "stacks-image-update: stack ${stack_name}"

    cd "${entry}"
    if [ $? -ne 0 ]
    then
        echo "stacks-image-update: ERROR cannot cd to ${entry}"
        failed=1
        continue
    fi

    echo "stacks-image-update: ${stack_name}: compose build --pull"
    docker compose build --pull
    if [ $? -ne 0 ]
    then
        echo "stacks-image-update: ERROR ${stack_name}: build failed"
        failed=1
        continue
    fi

    echo "stacks-image-update: ${stack_name}: compose pull --ignore-buildable"
    docker compose pull --ignore-buildable
    if [ $? -ne 0 ]
    then
        echo "stacks-image-update: ERROR ${stack_name}: pull failed"
        failed=1
        continue
    fi

    echo "stacks-image-update: ${stack_name}: compose up -d"
    docker compose up -d
    if [ $? -ne 0 ]
    then
        echo "stacks-image-update: ERROR ${stack_name}: up failed"
        failed=1
        continue
    fi

    echo "stacks-image-update: ${stack_name}: ok"
done

if [ "${did_any}" -eq 0 ]
then
    echo "stacks-image-update: ERROR no compose.yaml found under ${STACKS_ROOT}"
    exit 1
fi

echo "stacks-image-update: end $(date --iso-8601=seconds)"

if [ "${failed}" -ne 0 ]
then
    echo "stacks-image-update: finished with errors"
    exit 1
fi

echo "stacks-image-update: finished ok"
exit 0
