#!/usr/bin/env bash
set -euo pipefail

root=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)
build="$root/build"
wasm="$root/server/broodwar/wasm"
umask 077
mkdir -p "$build"
exec 7>"$build/.personal.lock"
flock 7
stage=$(mktemp -d "$build/.broodwar.XXXXXXXX")
trap 'rm -rf -- "$stage"' EXIT

engine_is_current() {
    local file
    for file in "$wasm/openbw.js" "$wasm/openbw.wasm"; do
        [[ -s "$file" && "$file" -nt "$root/tools/openbw/browser.cpp" &&
            "$file" -nt "$root/tools/build_openbw_wasm.sh" ]] || return 1
    done
}

has_compiler() {
    local version
    version=$(em++ --version 2>/dev/null) && [[ ${version%%$'\n'*} == *4.0.23* ]]
}

if ! engine_is_current; then
    if ! has_compiler; then
        for sdk in "${EMSDK:-$HOME/emsdk}/upstream" "$HOME/.local/share/wargame/emscripten-4.0.23/install"; do
            if [[ -x "$sdk/emscripten/em++" ]]; then
                export PATH="$sdk/emscripten:$sdk/bin:$PATH"
                if has_compiler; then
                    break
                fi
            fi
        done
    fi
    bash "$root/tools/build_openbw_wasm.sh"
fi

node "$root/tools/stage_broodwar.mjs" "$stage"
bash "$root/tools/build_android_apk.sh" --broodwar-bundle "$stage"
