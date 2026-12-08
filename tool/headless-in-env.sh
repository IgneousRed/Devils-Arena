#!/bin/sh
set -eu
project=$(CDPATH= cd -- "$(dirname "$0")/.." && pwd)
mkdir -p "$project/.work/build"
"$project/tool/odin-ui.sh" build "$project/app/headless" -vet -debug -out:"$project/.work/build/headless"
exec "$project/.work/build/headless" "$@"
