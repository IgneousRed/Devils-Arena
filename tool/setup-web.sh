#!/bin/sh
set -eu
root=$(CDPATH= cd -- "$(dirname "$0")/.." && pwd -P)
if [ "$(uname -s)" = Darwin ]; then "$root/tool/odin-path" >/dev/null; fi
exec "$root/tool/dev" --web sh tool/setup-web-in-env.sh "$@"
