# ZombiesPC — Milestone 4 (Classic Zombies Economy, Wall Buys, Mystery Box & Pack-a-Punch)

Standalone 3D low-poly roguelike zombies shooter built in **Godot 4.7.2 (Standard GDScript)** with a **code-first, zero-external-assets** architecture. All 3D meshes, flat-shaded materials, procedural Pack-a-Punch camo shaders, modular urban districts, lighting, UI, and sound effects (`AudioStreamGenerator`) are generated procedurally in GDScript.

## Implemented Milestones

### Milestone 1 — Core 3D FPS Combat Sandbox
- **FPS Controls & Pause Menu**: Captured mouse look, WASD movement, Shift sprint with FOV boost, Space jump, R reload, and `Esc` pause menu with mouse sensitivity slider, master audio toggle, and volume slider.
- **Starter Pistol (`Kestrel 9mm`)**: Procedural 3D low-poly viewmodel with movement bob, mouse sway, recoil kickback, reciprocating slide, animated magazine reload, muzzle flash, tracer beams, 12-round magazine, and 96-round base reserve pool.
- **Articulated Low-Poly Zombies**: Separate Head (`2.5x` headshot multiplier, highlighted hitmarker, headshot ping) and Body hitboxes, `NavigationAgent3D` obstacle avoidance, hit flash feedback, melee attacks with cooldowns, and collapse death animations.

### Milestone 2 — Hub World, Skull Merchant, Meta-Progression & Save System
- **3D Safe-Zone Hub World (`Extraction Depot`)**: Peaceful enclosed depot/junkyard with a garage bay, warm flickering barrel fire with rising sparks, ambient overhead string/work lights, and a misty night sky. Weapons are holstered and firing is disabled inside the Hub.
- **Skull Mask Merchant NPC**: Articulated low-poly hooded merchant wearing a white skull mask behind a lantern-lit trade counter (`[E / F] Talk to Skull Merchant`).
- **Meta-Progression Upgrade Tree**: Permanent upgrades purchased with **Skull Scraps** (`Toughness`, `Ammo Hoarder`, `Quick Fingers`, `Pocket Ordinance` Frag Grenades, and `Starter Arsenal: Vulture .44` Heavy Revolver).
- **Persistent Save System with Base64 Export/Import**: Auto-saves to `user://savegame.json` and supports Base64/JSON Export & Import with strict schema, bounds, and SHA-256 checksum validation.

### Milestone 3 — Procedural Zone Generation, Threat Director & Transit Bus Extraction
- **Hub-to-Zone Deployment Transition**: Boarding the fortified idling transit bus in the Safe Hub triggers a fade-out deployment screen with diesel engine FX, sector seed telemetry, and packaged Milestone 2 meta-loadout summary while assembling the combat district and baking its `NavigationRegion3D`.
- **Procedural Modular District Generator (`scripts/zone_generator.gd`)**:
  - Generates a connected `5x5` (`70m x 70m`) low-poly town/industrial district from **6 modular building blocks**: **Straight Street**, **Intersection**, **Alleyway**, **Abandoned Storefront**, **Gas Station / Ruined Lot**, and **Dead End**.
  - Scatters randomized cover obstacles (burned-out cars, concrete jersey barriers, wooden barricades) on spawn anchors while preserving a clear **Main Road Artery** for extraction bus pathing.
  - Encloses the district with perimeter hazard walls, warning beacons, and animated Quarantine Gate archways so players never fall off the world.
- **Dynamic Zombie Director & Threat Pacing (`scripts/director.gd`)**: Drives continuous enemy spawning with `VisibleOnScreenNotifier3D` + 3D physics raycast occlusion checks and a live HUD **Threat Meter**.
- **Fortified Transit Bus Extraction System (`scripts/bus_extraction.gd`)**: Armored transit bus with 60-second evac window, 3-second interior boarding hold meter, and `1.5x` Extraction Scrap banking.

### Milestone 4 — Classic Zombies Economy & Upgrades
- **In-Round Currency & Scoring Engine (`scripts/economy_manager.gd`)**:
  - Strictly separates ephemeral run-session **Points** (starting at `500 PTS` each run) from persistent Hub **Skull Scraps** (`MetaProgression`).
  - Dynamic combat scoring: **+10** non-lethal hit, **+60** body kill, **+100** headshot/crit kill, and **+130** melee kill (`[V]` or Right-Click combat knife slash).
  - Animated rolling Points counter with floating gain/spend HUD pop-ups.
