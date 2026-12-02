# Wargame

Wargame is a standalone portrait RTS for Android. Open **Offline Skirmish** to play against an AI, or tap **Online Lobbies** to play with friends.

Tap a unit to select it or double-tap to select all visible friendly units of that type. Drag one finger to pan, or hold briefly before dragging to draw a selection box. The **Select** button primes the next drag for a box selection. Pinch to zoom and twist to rotate. On desktop, left-drag selects, right-drag pans, and the mouse wheel zooms.

Tap the ground to move or tap an enemy to attack. In Offline Skirmish, select a Peasant and tap a tree, ore deposit, or farm to gather. Use **Keep**, **Idle**, and **Army** to pick your Keep, an idle worker, or your army. Type chips filter troops, and the squad chips split your starting army or recall squads assigned with **+**. Tap or drag the minimap to jump around the battlefield.

Open **Build** from the bottom rail, choose a building, and tap or drag on the map to place its blueprint. **✓** confirms and sends an available worker, **✕** cancels, and **Chain** keeps the same blueprint armed for another placement.

## Install the Android playtest

1. Download the APK from the playtest thread, or download **wargame-android-playtest** from a successful **Verify Wargame** Actions run and unzip it.
2. Open `wargame-debug.apk` on your Android device. If prompted, allow installs from the app you used to open the file.
3. If Android reports a signing conflict, uninstall the previous playtest and try again. Playtest builds use fresh signing keys. Uninstalling clears saved preferences.

The signed APK supports ARM64 phones and x86-64 Android devices.

## Play Brood War offline

With the Android build tools below, your classic game files in `~/bw-mpq` or `~/sc-mpq`, and Emscripten (4.0.23) available, run this from the checkout on squire.

```bash
bash tools/build_personal_apk.sh
```

Install `build/wargame-personal-debug.apk` and tap **Brood War**. It opens Skirmish in landscape and plays offline. Tap **Back to Wargame** or press Android Back to return to the portrait launcher. Set `BW_MPQ_DIR` to use a different game directory. Keep this APK private because it contains your local game files. The public APK opens Brood War using the server URL saved in Settings. [Game file details](server/README.md)

## Play online with friends

1. On the server computer, install Node.js 24 and run the following from the repository.

   ```bash
   cd server
   npm ci --ignore-scripts
   npm start
   ```

2. On each phone, open **Online Lobbies**, enter a nickname and the same lobby server URL, then tap **Refresh**. For LAN play, use the host's LAN address, such as `http://192.168.1.20:8080`. If hosting on squire with Tailscale, use squire's Tailscale address or MagicDNS name, such as `http://squire:8080`, from a device on the same tailnet. The default loopback URL only works if the server is local to the client.
3. One player chooses **Create Lobby**, sets the map, speed, and bots, and creates the room. Friends tap **Join** in the room list or enter the four-letter room code. Everyone chooses a civilization, team, and available color, then taps **Ready**. The host taps **Start Match**.

Rooms are openly listed. The online playtest uses an authoritative server with keeps, villagers, scouts, a fixed starting stockpile, and civilization construction. It uses straight-line movement. Offline Skirmish also includes terrain pathfinding, gathering, and training from the full roster.

For an Internet host on Fly.io, create an app, put its name in `server/fly.toml`, and run `fly deploy --ha=false` from `server/`. Enter the app's HTTPS URL in Wargame. Keep a single instance running. Restarting the server clears its rooms and matches. [Lobby protocol](server/PROTOCOL.md)

## Build and test

On Linux, install Node.js (24), OpenJDK (17), Python 3, Android SDK Platform-Tools, `platforms;android-36`, `build-tools;36.1.0`, and `ndk;29.0.14206865`. Set `ANDROID_HOME` and `JAVA_HOME` for your installations.

```bash
bash tools/build_android_apk.sh
```

The script verifies the pinned Godot editor and templates when it downloads them, runs the offline, audio, and live two-client checks, and exports and verifies `build/wargame-debug.apk`. Run the server's standalone tests with `cd server && npm ci --ignore-scripts && npm test`.

To reproduce the [online screenshots](docs/screenshots/), start a local lobby server and run Godot with a display and Vulkan driver. The capture script creates temporary live rooms and finishes with a rendered match.

```bash
XDG_DATA_HOME="$(mktemp -d)" godot --path client --rendering-method mobile --resolution 720x1280 \
  --script res://tests/capture_online.gd -- http://127.0.0.1:8080 "$PWD/docs/screenshots"
```

The bundled typefaces are Playfair Display and DM Sans. Their licenses are in `client/assets/fonts/`.


To rebuild the civilization HUD art, run `python3 tools/paint_hud_skins.py` with Pillow and `blender -b -t 4 --python tools/render_hud_icons.py`. To update the online building catalog after changing the roster, run `godot --headless --path client --script res://tests/export_online_buildings.gd -- --write "$PWD/server/buildings.json"`.
