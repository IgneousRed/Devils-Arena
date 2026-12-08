#!/bin/sh
set -eu
cd "$(dirname "$0")/.."
./tool/check-deps
./tool/check.sh "$@"
exec ./tool/fuzz.sh
