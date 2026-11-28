# RTS Siege Up! Clean-Room Mechanics & Architecture Specification

*Prepared via REA (`morluto/rea` / `agioracle/rea-unity-game`), Cpp2IL metadata recovery, Unity serialized asset inspection, and official open-source `SiegeUp` repository cross-referencing (`SiegeUp.Core`, `SiegeUp.ModdingPlugin`, `SiegeUp-Mod-Example`, `ServerLauncher`). Contains clean-room behavioral specifications and data tables only; no proprietary source code or game assets are redistributed.*

---

## 1. Target Acquisition & REA Evidence Provenance

### 1.1 Android APK (`com.abuksigun.rpg_prototype`) Acquisition Status
Public Android APK sources were checked using plain HTTP requests without bypassing any anti-bot or CAPTCHA gates:

| Source | Target Checked | Result |
| --- | --- | --- |
| **APKPure** | `d.apkpure.com/b/XAPK/com.abuksigun.rpg_prototype` | Blocked by Cloudflare anti-bot challenge (`HTTP 403`, `cf-mitigated: challenge`). Stopped immediately. |
| **APKMirror** | `apkmirror.com/apk/abuksigun/rts-siege-up-medieval-war/` | Release index reachable (latest listed: `1.4.0r1`, `1.3.44`, `1.3.43r1`), but variant download page (`...-1-4-0r1-android-apk-download/`) is gated by Cloudflare challenge. Stopped immediately. |
| **Uptodown / Aptoide / APKCombo** | Public package endpoints | Returned `404` / unavailable without interactive storefront session. |
| **Google Play Store** | `com.abuksigun.rpg_prototype` | Requires authenticated Android device / Play account. |
| **Official Developer Release (itch.io)** | `https://abuksigun.itch.io/siegeup` | **Accessible (`HTTP 200`, free `$0`, no anti-bot gate).** Official Unity `6000.3.16f1` build `v1.3.43r1` (`siegeup-linux.zip`, 121 MB). |

> **Optional Android-specific diff path:** Because *RTS Siege Up!* ships the same Unity simulation (`SiegeUp.dll` + `SiegeUp.Core.dll` + `data.unity3d`) across Android and desktop builds—including `MobileInputController` inside `SiegeUp.dll`—nearly all game mechanics were recovered directly from the official `v1.3.43r1` build. If Android-only JNI/manifest/packaging details from `com.abuksigun.rpg_prototype` are needed later, pull the installed APK directly from an Android device with:
> ```bash
> adb shell pm path com.abuksigun.rpg_prototype
> adb pull <returned-apk-path> siegeup-android.apk
> ```

### 1.2 REA Toolchain Execution Summary
- **REA Framework:** `morluto/rea` (`rea-agents@6.7.0`) + `agioracle/rea-unity-game@0.5.0`
- **Target Build:** Official *Siege Up!* `v1.3.43r1` (Unity `6000.3.16f1`, UnityFS v8, IL2CPP `global-metadata.dat` version 39)
- **Pipeline Executed:**
  1. `rea-unity-game unity inspect` & `unity init` — verified IL2CPP backend and recorded immutable source hashes (`GameAssembly.so`, `data.unity3d`, `global-metadata.dat`).
  2. `rea-unity-game unity unpack-bundle` — extracted `data.unity3d` (121.37 MB uncompressed; 18,096 GameObjects, 13,087 MonoBehaviours, 2,268 MonoScripts).
  3. `Cpp2IL 2022.1.0-pre-release.21` — parsed IL2CPP metadata39 (`85,191` method definitions) into metadata-only navigation assemblies (`SiegeUp.dll`, `SiegeUp.Core.dll`, `SiegeUp.AnimationInstancing.dll`, `SiegeUp.ModdingPlugin.dll`, `SiegeUp.IconRenderer.dll`).
  4. `rea-agents inspect-managed-artifact` — generated authenticated REA managed evidence JSON for `SiegeUp.dll` (`1,819` types), `SiegeUp.Core.dll`, and `SiegeUp.AnimationInstancing.dll`.
  5. `TypeTreeGeneratorAPI 0.0.10` + `UnityPy` — decoded serialized `MonoBehaviour` and `ScriptableObject` definitions (`Config`, `Nation`, `ResourceType`, `Effect`, and all unit/building/wall/ship prefabs).
  6. Cross-referenced official open-source repositories: `SiegeUp/SiegeUp.Core`, `SiegeUp/SiegeUp.ModdingPlugin`, `SiegeUp/SiegeUp-Mod-Example`, and `SiegeUp/ServerLauncher`.

