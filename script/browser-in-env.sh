#!/usr/bin/env bash
set -eu
cd "$(dirname "$0")/.."
python3 tool/prepare_dependencies.py
. ./tool/emscripten.sh
: "${PLAYWRIGHT_MODULE:?The locked Playwright module is required}"
exec "$NODE" "$@"
