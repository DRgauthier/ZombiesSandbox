# ZombiesPC — Milestone 3 (Procedural Zone Generation, Threat Director & Bus Extraction)

Standalone 3D low-poly roguelike zombies shooter built in **Godot 4.7.2 (Standard GDScript)** with a **code-first, zero-external-assets** architecture. All 3D meshes, flat-shaded materials, modular urban districts, lighting, UI, and sound effects (`AudioStreamGenerator`) are generated procedurally in GDScript.

## Implemented Milestones

### Milestone 1 — Core 3D FPS Combat Sandbox
- **FPS Controls & Pause Menu**: Captured mouse look, WASD movement, Shift sprint with FOV boost, Space jump, R reload, and `Esc` pause menu with mouse sensitivity slider, master audio toggle, and volume slider.
- **Starter Pistol (`Kestrel 9mm`)**: Procedural 3D low-poly viewmodel with movement bob, mouse sway, recoil kickback, reciprocating slide, animated magazine reload, muzzle flash, tracer beams, 12-round magazine, and 96-round base reserve pool.
- **Articulated Low-Poly Zombies**: Separate Head (`2.5x` headshot multiplier, highlighted hitmarker, headshot ping) and Body hitboxes, `NavigationAgent3D` obstacle avoidance, hit flash feedback, melee attacks with cooldowns, and collapse death animations.

### Milestone 2 — Hub World, Skull Merchant, Meta-Progression & Save System
- **3D Safe-Zone Hub World (`Extraction Depot`)**: Peaceful enclosed depot/junkyard with a garage bay, warm flickering barrel fire with rising sparks, ambient overhead string/work lights, and a misty night sky. Weapons are holstered and firing is disabled inside the Hub.
- **Skull Mask Merchant NPC**: Articulated low-poly hooded merchant wearing a white skull mask behind a lantern-lit trade counter (`[E] Talk to Skull Merchant`).
- **Meta-Progression Upgrade Tree**: Permanent upgrades purchased with **Skull Scraps** (`Toughness`, `Ammo Hoarder`, `Quick Fingers`, `Pocket Ordinance` Frag Grenades, and `Starter Arsenal: Vulture .44` Heavy Revolver).
- **Persistent Save System with Base64 Export/Import**: Auto-saves to `user://savegame.json` and supports Base64/JSON Export & Import with strict schema, bounds, and SHA-256 checksum validation.

### Milestone 3 — Procedural Zone Generation, Threat Director & Transit Bus Extraction
- **Hub-to-Zone Deployment Transition**: Boarding the fortified idling transit bus in the Safe Hub triggers a fade-out deployment screen with diesel engine FX, sector seed telemetry, and packaged Milestone 2 meta-loadout summary while assembling the combat district and baking its `NavigationRegion3D`.
- **Procedural Modular District Generator (`scripts/zone_generator.gd`)**:
  - Generates a connected `5x5` (`70m x 70m`) low-poly town/industrial district from **6 modular building blocks**: **Straight Street**, **Intersection**, **Alleyway**, **Abandoned Storefront**, **Gas Station / Ruined Lot**, and **Dead End**.
  - Scatters randomized cover obstacles (burned-out cars, concrete jersey barriers, wooden barricades) on spawn anchors while preserving a clear **Main Road Artery** for extraction bus pathing.
  - Encloses the district with perimeter hazard walls, warning beacons, and animated Quarantine Gate archways so players never fall off the world.
  - Supports deterministic or randomized run seeds, concealed zombie spawn anchors (`VisibleOnScreenNotifier3D`), an optional **Primary Extraction Beacon** objective (`[E]` to charge uplink and summon the bus early), and scavengeable **Supply Crates** (ammo, health, and frag grenade refills).
- **Dynamic Zombie Director & Threat Pacing (`scripts/director.gd`)**:
  - Drives continuous enemy spawning from run elapsed time and zone state (`NORMAL`, `BEACON_CHARGE`, `EXTRACTION_INBOUND`, `EXTRACTION_HORDE`) rather than static wave numbers.
  - Conceals spawns out of player line-of-sight using both `VisibleOnScreenNotifier3D` and 3D physics raycast occlusion checks against world geometry.
  - Scales a live HUD **Threat Meter** (`LOW` -> `ELEVATED` -> `HIGH` -> `CRITICAL` -> `OVERRUN`) that incrementally raises spawn rate, concurrent horde size, health, and sprinter movement speeds.
- **Fortified Transit Bus Extraction System (`scripts/bus_extraction.gd`)**:
  - Low-poly armored transit bus equipped with a welded steel front **cowcatcher plow**, **reinforced window grates**, flashing amber hazard lights, twin headlight beams, spinning wheels, animated sliding boarding doors, deployable boarding ramp, and a **hollow walkable interior** with an `Area3D` extraction zone.
  - **Extraction Protocol**: Triggers automatically after **4 minutes** (configurable) or early upon clearing the **Primary Extraction Beacon** (plus a `[DEBUG] SUMMON EVAC BUS NOW` button in the Combat Pause Menu). Sounds twin transit air horns, activates a 3D-projected on-screen **HUD Waypoint**, drives along the road artery, and initiates a **60-second** horde defense evac countdown.
  - **Boarding & Rewards**: Stepping inside the bus cabin starts a **3-second extraction hold meter**. Completing the hold (or being inside when the timer expires) closes the doors, drives the bus out of the district, multiplies collected **Run Backpack Scraps by 1.5x**, writes securely to `user://savegame.json`, and presents the **Extracted** victory debrief before returning to the Safe Hub.
  - **Failure Rules**: Dying or failing to board before the bus departs loses unbanked run backpack loot while preserving all permanent meta-upgrades and previously banked Hub Skull Scraps.

