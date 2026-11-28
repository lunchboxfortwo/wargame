# Wargame — AoE-Style Asymmetric Civilizations Design Specification (Revision 2)

*Standalone Android RTS modeled on RTS Siege Up!'s proven mobile feel, upgraded with Age of Empires–style asymmetric civilizations, distinct tech trees, explicit weaknesses, and signature unique units. Launch roster updated per `@lunchboxfortwo`: **Teutons, Vikings, Turks/Ottomans, and Japanese**.*

---

## 1. Design Philosophy: Fixing the "Reskinned Civ" Problem

Our REA audit of *RTS Siege Up!* confirmed that its existing nations mirror all 18 buildings with identical HP, build costs, and economic loops. To capture the strategic replayability of *Age of Empires II* and *StarCraft* while preserving *Siege Up!*'s crisp 10–20 minute mobile pacing, **Wargame** separates **Shared Core Mechanics** from **True Asymmetric Civilization Identity**:

1. **Shared Foundation (Easy to Learn):** Every civilization uses the same 4 resources (**Food, Wood, Metal, Gold**), touch controls, grid-snapped walls/gates, population housing, and the 17-tag counter matrix (Spears > Cavalry > Archers/Siege > Infantry/Walls).
2. **Real Tech-Tree Asymmetry (Not Just Stat Tweaks):** Every civilization has **signature Unique Units**, **meaningful economic/military passives**, and **explicit tech-tree exclusions** (missing unit classes or weaker fortifications) that force genuinely different playstyles.
3. **Snappy 3-Tier Castle Progression (AoE-Style, Mobile-Paced):**
   - **Tier I — Settlement** *(0–3 min)*: Town Center, Houses, Farms, Storage, Wooden Walls, Peasants, light raiding/defense (Spearmen, Archers, Fishing/Scout Boats).
   - **Tier II — Stronghold** *(3–8 min, upgrade at Town Center: `120 Food, 80 Gold`, 25s)*: Stone Walls/Gates/Stairs/Towers, Barracks Heavy Infantry, Stables, Market, Shipyard/Dock warships, **Civ Unique Unit #1** (skirmish / naval / ranged identity).
   - **Tier III — Citadel** *(8–15 min, upgrade at Town Center: `200 Food, 150 Metal, 150 Gold`, 35s)*: Siege Workshop heavy artillery, Keep/Castle, **Civ Flagship Unique Unit**, and civilization capstone passives.

---

## 2. Shared Core Baseline Roster

All four launch civilizations start from this baseline (calibrated directly to our REA-extracted *Siege Up!* stat scale) and then **modify, replace, or restrict** slots according to their faction identity:

| Unit Class | Base Role | HP | Spd | Pop | Cost | Train | Key Counter Rule |
| --- | --- | --- | --- | --- | --- | --- | --- |
| **Villager / Peasant** | Gather, build, repair | 100 | 3.0 | 1 | 15F | 5s | Weak combat (`7` dmg), auto-gathers |
| **Spearman** | Anti-cavalry screen | 180 | 3.5 | 1 | 20W, 5G | 7s | `20` dmg, `+20` vs Cavalry, `-10` vs Bldg |
| **Swordsman** | Core melee frontline | 250 | 3.0 | 1 | 10M, 10G | 7s | `25` dmg, `-10` vs Bldg |
| **Archer** | Light ranged / wall defender | 150 | 3.0 | 1 | 10F, 15W | 7s | `8` dmg, `+3` vs Light, gains Wall/Tower buffs |
| **Crossbowman** | Armor-piercing ranged | 200 | 3.0 | 1 | 25F, 5M | 10s | `12` dmg, `+15` vs Heavy Infantry & Light Cav |
| **Light Cavalry / Scout** | Raider & vision | 200 | 4.8 | 2 | 15W, 20F | 10s | `14` dmg, `+10` vs Workers/Siege |
| **Heavy Knight** | Shock cavalry | 350 | 5.0 | 2 | 15G, 25F | 15s | `30` dmg, `+30` vs Ranged, `+40` vs Siege, `-25` vs Bldg |
| **Battering Ram** | Close-range wall/gate breacher | 1200 | 1.5 | 3 | 40W, 20G | 15s | `5` base + **`+55` vs Bldg/Wall**, high arrow resistance |
| **Mangonel / Catapult** | Mid-range siege & anti-clump | 300 | 2.0 | 3 | 45W, 25G | 20s | `8` splash(1.5) + **`+35` vs Bldg**, `+10` vs Light |
| **War Galley** | Standard naval combatant | 600 | 3.0 | 2 | 45W, 20G | 20s | `18` dmg, `+12` vs Ship |
| **Transport Ship** | Amphibious troop carrier | 700 | 2.5 | 2 | 40W, 15G | 15s | Carries `12` pop slots |