---

## 2. Core Simulation & Entity Architecture

*RTS Siege Up!* models all battlefield entities (units, buildings, walls, ships, resources) through a composable component pattern built over a networked entity root (`Actor`).

### 2.1 Primary Runtime Components
- **Identity & Ownership:**
  - `UniqueId` (GUID) + `PrefabRef` (asset GUID) for save/load and multiplayer scene snapshots.
  - `FactionMarker` assigning each entity a `FactionId` (`Undefined=0`, `Red=1`..`Brown=8`, `Spectator=101`).
  - `Actor` holding `populationSlots`, `isHero`, `detectable`, and a list of `UnitTag`s.
- **Health & Damage:**
  - `Health` (`maxHp`, `hp`, `enableRepair`, `invulnerable`, `destroyOnZeroHp`) synced via authoritative RPCs.
  - Separate receiver adapters (`UnitDamageReceiver`, `BuildingDamageReceiver`, `WallDamageReceiver`) so units, structures, and modular wall chunks handle death/ruins differently.
  - `Damager` (`damageValue`, `friendlyFire`, optional splash `Range`, `damageEffect`, and `damageEffectsAgainstTags` flat +/- modifiers per `UnitTag`).
- **Combat & Movement:**
  - `AttackControl` finite state machine (`Stopped`, `Attack`, `GoForAttack`) with `attackRange`, `viewRange`, `minAttackRange`, `cantAttackTags`, `attackWhileMoving`, optional `DeploymentModel` (`deployTime`), and multi-attack `AttackInfo` entries (`attackPeriodSec`, `attackDelaySec`, projectile prefab).
  - `ProjectilesModel` + `ProjectileController` managing pooled ballistic/direct projectiles with deterministic start/target interpolation and area damage on hit.
  - `UnitMover` driving a `NavMeshAgent` (`defaultSpeed`, `NavMode`: `Default` vs `NoColliders` for wall-top traversal) with `NavAgentFactionMask` allowing friendly units to pass through allied gates while blocking enemies.
  - `EffectReceiver` applying timed/infinite `Effect` stacks (`DamageReceiving` DoT, `HealthRegeneration`, `IncomingDamageModifier`, `DeliveredDamageModifier`, `SpeedModifier`, `AttackRangeModifier`, `NavModeModifier`).
- **Transport & Garrison:**
  - `UnitsContainer` (`maxPopulationSlots`, `garrisoningDistance`) paired with `TransportControl` (`boardPoint`, `unboardPoint`, staggered `unboardPeriodSec`) for naval transports (`TransportShip` cap 14, `TransportGalley` cap 10).
- **Visibility / Fog of War:**
  - `FogRemoveModel` (vision emitters) and `FogResolveModel` / `FogResolveView` (visibility gating of enemy units/buildings), backed by `FogBlockTextureGenerator` and `FogMeshGenerator` over voxel terrain.

### 2.2 The 17-Tag Counter Matrix (`UnitTag`)
Combat bonuses and penalties are driven by flat additive modifiers (`damageValue + sum(matching tag modifiers)`) against 17 tags:
- **Infantry:** `Worker`, `LightWarrior`, `HeavyWarrior`
- **Ranged:** `LightShooter`, `HeavyShooter`
- **Cavalry:** `LightCavalry`, `HeavyCavalry`
- **Siege & Explosives:** `SiegeWeapon`, `Bomb`
- **Naval:** `Naval`, `Ship`, `SeaBuilding`
- **Structures & World:** `Building`, `Wall`, `Fence`, `Organic`, `Animal`

Notice how clean and legible this is for mobile RTS balance: instead of opaque armor formulas, every unit has a crisp base damage plus explicit bonuses/penalties (e.g., Spearman `+20` vs Cavalry, Knight `+30` vs Shooters / `+40` vs Siege / `-25` vs Buildings, Battering Ram `5` base + `+55` vs Buildings = `60` per strike).

