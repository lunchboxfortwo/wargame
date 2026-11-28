# Wargame — Standalone Android Architecture, Visual Targets & `@jellybean` Build Plan

*Concrete technical plan, visual-quality bar, headless Android APK pipeline on `squire`, and discrete overnight dispatch chunks for `@jellybean` to deliver a gorgeous, playable Android RTS (`Teutons`, `Vikings`, `Turks/Ottomans`, `Japanese`) with open online lobbies.*

---

## 1. Verified Host Build Environment (`squire`)

All build, 3D asset generation, and Android verification tools were verified directly on `squire` (Ubuntu 24.04 x86_64, `31.41 GiB` per-session memory cap, `2.3 TB` free disk):

| Component | Verified Location / Version | Purpose in Pipeline |
| --- | --- | --- |
| **Android SDK** | `/home/lunchbox/android-sdk` (licenses accepted) | Platforms `android-33..36`, `build-tools/34.0.0..36.0.0`, `cmdline-tools/latest` |
| **Android NDK** | `/home/lunchbox/android-sdk/ndk/` | `26.1.10909125`, `27.0.12077973`, `27.1.12297006`, `28.2.13676358` |
| **ADB & Emulator** | `/home/lunchbox/android-sdk/platform-tools/adb` | Host shared emulator via `request_grant(kind:host, target:"127.0.0.1:5037")` (`system-images/android-33..36` present) |
| **OpenJDK** | OpenJDK `17.0.21.1` | Signs & packages Android APKs (Gradle / Godot Android export) |
| **Blender (Headless)** | `/usr/bin/blender` | Generates clean-room stylized low-poly `.glb` meshes for all 4 civs' castles, walls, units, Longboats & Bombards |
| **ImageMagick / FFmpeg** | `/usr/bin/convert`, `/usr/bin/ffmpeg` | Sprite/icon atlases, UI textures, verification screenshot checks |
| **Node / .NET / Rust / Python** | `node v24.16.0`, `.NET 8.0.134`, `rustc`/`cargo`, `python 3.12.3` | Open lobby server (`Node`), balance validation, headless tests |

---

## 2. Engine Decision: Godot 4.7.2 (Mobile / Compatibility Renderer)

We evaluated **Godot 4.7.2-stable**, **Kotlin + LibGDX**, and **Rust/Bevy** against two hard goals: **gorgeous 3D visuals** and **reliable headless Android APK builds on `squire` by tomorrow morning**.

| Factor | **Godot 4.7.2-stable** *(Selected)* | Kotlin + LibGDX | Rust (Bevy) |
| --- | --- | --- | --- |
| **Headless Android APK on `squire`** | Single `godot --headless --export-debug "Android"` using `/home/lunchbox/android-sdk` + OpenJDK 17 (`Godot_v4.7.2-stable_linux.x86_64.zip` is 74 MB; extract only `android_debug.apk` / `android_release.apk` from the `.tpz` templates). | Fast Gradle build, zero external binary. | Heavier cross-compile & link memory. |
| **Visual Quality Speed (Overnight Target)** | **Unmatched.** Built-in directional shadows, stylized water shaders, ACES tonemapping, `MultiMeshInstance3D` instancing (200+ units at 60 FPS on phones), `NavigationServer3D` (dynamic NavMesh + faction gate masks), and responsive touch UI (`Control` nodes). | Requires writing 3D shadow pipeline, water shader, NavMesh, and mobile HUD from scratch. | High boilerplate for touch HUD, NavMesh, and Android lifecycle. |
| **Shared Authoritative Server** | **Same project** exports both `wargame.apk` (`arm64-v8a` + `x86_64`) and `wargame-server.x86_64` (`--headless`) — exact same NavMesh, walls, and combat math! | Shared Kotlin JVM `sim` module. | Shared Rust `sim` crate. |

### Exact Headless Android APK & Emulator Verification Path on `squire`
1. **Cache Godot 4.7.2 locally under private `$HOME/.local/share/godot` (no root required):**
   - Download `Godot_v4.7.2-stable_linux.x86_64.zip` and extract only `templates/android_debug.apk`, `templates/android_release.apk`, and `templates/version.txt` from `Godot_v4.7.2-stable_export_templates.tpz` into `$HOME/.local/share/godot/export_templates/4.7.2.stable/`.
   - Generate a local debug keystore (`keytool -genkeypair ...`) and point `editor_settings-4.tres` at `/home/lunchbox/android-sdk` and OpenJDK 17.
