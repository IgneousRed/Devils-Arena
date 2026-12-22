#!/usr/bin/env bash
set -eu
CDPATH= cd -- "$(dirname "$0")/.."
if [ "$(pwd -P)" != "${TMPDIR:-}" ] || [ -z "${PLAYWRIGHT_MODULE:-}" ]; then
    echo 'Run script/browser.sh to use an isolated browser fixture.' >&2
    exit 2
fi
python3 tool/prepare_dependencies.py
. ./tool/emscripten.sh
exec "$NODE" "$@"
