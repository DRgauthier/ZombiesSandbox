# ZombiesPC — Milestone 5 (Multiplayer Networking, Dedicated Home Server, Lobby & Revive)

Standalone 3D low-poly roguelike zombies shooter built in **Godot 4.7.2 (Standard GDScript)** with a **code-first, zero-external-assets** architecture. All 3D meshes, flat-shaded materials, procedural Pack-a-Punch camo shaders, modular urban districts, lighting, UI, and sound effects (`AudioStreamGenerator`) are generated procedurally in GDScript — with **zero third-party binary dependencies**.

## Implemented Milestones

### Milestone 1 — Core 3D FPS Combat Sandbox
- **FPS Controls & Pause Menu**: Captured mouse look, WASD movement, Shift sprint with FOV boost, Space jump, Ctrl/C crouch, R reload, and `Esc` pause menu with mouse sensitivity slider, master audio toggle, and volume slider.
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

### Milestone 5 — Multiplayer Networking, Dedicated Home Server, Lobby & Revive
- **Dedicated Home Server Mode (Windows & Linux Headless Binaries)**:
  - Run a lightweight, GPU-free `ZombiesPC_Server` executable (`ZombiesPC_Server.exe` on Windows or `ZombiesPC_Server.x86_64` on Linux) on your home server PC using `server/start_server.bat` or `server/start_server.sh` (configured via `server/server_config.json` or CLI flags `--port`, `--max-players`, `--name`, `--auto-start`).
  - Supports 1–4 players on UDP Port `7777` with automatic 1 Hz LAN discovery broadcasts (`PacketPeerUDP` on UDP `7778`), dynamic `[LEADER]` promotion for the first connected human player, zero ghost host avatar, and automatic standby/reset when the last player disconnects.
- **Network Manager & Non-Blocking UPnP (`scripts/network_manager.gd`)**:
  - Autoload singleton managing `ENetMultiplayerPeer`, peer connection lifecycle (`peer_connected`, `peer_disconnected`, `server_disconnected`), saved callsign & server address preferences (`user://network_prefs.json`), ping telemetry, and squad ready state.
  - Threaded background `UPNP` discovery (`upnp.discover()`) and UDP `7777` port mapping (`upnp.add_port_mapping(7777, 7777, "ZombiesPC", "UDP")`) when hosting locally without freezing the UI thread, exposing live status (`"UPnP: Active (Port 7777 Open)"` or `"UPnP: Unavailable (Manual Forward Required)"`).
- **Dedicated-Server-First Multiplayer Lobby UI (`scenes/lobby_menu.tscn`, `scripts/ui/lobby_menu.gd`)**:
  - Accessible via **`[M]`** in the Safe Hub or the Hub Menu (**Multiplayer Lobby [M]**).
  - Features a saved Server Address box (`IP`, `IP:Port`, or DDNS hostname) with inline validation errors, a live **Discover LAN Games** browser tagging `[DEDICATED]` and `[HOST]` lobbies, an optional **Host Locally** fallback card showing local LAN IP, port, UPnP status, and slot count (`1–4`), a connected squad roster with `[HOST]`/`[LEADER]` badges, ping readouts, and **Ready Up** checkboxes, plus a **Start Deployment** button exclusive to the Host or Dedicated Lobby Leader (unlocked once all connected players are ready).
- **In-Game Connection Guide Modal (`scenes/connection_guide_dialog.tscn`, `scripts/ui/connection_guide_dialog.gd`)**:
  - Accessible from the **"Connection Guide / Help (?)"** button in the Lobby Menu with 3 clear tabs:
    1. **Dedicated Home Server** — step-by-step Windows/Linux home server setup, static LAN IP, and one-time UDP `7777` router forward.
    2. **Local LAN / Same Household** — live auto-detected Local LAN IP (`IP.get_local_addresses()`) with Copy button, LAN discovery instructions, and zero-router-setup note.
    3. **External Internet (Direct P2P)** — live UPnP mapping status, external address copy button, manual UDP `7777` router port-forwarding fallback, and `ZombiesPC.exe` Windows Defender Firewall guidance.