2. **Export Dual-ABI Debug/Playtest APK (`arm64-v8a` + `x86_64`):**
   - `arm64-v8a` installs directly onto `@lunchboxfortwo`'s physical Android phone.
   - `x86_64` installs directly onto `squire`'s x86_64 Android emulator for automated visual verification.
   - Run: `godot --headless --path . --export-debug "Android" build/wargame-debug.apk`
   - Verify signature & manifest: `/home/lunchbox/android-sdk/build-tools/36.0.0/apksigner verify --verbose build/wargame-debug.apk`
3. **Automated Emulator Boot & Visual Verification Gate (Required Per Chunk):**
   - Request the host emulator (`request_grant(mode:request, kind:host, target:"127.0.0.1:5037", ...)`), never launch a new emulator.
   - Install & launch: `adb install -r build/wargame-debug.apk && adb shell am start -n com.wargame.rts/com.godot.game.GodotApp`
   - Confirm zero fatal exceptions in `adb logcat -d -s godot AndroidRuntime:E` and capture real PNG screenshots (`adb exec-out screencap -p > verify/<screen>.png`) for visual review!

---

## 3. Concrete Visual-Quality Targets (No Programmer-Art Slop)

To ensure `@lunchboxfortwo` opens a **genuinely gorgeous, tactile, readable mobile RTS** tomorrow morning, every build chunk must hit these concrete art, lighting, silhouette, and HUD standards:

### 3.1 Art Direction & Lighting ("Sunlit Tabletop Diorama")
- **Reference Mood:** Warm, crisp faceted low-poly medieval diorama (*RTS Siege Up!* clarity meets *Thronefall* / *Bad North* polish).
- **Lighting & Atmosphere:**
  - Warm golden-afternoon directional sun (`#FFF3D6`, elevation ~42°, azimuth ~35°) with soft 2048px PCF directional shadows (`shadow_bias` tuned to eliminate peter-panning).
  - Cool sky ambient hemisphere (`#8EC5FC` sky / `#4A5D4E` ground bounce) via `WorldEnvironment` + `ProceduralSkyMaterial` + subtle ACES Filmic tonemapping (`tonemap_mode = ACES`) and gentle distant atmospheric haze (never muddy).
- **Terrain & Stylized Water:**
  - Terraced, vertex-colored terrain mesh with crisp elevation cliffs, warm sandy beaches (`#E4CE9B`), emerald highland grass (`#6BA353` / `#558B42`), golden wheat patches on Farms, and textured stone pathways.
  - Custom Godot `ShaderMaterial` water: deep cerulean to turquoise depth-gradient shallow shorelines, animated dual-scroll normal ripples, crisp white animated shoreline foam bands, and subtle wake ripples behind moving Viking Longboats and War Galleys.

### 3.2 Readable Civilization Silhouettes (Headless Blender `.glb` Asset Pipeline)
Every unit and building is generated via clean-room headless Blender scripts (`/usr/bin/blender --background --python tools/gen_assets.py`) with **flat-shaded crisp facets**, **distinct top-down 45° silhouettes**, and a dedicated **Faction Color Material Slot** (`Red`, `Blue`, `Gold`, `Emerald`):

| Civilization | Architectural Identity | Signature Unit Silhouette |
| --- | --- | --- |
| **Teutons** | Heavy grey ashlar stone keep, steep slate roofs, black-and-white cross heraldic shields & battlements | **Teutonic Knight:** Broad cape, horned/winged great helm, tower shield, heavy broadsword |
| **Vikings** | Steep-pitched dark-timber longhouses, carved roof dragon finials, round shields hung on walls | **Viking Longboat:** Sleek curved hull, high dragon figurehead prow, vibrant striped square sail + oars |
| **Turks / Ottomans** | Sunlit cream limestone keep with central turquoise/copper dome, slender minarets, crimson crescent banners | **Great Turkish Bombard:** Massive ribbed bronze barrel on heavy spoked oak carriage with iron recoil struts & gunner |
| **Japanese** | Curved upturned dark-slate Tenshu castle eaves over white plaster & timber stone bases, vermilion torii gates | **Samurai:** Lacquered kabuto helmet with golden crescent crest, katana, tall faction-colored *sashimono* back banner |

