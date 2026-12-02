#!/usr/bin/env bash
set -euo pipefail

root=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)
default_sdk=/home/lunchbox/android-sdk
if [[ -d "$HOME/.local/share/wargame/android-sdk/platforms/android-36" ]]; then
    default_sdk="$HOME/.local/share/wargame/android-sdk"
fi
export ANDROID_HOME="${ANDROID_HOME:-${ANDROID_SDK_ROOT:-$default_sdk}}"
# Gradle rejects conflicting SDK locations even after ANDROID_HOME is set.
unset ANDROID_SDK_ROOT
export JAVA_HOME="${JAVA_HOME:-/usr/lib/jvm/java-17-openjdk-amd64}"
sdk_tools="$ANDROID_HOME/build-tools/36.1.0"
godot="$HOME/.local/share/godot/bin/godot-4.7.2-stable"
target="$root/build/wargame-debug.apk"
bundle=
if [[ $# == 2 && $1 == --broodwar-bundle ]]; then
    bundle=$(realpath -- "$2")
    target="$root/build/wargame-personal-debug.apk"
elif [[ $# != 0 ]]; then
    echo 'Usage: bash tools/build_android_apk.sh' >&2
    exit 1
fi

"$root/tools/setup_godot_android.sh"
mkdir -p "$root/build"
exec 8>"$root/build/.build.lock"
flock 8
tmp=$(mktemp -d "$root/build/.android.XXXXXXXX")
lobby_pid=
cleanup() {
    if [[ -n "$lobby_pid" ]]; then
        kill "$lobby_pid" 2>/dev/null || true
        wait "$lobby_pid" 2>/dev/null || true
    fi
    rm -rf -- "$tmp"
}
trap cleanup EXIT
mkdir -p "$tmp/config"

template="$HOME/.local/share/godot/export_templates/4.7.2.stable"
gradle_dir="$root/client/.android/build"
mkdir -p "$gradle_dir"
template_version="$gradle_dir/../.build_version"
if [[ ! -f "$gradle_dir/build.gradle" || ! -f "$template_version" ]] ||
    [[ $(<"$template_version") != 4.7.2.stable ]]; then
    rm -rf -- "$gradle_dir"
    unzip -q "$template/android_source.zip" -d "$gradle_dir"
    printf '%s\n' '4.7.2.stable' > "$template_version"
fi
touch "$gradle_dir/.gdignore"
chmod +x "$gradle_dir/gradlew"
sources="$gradle_dir/src/main/java/com/wargame/broodwar"
mkdir -p "$sources"
cp "$root/tools/android/"*.java "$sources/"
python3 - "$template/android_source.zip" "$root/tools/android/AndroidManifest.xml" "$gradle_dir" <<'PYTHON'
import sys
from pathlib import Path
from xml.etree import ElementTree as ET
from zipfile import ZipFile

ET.register_namespace("android", "http://schemas.android.com/apk/res/android")
ET.register_namespace("tools", "http://schemas.android.com/tools")
with ZipFile(sys.argv[1]) as template:
    manifest = ET.fromstring(template.read("src/main/AndroidManifest.xml"))
manifest.find("application").extend(ET.parse(sys.argv[2]).find("application"))
ET.ElementTree(manifest).write(Path(sys.argv[3]) / "src/main/AndroidManifest.xml", encoding="utf-8", xml_declaration=True)
PYTHON
export GRADLE_USER_HOME="${GRADLE_USER_HOME:-$HOME/.gradle}"
export GRADLE_OPTS="${GRADLE_OPTS:-} -Dorg.gradle.workers.max=4"

# Give export a fresh editor configuration and use the pinned private template cache.
editor=(env XDG_CONFIG_HOME="$tmp/config" "$godot")
run_godot() {
    local result=0
    XDG_DATA_HOME="${WARGAME_TEST_DATA_HOME:-$HOME/.local/share}" \
        "${editor[@]}" --headless --path "$root/client" "$@" > "$tmp/godot.log" 2>&1 || result=$?
    cat "$tmp/godot.log"
    if (( result != 0 )) || grep -Eq '(^|[[:space:]])(SCRIPT |SHADER )?ERROR:' "$tmp/godot.log"; then
        return 1
    fi
}

run_godot --import
if [[ -z "$bundle" ]]; then
    run_godot --script res://tests/camera_math_test.gd
    run_godot --script res://tests/simulation_test.gd
    run_godot --script res://tests/match_input_test.gd
    run_godot --script res://tests/portrait_hud_test.gd
    run_godot --script res://tests/export_online_buildings.gd -- --check "$root/server/buildings.json"
    run_godot --script res://tests/unit_motion_test.gd
    run_godot --script res://tests/terrain_navigation_test.gd
    run_godot --script res://tests/base_capacity_test.gd
    run_godot --script res://tests/civilizations_test.gd
    run_godot --script res://tests/defense_towers_test.gd
    run_godot --script res://tests/skirmish_flow_test.gd
    run_godot --script res://tests/skirmish_soak_test.gd
    run_godot --script res://tests/strategic_maps_test.gd
    run_godot --script res://tests/audio_sfx_test.gd

    npm --prefix "$root/server" ci --ignore-scripts
    HOST=127.0.0.1 PORT=0 node "$root/server/index.js" > "$tmp/lobby.log" 2>&1 &
    lobby_pid=$!
    lobby_address=
    for attempt in {1..50}; do
        lobby_address=$(sed -n 's/^Wargame lobby server listening on //p' "$tmp/lobby.log")
        if [[ -n "$lobby_address" ]] || ! kill -0 "$lobby_pid" 2>/dev/null; then
            break
        fi
        sleep 0.1
    done
    if [[ -z "$lobby_address" ]]; then
        cat "$tmp/lobby.log" >&2
        echo 'Could not start the local lobby server.' >&2
        exit 1
    fi
    # Keep the online UI test from changing the developer’s saved nickname or server.
    WARGAME_TEST_DATA_HOME="$tmp/online-data" run_godot --script res://tests/online_lobby_test.gd -- "http://$lobby_address"
    WARGAME_TEST_DATA_HOME="$tmp/launcher-data" run_godot --script res://tests/lobby_redesign_test.gd

    run_godot --quit-after 2
fi

run_godot --export-debug Android "$tmp/unsigned.apk"
if [[ -n "$bundle" ]]; then
    python3 "$root/tools/android/broodwar_apk.py" stage "$tmp/unsigned.apk" "$bundle"
fi
"$sdk_tools/zipalign" -f -P 16 4 "$tmp/unsigned.apk" "$tmp/aligned.apk"

"$JAVA_HOME/bin/java" --add-exports java.base/sun.security.x509=ALL-UNNAMED \
    --add-exports java.base/sun.security.tools.keytool=ALL-UNNAMED \
    --class-path "$sdk_tools/lib/apksigner.jar" "$root/tools/SignPlaytestApk.java" \
    "$tmp/aligned.apk" "$tmp/signed.apk"
"$sdk_tools/zipalign" -c -P 16 4 "$tmp/signed.apk"
# Check the v2 fallback as well as v3, even when the template targets newer devices.
signature=$("$sdk_tools/apksigner" verify --verbose --min-sdk-version 24 "$tmp/signed.apk")
printf '%s\n' "$signature"
for scheme in v2 v3; do
    if ! grep -E "^Verified using $scheme scheme .*: true$" <<<"$signature" >/dev/null; then
        echo "Missing Android APK signature scheme $scheme." >&2
        exit 1
    fi
done
for asset in teutons/teuton_tower vikings/viking_tower ottomans/ottoman_tower japanese/japanese_tower; do
    civ="${asset%/*}"
    unzip -p "$tmp/signed.apk" "assets/data/civs/$civ.json" | cmp "$root/data/civs/$civ.json" -
    scene=$(unzip -p "$tmp/signed.apk" "assets/assets/models/$asset.glb.import" |
        sed -n 's/^path="res:\/\/\([^"]*\)"$/\1/p')
    unzip -p "$tmp/signed.apk" "assets/${scene:?Tower model is missing its imported scene}" > /dev/null
done
manifest=$("$sdk_tools/aapt2" dump permissions "$tmp/signed.apk")
if ! grep -q 'android.permission.INTERNET' <<<"$manifest"; then
    echo 'Missing Android internet permission.' >&2
    exit 1
fi
"$sdk_tools/aapt2" dump xmltree --file AndroidManifest.xml "$tmp/signed.apk" > "$tmp/manifest.txt"
python3 "$root/tools/android/broodwar_apk.py" verify "$tmp/signed.apk" "$bundle" "$tmp/manifest.txt"
badging=$("$sdk_tools/aapt2" dump badging "$tmp/signed.apk" 2> "$tmp/badging.log")
if [[ -s "$tmp/badging.log" ]]; then
    cat "$tmp/badging.log" >&2
    exit 1
fi
if ! grep -q "^package: name='com.wargame.rts' " <<<"$badging" ||
    ! grep -Eq "^native-code: ('arm64-v8a' 'x86_64'|'x86_64' 'arm64-v8a') *$" <<<"$badging"; then
    printf '%s\n' "$badging" >&2
    echo 'Unexpected app ID or native ABIs.' >&2
    exit 1
fi
run_godot --script res://tests/android_icons_test.gd -- "$tmp/signed.apk"
mv -f -- "$tmp/signed.apk" "$target"
printf 'Verified APK: %s\n' "$target"
