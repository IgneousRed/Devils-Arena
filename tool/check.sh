#!/bin/sh
set -eu
root=$(CDPATH= cd -- "$(dirname "$0")/.." && pwd -P)
exec "$root/tool/dev" --web bash tool/check-in-env.sh "$@"
