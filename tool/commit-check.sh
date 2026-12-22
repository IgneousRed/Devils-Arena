#!/bin/sh
set -eu
cd "$(dirname "$0")/.."
export DEVILS_ARENA_PUBLISHED=1
case "$#:${1-}" in
    0:)
        export GIT_NO_LAZY_FETCH=1
        ./tool/check-deps --offline --staged
        exec ./tool/dev check-publication --staged
        ;;
    1:full) ./tool/check.sh ;;
    1:browser)
        ./tool/dev check-deps
        ./tool/check.sh browser
        ;;
    *) echo 'Usage: tool/commit-check.sh [full|browser]' >&2; exit 2 ;;
esac
exec ./tool/fuzz.sh