---

## 3. The Four Launch Civilizations

### 3.1 Teutons *(Heavy Armor, Castles & Immovable Infantry)*
- **Playstyle:** Fortified medieval powerhouse with the sturdiest castles, cheapest farms, and heaviest armored melee frontline in the game. Wins by anchoring chokepoints behind massive stone walls and grinding down opponents with armored marches.
- **Civilization Passives:**
  - **Teutonic Masonry:** Stone Walls, Gates, and Stone Wall Towers gain **`+20%` HP (`3,000 HP`)**, and wall/tower defenders get an extra **`+10%` range** on top of `TowerShooter`.
  - **Feudal Granaries:** Farms cost **`-30%` Wood (`28 Wood`)**, giving Teutons a booming, food-rich economy for heavy knights and armored infantry.
  - **Iron Plate:** All Barracks infantry and Heavy Knights gain **`+15%` HP** starting at Tier II (Stronghold).
- **Signature Unique Unit #1 — Teutonic Knight (Keep / Tier III):**
  - *Stats:* `600 HP` | `Spd 2.1` *(slow, deliberate march)* | `Pop 2` | `Cost: 20 Metal, 25 Gold` | `Train: 16s`
  - *Combat:* `34` melee damage with `1.4` cleave splash, immune to `Stun`/slow, takes **`-30%` incoming melee & arrow damage**; `-10` vs Buildings.
  - *Role:* Virtually unkillable melee juggernaut that crushes Swordsmen, Huskarls, and Knights in stand-up fights—must be kited by ranged units, raided around, or blasted by gunpowder/siege.
- **Signature Unique Unit #2 — Ironclad Ram (Siege Workshop / Tier II–III):**
  - *Stats:* `1,500 HP` (`+25%` over standard Ram) | `Spd 1.5` | `Pop 3` | `Cost: 40 Wood, 25 Gold` | `Train: 15s`
  - *Combat:* `5` base + **`+65` vs Building/Wall** (`70` dmg/hit), extra resistance to arrow and tower fire.
  - *Role:* Paired with Teutonic Knights to march straight through enemy gates under heavy defensive fire.
- **Tech-Tree Exclusions / Weaknesses:**
  - **Slowest Army Mobility:** No `Light Cavalry / Horse Archer` raiders; Teutonic Knights (`2.1` spd) can be kited and outmaneuvered on large or split-coast maps.
  - **No Gunpowder Artillery:** No Bombards or Hand Cannoneers; relies on Ironclad Rams and Catapults to crack fortresses.
  - **Average-to-Weak Navy:** No fast skirmish ships; vulnerable to Viking Longboat coastal harassment.

---

### 3.2 Vikings *(Naval Skirmish, Coastal Raiding & Tempo)*
- **Playstyle:** Aggressive tempo, river/sea dominance, and multi-front amphibious raids. Punishes greedy booming or slow siege setups before stone fortresses go up.
- **Civilization Passives:**
  - **Seafaring Shipwrights:** Shipyard/Dock costs **`-25%` Wood (`38W, 20M`)** and ships train **`20%` faster**.
  - **Raider's Plunder:** Viking infantry and Longboats generate **`+5 Gold` and `+5 Food`** whenever they destroy an enemy Worker, Farm, House, or Ship.
  - **Shieldwall March:** Infantry move **`+10%` faster** and disembark from ships **twice as fast** (`unboardPeriodSec` halved).
- **Signature Unique Unit #1 — Viking Longboat (Shipyard / Tier II):**
  - *Stats:* `460 HP` | `Spd 4.2` *(fastest warship in the game)* | `Pop 2` | `Cost: 35 Wood, 15 Gold` | `Train: 14s`
  - *Combat:* Fires rapid volley arrows (`10` dmg, fast `0.9s` attack period, **`+10` vs Ship**, **`+12` vs Worker**, **`attackWhileMoving = true`**!).
  - *Hybrid Transport:* Built-in `UnitsContainer` carrying **`6` population slots** directly onto shallow coastlines!
  - *Role:* **Excels in small sea skirmishes** through superior speed, kiting while moving, low cost, and instant hit-and-run coastal landings—without needing a separate fragile Transport Ship.
- **Signature Unique Unit #2 — Huskarl / Berserker Raider (Barracks / Tier II–III):**
  - *Stats:* `260 HP` | `Spd 3.8` | `Pop 1` | `Cost: 15 Food, 10 Metal, 10 Gold` | `Train: 9s`
  - *Combat:* `26` melee damage (`+10` vs `LightShooter`/`HeavyShooter`, `+10` vs `WoodenWall`/Economic Buildings), passive **`-35%` incoming arrow/tower damage**.
  - *Role:* Jumps straight off Longboats onto enemy shorelines, shrugs off archer fire, and torches farms/workers.
