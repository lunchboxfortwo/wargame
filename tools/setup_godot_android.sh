#!/usr/bin/env bash
set -euo pipefail

godot_release=4.7.2-stable
godot_cache="$HOME/.local/share/godot"
archive_stem="Godot_v${godot_release}"
release_url="https://github.com/godotengine/godot-builds/releases/download/$godot_release"
templates="$godot_cache/export_templates/4.7.2.stable"
godot_bin="$godot_cache/bin/godot-$godot_release"
export ANDROID_HOME="${ANDROID_HOME:-${ANDROID_SDK_ROOT:-/home/lunchbox/android-sdk}}"
export JAVA_HOME="${JAVA_HOME:-/usr/lib/jvm/java-17-openjdk-amd64}"

if [[ $(uname -s) != Linux || $(uname -m) != x86_64 ]]; then
    echo 'This setup downloads the Linux x86_64 Godot editor.' >&2
    exit 1
fi
for executable in "$JAVA_HOME/bin/java" "$JAVA_HOME/bin/javac" \
    "$ANDROID_HOME/platform-tools/adb" \
    "$ANDROID_HOME/build-tools/36.1.0/apksigner" \
    "$ANDROID_HOME/build-tools/36.1.0/zipalign" \
    "$ANDROID_HOME/build-tools/36.1.0/aapt2"; do
    if [[ ! -x "$executable" ]]; then
        echo "Missing required executable: $executable" >&2
        exit 1
    fi
done
java_release=$("$JAVA_HOME/bin/java" -version 2>&1)
if [[ ! "$java_release" =~ version\ \"17[.\"] ]]; then
    echo 'JAVA_HOME must point to OpenJDK 17.' >&2
    exit 1
fi

umask 077
mkdir -p "$godot_cache/bin" "$templates"
exec 9>"$godot_cache/setup.lock"
flock 9
tmp=$(mktemp -d "$godot_cache/.setup.XXXXXXXX")
trap 'rm -rf -- "$tmp"' EXIT

download() {
    local name=$1 sha256=$2
    curl --fail --location --retry 3 --silent --show-error "$release_url/$name" -o "$tmp/$name"
    printf '%s  %s\n' "$sha256" "$tmp/$name" | sha256sum --check --status
}

if [[ ! -x "$godot_bin" ]]; then
    editor_zip="$archive_stem"_linux.x86_64.zip
    download "$editor_zip" cadd3204e728a35d3f13adb7fd0d7902636b79f6b95c40c265eb73b6c35329e4
    unzip -p "$tmp/$editor_zip" "$archive_stem"_linux.x86_64 > "$tmp/godot"
    chmod 700 "$tmp/godot"
    mv -- "$tmp/godot" "$godot_bin"
fi

if [[ ! -s "$templates/android_debug.apk" || ! -s "$templates/android_release.apk" \
    || ! -s "$templates/android_source.zip" || ! -s "$templates/version.txt" ]]; then
    template_zip="$archive_stem"_export_templates.tpz
    download "$template_zip" f298490b8d44d934be425a5a65a51bf15f422428b229a06a6e11d9ffea248011
    for entry in android_debug.apk android_release.apk android_source.zip version.txt; do
        unzip -p "$tmp/$template_zip" "templates/$entry" > "$tmp/$entry"
        mv -- "$tmp/$entry" "$templates/$entry"
    done
fi

"$godot_bin" --version