### 3.3 Snappy Mobile HUD & Combat "Juice"
- **Safe-Area Mobile Layout (Landscape, 16:9 to 20:9 phones):**
  - **Top Bar:** Translucent charcoal-slate (`#161A22CC`) with gold hairline border (`#D4AF37`), crisp icon + numeric counters for **Food, Wood, Metal, Gold**, **Population (`14/30`)**, and **Castle Tier badge (I / II / III)** with one-tap upgrade button when affordable.
  - **Bottom-Left Thumb Cluster:** One-tap **Box Select Toggle** (highlights bright amber when active, auto-turns off after drag so camera pan never fights selection), **Idle Worker** button with live count badge, and **Select Army** quick button.
  - **Bottom-Right Context Card:** Clean grid of large (`>= 56dp`) touch targets with resource pills and build/train progress rings—switches seamlessly between **Build Menu**, **Drag-Line Wall Preview** (live green/red tiles + total Wood/Gold cost), **Unit Training Queue**, and **Selected Squad Orders** (`Attack-Move`, `Board/Unload`, `Deploy Bombard`).
- **Tactile Combat & Feedback Juice:**
  - Crisp faction-colored selection rings beneath units + thin floating HP bars (shown only when damaged or selected so the battlefield stays clean).
  - Ground-tap chevron pulse for Move (green) and Attack (crimson); floating `+10` resource drop-off numbers.
  - Visual siege impact: Ottoman Bombard muzzle flash + billowing smoke puff + screen micro-shake + flying stone debris chips on wall hit; Japanese Samurai rapid slash arcs; Viking Longboat arrow volleys + water wakes; buildings crack and emit rising fire/ember particles below `30%` HP.

---

## 4. Simple Open Online Lobby Architecture

Matches `@lunchboxfortwo`'s instruction: *"Online private lobbies, no need to make it private, don't think a lot of ppl will play this."*

- **Zero Accounts, Zero Passwords, Zero Matchmaking Queues:**
  1. Launch → pick Nickname (saved locally; defaults to `Commander-####`).
  2. Tap **Online Lobbies** → live list of all open rooms (`Host Name`, `Map`, `Players 1/4`, `Waiting / In Game`, `Ping`).
  3. **One tap to Host** (pick Map, Bots, Game Speed) or **One tap to Join** any open room (optional 4-char room code displayed for voice chat callouts, no privacy lock).
  4. Ready Room: choose **Civilization** (`Teutons`, `Vikings`, `Turks/Ottomans`, `Japanese`, or `Random`), **Team**, and **Color** → **Ready** → **Start Match**.
- **Authoritative Server over WebSockets (`wss://`) — Built for Cellular/Wi-Fi Android:**
  - Lightweight Node.js lobby directory + authoritative room server (`server/`) speaking compact JSON/binary WebSocket frames (`C2S_COMMAND`, `S2C_FULL_SNAPSHOT` on join/reconnect, `S2C_DELTA_STATE` at `10 Hz`).
  - Zero UDP NAT/CGNAT failures on phone networks; reconnect after Wi-Fi/5G handoff restores exact state from `S2C_FULL_SNAPSHOT`.
  - Runs locally on `squire` (or any $5 VPS / Fly.io instance) and exposes a configurable server URL in the Lobby screen with a built-in default + LAN auto-fallback.

---

## 5. Clean, Discrete `@jellybean` Build Chunks (Playable-by-Morning Sequence)

Each chunk is self-contained, scoped to fit well inside `squire`'s `31.41 GiB` memory cap, and ends with an **automated verification gate** (unit tests + headless Android APK build + emulator screenshot proof where visual).

### Chunk 1 — Repo Scaffold, Godot 4.7.2 Headless Android Pipeline & Sunlit Diorama Map
- **Goal:** Bootstrap `lunchboxfortwo/wargame` with a working, reproducible headless Android APK build on `squire` and a gorgeous sunlit low-poly island/river diorama scene with smooth touch camera controls.
- **Deliverables:**
  - Repository structure (`data/`, `sim/`, `client/`, `server/`, `tools/`), Godot 4.7.2 project configured with Mobile/Compatibility renderer, ACES tonemapping, directional sun + PCF shadows, and Android landscape safe-area settings.
  - `tools/setup_godot_android.sh` & `tools/build_android_apk.sh` using `/home/lunchbox/android-sdk` + OpenJDK 17 to export dual-ABI (`arm64-v8a` + `x86_64`) signed debug APK.
  - Playable starter map (`Archipelago River` — two fortified coastal peninsulas separated by navigable water + central shallow crossing) with vertex-colored terraced terrain and animated stylized shoreline water shader.
  - Touch camera controller: single-finger inertia pan, two-finger pinch zoom, optional twist rotate, clamped smoothly to map bounds.