- **Tech-Tree Exclusions / Weaknesses:**
  - **No Heavy Cavalry (`Heavy Knight` locked):** Must counter enemy siege via flanking Huskarls or coastal raids.
  - **Weak Stone Fortifications:** Stone Walls have **`-20%` HP (`2,000 HP`)** and **no `StoneWallTower`** (Vikings rely on cheaper Wooden Walls and active defense).
  - **No Heavy Long-Range Siege:** Locked to `BatteringRam` (no Catapult/Bombard); struggles to crack heavily fortified inland Teuton Citadels if they fail to keep map tempo.

---

### 3.3 Turks / Ottomans *(Gunpowder Siege & Wall-Breaker Juggernaut)*
- **Playstyle:** Methodical mid-to-late-game gunpowder and siege powerhouse. Turns enemy stone castles and defensive chokepoints into rubble faster than any other faction.
- **Civilization Passives:**
  - **Imperial Foundry:** Siege Workshop costs **`-20%` Wood** and trains siege engines **`15%` faster**.
  - **Siege Engineers:** All Ottoman Siege Weapons gain **`+15%` HP and `+10%` attack range** at Tier III (Citadel).
  - **Silk Road Bazaar:** Market buy/sell spread reduced by **`25%`** (lets Ottomans convert surplus Wood/Food into Metal/Gold for artillery).
- **Signature Unique Unit #1 — Great Turkish Bombard (Siege Workshop / Tier III):**
  - *Stats:* `450 HP` | `Spd 1.6` *(slow)* | `Pop 4` | `Cost: 50 Metal, 45 Gold` | `Train: 28s`
  - *Deployment:* `deployTime = 2.0s` setup before firing (must unpack like a siege tank, rewarding tactical positioning and making retreats risky).
  - *Combat:* Long range (`14.0` units, outranging standard Towers), `2.0` splash radius, `5.5s` reload, **`25` base damage + `+120` vs `Wall` (`145` dmg/shot) + `+95` vs `Building` (`120` dmg/shot)** + `+20` vs `SiegeWeapon`.
  - *Breach Math:* Melts a standard `2,500 HP` Stone Wall or Gate in ~18 shots (~95s solo, or **~30 seconds with a 3-Bombard battery**) from safely outside arrow range—over **3x faster per unit than a standard Catapult**, and even cracks `3,000 HP` Teuton walls cleanly.
- **Signature Unique Unit #2 — Janissary (Shooting Range / Tier II–III):**
  - *Stats:* `190 HP` | `Spd 2.9` | `Pop 1` | `Cost: 20 Food, 15 Gold` | `Train: 11s`
  - *Combat:* High-burst matchlock shot (`22` dmg, `2.2s` reload, **`+12` vs `HeavyWarrior` & `HeavyCavalry`**, `-15` vs `Building`).
  - *Role:* Premier bodyguard escort that punches straight through Teutonic Knights and enemy divers threatening the Bombard battery.
- **Tech-Tree Exclusions / Weaknesses:**
  - **Slow, Gold-Hungry Early Tempo:** No early economic bonus; Tier I–II army is expensive and vulnerable to Viking coastal raids and Japanese fast-infantry pushes before Tier III Bombards arrive.
  - **Low Mobility & High Pop Cost:** Bombards take `4` pop slots and need `2.0s` to deploy; unprotected Bombards evaporate to fast cavalry or Samurai flanks.
  - **Heavy, Slow Navy:** Relies on slower high-HP warships rather than nimble raiders; loses open-sea skirmishes to Viking Longboats unless fighting near coastal towers.

---

### 3.4 Japanese *(Fast-Attacking Infantry, Precision Archers & Maritime Economy)*
- **Playstyle:** Crisp, high-DPS disciplined army backed by a streamlined wood/fishing economy. Excels in aggressive Tier II infantry/archer skirmishes, punishing slow heavy armies and rushing down exposed siege lines.
- **Civilization Passives:**
  - **Bushido Steel:** All Barracks infantry (Spearmen, Swordsmen, Samurai) attack **`20%` faster** (`attackPeriodSec * 0.80`) starting from Tier I.
  - **Coastal Harvest:** Fishing Boats gather **`+25%` faster**, and `Storage` / `Shipyard` / `Dock` buildings cost **`-25%` Wood**.
  - **Watchtower Precision:** Defensive Towers fire **`+15%` faster**, and building/ship repairs cost **`55%`** instead of `70%` (`repairPriceK = 0.55`).