### 2.3 Status Effects & Modifiers
| Effect | Modifier Mechanics | Verified Value |
| --- | --- | --- |
| **Bleeding** | Periodic damage (`DamageReceiving`) | 15 HP / 1.0s |
| **Burning** | Periodic damage (`DamageReceiving`) | 20 HP / 1.0s (Fire Galley: 5s) |
| **Poisoning** | Periodic damage + slow (`DamageReceiving` + `SpeedModifier`) | 8 HP / 1.0s + move slow (Alchemist: 7s) |
| **Stun** | Heavy movement slow (`SpeedModifier`) | 0.5x speed (Mameluke: 5s) |
| **Healing** | Periodic heal (`HealthRegeneration`) | +35 HP / 1.0s |
| **Repairing** | Periodic heal on siege/ships (`HealthRegeneration`) | +10 HP / 1.0s |
| **Blessing** | Regen + incoming damage reduction | +5 HP / 1.0s + damage reduction |
| **Hero** | Passive regen (`HealthRegeneration`) | +5 HP / 1.0s |
| **TowerShooter** | Attack range buff on wall towers (`AttackRangeModifier`) | **1.15x (+15%) attack range** |
| **WallProtector** | Defensive wall-top zone (`IncomingDamageModifier` + `NavModeModifier`) | Reduced incoming damage + rampart movement (`NoColliders`) |

---

## 3. Economy, Resources & Base-Building Rules

### 3.1 Resources & Market Exchange
Four primary resources drive all building and unit production, plus five harvestable food subresources converted 1:1 into Food upon drop-off:

| Resource | Category | Market Buy (Gold) | Market Sell (Gold) | Notes |
| --- | --- | --- | --- | --- |
| **Gold** | Primary | 1.0 | 1.0 | Main currency; stone walls cost Gold (`1 Gold/segment`) |
| **Food** | Primary | 0.8 | 0.4 | Converted 1:1 from `Wheat`, `Corn`, `Fish`, `Fruits`, `Meat` |
| **Wood** | Primary | 0.6 | 0.4 | Early buildings, houses, farms, archers, ships, wooden walls |
| **Metal** | Primary | 1.3 | 0.6 | Heavy infantry, barracks, forge/siege workshop, advanced units |

### 3.2 Global Economic & Placement Constants (`Config`)
- **Base Resource Storage Cap:** `500` per resource (`maxResourceAmount = 500`), expandable via `Storage` buildings.
- **Repair Cost Factor:** `0.70` of proportional original build cost (`repairPriceK = 0.7`).
- **Fire Warning Threshold:** Buildings ignite visually below `30%` HP (`showFireHpLimit = 30`).
- **Build & Expansion Radii:**
  - Standard building placement max distance from friendly base: `25.0` units (`constructionMaxDistance`).
  - Wall placement max distance: `28.0` units (`wallsConstructionMaxDistance`).
  - New City Hall proximity rule: `10.0` units (`cityHallConstructionMaxDistance`).
  - Minimum distance from enemies to construct: `14.0` units in base (`minDistanceToEnemyForBuilding`), `20.0` units outside base (`minDistanceToEnemyForBuildingOutOfBase`).
  - Forward-building via army presence: within `6.0` units of friendly army (`maxDistanceToArmyForBuildingOutOfBase`) or `12.0` units for forward walls (`maxDistanceToArmyForWallsOutOfBase`).
- **Grid & Formation Spacing:**
  - Building snap grid: `1.0` unit (`positioningSnapStep = 1.0`).
  - Standard unit formation spacing: `1.6` (move) / `1.0` (attack); wide units (siege/ships): `5.0` (move) / `3.0` (attack).
- **Population & Housing:**
  - `CityHall` / `GreatTemple` provides `+10` population (max `1` per player).
  - `House` / `DagothHouse` costs `30 Wood`, `250 HP`, provides `+10` population (max `50`).
  - `Farm` / `CornFarm` costs `40 Wood`, `250 HP`, max `4` per player, yields `3.0 Food every 3.0s` (`1.0 Food/s` per farm) harvested by peasants (`ResourceMineControl`).
- **Automated Worker Loop (`ResourceMineControl`):**
  - Peasants auto-gather from `ResourceSource` slots, carry in `ResourceContainer`, deliver to nearest `ResourceStorage`, and auto-search for nearby resources when a node depletes.

---

## 4. Walls, Gates, Stairs & Siege Warfare Mechanics

Walls are the signature mechanic of *RTS Siege Up!* and are cleanly decoupled from standard buildings:
1. **Modular Grid Placement (`WallPositioningManager` + `WallElement`):** Players drag continuous wall lines on the `1.0`-unit snap grid; `WallMeshGeneratorBase` dynamically merges adjacent segments into continuous crenellated ramparts.
2. **Low Cost, High HP Walls:**
   - `WoodenWallElement`: `2,000 HP`, `3 Wood` per tile (`WoodenWallGate`: `2,000 HP`, `20 Wood`).
   - `StoneWallElement`: `2,500 HP`, `1 Gold` per tile (`StoneWallGate`: `2,500 HP`, `20 Gold`; `StoneWallTower`: `2,500 HP`, `20 Gold`; `StoneWallStairs`: `2,000 HP`, `10 Wood`).
