# Wargame

Archipelago River is a standalone Android RTS map. Tap Peasants to select them, then tap a resource node or farm to assign gathering. Use **Build Menu** or **Drag-Line Walls** to place structures. Select a production building to queue troops. Use **Select Army** to select combat troops, then tap ground or an enemy to issue an order.

Drag the map to pan. Pinch to zoom and twist with two fingers to rotate. Double-tap a unit to select its visible peers. Enable **Box Select** before dragging a selection rectangle. On desktop, left-click to select or place, right-drag to pan, and use the scroll wheel to zoom.

The Node.js lobby server lives in `server/`. See [the lobby protocol](server/PROTOCOL.md) and [the architecture plan](docs/android-architecture.md) for the client integration.

## Android playtest

Download `wargame-android-playtest` from a successful **Verify Wargame** pull request run and unzip it. Open `wargame-debug.apk` on your Android device to install it. Each playtest build uses a fresh signing key, so uninstall a previously installed playtest build before installing a different one.

To build on Linux, install OpenJDK 17, Python 3, Android SDK Platform-Tools, and Build Tools 36.0.0. Set `ANDROID_HOME` and `JAVA_HOME` to those installations, then run:

```bash
bash tools/build_android_apk.sh
```

The script downloads and verifies Godot 4.7.2 and its Android templates, runs the camera, simulation and match-input checks, then exports and verifies `build/wargame-debug.apk` for `arm64-v8a` and `x86_64`.

## Development

- Open `client/project.godot` in Godot 4.7.2.
- Run the lobby tests with `cd server && npm ci --ignore-scripts && npm test` on Node.js 24.
- To recreate the [Mobile renderer screenshots](docs/screenshots/), run the following with a display and a Vulkan driver.

  ```bash
  godot --path client --rendering-method mobile --resolution 1280x720 --fixed-fps 30 \
    --script res://tests/capture_mobile.gd -- "$PWD/verify"
  ```

The bundled typefaces are Playfair Display and DM Sans. Their licenses are in `client/assets/fonts/`.
