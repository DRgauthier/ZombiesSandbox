# ZombiesPC — Milestone 1 (3D Low-Poly Zombies FPS Sandbox)

Standalone 3D low-poly Call of Duty Zombies-style PC combat sandbox built in **Godot 4.7.2 (Standard GDScript)** with a **code-first, zero-external-assets** architecture. All 3D meshes, flat-shaded materials, lighting, UI, and sound effects (`AudioStreamGenerator`) are generated procedurally in GDScript.

## Milestone 1 Scope
- **Enclosed Low-Poly Test Arena (`52x52`)**: Industrial dusk yard with perimeter walls, crates, concrete pillars, jersey barriers, moody fog/lighting, perimeter breach spawn bays, and a runtime-baked `NavigationRegion3D`.
- **FPS Controls & Pause Menu**: Captured mouse look, WASD movement, Shift sprint with FOV boost, Space jump, R reload, and `Esc` pause menu with mouse sensitivity slider, master audio toggle, and volume slider.
- **Starter Pistol (`Kestrel 9mm`)**: Procedural 3D low-poly viewmodel with movement bob, mouse sway, recoil kickback, reciprocating slide, animated magazine reload, muzzle flash, tracer beams, 12-round magazine, and 96-round reserve pool.
- **Articulated Low-Poly Zombies & Escalating Waves**: Separate Head (`2.5x` headshot multiplier, highlighted hitmarker, headshot ping) and Body hitboxes, `NavigationAgent3D` obstacle avoidance, hit flash feedback, melee attacks with cooldowns, and intermissions between escalating waves.
- **HUD & Instant Restart Loop**: Health bar with delayed out-of-combat regen and damage vignette, `Mag / Reserve` ammo readout, wave & zombie remaining counters, kill/headshot tracking, dynamic crosshair & hitmarkers, and Game Over summary screen with instant Restart.

## Controls

| Action | Input |
| --- | --- |
| Move | `W` `A` `S` `D` (or Arrow Keys) |
| Look | Mouse |
| Fire | Left Mouse Button |
| Reload | `R` |
| Sprint | `Left Shift` (while moving forward) |
| Jump | `Space` |
| Pause / Settings | `Esc` (`ui_cancel`) |
| Instant Restart (on Game Over) | `R`, `Enter`, or click **Restart Immediately** |

## Downloading `ZombiesPC.exe` from GitHub Actions

Every push to `main` (and any manual trigger via **Run workflow**) builds a single standalone 64-bit Windows executable with **Embed PCK** enabled (no `.pck` file needed alongside it):

1. Open this repository on GitHub and click the **Actions** tab.
2. Select the **Build Windows Standalone (.exe)** workflow on the left.
3. Click the latest successful workflow run.
4. Scroll down to the **Artifacts** section and download **`zombies-pc-m1-windows`**.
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
    game_controller.gd          # Root state controller, pause & restart orchestration
    game_settings.gd            # Autoload: sensitivity, FOV, master audio settings
    input_helper.gd             # Input map validation, mouse capture & pause helpers
    mesh_builder.gd             # Procedural flat-shaded low-poly mesh & material helpers
    wave_manager.gd             # Escalating zombie wave director & spawn selection
  player/
    player_controller.gd        # FPS movement, sprint FOV, health/regen, viewmodel rig
  weapons/
    weapon_base.gd              # Extensible hitscan weapon base (tracers, recoil, reload)
    starter_pistol.gd           # Procedural 3D Kestrel 9mm starter pistol viewmodel
  enemies/
    zombie_hitbox.gd            # Dedicated Head / Body hitbox Area3D
    zombie_enemy.gd             # Articulated zombie, navmesh avoidance, melee & death anim
  world/
    test_arena.gd               # 52x52 low-poly arena, lighting/fog, spawn bays, navmesh
  audio/
    audio_manager.gd            # Autoload: procedural AudioStreamGenerator SFX synth
  ui/
    crosshair_overlay.gd        # Dynamic spread crosshair & body/headshot hitmarkers
    game_hud.gd                 # HUD, pause settings menu, and game over summary
.github/
  workflows/
    build-windows.yml           # Automated Godot 4.7.2 Windows single-file .exe build
```