3. **Walkable Ramparts & Towers (`WallEffectZoneGenerator`):**
   - Units ascend via `StoneWallStairs` onto continuous stone walls.
   - `WallEffectZoneGenerator` clusters wall-top cells and spawns effect zones that grant defenders `WallProtector` (incoming damage reduction + `NoColliders` rampart nav) and `TowerShooter` (`+15%` attack range on wall towers).
4. **Automatic Faction Gates (`GateControlModel` + `NavAgentFactionMask`):**
   - Gates embed an `ActorDetector` and `gateNavMeshObstacle`. When no enemies are within detection range, allied units pass through via faction NavMesh area masks; when enemies approach, the gate closes automatically to block passage until breached.
5. **Anti-Building Siege Scaling:**
   - Standard infantry/archers/cavalry suffer steep **penalties against Buildings/Walls** (`-3` to `-25` damage), making walls genuinely impervious to small infantry raids.
   - Dedicated siege units invert this completely:
     - `BatteringRam`: `1,200 HP`, `1.5` speed, `5` base + **`+55` vs Building** (`60` dmg/hit).
     - `Catapult`: `300 HP`, `2.0` speed, `1.5` splash, `8` base + **`+35` vs Building** (`43` dmg) + `+10` vs Light units/Workers.
     - `Mortar`: `400 HP`, `2.0` speed, `1.75` splash, `12` base + **`+80` vs Building** (`92` dmg) + `+15` vs Light units.
     - `Ballista` / `Khwahcha`: Anti-siege (`+30` / `+10` vs `SiegeWeapon`) and anti-ship (`+15` / `+10` vs `Ship`), penalized vs buildings (`-15` / `-4`).

---

## 5. Nation Symmetry Audit (UnitedRealms vs DagothEmpire)

Direct extraction of `NationsConfig` and the two playable multiplayer nations (`UnitedRealms` and `DagothEmpire`, plus NPC `Bandits`) **confirms the exact issue `@lunchboxfortwo` raised**: both nations are an exact 18-building structural mirror with identical building HP, identical building costs, identical caps, and nearly identical production timers:

| Building Role | UnitedRealms | DagothEmpire | HP | Build Cost | Max |
| --- | --- | --- | --- | --- | --- |
| Town Center | `CityHall` | `GreatTemple` | 2,500 | 20 Wood, 30 Gold | 1 (+10 Pop) |
| Housing | `House` | `DagothHouse` | 250 | 30 Wood | 50 (+10 Pop) |
| Food Source | `Farm` (Wheat) | `CornFarm` (Corn) | 250 | 40 Wood | 4 (`3/3s`) |
| Drop-off | `Storage` | `DagothStorage` | 1,500 | 50 Wood, 50 Food | Unlimited |
| Trade | `Market` | `TradingPost` | 350 | 30 Wood | Unlimited |
| Melee | `Barracks` | `HouseOfWarriors` | 1,000 | 20 Gold, 25 Metal | 10 |
| Ranged | `ShootingRange` | `JavelinCourt` | 750 | 15 Gold, 30 Wood | 10 |
| Cavalry | `Stable` | `DagothStable` | 750 | 15 Gold, 35 Food | 10 |
| Siege | `SiegeWorkshop` | `Forge` | 750 | 50 Wood, 10 Metal | 10 |
| Naval | `Shipyard` | `Dock` | 1,000 | 50 Wood, 20 Metal | 10 |
| Specialists | `College` | `TempleOfKnowledge` | 1,000 | 60 Gold, 60 Metal | 10 |
| Defense Tower | `Tower` | `CrystalTower` | 1,250 | 70 Wood, 20 Gold | 6 |
| Walls (6 types) | `Stone/WoodenWall*` | `DagothStone/WoodenWall*` | 2,000–2,500 | 1–20 Gold / 3–20 Wood | Unlimited |

