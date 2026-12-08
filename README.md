# ZombiesPC — Milestone 2 (Hub World, Skull Merchant, Meta-Progression & Persistent Save System)

Standalone 3D low-poly Call of Duty Zombies-style PC game built in **Godot 4.7.2 (Standard GDScript)** with a **code-first, zero-external-assets** architecture. All 3D meshes, flat-shaded materials, lighting, UI, and sound effects (`AudioStreamGenerator`) are generated procedurally in GDScript.

## Implemented Milestones

### Milestone 1 — Core 3D FPS Combat Sandbox
- **Enclosed Low-Poly Test Arena (`52x52`)**: Industrial dusk yard with perimeter walls, crates, concrete pillars, jersey barriers, moody fog/lighting, perimeter breach spawn bays, and a runtime-baked `NavigationRegion3D`.
- **FPS Controls & Pause Menu**: Captured mouse look, WASD movement, Shift sprint with FOV boost, Space jump, R reload, and `Esc` pause menu with mouse sensitivity slider, master audio toggle, and volume slider.
- **Starter Pistol (`Kestrel 9mm`)**: Procedural 3D low-poly viewmodel with movement bob, mouse sway, recoil kickback, reciprocating slide, animated magazine reload, muzzle flash, tracer beams, 12-round magazine, and 96-round base reserve pool.
- **Articulated Low-Poly Zombies & Escalating Waves**: Separate Head (`2.5x` headshot multiplier, highlighted hitmarker, headshot ping) and Body hitboxes, `NavigationAgent3D` obstacle avoidance, hit flash feedback, melee attacks with cooldowns, and intermissions between escalating waves.

### Milestone 2 — Hub World, Skull Merchant, Meta-Progression & Save System
- **3D Safe-Zone Hub World (`Extraction Depot`)**: Peaceful enclosed depot/junkyard with a garage bay, warm flickering barrel fire with rising sparks, ambient overhead string/work lights, and a misty night sky. Weapons are holstered and firing is disabled inside the Hub.
- **Skull Mask Merchant NPC**: Articulated low-poly hooded merchant wearing a prominent white skull mask with glowing eye sockets behind a lantern-lit trade counter. Approaching within 3 meters shows `[E] Talk to Skull Merchant` and plays a low-pitch procedural synth chime on interaction.
- **Meta-Progression Upgrade Tree**: Players earn **Skull Scraps** at the end of combat runs (based on zombie kills, headshots, and waves cleared) and spend them on permanent starter upgrades applied to every future run. A `[DEBUG] +500 SCRAPS` button is also available inside the Merchant and Hub Pause menus for Milestone 2 testing.
- **Parked Extraction Bus Run Launcher**: Low-poly transit bus parked on the north yard apron with glowing interior windows, headlight beams, and diesel idle vibration. Stepping into the boarding door zone prompts `[E] Board Bus to Start Run`, transitioning directly into the Milestone 1 combat arena with your current meta-loadout applied.
- **Persistent Save System with Base64 Export/Import**: Automatically persists progression to `user://savegame.json` on every upgrade purchase, weapon switch, or completed run, and loads automatically on boot. Includes full Base64/JSON string Export (with Copy to Clipboard) and strict Import validation (schema, bounds, and SHA-256 checksum verification).
- **Hub -> Run -> Game Over -> Hub Loop**: Booting defaults to the Hub. Dying in the combat arena calculates earned Skull Scraps, saves automatically, and presents a **Return to Hub** summary screen so you can spend Scraps, adjust starter loadouts, and board the Extraction Bus again.

## Controls

### Hub World Controls
| Action | Input |
| --- | --- |
| Move | `W` `A` `S` `D` (or Arrow Keys) |
| Look | Mouse |
| Sprint | `Left Shift` (while moving forward) |
| Jump | `Space` |
| Interact (Skull Merchant / Extraction Bus) | `E` |
| Hub Menu (Settings, Save Export/Import, Debug Scraps) | `Esc` (`ui_cancel`) |

### Combat Arena Controls
| Action | Input |
| --- | --- |
| Move | `W` `A` `S` `D` (or Arrow Keys) |
| Look | Mouse |
| Fire | Left Mouse Button |
| Reload | `R` |
| Throw Frag Grenade *(requires Pocket Ordinance)* | `G` |
| Sprint | `Left Shift` (while moving forward) |
| Jump | `Space` |
| Pause / Settings / Save Data / Return to Hub | `Esc` (`ui_cancel`) |
| Return to Hub (on Game Over) | `Enter` or click **Return to Hub** |

## Skull Mask Merchant — Meta-Progression Upgrades

All upgrades purchased from the Skull Mask Merchant apply permanently to every future run:

| Upgrade | Max Tier | Effect | Scrap Costs per Tier |
| --- | --- | --- | --- |
| **Toughness (HP)** | 5 | Increases starting max health from `100 HP` up to `200 HP` (`+20 HP` per tier). | `75 / 140 / 220 / 320 / 450` |
| **Ammo Hoarder** | 3 | Increases starting sidearm reserve capacity (Pistol: `96 -> 144 -> 192 -> 240`; Revolver: `48 -> 72 -> 96 -> 120`). | `80 / 160 / 260` |
| **Quick Fingers** | 3 | Passive starting reload speed bonus (`+10% / +20% / +30%`). | `90 / 180 / 300` |
| **Pocket Ordinance** | 3 | Start every run with `1` to `3` low-poly Frag Grenades (`[G]` to throw; timed blast damages nearby zombies). | `100 / 190 / 310` |
| **Starter Arsenal: Vulture .44** | 1 | Unlocks the **Vulture .44 Heavy Revolver** (`6-shot` cylinder, `82` base damage / `205` headshot, slower fire rate) so you can freely switch between it and the **Kestrel 9mm** (`12-shot` pistol) before boarding the bus. | `220` |