- **Verification Gate:** `build_android_apk.sh` succeeds + `apksigner verify` passes + installs/boots on `squire`'s emulator with zero fatal logcat errors + screenshot proves sunlit terrain, animated water, and crisp framing.

### Chunk 2 — Clean-Room Low-Poly 3D Asset Pack (Headless Blender Pipeline)
- **Goal:** Eliminate programmer-art primitives early by generating a cohesive, stylized low-poly `.glb` asset set for all 4 civilizations using `/usr/bin/blender`.
- **Deliverables:**
  - `tools/gen_assets.py` (deterministic headless Blender generator) outputting clean-room `.glb` models with flat-shaded facets and faction-color material slots:
    - **Shared & Environment:** Terraced cliffs, pine/oak/cherry trees, gold/metal ore outcrops, wheat farms, wooden & stone wall segments/gates/towers/stairs, generic peasant/spearman/swordsman/archer/knight/ram/catapult/galley/transport.
    - **Civ Keeps & Signature Units:** Teuton Keep + **Teutonic Knight**; Viking Longhouse + **Viking Longboat** (dragon prow + striped sail) + **Huskarl**; Ottoman Domed Keep + **Great Turkish Bombard** + **Janissary**; Japanese Curved-Eave Tenshu Castle + **Samurai** (sashimono banner) + **Yumi Archer**.
  - `client/rendering/vfx/`: Projectile trails, Bombard muzzle smoke & wall impact debris, Samurai slash arc, fire/ember shader for buildings `<30%` HP, water wake ripples.
- **Verification Gate:** Asset generator runs cleanly headlessly + asset showcase scene boots on emulator + screenshot confirms readable silhouettes and distinct faction colors for all 4 civs at gameplay camera zoom.

### Chunk 3 — Core RTS Simulation, Economy, Drag-Line Walls/Gates & Snappy Touch HUD
- **Goal:** Implement the complete *Siege Up!*-grade RTS gameplay loop in a decoupled fixed-tick (`10 Hz`) simulation wired to responsive Android touch controls.
- **Deliverables:**
  - `sim/` fixed-tick simulation: 4 resources (**Food, Wood, Metal, Gold**), `500` base cap + Storage, automated Peasant gather/drop-off loop, Farms (`3 Food/3s`), Houses (`+10 Pop`), Market exchange, build placement validation (grid snap `1.0`, distance-to-base/enemy rules), and production queues.
  - **Modular Walls & Auto-Closing Faction Gates:** Drag-line Wooden/Stone Wall builder with live valid/invalid tile preview and cost tally; `NavigationServer3D` dynamic obstacle updates + faction gate masks that let allies through and close when enemies approach; `WallProtector` / `TowerShooter` (`+15%` range) rampart buffs.
  - **Combat & 17-Tag Counter Matrix:** `AttackControl`, ballistic/direct projectiles, splash damage, status effects (`Burning`, `Stun`, `Healing`, `Repairing`).
  - **Snappy Mobile HUD:** Safe-area top resource/pop/tier bar, bottom-left **Box Select Toggle** + **Idle Worker** + **Select Army**, double-tap unit-type select, bottom-right context build/train/order card, floating HP bars and resource popups.
- **Verification Gate:** Headless simulation test suite passes (economy loop, wall/gate blocking, tag damage math, training queues) + APK boots on emulator with screenshot proof of HUD, wall placement preview, and unit selection/combat.