- **Player, Zombie, Combat & World Synchronization**:
  - `PlayerSpawner` (`MultiplayerSpawner`) + ~25 Hz `MultiplayerSynchronizer` on `scenes/player.tscn` syncing global position, yaw, remote head pitch, animation state (`idle`, `walk`, `sprint`, `crouch`, `fire`, `reload`, `downed`, `dead`), health, and downed/revive state, with per-peer authority (`set_multiplayer_authority(peer_id)`) and disabled cameras/audio listeners/personal HUDs on remote players.
  - Client-immediate gunfire VFX/SFX/recoil paired with server-authoritative `@rpc("any_peer", "call_local", "reliable")` hit validation (`rpc_validate_shot`, `rpc_validate_melee`, `rpc_throw_grenade`).
  - Server-authoritative zombie AI, spawning (`director.gd`), pathfinding, and health pools replicated via `MultiplayerSynchronizer` on `scenes/zombie.tscn`, dynamically targeting the nearest standing player (including non-host clients).
  - Server-validated interactable RPCs for Wall Buys, Mystery Box, Pack-a-Punch, Beacons, Supply Crates, and Bus Extraction preventing double-buys and deducting per-peer points (`EconomyManager.peer_points`).
- **Downed & Revive Mechanic (`scripts/revive_system.gd`)**:
  - Reaching `0 HP` in co-op drops a survivor into a low-camera downed crawl state with a **45-second bleedout timer** and a 3D teammate rescue waypoint.
  - Teammates hold **`[F]`** within range for **3 seconds** to revive the downed player at **50% HP**.
  - A **Total Party Wipe** (all players downed or bled out) applies run loss penalties and returns the entire squad cleanly to the Safe Hub.

## Controls

### Hub World Controls
| Action | Input |
| --- | --- |
| Move | `W` `A` `S` `D` (or Arrow Keys) |
| Look | Mouse |
| Sprint | `Left Shift` (while moving forward) |
| Crouch | `Left Ctrl` or `C` |
| Jump | `Space` |
| Interact (Skull Merchant / Fortified Transit Bus) | `E` or `F` |
| Multiplayer Lobby (Connect / LAN Browser / Host / Connection Guide) | `M` |
| Hub Menu (Multiplayer Lobby, Settings, Save Export/Import, Debug Scraps) | `Esc` (`ui_cancel`) |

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
| Revive Downed Teammate (Hold 3s nearby) | Hold `F` |
| Sprint | `Left Shift` (while moving forward) |
| Crouch | `Left Ctrl` or `C` |
| Jump | `Space` |
| Pause / Settings / Save Data / Debug Tools / Abort to Hub | `Esc` (`ui_cancel`) |
| Return to Safe Hub (on Debrief Screen) | `Enter` or click **Return to Safe Hub** |

## Economy: Run Points vs. Persistent Skull Scraps

- **In-Round Points (Session Only, Tracked Per Player)**: Used exclusively inside a combat district to buy Wall Weapons (`500–1,500`), Ammo Refills (`50%` weapon cost), Mystery Box rolls (`950`), Pack-a-Punch upgrades (`5,000`), and Elemental Re-Packs (`2,500`). Resets on each new run.
- **Persistent Skull Scraps (Meta-Progression)**: Earned live during a run (`8` per kill, `+4` headshot bonus, `+20` per survival minute, `+60` for completing the Primary Extraction Beacon). Safe extraction via Bus multiplies Backpack Loot by **`1.5x`** and saves permanently to `user://savegame.json`.

## Downloading Game & Dedicated Server Builds from GitHub Actions

Every push to `main` (and any manual trigger via **Run workflow**) builds three standalone packages with **Embed PCK** enabled:

1. Open this repository on GitHub and click the **Actions** tab.
2. Select the **Build Windows Client & Dedicated Servers** workflow on the left.
3. Click the latest successful workflow run and download the artifacts you need:
   - **`zombies-pc-m5-windows-client`** — Unzip and run **`ZombiesPC.exe`** on your gaming PC.
   - **`zombies-pc-m5-server-windows`** — Unzip on a Windows home server PC and run **`start_server.bat`** (wraps `ZombiesPC_Server.exe --headless`).
   - **`zombies-pc-m5-server-linux`** — Unzip on a Linux home server PC and run **`./start_server.sh`** (wraps `ZombiesPC_Server.x86_64 --headless`).
4. See [`server/README_SERVER.md`](server/README_SERVER.md) for home server firewall, router UDP `7777` forwarding, and `server_config.json` details.

## Running Locally in Godot 4.7.2