**Skull Scraps Formula (awarded at Run End):** `8` per kill + `4` bonus per headshot + `25` per wave cleared.

## Using Save Export & Import

Your profile automatically saves to `user://savegame.json` whenever upgrades change or a run finishes, and loads automatically on boot. To back up or transfer your profile across machines:

1. Press **`Esc`** in the Hub (or Pause menu during a run) and click **`SAVE DATA (EXPORT / IMPORT)`**.
2. **To Export**:
   - Your current profile (Skull Scraps, upgrade tiers, selected sidearm, lifetime stats, and SHA-256 integrity checksum) is displayed as a compact Base64 string in the **Export Save Code** box.
   - Click **`COPY TO CLIPBOARD`** (or select and copy the text manually) and save the code somewhere safe.
3. **To Import**:
   - Paste an exported Base64 string into the **Import Save Code** box (or click **`PASTE FROM CLIPBOARD`**).
   - Click **`VALIDATE & IMPORT SAVE`**.
   - The validator decodes the Base64 payload, checks the JSON schema, version number, currency/tier bounds, weapon unlock consistency, and SHA-256 checksum.
   - Corrupted or tampered strings are safely rejected with a red **`Invalid save string`** error without altering your current profile.
   - Valid strings overwrite your local profile, immediately update all UI counters, play a confirmation chime, and persist to `user://savegame.json`.
4. **Resetting Profile (for testing)**: Click **`RESET PROFILE TO 0`** twice to wipe local scraps and upgrades back to Tier 0.

## Downloading `ZombiesPC.exe` from GitHub Actions

Every push to `main` (and any manual trigger via **Run workflow**) builds a single standalone 64-bit Windows executable with **Embed PCK** enabled (no `.pck` file needed alongside it):

1. Open this repository on GitHub and click the **Actions** tab.
2. Select the **Build Windows Standalone (.exe)** workflow on the left.
3. Click the latest successful workflow run.
4. Scroll down to the **Artifacts** section and download **`zombies-pc-m2-windows`**.
5. Unzip the downloaded archive and double-click **`ZombiesPC.exe`** to play.

> **Note:** On first launch, Windows SmartScreen may show an "Unknown publisher" prompt for unsigned builds — click **More info** -> **Run anyway**.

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
  core/
    game_controller.gd          # Root state controller: Hub, Merchant, Save UI, Bus -> Combat -> Hub loop
    game_settings.gd            # Autoload: sensitivity, FOV, master audio settings
    input_helper.gd             # Input map validation, mouse capture & pause helpers
    mesh_builder.gd             # Procedural flat-shaded low-poly mesh & material helpers
    wave_manager.gd             # Escalating zombie wave director & spawn selection
  hub/
    HubWorld.gd                 # Safe-zone 3D depot yard, barrel fire, garage, string lights
    SkullMerchant.gd            # Articulated hooded Skull Mask Merchant NPC & 3m trigger
    ExtractionBus.gd            # Low-poly parked transit bus with headlights, interior glow & entry zone
  progression/
    MetaProgression.gd          # Autoload: Skull Scraps, 5 permanent upgrades, effective run loadout
    SaveManager.gd              # Autoload: user://savegame.json persistence & Base64 Export/Import validator
  player/
    player_controller.gd        # FPS movement, safe-zone holstering, upgraded HP, Frag Grenade throwing
  weapons/
    weapon_base.gd              # Extensible hitscan weapon base with meta upgrade scaling
    starter_pistol.gd           # Procedural 3D Kestrel 9mm starter pistol viewmodel
    heavy_revolver.gd           # Procedural 3D Vulture .44 unlockable heavy revolver viewmodel
    frag_grenade.gd             # Low-poly physics Frag Grenade with fuse blink & radial blast damage
  enemies/
    zombie_hitbox.gd            # Dedicated Head / Body hitbox Area3D
    zombie_enemy.gd             # Articulated zombie, navmesh avoidance, melee & death anim
  world/
    test_arena.gd               # 52x52 low-poly combat arena, lighting/fog, spawn bays, navmesh
  audio/
    audio_manager.gd            # Autoload: procedural AudioStreamGenerator SFX synth (M1 + M2 SFX)
  ui/
    crosshair_overlay.gd        # Dynamic spread crosshair & body/headshot hitmarkers
    game_hud.gd                 # Hub/Combat HUD, interaction prompts, pause menu & game over summary
    MerchantUI.gd               # Skull Mask Merchant upgrade shop & starter weapon selector modal
    SaveDataUI.gd               # Save Export/Import modal with clipboard copy & validation feedback
.github/
  workflows/
    build-windows.yml           # Automated Godot 4.7.2 Windows single-file .exe build
```
