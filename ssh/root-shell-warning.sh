if [[ $- == *i* && $EUID == 0 ]]; then
    printf '\n%s\n' \
        'WARNING: root maintenance shell. Not for agents, tests, or coding work.' \
        'Use this shell only for setup, configuration, and repairs.' \
        'Run that work as the existing unprivileged application user.' \
        '' >&2
fi
