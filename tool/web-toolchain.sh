ODIN=$(./tool/odin-ui.sh --compiler)
export ODIN
. ./tool/emscripten.sh
: "${RAYLIB_WEB_LIB:?The locked environment must supply WebAssembly Raylib}"
: "${RAYLIB_WEB_LICENSE:?The locked environment must supply the Raylib license}"
if [ ! -f "$RAYLIB_WEB_LIB" ] || [ ! -f "$RAYLIB_WEB_LICENSE" ]; then
    echo 'The locked WebAssembly Raylib artifact is unavailable; rerun tool/dev.' >&2
    exit 2
fi
export RAYLIB_WEB_LIB RAYLIB_WEB_LICENSE
