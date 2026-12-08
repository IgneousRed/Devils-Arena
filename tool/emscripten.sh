# Sourced from the project root after tool/dev applies the locked manifest.
: "${EMCC:?Enter the locked Nix project environment through tool/dev}"
: "${NODE:?Enter the locked Nix project environment through tool/dev}"
if [ ! -x "$EMCC" ] || [ ! -x "$NODE" ]; then
    echo 'The locked Emscripten/Node environment is unavailable; rerun tool/dev.' >&2
    exit 2
fi
PATH="$(dirname "$EMCC"):$(dirname "$NODE"):$PATH"
export PATH
unset EM_CACHE
EM_FROZEN_CACHE=1
EM_NODE_JS="$NODE"
export EM_FROZEN_CACHE EM_NODE_JS
