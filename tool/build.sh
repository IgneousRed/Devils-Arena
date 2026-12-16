#!/bin/sh
set -eu
root=$(CDPATH= cd -- "$(dirname "$0")/.." && pwd -P)
if [ "${1:-}" = native ]; then
    exec "$root/tool/dev" bash tool/build-in-env.sh "$@"
fi
exec "$root/tool/dev" --web bash tool/build-in-env.sh "$@"