1. Install **Godot 4.7.2 (Standard)** from [godotengine.org](https://godotengine.org/download/archive/4.7.2-stable/).
2. Open `project.godot` in Godot and press **F5** to play `scenes/main.tscn`.
3. To test a local headless dedicated server directly from the Godot CLI:
   ```bash
   godot --headless --path . scenes/dedicated_server.tscn -- --dedicated --port=7777 --max-players=4
   ```

## Project Structure

```text
project.godot
export_presets.cfg              # Presets: Windows Desktop, Windows Dedicated Server, Linux Dedicated Server
server/
  start_server.bat              # Windows Dedicated Home Server launcher
  start_server.sh               # Linux Dedicated Home Server launcher
  server_config.json            # Default server name, UDP port (7777), max players (4), auto-start
  README_SERVER.md              # Dedicated Home Server setup, firewall & router port-forward guide
scenes/
  main.tscn                     # Main client entry scene pointing to GameController
  dedicated_server.tscn         # Headless Dedicated Home Server bootstrap scene
  player.tscn                   # Replicated 3D player prefab with MultiplayerSynchronizer
  zombie.tscn                   # Replicated 3D zombie prefab with MultiplayerSynchronizer
  lobby_menu.tscn               # Dedicated-Server-first Multiplayer Lobby & Local Host UI
  connection_guide_dialog.tscn  # 3-tab In-Game Connection Guide modal (Server / LAN / Internet)
  wall_buy.tscn                 # Interactive chalk-outline Wall Buy scene
  mystery_box.tscn              # Mystery Box chest with blue sky beam
  pack_a_punch.tscn             # Pack-a-Punch upgrade & elemental re-pack kiosk
scripts/
  network_manager.gd            # Autoload: ENetMultiplayerPeer, threaded UPnP, LAN broadcast, Dedicated Server state
  dedicated_server.gd           # Headless dedicated server CLI/config bootstrap & console monitor
  player_spawner.gd             # MultiplayerSpawner subclass for peer-owned player instantiation
  revive_system.gd              # 45s bleedout downed state, 3s hold-[F] revive (50% HP) & party wipe
  economy_manager.gd            # Autoload: Per-peer authoritative Points currency & scoring engine
  wall_buy.gd                   # Server-validated chalk wall weapon & half-cost ammo buy
  mystery_box.gd                # Server-validated Mystery Box rolls, 4s cycle, 10s claim & Teddy Bear move
  pack_a_punch.gd               # Server-validated 5000-pt Tier 1 forge & 2500-pt elemental re-pack machine
  zone_generator.gd             # Procedural 5x5 district generator, synced crates/beacon & navmesh
  director.gd                   # Host-authoritative zombie director, multi-player LOS spawning & threat RPC
  bus_extraction.gd             # Fortified extraction bus, multi-player cabin boarding & RPC sync
  core/
    game_controller.gd          # Root state controller: Solo, Listen-Host, Client & Dedicated Server orchestration
    game_settings.gd            # Autoload: sensitivity, FOV, master audio settings
    input_helper.gd             # Input map validation ([E]/[F], [M] lobby, crouch, melee, weapon slots)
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
    player_controller.gd        # FPS + 3rd-person replicated rig, authority, 25 Hz sync, crouch, downed crawl
  weapons/
    weapon_base.gd              # Hitscan/shotgun/Wonder Weapon base, client-immediate FX + server shot RPC
    weapon_catalog.gd           # 13-weapon catalog, Mystery Box weights, display meshes & chalk silhouettes
    procedural_weapon.gd        # Data-driven low-poly FPS viewmodels for Wall/Box/Wonder weapons
    starter_pistol.gd           # Kestrel 9mm -> MUSTANG & SALLY
    heavy_revolver.gd           # Vulture .44 -> OLD FAITHFUL
    frag_grenade.gd             # Low-poly physics Frag Grenade with fuse blink & radial blast damage
  enemies/
    zombie_hitbox.gd            # Dedicated Head / Body hitbox Area3D
    zombie_enemy.gd             # Server-authoritative zombie AI targeting nearest standing peer + sync proxy
  world/
    test_arena.gd               # Legacy Milestone 1 arena (retained)
  audio/
    audio_manager.gd            # Autoload: procedural AudioStreamGenerator SFX synth (M1–M5 SFX)
  ui/
    crosshair_overlay.gd        # Dynamic spread crosshair & body/headshot hitmarkers
    game_hud.gd                 # Points, pop-ups, 2-slot HUD, squad roster, bleedout/revive bars & waypoints
    lobby_menu.gd               # Dedicated-Server-first Lobby UI, LAN browser, Host Locally & Ready roster
    connection_guide_dialog.gd  # 3-tab In-Game Connection Guide modal with live LAN IP & UPnP status
    MerchantUI.gd               # Skull Mask Merchant upgrade shop & starter weapon selector modal
    SaveDataUI.gd               # Save Export/Import modal with clipboard copy & validation feedback
.github/
  workflows/
    build-windows.yml           # Automated Godot 4.7.2 Windows Client + Windows & Linux Dedicated Server builds
```
