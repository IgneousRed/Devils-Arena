#!/bin/sh
set -eu
root=$(CDPATH= cd -- "$(dirname "$0")/.." && pwd -P)
exec "$root/tool/dev" sh tool/setup-web-in-env.sh "$@"
