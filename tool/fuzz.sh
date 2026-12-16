#!/bin/sh
set -eu
CDPATH= cd -- "$(dirname "$0")/.."
exec nice -n 10 python3 -EsB tool/run_odin_fuzz.py "$@"