### Chunk 4 — Four Asymmetric Civilizations (`Teutons`, `Vikings`, `Turks/Ottomans`, `Japanese`) & Skirmish AI
- **Goal:** Bring all four launch civilizations to life with their real passives, tech-tree exclusions, Castle Tier I→III progression, unique units, and a competent offline skirmish AI opponent.
- **Deliverables:**
  - Data-driven `data/civs/{teutons,vikings,ottomans,japanese}.json` enforcing all passives, disabled units, and unique units from the Revision 2 Civilization Spec:
    - **Teutons:** `3,000 HP` Masonry walls, cheap Farms, Iron Plate HP, **Teutonic Knight** (cleave + arrow/melee resistance) + **Ironclad Ram**.
    - **Vikings:** Cheaper/faster Shipyards, Raider Plunder bounty, **Viking Longboat** (`attackWhileMoving`, fast `4.2` speed, `Cap=6` coastal boarding/unboarding!), **Huskarl**, weak stone walls & no Heavy Knights.
    - **Turks/Ottomans:** Imperial Foundry, Siege Engineers, Market bonus, **Great Turkish Bombard** (`2.0s` deploy animation, `14.0` range, `+120` vs Wall melting stone fortifications!) + **Janissary**.
    - **Japanese:** Bushido `+20%` infantry attack speed, Coastal Harvest fishing/wood discount, **Samurai** (anti-Heavy/Unique/Siege fast duelist) + long-range **Yumi Archer**, no Heavy Knights/Bombards.
  - Modular Skirmish AI (`sim/ai/`): worker assignment, housing/farm expansion, wall defense, Tier II→III teching, civ-appropriate army/naval production, and attack waves.
  - Civ Picker + Map Selector (`Archipelago River` for naval/raiding + `Twin Castles` for land siege) on the Skirmish Setup screen.
- **Verification Gate:** Automated headless AI-vs-AI soak tests complete cleanly across all 4 civs with zero crashes/NaNs (verifying Longboat boarding, Bombard wall breach speed, Teuton wall HP, and Japanese attack speed) + playable offline skirmish APK verified on emulator with screenshots of each civ's unique unit in action.

### Chunk 5 — Open Online Lobbies & Authoritative WebSocket Multiplayer
- **Goal:** Enable `@lunchboxfortwo` and friends to host and join open online matches in two taps with zero accounts, zero passwords, and solid mobile reconnects.
- **Deliverables:**
  - `server/` lightweight Node.js (`v24`) Open Lobby + Authoritative Room Server (`GET /api/lobbies`, `POST /api/lobbies`, WebSocket room transport with `C2S_COMMAND`, `10 Hz` `S2C_DELTA_STATE`, and `S2C_FULL_SNAPSHOT` on join/reconnect).
  - Client **Online Lobbies UI:** Local Nickname entry, live Open Lobby Browser (map, player count, status, one-tap Join, optional 4-letter code), **Create Lobby** modal (map, bots, speed), and **Ready Room** (Civ, Team, Color, Ready, Host Start).
  - Server URL setting preconfigured with easy one-line override for playtesting over `squire` / VPS / LAN.
- **Verification Gate:** Integration test spins up the lobby server locally, connects 2 automated clients, creates/joins an open lobby, selects different civs, starts match, executes Move/Build/Attack commands in sync, simulates a client drop + reconnect via `S2C_FULL_SNAPSHOT`, and passes 100%.

### Chunk 6 — Audio, Polish, Release APK Packaging & Morning Playtest Handoff
- **Goal:** Final polish pass so the APK feels responsive, juicy, and ready for `@lunchboxfortwo` to sideload and play immediately tomorrow morning.
- **Deliverables:**
  - Clean procedural/open-licensed SFX pack (UI clicks, construction hammer, sword clash, bow volley, Bombard cannon thunder, Longboat horn, Castle Tier upgrade fanfare, victory/defeat stingers) + audio mute toggle.
  - Performance audit: `MultiMeshInstance3D` batching & draw-call check keeping steady `60 FPS` on mid-range Android with 120+ units active; clean app icon (`Wargame` shield emblem) and Android adaptive icon.
  - Final signed `wargame-playtest.apk` (`arm64-v8a` + `x86_64`), emulator visual walkthrough screenshots (Title/Civ Select, Skirmish Base & Walls, Viking Longboat Coastal Raid, Ottoman Bombard Wall Breach, Online Lobby Browser), and concise sideload + lobby-host instructions for `@lunchboxfortwo`.
- **Verification Gate:** Clean end-to-end headless build of `wargame-playtest.apk`, `apksigner verify`, full emulator boot + interactive smoke test + screenshot inspection across all 5 views.