### Extracted Core Unit Stat Baseline
| Unit | Nation | HP | Spd | Pop | Train Time & Cost | Base Dmg & Key Tag Modifiers |
| --- | --- | --- | --- | --- | --- | --- |
| **Peasant / PeasantDagoth** | Both | 100 | 3.0 | 1 | 5s (`15F`) | `7` (`-3` Bldg, `+8` Animal) |
| **Spearman** | UR | 180 | 3.5 | 1 | 7s (`20W, 5G`) | `20` (`+20` Hvy/LgtCav, `-10` Bldg) |
| **Barbarian** | DE | 180 | 4.0 | 1 | 7s (`20W, 10G`) | `25` (`-5` Bldg) |
| **Swordsman** | UR | 250 | 3.0 | 1 | 7s (`10M, 10G`) | `25` (`-10` Bldg) |
| **SwordMaster** | DE | 200 | 3.5 | 1 | 7s (`10M, 10G`) | `30` (`-15` Bldg) |
| **HeavySwordsman** | UR | 450 | 2.0 | 2 | 15s (`15M, 15G`) | `20` (1.5 splash, `-5` Bldg) |
| **TempleGuard** | DE | 350 | 2.5 | 2 | 15s (`10M, 15G`) | `20` (1.5 splash, `+10` Cav, `-10` Bldg) |
| **Archer** | UR | 150 | 3.0 | 1 | 7s (`10F, 15W`) | `8` (`+3` LgtWar/Sht, `-3` Bldg) |
| **Hunter** | DE | 150 | 3.5 | 1 | 7s (`10F, 10W`) | `5` (`+2` Lgt, `+20` Animal, `-3` Bldg) |
| **Crossbowman** | UR | 200 | 3.0 | 1 | 10s (`25F, 5M`) | `12` (`+15` LgtCav/HvyWar, `-7` Bldg) |
| **Spearwielder** | DE | 180 | 3.0 | 1 | 10s (`25F, 15W`) | `25` (`+10` HvyCav/HvyWar, `-20` Bldg) |
| **HorseArcher** | UR | 200 | 4.5 | 2 | 10s (`15W, 20F`) | `6` (`+6` Worker, `-3` Bldg) |
| **Knight** | UR | 350 | 5.0 | 2 | 15s (`15G, 25F`) | `30` (`+30` Shooters, `+40` Siege, `-25` Bldg) |
| **Mameluke** | DE | 450 | 5.0 | 2 | 15s (`20M, 25F`) | `15` + Stun(5s) (`+25` Shooters, `+30` Siege, `-10` Bldg) |
| **BatteringRam** | UR | 1200 | 1.5 | 3 | 15s (`40W, 20G`) | `5` (`+55` Bldg) |
| **Ballista** | UR | 200 | 2.5 | 2 | 20s (`35W, 15M`) | `20` (`+30` Siege, `+15` Ship, `-15` Bldg) |
| **Catapult** | UR | 300 | 2.0 | 3 | 20s (`45W, 25G`) | `8` (1.5 splash, `+35` Bldg, `+10` Lgt/Wrk) |
| **Khwahcha** | DE | 200 | 2.5 | 2 | 15s (`30W, 25G`) | `8` (`+10` Siege/Ship, `-4` Bldg) |
| **Mortar** | DE | 400 | 2.0 | 3 | 30s (`35M, 25G`) | `12` (1.75 splash, `+80` Bldg, `+15` Lgt) |
| **BattleShip** | UR | 700 | 3.0 | 2 | 25s (`50W, 20G`) | `20` (`+15` Ship, `-15` Bldg) |
| **Carrack** | DE | 900 | 2.5 | 2 | 25s (`50W, 25G`) | `20` (`+5` Ship, `+5` Bldg) |
| **FireGalley** | DE | 500 | 3.5 | 2 | 15s (`40W, 20G`) | `4` (1.0 splash, Burning 5s, `+6` Ship) |
| **ExplosiveBoat** | UR | 350 | 2.0 | 2 | 15s (`15W, 25G`) | `600` (6.0 splash suicide blast) |
| **TransportShip / Galley** | UR / DE | 700 / 550 | 2.5 / 3.5 | 2 | 15s (`40W, 15G`) | Capacity `14` / `10` pop slots |

**Design takeaway:** While Siege Up recently added mild stat tweaks between `UnitedRealms` and `DagothEmpire` (e.g., `Mortar`/`FireGalley` vs `Catapult`/`ExplosiveBoat`), both factions still share the exact same 18-building progression, identical economic engine, identical wall costs/HP, and mirrored unit slots—meaning they play essentially the same strategic game. Our standalone AoE-style civilization layer directly solves this.

