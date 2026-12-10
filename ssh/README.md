# Shell SSH helpers

Not a stack. There is no `compose.yaml` here, so the image timer skips this
directory.

`sshd-run.sh` is the key-only OpenSSH entrypoint. `root-shell-warning.sh` is
the interactive root Bash warning. Shell SSH images copy both at build time.
Do not copy them from another stack.