- **Signature Unique Unit #1 — Samurai (Barracks / Keep Tier II–III):**
  - *Stats:* `290 HP` | `Spd 3.6` | `Pop 1` | `Cost: 15 Metal, 15 Gold` | `Train: 10s`
  - *Combat:* Blistering `0.75s` attack cycle, `24` melee damage + **`+15` vs `HeavyWarrior` & Unique/Hero units** + **`+15` vs `SiegeWeapon`**, `-10` vs `Building`.
  - *Role:* Mobile, fast-swinging duelist that slices through Teutonic Knights in flank engagements, shreds Viking Huskarls in melee, and sprints in to destroy Ottoman Bombards before they can pack up.
- **Signature Unique Unit #2 — Yumi Archer (Shooting Range / Tier II):**
  - *Stats:* `155 HP` | `Spd 3.2` | `Pop 1` | `Cost: 12 Food, 15 Wood` | `Train: 8s`
  - *Combat:* `10` damage (`+4` vs `LightShooter`/`HeavyShooter`, `+3` vs `LightWarrior`, `-3` vs `Building`) with **`+15%` longer attack range** than standard Archers.
  - *Role:* Dominates ranged wall duels, kites slow Teutonic Knights mercilessly, and zones Viking Longboats away from friendly fishing coastlines.
- **Tech-Tree Exclusions / Weaknesses:**
  - **No Heavy Gunpowder Artillery:** No Bombards; must breach stone walls using Battering Rams, Catapults, and fast-attacking Samurai swarms.
  - **No Heavy Shock Cavalry (`Heavy Knight` locked):** Limited to fast `Light Cavalry` scouts; lacks armored cavalry charges to soak Janissary volleys head-on.
  - **Lower Raw HP per Unit:** Relies on superior DPS, range, and mobility rather than raw tankiness—caught stationary under Ottoman Bombard or Catapult splash, Japanese squads melt quickly.

---

## 4. Asymmetric Matchup & Counterplay Matrix

| Matchup | Strategic Tension & Counterplay |
| --- | --- |
| **Teutons vs Turks/Ottomans** | *Unstoppable Force vs Immovable Object:* Ottoman Bombards and Janissaries are the natural counter to `3,000 HP` Teuton stone walls and Teutonic Knights—so Teutons must leverage cheap Farms to hit Tier II–III faster and dive Bombards with Iron Plate Knights before the artillery mass scales. |
| **Vikings vs Turks/Ottomans** | *Tempo vs Lategame:* Vikings must raid Ottoman Gold/Metal early with Longboats and Huskarls; if Ottomans reach Citadel and deploy Bombards with Janissary escorts, Viking weak stone/wooden walls crumble rapidly. |
| **Vikings vs Japanese** | *Sea & Skirmish Clash:* Viking Longboats win open-water skirmishes and threaten Japanese fishing boats, while Japanese Yumi Archers defend coastlines and fast-swinging Samurai beat Viking Huskarls in land battles. |
| **Japanese vs Teutons** | *Speed & Precision vs Armor:* Japanese Yumi Archers kite slow Teutonic Knights and Samurai match them in DPS, while Teutons force brutal frontal sieges with Ironclad Rams and `3,000 HP` castles that Japanese siege struggles to crack quickly. |
| **Teutons vs Vikings** | *Fortress vs Raider:* Teuton Masonry and cheap Farms wall off early Viking raids, while Vikings use Longboat speed to hit exposed flanks and starve Teuton Gold mines across rivers/islands. |
| **Japanese vs Turks/Ottomans** | *Fast Rush vs Gunpowder Line:* Japanese Bushido infantry and Samurai punish slow Ottoman startups and flank deployed Bombards, while Ottoman Janissaries + Bombards punish Japanese armies that let Turks entrench. |

---

## 5. Data-Driven Civilization Config Schema

All four launch civilizations load from declarative JSON (`data/civs/teutons.json`, `vikings.json`, `ottomans.json`, `japanese.json`) on top of the shared base roster, keeping balance tuning fast and mod-friendly:

```json
{
  "civId": "japanese",
  "displayName": "Japanese",
  "themeColor": "#C62828",
  "passives": [
    { "type": "attack_period_mult", "targetBuilding": "Barracks", "mult": 0.80 },
    { "type": "gather_rate_mult", "targetUnit": "FishingBoat", "mult": 1.25 },
    { "type": "building_cost_mult", "targetBuildings": ["Storage", "Shipyard", "Dock"], "resource": "Wood", "mult": 0.75 },
    { "type": "repair_cost_mult", "mult": 0.55 }
  ],
  "disabledUnits": ["HeavyKnight"],
  "uniqueUnits": ["Samurai", "YumiArcher"]
}
```