- **2-Slot Weapon Inventory & Expanded Procedural Arsenal (`scripts/weapons/weapon_catalog.gd`, `scripts/weapons/procedural_weapon.gd`)**:
  - Carry up to 2 weapons with instant switching (`[1]`, `[2]`, `[Q]`, or Mouse Wheel).
  - Features 13 distinct low-poly procedural firearms across sidearms, battle rifles, SMGs, multi-pellet shotguns, LMGs, anti-tank rifles, and experimental Wonder Weapons.
- **Interactive Wall Buys (`scenes/wall_buy.tscn`, `scripts/wall_buy.gd`)**:
  - Glowing chalk-outline 3D weapon silhouettes mounted flush on district walls (`M1 Garand` 500, `MP-40` 1000, `M1897 Trench Gun` 1200, `STG-44` 1500).
  - Initial purchase deducts points and equips the weapon; subsequent interactions act as a half-cost ammo refill.
- **Mystery Box Machine (`scenes/mystery_box.tscn`, `scripts/mystery_box.gd`)**:
  - Low-poly iron-bound chest with glowing blue accents, vertical blue sky beacon beam, and animated hinged lid (`950 PTS` per roll).
  - 4-second weapon shuffling cycle from a weighted loot table (high-tier rifles, shotguns, LMGs, snipers, and rare experimental **Ray Gun Mk.I** splash plasma & **Wunderwaffe DG-2** chain lightning Wonder Weapons).
  - 10-second hover pickup window locked to the rolling user; unclaimed rolls close and reset. Includes a **Teddy Bear** roll chance after 4+ rolls that laughs, grants no weapon, and relocates the box to another designated zone spawn pad.
- **Pack-a-Punch Machine (`scenes/pack_a_punch.tscn`, `scripts/pack_a_punch.gd`)**:
  - Vintage-arcane upgrade kiosk placed inside a high-risk district pocket (`5,000 PTS` Tier 1 upgrade).
  - Takes the player's equipped weapon cleanly (auto-swapping to secondary or safe unarmed state), runs a 3-second mechanical forge with spinning rollers, gears, particle sparks, and SFX, and returns an upgraded weapon with **~2x base damage**, expanded magazine & reserve capacity, animated **Pack-a-Punch camo shader**, shifted muzzle flash/tracer tint, and enhanced name (e.g., `Kestrel 9mm` -> `MUSTANG & SALLY`, `Vulture .44` -> `OLD FAITHFUL`).
  - Supports secondary **Re-Pack (`2,500 PTS`)** to imbue random **Elemental Ammo Modifications**: **Fire** (burn DoT), **Shock** (stun + chain arc), or **Cryo** (slow + shatter vulnerability).

## Controls

### Hub World Controls
| Action | Input |
| --- | --- |
| Move | `W` `A` `S` `D` (or Arrow Keys) |
| Look | Mouse |
| Sprint | `Left Shift` (while moving forward) |
| Jump | `Space` |
| Interact (Skull Merchant / Fortified Transit Bus) | `E` or `F` |
| Hub Menu (Settings, Save Export/Import, Debug Scraps) | `Esc` (`ui_cancel`) |

### Combat District Controls
| Action | Input |
| --- | --- |
| Move | `W` `A` `S` `D` (or Arrow Keys) |
| Look | Mouse |
| Fire | Left Mouse Button |
| Melee Knife Slash (+130 pts on kill) | `V` or Right Mouse Button |
| Reload | `R` |
| Switch Weapons (2-Slot Inventory) | `1` / `2` / `Q` / Mouse Wheel |
| Throw Frag Grenade *(requires Pocket Ordinance)* | `G` |
| Interact (Wall Buys / Mystery Box / Pack-a-Punch / Beacon / Crates) | `F` or `E` |
| Sprint | `Left Shift` (while moving forward) |
| Jump | `Space` |
| Pause / Settings / Save Data / Debug +5000 Pts / Debug Summon Bus / Abort to Hub | `Esc` (`ui_cancel`) |
| Return to Safe Hub (on Debrief Screen) | `Enter` or click **Return to Safe Hub** |

## Economy: Run Points vs. Persistent Skull Scraps

- **In-Round Points (Session Only)**: Used exclusively inside a combat district to buy Wall Weapons (`500–1,500`), Ammo Refills (`50%` weapon cost), Mystery Box rolls (`950`), Pack-a-Punch upgrades (`5,000`), and Elemental Re-Packs (`2,500`). Resets on each new run.
- **Persistent Skull Scraps (Meta-Progression)**: Earned live during a run (`8` per kill, `+4` headshot bonus, `+20` per survival minute, `+60` for completing the Primary Extraction Beacon). Safe extraction via Bus multiplies Backpack Loot by **`1.5x`** and saves permanently to `user://savegame.json`.

