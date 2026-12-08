#!/bin/sh
set -eu
root=$(CDPATH= cd -- "$(dirname "$0")/.." && pwd -P)
exec "$root/tool/dev" --profile fuzz nice -n 10 python3 tool/run_odin_fuzz.py "$@"