## Controls

### Hub World Controls
| Action | Input |
| --- | --- |
| Move | `W` `A` `S` `D` (or Arrow Keys) |
| Look | Mouse |
| Sprint | `Left Shift` (while moving forward) |
| Jump | `Space` |
| Interact (Skull Merchant / Fortified Transit Bus) | `E` |
| Hub Menu (Settings, Save Export/Import, Debug Scraps) | `Esc` (`ui_cancel`) |

### Combat District Controls
| Action | Input |
| --- | --- |
| Move | `W` `A` `S` `D` (or Arrow Keys) |
| Look | Mouse |
| Fire | Left Mouse Button |
| Reload | `R` |
| Throw Frag Grenade *(requires Pocket Ordinance)* | `G` |
| Interact (Extraction Beacon / Supply Crates) | `E` |
| Sprint | `Left Shift` (while moving forward) |
| Jump | `Space` |
| Pause / Settings / Save Data / Debug Summon Bus / Abort to Hub | `Esc` (`ui_cancel`) |
| Return to Safe Hub (on Debrief Screen) | `Enter` or click **Return to Safe Hub** |

## Skull Scraps & Extraction Multiplier

- **Run Backpack Loot**: Earned live during a run (`8` per kill, `+4` headshot bonus, `+20` per survival minute, `+60` for completing the Primary Extraction Beacon).
- **Safe Extraction**: Multiplies Run Backpack Loot by **`1.5x`**, banks it into your Hub balance, and writes immediately to `user://savegame.json`.
- **Death / Missed Bus**: Unbanked Run Backpack Loot is lost; permanent Hub meta-upgrades and banked Skull Scraps remain intact.

## Downloading `ZombiesPC.exe` from GitHub Actions

Every push to `main` (and any manual trigger via **Run workflow**) builds a single standalone 64-bit Windows executable with **Embed PCK** enabled:

1. Open this repository on GitHub and click the **Actions** tab.
2. Select the **Build Windows Standalone (.exe)** workflow on the left.
3. Click the latest successful workflow run and download **`zombies-pc-m3-windows`**.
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
scripts/
  zone_generator.gd             # Milestone 3: 5x5 modular district generator, obstacles, beacon, crates, navmesh
  director.gd                   # Milestone 3: Time/state zombie director, LOS-concealed spawning & threat meter
  bus_extraction.gd             # Milestone 3: Fortified extraction bus, road pathing, 60s evac & Area3D interior hold
  core/
    game_controller.gd          # Root state controller: Hub, Deploy Transition, Procedural Run, Extraction Debrief
    game_settings.gd            # Autoload: sensitivity, FOV, master audio settings
    input_helper.gd             # Input map validation, mouse capture & pause helpers
    mesh_builder.gd             # Procedural flat-shaded low-poly mesh & material helpers
    wave_manager.gd             # Legacy Milestone 1 wave director (retained)
  hub/
    HubWorld.gd                 # Safe-zone 3D depot yard, barrel fire, garage, string lights
    SkullMerchant.gd            # Articulated hooded Skull Mask Merchant NPC & 3m trigger
    ExtractionBus.gd            # Fortified parked Hub departure transit bus (cowcatcher & window grates)
  progression/
    MetaProgression.gd          # Autoload: Skull Scraps, 5 permanent upgrades, 1.5x extraction banking
    SaveManager.gd              # Autoload: user://savegame.json persistence & Base64 Export/Import validator
  player/
    player_controller.gd        # FPS movement, safe-zone holstering, upgraded HP, extraction ride-out safety
  weapons/
    weapon_base.gd              # Extensible hitscan weapon base with meta upgrade scaling
    starter_pistol.gd           # Procedural 3D Kestrel 9mm starter pistol viewmodel
    heavy_revolver.gd           # Procedural 3D Vulture .44 unlockable heavy revolver viewmodel
    frag_grenade.gd             # Low-poly physics Frag Grenade with fuse blink & radial blast damage
  enemies/
    zombie_hitbox.gd            # Dedicated Head / Body hitbox Area3D
    zombie_enemy.gd             # Articulated zombie, navmesh avoidance, melee & death anim
  world/
    test_arena.gd               # Legacy Milestone 1 arena (retained)
  audio/
    audio_manager.gd            # Autoload: procedural AudioStreamGenerator SFX synth (M1 + M2 + M3 SFX)
  ui/
    crosshair_overlay.gd        # Dynamic spread crosshair & body/headshot hitmarkers
    game_hud.gd                 # Hub/Combat HUD, deploy fade, 3D waypoints, threat bar, hold meter & debrief
    MerchantUI.gd               # Skull Mask Merchant upgrade shop & starter weapon selector modal
    SaveDataUI.gd               # Save Export/Import modal with clipboard copy & validation feedback
.github/
  workflows/
    build-windows.yml           # Automated Godot 4.7.2 Windows single-file .exe build
```