## Downloading `ZombiesPC.exe` from GitHub Actions

Every push to `main` (and any manual trigger via **Run workflow**) builds a single standalone 64-bit Windows executable with **Embed PCK** enabled:

1. Open this repository on GitHub and click the **Actions** tab.
2. Select the **Build Windows Standalone (.exe)** workflow on the left.
3. Click the latest successful workflow run and download **`zombies-pc-m4-windows`**.
4. Unzip the archive and double-click **`ZombiesPC.exe`** to play.

## Running Locally in Godot 4.7.2

1. Install **Godot 4.7.2 (Standard)** from [godotengine.org](https://godotengine.org/download/archive/4.7.2-stable/).
2. Open `project.godot` in Godot and press **F5** to play `scenes/main.tscn`.

## Project Structure

```text
project.godot
export_presets.cfg
scenes/
  main.tscn                     # Minimal entry scene pointing to GameController
  wall_buy.tscn                 # Milestone 4: Interactive chalk-outline Wall Buy scene
  mystery_box.tscn              # Milestone 4: Mystery Box chest with blue sky beam
  pack_a_punch.tscn             # Milestone 4: Pack-a-Punch upgrade & elemental re-pack kiosk
scripts/
  economy_manager.gd            # Milestone 4 Autoload: In-round Points currency & scoring engine
  wall_buy.gd                   # Milestone 4: Chalk silhouette wall weapon & half-cost ammo buy
  mystery_box.gd                # Milestone 4: Weighted loot rolls, 4s cycle, 10s claim & Teddy Bear move
  pack_a_punch.gd               # Milestone 4: 5000-pt Tier 1 forge & 2500-pt elemental re-pack machine
  zone_generator.gd             # Procedural 5x5 district generator, economy prop placement & navmesh
  director.gd                   # Time/state zombie director, LOS-concealed spawning & threat meter
  bus_extraction.gd             # Fortified extraction bus, road pathing, 60s evac & interior hold
  core/
    game_controller.gd          # Root state controller: Hub, Deploy, Procedural Run, Economy & Debrief
    game_settings.gd            # Autoload: sensitivity, FOV, master audio settings
    input_helper.gd             # Input map validation ([E]/[F], melee, weapon slots) & mouse capture
    mesh_builder.gd             # Procedural flat-shaded low-poly mesh & material helpers
    wave_manager.gd             # Legacy Milestone 1 wave director (retained)
  hub/
    HubWorld.gd                 # Safe-zone 3D depot yard, barrel fire, garage, string lights
    SkullMerchant.gd            # Articulated hooded Skull Mask Merchant NPC & 3m trigger
    ExtractionBus.gd            # Fortified parked Hub departure transit bus (cowcatcher & window grates)
  progression/
    MetaProgression.gd          # Autoload: Persistent Skull Scraps, 5 permanent upgrades, 1.5x banking
    SaveManager.gd              # Autoload: user://savegame.json persistence & Base64 Export/Import
  player/
    player_controller.gd        # FPS movement, 2-slot weapon inventory, combat knife melee & safe-zone holster
  weapons/
    weapon_base.gd              # Hitscan/shotgun/Wonder Weapon base, PaP camo shader & elemental ammo mods
    weapon_catalog.gd           # 13-weapon catalog, Mystery Box weights, display meshes & chalk silhouettes
    procedural_weapon.gd        # Data-driven low-poly FPS viewmodels for Wall/Box/Wonder weapons
    starter_pistol.gd           # Kestrel 9mm -> MUSTANG & SALLY
    heavy_revolver.gd           # Vulture .44 -> OLD FAITHFUL
    frag_grenade.gd             # Low-poly physics Frag Grenade with fuse blink & radial blast damage
  enemies/
    zombie_hitbox.gd            # Dedicated Head / Body hitbox Area3D
    zombie_enemy.gd             # Articulated zombie, navmesh avoidance, melee, Burn/Shock/Cryo statuses
  world/
    test_arena.gd               # Legacy Milestone 1 arena (retained)
  audio/
    audio_manager.gd            # Autoload: procedural AudioStreamGenerator SFX synth (M1–M4 SFX)
  ui/
    crosshair_overlay.gd        # Dynamic spread crosshair & body/headshot hitmarkers
    game_hud.gd                 # Rolling Points counter, pop-ups, 2-slot weapon HUD, waypoints & debrief
    MerchantUI.gd               # Skull Mask Merchant upgrade shop & starter weapon selector modal
    SaveDataUI.gd               # Save Export/Import modal with clipboard copy & validation feedback
.github/
  workflows/
    build-windows.yml           # Automated Godot 4.7.2 Windows single-file .exe build
```

