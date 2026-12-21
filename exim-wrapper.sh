#!/bin/sh
# Installed as /usr/local/bin/exim, before /usr/sbin/exim in PATH, so that
# every start of exim sets these variables from their Docker secrets: the
# daemon and also an exim started with docker exec, which runs no ENTRYPOINT.
# /run/secrets/<NAME> overrides the variable <NAME>.
set -e
for name in SMARTHOST_PASSWORD; do
  if [ -f "/run/secrets/$name" ]; then
    value=$(cat "/run/secrets/$name")
    export "$name=$value"
  fi
done
exec /usr/sbin/exim "$@"
