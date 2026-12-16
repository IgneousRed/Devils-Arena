#!/bin/sh
set -eu
cd "$(dirname "$0")/.."
python3 tool/prepare_dependencies.py
. ./tool/web-toolchain.sh
printf 'Project web raylib: %s\n' "$RAYLIB_WEB_LIB"
