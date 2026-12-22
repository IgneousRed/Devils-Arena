#!/usr/bin/env bash
set -eu
cd "$(dirname "$0")/.."
case "${1:-}" in
    ""|browser) ;;
    *) echo 'Usage: tool/check.sh [browser]' >&2; exit 1 ;;
esac
if [ "$#" -gt 1 ]; then echo 'Usage: tool/check.sh [browser]' >&2; exit 1; fi
mkdir -p .work
for script in tool/*.sh script/*.sh; do bash -n "$script"; done
python3 -m unittest discover -s test -p '*_test.py'
./tool/build.sh native
WEB_OUTPUT=.work/build/debug-check ./tool/build.sh debug
WEB_OUTPUT=.work/build/release-check ./tool/build.sh
. ./tool/emscripten.sh
for script in web/*.js test/*.mjs; do node --check "$script"; done
node --test test/web_test.mjs test/host_test.mjs
if [ "${1:-}" = browser ]; then ./script/browser.sh test/browser.mjs; fi
# Run lint last so existing non-lint checks also run when shared policies find debt.
./tool/lint.sh
