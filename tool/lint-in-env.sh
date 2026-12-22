#!/usr/bin/env bash
set -eu
cd "$(dirname "$0")/.."
ODIN=$(./tool/odin-ui.sh --compiler)
export ODIN
if [ "$#" -eq 0 ]; then set -- native web schema headless engine test storage; fi
mkdir -p .work/build
vet_flags='-vet -vet-tabs -vet-using-param -vet-nil-deref -vet-uninitialized -vet-atomic-access -strict-style -warnings-as-errors'
owned_vet="$vet_flags -vet-packages:src,catalog,effects,engine,functions,migrations,procedures,state,views,schema,headless,test -strict-style-packages:src,catalog,effects,engine,functions,migrations,procedures,state,views,schema,headless,test"
# Only closed entry points can use the separate unused-procedure pass.
check_entry() {
    local package=${1##*/}
    ./tool/odin-ui.sh check "$@" $owned_vet
    ./tool/odin-ui.sh check "$@" $vet_flags -vet-unused-procedures \
        -vet-packages:"$package" -strict-style-packages:"$package"
}

for target in "$@"; do
    case "$target" in
        native) check_entry src ;;
        web)
            for development in true false; do
                check_entry src -target:js_wasm32 -webkit-switch-workaround \
                    -define:RAYLIB_WASM_LIB=env.o -define:WEB_DEVELOPMENT="$development"
            done
            ;;
        schema)
            check_entry tool/schema
            ./tool/odin-ui.sh test tool/schema $owned_vet -out:.work/build/schema-tests
            ;;
        headless)
            check_entry app/headless
            ./tool/odin-ui.sh test app/headless $owned_vet -out:.work/build/headless-tests
            ;;
        engine) ./tool/odin-ui.sh test src/engine $owned_vet -out:.work/build/engine-tests ;;
        test) ./tool/odin-ui.sh test test $owned_vet -out:.work/build/tests ;;
        storage) (
            storage=$(mktemp -d "$PWD/.work/storage.XXXXXX")
            storage_root=$PWD
            trap 'rm -rf "$storage"' EXIT
            cd "$storage"
            "$storage_root/tool/odin-ui.sh" test "$storage_root/src/effects" \
                $owned_vet -out:"$storage_root/.work/build/storage-tests"
        ) ;;
        *) echo 'Usage: tool/lint.sh [native|web|schema|headless|engine|test|storage] ...' >&2; exit 2 ;;
    esac
done
echo 'Selected Odin checks passed; running shared odin-lint.'
odin-lint \
    --root . --source-root src --collection "odin_ui=$ODIN_UI_COLLECTION" \
    src app/headless tool/schema test
