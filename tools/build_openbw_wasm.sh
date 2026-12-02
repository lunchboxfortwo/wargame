#!/usr/bin/env bash
set -euo pipefail

root=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)
revision=df667672ef480aa695acb3029a6492e445debcc1
if ! command -v em++ >/dev/null || ! em++ --version | head -1 | grep -Fq '4.0.23'; then
    echo 'Activate Emscripten 4.0.23 before building OpenBW.' >&2
    exit 1
fi

scratch=$(mktemp -d "${TMPDIR:-/tmp}/openbw-wasm.XXXXXXXX")
trap 'rm -rf -- "$scratch"' EXIT
if [[ -n "${OPENBW_SOURCE:-}" ]]; then
    source_dir=$OPENBW_SOURCE
else
    source_dir="$scratch/openbw"
    git init --quiet "$source_dir"
    git -C "$source_dir" fetch --quiet --depth=1 https://github.com/nikoltu/open1161HD-android-native.git "$revision"
    git -C "$source_dir" checkout --quiet --detach FETCH_HEAD
fi
if [[ $(git -C "$source_dir" rev-parse HEAD) != "$revision" ]]; then
    echo "OpenBW source must be at $revision." >&2
    exit 1
fi

em++ "$root/tools/openbw/browser.cpp" -I"$source_dir" -std=c++17 -O2 -fexceptions --bind \
    -lworkerfs.js -sFORCE_FILESYSTEM -sMODULARIZE -sEXPORT_ES6 -sENVIRONMENT=worker \
    -sEXPORTED_RUNTIME_METHODS=FS,WORKERFS -sEXPORT_EXCEPTION_HANDLING_HELPERS \
    -sINITIAL_MEMORY=67108864 \
    -sALLOW_MEMORY_GROWTH -sMAXIMUM_MEMORY=536870912 -sSTACK_SIZE=2097152 \
    -o "$scratch/openbw.js"

output="$root/server/broodwar/wasm"
mkdir -p "$output"
install -m 0644 "$scratch/openbw.wasm" "$scratch/openbw.js" "$output"