---

## 6. Mobile Controls, Camera & Pathfinding

### 6.1 Touch Controls (`MobileInputController` + `ControlProxyPresentation`)
*RTS Siege Up!* is widely praised on Android because its touch UX solves mobile RTS friction without cluttered hotkeys:
- **Camera:** Single-finger inertia pan (`maxInertiaSpeed`, `stopSpeed`), two-finger pinch zoom (`minFieldOfView`..`maxFieldOfView`), optional two-finger camera rotation (`enableCameraRotation`, `cameraRotationSpeed`), supporting both portrait and landscape speeds.
- **Unit Selection:**
  - Single tap selects a unit/building.
  - Double tap (`doubleTapDistance`, `doubleTapTime`) selects all visible units of the same type.
  - Dedicated toggleable **Box/Rect Selection Mode** (`selectionMode`, `autoTurnOffSelection`) or long-press drag (`allowLongTapSelection`) draws a selection rectangle (`RectSelectionView`) without fighting camera pan.
  - One-tap utility action: `SelectUnemployedPeasantsAction` (idle worker finder).
- **Issuing Orders:**
  - Tap ground to move (`GoPointControl`), tap enemy to attack (`AttackControl`), or toggle `MovingAttackAction` (attack-move).
  - Drag-to-place buildings (`BuildingDragView`) and drag-line wall placement (`WallPositioningManager`) with live valid/invalid footprint previews (`BuildingLocationValidator`).

### 6.2 Pathfinding & AI (`NavMeshAgent` + `SiegeUp.Core.AStarPathFinding`)
- Real-time unit movement uses a NavMesh with per-faction area masks (`NavAgentFactionMask`, `NavMeshFactionArea`) for gates and dynamic `NavMeshObstacle` carving for buildings.
- High-level bot planning and terrain routing in `SiegeUp.Core` uses a time-sliced weighted A* grid (`AStarPathFinding`: 4-way Manhattan grid, `HeuristicWeight = 2.5f`, `NodesPerFrame = 500`, max traversable height step `0.5f`).
- AI opponents decompose into modular sub-managers: `BotDefaultWorkerManager`, `BotDefaultBuildManager`, `BotDefaultUnitsBuilder`, `BotDefaultArmyManager`, `BotDefaultDefendManager`, `BotDefaultWallUnitsManager`, `BotDefaultTradeManager`, `BotDefaultHuntingManager`, and `BotDefaultControlPointsManager`.

---

## 7. Serialization & Multiplayer Protocol (`SiegeUp.Core` + `NetworkManager`)

- **Binary Serialization (`SiegeUp.Core.AutoSerializeTool`):**
  - Uses explicit `[ComponentId(int)]`, `[AutoSerialize(int)]`, and `[MethodId(int)]` integer tags over a zero-allocation little-endian byte buffer (`BinaryUtil`, adapted from ZeroFormatter).
  - Levels, save games, replays, and multiplayer full-state snapshots share the exact same `SerializedGameObjectBin` + `RestoreProcess` pipeline (`id`, `prefabRef`, `name`, `position`, `rotation`, `List<SerializedComponentBin>`).
- **Authoritative Client-Server Multiplayer (`NetworkManager`, `NetworkServer`, `NetworkClient`):**
  - Runs over `Unity.Networking.Transport` UDP (`reliablePipeline` + `unreliablePipeline`, plus `BufferedStreamWriter` MTU fragmentation) with optional NAT traversal (`NatTraversalClient`) and dedicated headless server spawning (`SiegeUp/ServerLauncher` registering with an orchestrator).
  - **Wire Message Types (`NetworkManager.DataType`):**
    - Handshake/Discovery: `ServerInfoRequest (1)` / `ServerInfoResponse (101)`, `JoinRequest (2)` / `JoinResponse (102)`, `Ping (4)`, `Disconnect (5)`.
    - State Sync: `ServerStateRequest (3)` / `ServerStateResponse (103)` sending `SerializedScene` (`timeCounter`, `serialized` entities, `LobbySettings`, `gameState`, `serializedLevelData`).
    - Gameplay: Client → Server `Command (11)` (player orders); Server → Client `Rpc (113)`, `PrivateRpc (114)`, `GlobalRpc (115)`.
- **Why this matters for our standalone game:** Authoritative server state + command packets completely avoids deterministic lockstep desync bugs across mixed Android SoCs/GPUs and makes late-join/reconnect trivial via full binary scene snapshots.
