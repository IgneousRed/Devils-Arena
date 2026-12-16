: "${EMCC:?Enter the locked project environment through tool/dev}"
: "${NODE:?Enter the locked project environment through tool/dev}"
if [ ! -x "$EMCC" ] || [ ! -x "$NODE" ]; then
    echo 'The locked Emscripten/Node environment is unavailable; rerun tool/dev.' >&2
    exit 2
fi
PATH="$(dirname "$EMCC"):$(dirname "$NODE"):$PATH"
export PATH
