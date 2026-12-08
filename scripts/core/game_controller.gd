class_name GameController
extends Node3D

## Root Milestone 5 game state controller (attached to scenes/main.tscn).
## Orchestrates the Safe Hub (HubWorld, SkullMerchant, Fortified ExtractionBus),
## Multiplayer Lobby & Connection Guide, PlayerSpawner & Zombie MultiplayerSpawner,
## Hub-to-Zone Deployment Transition, Procedural Modular District (ZoneGenerator),
## Dynamic Threat Spawner (Director), Fortified Transit Bus Extraction (BusExtraction),
## Server-Authoritative Combat Validation RPCs, Downed & Revive System, SaveDataUI, and GameHUD.

enum GameState {
	HUB,
	MERCHANT_UI,
	LOBBY_UI,
	DEPLOYING,
	COMBAT,
	PAUSED,
	SAVE_UI,
	GAME_OVER,
}

const LOBBY_MENU_SCENE: PackedScene = preload("res://scenes/lobby_menu.tscn")
const ZOMBIE_SCENE_PATH: String = "res://scenes/zombie.tscn"

const SCAVENGE_PISTOL_AMMO: int = 16
const SCAVENGE_REVOLVER_AMMO: int = 8
const CRATE_PISTOL_AMMO: int = 36
const CRATE_REVOLVER_AMMO: int = 18
const CRATE_HEAL_AMOUNT: float = 30.0
const PARTY_WIPE_RETURN_DELAY: float = 3.5

var state: GameState = GameState.HUB
var total_kills: int = 0
var total_headshots: int = 0
var backpack_scraps: int = 0
var active_zone_seed: int = 0
var active_district_name: String = ""
var force_dedicated_server_mode: bool = false

var _active_world_mode: GameState = GameState.HUB
var _active_interaction: Dictionary = {}
var _survival_minutes_awarded: int = 0
var _beacon_progress: float = 0.0
var _wipe_auto_return_timer: float = -1.0
var _auto_start_seconds: float = 3.0
var _auto_start_timer: float = -1.0

# Deployment transition state machine
var _deploy_timer: float = 0.0
var _deploy_world_built: bool = false
var _deploy_seed_override: int = -1
var _deploy_loadout_cache: Dictionary = {}
var _deploy_loadout_summary: String = ""

var _gameplay_world: Node3D
var _world_container: Node3D
var _players_container: Node3D
var _player_spawner: PlayerSpawner
var _enemy_container: Node3D
var _zombie_spawner: MultiplayerSpawner
var _projectile_container: Node3D
var _hub_world: HubWorld
var _zone: ZoneGenerator
var _bus_extraction: BusExtraction
var _director: Director
var _revive_system: ReviveSystem
var _player: PlayerController
var _hud: GameHUD
var _merchant_ui: MerchantUI
var _save_data_ui: SaveDataUI
var _lobby_menu: LobbyMenu
var _bound_weapon: WeaponBase


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	InputHelper.ensure_input_actions()

	_build_scene_hierarchy()
	_wire_signals()

	if force_dedicated_server_mode or DedicatedServer.should_auto_start():
		start_dedicated_server_mode(DedicatedServer.parse_server_config())
	else:
		enter_hub()


## Initializes this instance as a pure Headless Dedicated Home Server (no local Peer 1 player avatar).
func start_dedicated_server_mode(cfg: Dictionary = {}) -> Dictionary:
	var port: int = int(cfg.get("port", NetworkManager.DEFAULT_PORT))
	var slots: int = int(cfg.get("max_players", NetworkManager.MAX_PLAYERS))
	var srv_name: String = String(cfg.get("server_name", "ZombiesPC Home Server"))
	var use_upnp: bool = bool(cfg.get("enable_upnp", false))
	_auto_start_seconds = maxf(0.0, float(cfg.get("auto_start_seconds", 3.0)))
	_auto_start_timer = -1.0

	_hud.visible = false
	_merchant_ui.visible = false
	_save_data_ui.visible = false
	if _lobby_menu != null:
		_lobby_menu.visible = false

	var res: Dictionary = NetworkManager.host_dedicated_server(port, slots, srv_name, use_upnp)
	if not bool(res.get("ok", false)):
		push_error("[SERVER] Failed to start dedicated server: %s" % String(res.get("error", "Unknown error")))
		return res

	enter_hub()
	print("============================================================")
	print("[SERVER] ZombiesPC Dedicated Server v0.5.0 ONLINE")
	print("[SERVER] Server Name : %s" % srv_name)
	print("[SERVER] Local LAN IP: %s:%d (UDP)" % [NetworkManager.get_local_lan_ip(), port])
	print("[SERVER] Max Players : %d" % slots)
	print("[SERVER] LAN Beacon  : Broadcasting on UDP %d" % NetworkManager.LAN_DISCOVERY_PORT)
	print("[SERVER] Auto-Deploy : %s" % (("All Ready -> %.0fs" % _auto_start_seconds) if _auto_start_seconds > 0.0 else "Manual (Lobby Leader)"))
	print("============================================================")
	return res


func _unhandled_input(event: InputEvent) -> void:
	if NetworkManager != null and NetworkManager.is_dedicated_server_host():
		return
	if event.is_action_pressed(&"ui_cancel"):
		match state:
			GameState.HUB, GameState.COMBAT:
				_set_paused(true)
				get_viewport().set_input_as_handled()
			GameState.PAUSED:
				_set_paused(false)
				get_viewport().set_input_as_handled()
			GameState.MERCHANT_UI:
				_merchant_ui.close()
				get_viewport().set_input_as_handled()
			GameState.SAVE_UI:
				_save_data_ui.close()
				get_viewport().set_input_as_handled()
			GameState.LOBBY_UI:
				if _lobby_menu != null and _lobby_menu.is_open():
					if _lobby_menu.get_connection_guide() != null and _lobby_menu.get_connection_guide().is_open():
						_lobby_menu.get_connection_guide().close()
					else:
						_lobby_menu.close()
				get_viewport().set_input_as_handled()
	elif state == GameState.HUB and event.is_action_pressed(&"lobby_menu"):
		_open_lobby_menu()
		get_viewport().set_input_as_handled()
	elif state == GameState.LOBBY_UI and event.is_action_pressed(&"lobby_menu"):
		if _lobby_menu != null and not (_lobby_menu.get_connection_guide() != null and _lobby_menu.get_connection_guide().is_open()):
			_lobby_menu.close()
			get_viewport().set_input_as_handled()
	elif state == GameState.HUB and event.is_action_pressed(&"interact"):
		if not _active_interaction.is_empty():
			var target: Object = _active_interaction.get("target")
			if target != null and is_instance_valid(target) and target.has_method("interact"):
				target.call("interact")
				get_viewport().set_input_as_handled()
	elif state == GameState.COMBAT and event.is_action_pressed(&"interact"):
		if _player != null and _player.is_standing() and not _active_interaction.is_empty():
			_handle_combat_interaction()
			get_viewport().set_input_as_handled()
	elif state == GameState.MERCHANT_UI and event.is_action_pressed(&"interact"):
		_merchant_ui.close()
		get_viewport().set_input_as_handled()
	elif state == GameState.GAME_OVER and event is InputEventKey:
		var key_ev := event as InputEventKey
		if key_ev.pressed and not key_ev.echo and (key_ev.keycode == KEY_ENTER or key_ev.keycode == KEY_KP_ENTER):
			_request_return_to_hub()
			get_viewport().set_input_as_handled()
	elif (state == GameState.HUB or state == GameState.COMBAT) and event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.pressed and not InputHelper.is_mouse_captured():
			InputHelper.capture_mouse()


func _process(delta: float) -> void:
	if state == GameState.DEPLOYING:
		_process_deploy_transition(delta)
		return

	if state == GameState.GAME_OVER and _wipe_auto_return_timer > 0.0:
		_wipe_auto_return_timer -= delta
		if _wipe_auto_return_timer <= 0.0:
			_wipe_auto_return_timer = -1.0
			if NetworkManager == null or not NetworkManager.is_multiplayer_active() or NetworkManager.is_host():
				_request_return_to_hub()

	# Dedicated server headless loop (no local player / HUD)
	if NetworkManager != null and NetworkManager.is_dedicated_server_host():
		_process_dedicated_server(delta)
		return

	if _hud != null and _player_spawner != null:
		_hud.update_squad_status(_player_spawner.get_all_players())

	if state == GameState.COMBAT and _player != null and is_instance_valid(_player) and _hud != null:
		var reloading: bool = _bound_weapon != null and is_instance_valid(_bound_weapon) and _bound_weapon.is_reloading
		_hud.update_crosshair(_player.get_crosshair_spread(), reloading)

		# Update Downed & Revive HUD + hold [F] revive check
		var hold_revive: bool = (Input.is_key_pressed(KEY_F) or Input.is_action_pressed(&"interact")) and InputHelper.is_mouse_captured()
		var revive_info: Dictionary = _revive_system.update_local_revive_hud_and_input(_player, hold_revive)
		_hud.update_revive_hud(revive_info, _player.get_camera())

		var rev_prompt: String = String(revive_info.get("prompt", ""))
		if not rev_prompt.is_empty():
			_active_interaction = {}
			_hud.set_interaction_prompt(rev_prompt)
		elif _player.is_standing() and _zone != null and is_instance_valid(_zone):
			_active_interaction = _zone.update_objectives(delta, _player.global_position, _player)
			_hud.set_interaction_prompt(String(_active_interaction.get("prompt", "")))
		else:
			_active_interaction = {}
			_hud.set_interaction_prompt("")

		_update_survival_rewards()
		_update_combat_hud_telemetry_and_waypoints()

	elif state == GameState.HUB and _hub_world != null and _player != null and is_instance_valid(_player) and _hud != null:
		_active_interaction = _hub_world.update_player_proximity(_player.global_position)
		_hud.set_interaction_prompt(String(_active_interaction.get("prompt", "")))


func _process_dedicated_server(delta: float) -> void:
	if state == GameState.HUB:
		if _auto_start_seconds > 0.0 and NetworkManager.players.size() > 0 and NetworkManager.are_all_players_ready():
			if _auto_start_timer < 0.0:
				_auto_start_timer = _auto_start_seconds
				print("[SERVER] All %d player(s) ready! Auto-deploying in %.1fs..." % [NetworkManager.players.size(), _auto_start_seconds])
			else:
				_auto_start_timer -= delta
				if _auto_start_timer <= 0.0:
					_auto_start_timer = -1.0
					NetworkManager.request_start_deployment(-1)
		else:
			_auto_start_timer = -1.0
	elif state == GameState.COMBAT and _zone != null and is_instance_valid(_zone):
		# Keep beacon charging synced on dedicated server relative to closest standing player
		var best_pos: Vector3 = Vector3(9999.0, 0.0, 9999.0)
		var bpos: Vector3 = _zone.get_beacon_position()
		var best_d2: float = INF
		for p in _player_spawner.get_all_players():
			if p.is_standing():
				var d2: float = p.global_position.distance_squared_to(bpos)
				if d2 < best_d2:
					best_d2 = d2
					best_pos = p.global_position
		_zone.update_objectives(delta, best_pos, null)


func enter_hub() -> void:
	_wipe_auto_return_timer = -1.0
	_auto_start_timer = -1.0
	_director.stop_run()
	_director.clear_all_enemies()
	_revive_system.stop_for_hub()
	_clear_projectiles()
	_clear_active_world()
	EconomyManager.clear_for_hub()

	_hub_world = HubWorld.new()
	_hub_world.name = "HubWorld"
	_world_container.add_child(_hub_world)

	var merchant: SkullMerchant = _hub_world.get_merchant()
	if merchant != null:
		merchant.interacted.connect(_open_merchant_ui)
	var bus: ExtractionBus = _hub_world.get_extraction_bus()
	if bus != null:
		bus.board_requested.connect(_on_hub_bus_board_requested)

	_active_interaction = {}
	state = GameState.HUB
	_active_world_mode = GameState.HUB

	_merchant_ui.visible = false
	_save_data_ui.visible = false
	if _lobby_menu != null:
		_lobby_menu.visible = false
	_hud.hide_deploy_transition()
	_hud.set_modal_active(false)
	_hud.set_pause_visible(false)
	_hud.set_run_debrief_visible(false)
	_hud.set_mode(GameHUD.HUDMode.HUB)
	_hud.refresh_hub_profile()

	_set_pause_mode_safe(false)

	var hub_spawn: Transform3D = _hub_world.get_player_spawn_transform()
	_player_spawner.set_spawn_context(hub_spawn, true)
	if NetworkManager != null and NetworkManager.is_dedicated_server_host():
		_hud.visible = false
		for pid in NetworkManager.players.keys():
			_player_spawner.spawn_player_for_peer(int(pid))
		_player_spawner.reposition_all_players(hub_spawn, true)
		return

	if NetworkManager == null or not NetworkManager.is_multiplayer_active():
		if _player == null or not is_instance_valid(_player):
			var p: PlayerController = _player_spawner.spawn_player_for_peer(1, hub_spawn, true)
			_bind_local_player(p)
		_player.reset_for_hub(hub_spawn)
	elif NetworkManager.is_host():
		for pid in NetworkManager.players.keys():
			_player_spawner.spawn_player_for_peer(int(pid))
		_player_spawner.reposition_all_players(hub_spawn, true)
	else:
		var local_p: PlayerController = _player_spawner.get_local_player()
		if local_p != null:
			_bind_local_player(local_p)
			local_p.reset_for_hub(hub_spawn)

	_hud.show_banner("EXTRACTION DEPOT — SAFE ZONE", 2.2, Color(0.42, 0.92, 0.72))


## Initiates the Hub-to-Zone deployment fade transition, packaging active meta-loadout
## and generating a fresh (or deterministic) modular combat district.
func begin_zone_deployment(seed_override: int = -1) -> void:
	if state == GameState.DEPLOYING:
		return

	_wipe_auto_return_timer = -1.0
	_deploy_seed_override = seed_override
	_deploy_loadout_cache = MetaProgression.get_effective_loadout()
	_deploy_loadout_summary = _format_loadout_summary(_deploy_loadout_cache)
	_deploy_timer = 0.0
	_deploy_world_built = false
	_active_interaction = {}

	state = GameState.DEPLOYING
	_merchant_ui.visible = false
	_save_data_ui.visible = false
	if _lobby_menu != null:
		_lobby_menu.visible = false
	_hud.set_pause_visible(false)
	_hud.set_run_debrief_visible(false)
	_hud.set_interaction_prompt("")
	_set_pause_mode_safe(true)

	_hud.show_deploy_transition(
		"LOCKING QUARANTINE SECTOR",
		seed_override if seed_override >= 0 else 0,
		_deploy_loadout_summary,
		"TRANSIT BUS DEPARTING DEPOT — ENGINE ENGAGED...",
		0.05
	)


## Directly builds and launches a procedural zone run (used by transition completion & headless tests).
func start_combat_run(seed_override: int = -1, custom_bus_call_time: float = -1.0) -> void:
	_deploy_loadout_cache = MetaProgression.get_effective_loadout()
	_build_procedural_combat_zone(seed_override, custom_bus_call_time)
	_finalize_enter_combat()


func get_hub_world() -> HubWorld:
	return _hub_world


func get_zone() -> ZoneGenerator:
	return _zone


func get_director() -> Director:
	return _director


func get_bus_extraction() -> BusExtraction:
	return _bus_extraction


func get_player() -> PlayerController:
	return _player


func get_player_spawner() -> PlayerSpawner:
	return _player_spawner


func get_revive_system() -> ReviveSystem:
	return _revive_system


func get_hud() -> GameHUD:
	return _hud


func get_merchant_ui() -> MerchantUI:
	return _merchant_ui


func get_save_data_ui() -> SaveDataUI:
	return _save_data_ui


func get_lobby_menu() -> LobbyMenu:
	return _lobby_menu


func _process_deploy_transition(delta: float) -> void:
	_deploy_timer += delta

	if _deploy_timer < 0.42:
		var a: float = clampf(_deploy_timer / 0.42, 0.0, 1.0)
		_hud.update_deploy_transition_alpha(a, "TRANSIT BUS DEPARTING DEPOT — ENGINE ENGAGED...")
		return

	if not _deploy_world_built:
		_deploy_world_built = true
		_build_procedural_combat_zone(_deploy_seed_override)
		_hud.show_deploy_transition(
			active_district_name,
			active_zone_seed,
			_deploy_loadout_summary,
			"SECTOR GENERATED — DROP IN IMMINENT",
			1.0
		)
		return

	if _deploy_timer < 1.05:
		_hud.update_deploy_transition_alpha(1.0, "NAV-MESH ONLINE — SECURING DROP POINT...")
		return

	if _deploy_timer < 1.50:
		var fade_out: float = 1.0 - clampf((_deploy_timer - 1.05) / 0.45, 0.0, 1.0)
		_hud.update_deploy_transition_alpha(fade_out, "DROPPING INTO QUARANTINE ZONE")
		return

	_finalize_enter_combat()


func _build_procedural_combat_zone(seed_override: int = -1, custom_bus_call_time: float = -1.0) -> void:
	_director.stop_run()
	_director.clear_all_enemies()
	_clear_projectiles()
	_clear_active_world()

	_zone = ZoneGenerator.new()
	_zone.name = "ProceduralZone"
	_world_container.add_child(_zone)
	active_zone_seed = _zone.generate_zone(seed_override)
	active_district_name = _zone.district_name

	_zone.beacon_activated.connect(_on_beacon_activated)
	_zone.beacon_progress_changed.connect(_on_beacon_progress_changed)
	_zone.beacon_completed.connect(_on_beacon_completed)
	_zone.supply_crate_looted_by_peer.connect(_on_supply_crate_looted_by_peer)

	var mbox: MysteryBox = _zone.get_mystery_box()
	if mbox != null:
		mbox.weapon_revealed.connect(_on_mystery_box_revealed)
		mbox.teddy_bear_triggered.connect(_on_mystery_box_teddy)
		mbox.box_relocated.connect(_on_mystery_box_relocated)

	var pap: PackAPunch = _zone.get_pack_a_punch()
	if pap != null:
		pap.upgrade_started.connect(_on_pap_upgrade_started)
		pap.upgrade_completed.connect(_on_pap_upgrade_completed)

	# Ensure local player reference is valid before wiring BusExtraction & Director
	if _player == null or not is_instance_valid(_player):
		_player = _player_spawner.get_local_player()
	if _player == null and (NetworkManager == null or not NetworkManager.is_multiplayer_active()):
		_bind_local_player(_player_spawner.spawn_player_for_peer(1))

	_bus_extraction = BusExtraction.new()
	_bus_extraction.name = "BusExtraction"
	_world_container.add_child(_bus_extraction)
	var route: Dictionary = _zone.get_bus_route()
	_bus_extraction.setup_route(
		route["entry"],
		route["stop"],
		route["exit"],
		_player,
		custom_bus_call_time
	)
	_bus_extraction.bus_called.connect(_on_bus_called)
	_bus_extraction.bus_arrived.connect(_on_bus_arrived)
	_bus_extraction.extraction_hold_updated.connect(_on_extraction_hold_updated)
	_bus_extraction.extraction_succeeded.connect(_on_extraction_succeeded)
	_bus_extraction.extraction_missed.connect(_on_extraction_missed)

	_director.setup(_zone.get_spawn_anchors(), _enemy_container, _player, active_zone_seed)
	_revive_system.reset_for_run()

	total_kills = 0
	total_headshots = 0
	backpack_scraps = 0
	_survival_minutes_awarded = 0
	_beacon_progress = 0.0
	_active_interaction = {}

	if NetworkManager == null or not NetworkManager.is_multiplayer_active() or NetworkManager.is_host():
		EconomyManager.reset_for_run()
	else:
		EconomyManager.run_active = true

	var zone_spawn: Transform3D = _zone.get_player_spawn_transform()
	_player_spawner.set_spawn_context(zone_spawn, false)
	if NetworkManager != null and NetworkManager.is_multiplayer_active():
		if NetworkManager.is_host():
			for pid in NetworkManager.players.keys():
				_player_spawner.spawn_player_for_peer(int(pid))
			_player_spawner.reposition_all_players(zone_spawn, false)
		elif _player != null:
			_player.reset_for_new_run(zone_spawn, _deploy_loadout_cache)
	elif _player != null:
		_player.reset_for_new_run(zone_spawn, _deploy_loadout_cache)


func _finalize_enter_combat() -> void:
	state = GameState.COMBAT
	_active_world_mode = GameState.COMBAT

	_merchant_ui.visible = false
	_save_data_ui.visible = false
	if _lobby_menu != null:
		_lobby_menu.visible = false
	_hud.hide_deploy_transition()
	_hud.set_modal_active(false)
	_hud.set_pause_visible(false)
	_hud.set_run_debrief_visible(false)
	_hud.set_mode(GameHUD.HUDMode.COMBAT)
	_hud.update_run_stats(0, 0, 0, active_district_name, active_zone_seed)

	_set_pause_mode_safe(false)
	_director.start_run()
	_hud.show_banner(
		"%s — SURVIVE TO EVAC OR ACTIVATE BEACON" % active_district_name,
		3.2,
		Color(0.98, 0.84, 0.34)
	)


func _build_scene_hierarchy() -> void:
	_gameplay_world = Node3D.new()
	_gameplay_world.name = "GameplayWorld"
	_gameplay_world.process_mode = Node.PROCESS_MODE_PAUSABLE
	add_child(_gameplay_world)

	_world_container = Node3D.new()
	_world_container.name = "ActiveWorld"
	_gameplay_world.add_child(_world_container)

	_players_container = Node3D.new()
	_players_container.name = "Players"
	_gameplay_world.add_child(_players_container)

	_enemy_container = Node3D.new()
	_enemy_container.name = "Enemies"
	_gameplay_world.add_child(_enemy_container)

	_projectile_container = Node3D.new()
	_projectile_container.name = "Projectiles"
	_gameplay_world.add_child(_projectile_container)

	_player_spawner = PlayerSpawner.new()
	_player_spawner.name = "PlayerSpawner"
	_gameplay_world.add_child(_player_spawner)
	_player_spawner.setup(_players_container, _projectile_container)

	_zombie_spawner = MultiplayerSpawner.new()
	_zombie_spawner.name = "ZombieSpawner"
	_gameplay_world.add_child(_zombie_spawner)
	_zombie_spawner.spawn_path = _zombie_spawner.get_path_to(_enemy_container)
	_zombie_spawner.add_spawnable_scene(ZOMBIE_SCENE_PATH)

	_director = Director.new()
	_director.name = "Director"
	_gameplay_world.add_child(_director)

	_revive_system = ReviveSystem.new()
	_revive_system.name = "ReviveSystem"
	_revive_system.setup(_player_spawner)
	_gameplay_world.add_child(_revive_system)

	_hud = GameHUD.new()
	_hud.name = "GameHUD"
	add_child(_hud)

	_merchant_ui = MerchantUI.new()
	_merchant_ui.name = "MerchantUI"
	add_child(_merchant_ui)

	_save_data_ui = SaveDataUI.new()
	_save_data_ui.name = "SaveDataUI"
	add_child(_save_data_ui)

	_lobby_menu = LOBBY_MENU_SCENE.instantiate() as LobbyMenu
	_lobby_menu.name = "LobbyMenu"
	add_child(_lobby_menu)


func _wire_signals() -> void:
	_player_spawner.local_player_ready.connect(_bind_local_player)
	_player_spawner.player_spawned.connect(_on_any_player_spawned)

	_director.zombie_killed.connect(_on_zombie_killed)
	_director.scavenge_ammo_triggered.connect(_on_scavenge_ammo_triggered)

	_revive_system.player_downed_announced.connect(_on_revive_player_downed_announced)
	_revive_system.player_revived.connect(_on_revive_player_revived)
	_revive_system.player_bled_out.connect(_on_revive_player_bled_out)
	_revive_system.party_wiped.connect(_on_party_wiped)

	EconomyManager.points_changed.connect(_on_economy_points_changed)
	EconomyManager.purchase_failed.connect(_on_economy_purchase_failed)

	_hud.resume_requested.connect(func() -> void: _set_paused(false))
	_hud.multiplayer_lobby_requested.connect(_open_lobby_menu_from_pause)
	_hud.save_data_requested.connect(_open_save_data_ui)
	_hud.return_to_hub_requested.connect(_request_return_to_hub)
	_hud.debug_add_scraps_requested.connect(_on_debug_add_scraps)
	_hud.debug_add_points_requested.connect(_on_debug_add_points)
	_hud.debug_summon_bus_requested.connect(_on_debug_summon_bus)
	_hud.quit_requested.connect(_on_quit_requested)

	_merchant_ui.closed.connect(_on_merchant_closed)
	_save_data_ui.closed.connect(_on_save_data_closed)
	_lobby_menu.closed.connect(_on_lobby_closed)
	_lobby_menu.start_deployment_requested.connect(_on_lobby_start_deployment_requested)

	# NetworkManager session signals
	NetworkManager.host_session_started.connect(_on_host_session_started)
	NetworkManager.before_client_connect.connect(_on_before_client_connect)
	NetworkManager.connection_succeeded.connect(_on_client_connected_to_host)
	NetworkManager.peer_connected.connect(_on_network_peer_connected)
	NetworkManager.peer_disconnected.connect(_on_network_peer_disconnected)
	NetworkManager.server_disconnected.connect(_on_network_server_disconnected)
	NetworkManager.session_closed.connect(_on_network_session_closed)
	NetworkManager.lobby_updated.connect(_on_network_lobby_updated)
	NetworkManager.deployment_requested.connect(_on_network_deployment_requested)
	NetworkManager.return_to_hub_requested.connect(_on_network_return_to_hub_requested)


func _bind_local_player(player: PlayerController) -> void:
	if player == null or not is_instance_valid(player):
		return
	if _player == player:
		return

	if _player != null and is_instance_valid(_player):
		_disconnect_local_player_signals(_player)

	_player = player
	_player.health_changed.connect(_on_player_health_changed)
	_player.player_damaged.connect(_on_player_damaged)
	_player.player_downed.connect(_on_local_player_downed)
	_player.player_died.connect(_on_player_died)
	_player.weapon_equipped.connect(_on_weapon_equipped)
	_player.inventory_changed.connect(_on_player_inventory_changed)
	_player.grenades_changed.connect(_on_player_grenades_changed)
	_player.grenade_hit_confirmed.connect(_on_grenade_hit_confirmed)
	_player.melee_hit_confirmed.connect(_on_melee_hit_confirmed)
	_player.shot_validation_requested.connect(_on_local_shot_validation_requested)
	_player.melee_validation_requested.connect(_on_local_melee_validation_requested)
	_player.grenade_throw_requested.connect(_on_local_grenade_throw_requested)

	_bind_weapon(_player.get_current_weapon())
	_hud.update_health(_player.current_health, _player.max_health)
	_hud.update_grenades(_player.current_grenades, _player.max_grenades)


func _disconnect_local_player_signals(p: PlayerController) -> void:
	if p.health_changed.is_connected(_on_player_health_changed):
		p.health_changed.disconnect(_on_player_health_changed)
	if p.player_damaged.is_connected(_on_player_damaged):
		p.player_damaged.disconnect(_on_player_damaged)
	if p.player_downed.is_connected(_on_local_player_downed):
		p.player_downed.disconnect(_on_local_player_downed)
	if p.player_died.is_connected(_on_player_died):
		p.player_died.disconnect(_on_player_died)
	if p.weapon_equipped.is_connected(_on_weapon_equipped):
		p.weapon_equipped.disconnect(_on_weapon_equipped)
	if p.inventory_changed.is_connected(_on_player_inventory_changed):
		p.inventory_changed.disconnect(_on_player_inventory_changed)
	if p.grenades_changed.is_connected(_on_player_grenades_changed):
		p.grenades_changed.disconnect(_on_player_grenades_changed)
	if p.grenade_hit_confirmed.is_connected(_on_grenade_hit_confirmed):
		p.grenade_hit_confirmed.disconnect(_on_grenade_hit_confirmed)
	if p.melee_hit_confirmed.is_connected(_on_melee_hit_confirmed):
		p.melee_hit_confirmed.disconnect(_on_melee_hit_confirmed)
	if p.shot_validation_requested.is_connected(_on_local_shot_validation_requested):
		p.shot_validation_requested.disconnect(_on_local_shot_validation_requested)
	if p.melee_validation_requested.is_connected(_on_local_melee_validation_requested):
		p.melee_validation_requested.disconnect(_on_local_melee_validation_requested)
	if p.grenade_throw_requested.is_connected(_on_local_grenade_throw_requested):
		p.grenade_throw_requested.disconnect(_on_local_grenade_throw_requested)


func _on_any_player_spawned(_peer_id: int, player: PlayerController) -> void:
	if player != null and is_instance_valid(player):
		player.set_combat_enabled(_active_world_mode == GameState.COMBAT)
		if _player_spawner != null:
			_player_spawner.refresh_player_nametags()


# ------------------------------------------------------------------------------
# Network Session Event Handlers
# ------------------------------------------------------------------------------

func _on_host_session_started(_port: int) -> void:
	if NetworkManager.is_dedicated_server_host():
		# Pure headless server: do NOT spawn a player avatar for Peer 1!
		_player_spawner.clear_offline_players_immediately()
		_player = null
		return

	# Listen-server: Immediately free offline peer 1 and re-spawn through MultiplayerSpawner so clients replicate peer 1 cleanly
	var spawn_xform: Transform3D = _hub_world.get_player_spawn_transform() if (_hub_world != null and is_instance_valid(_hub_world)) else Transform3D.IDENTITY
	if _player != null and is_instance_valid(_player):
		spawn_xform = _player.global_transform
	_player_spawner.clear_offline_players_immediately()
	_player = null
	_player_spawner.set_spawn_context(spawn_xform, _active_world_mode == GameState.HUB)
	var host_p: PlayerController = _player_spawner.spawn_player_for_peer(1, spawn_xform, true)
	_bind_local_player(host_p)


func _on_before_client_connect() -> void:
	_player_spawner.clear_offline_players_immediately()
	_player = null


func _on_client_connected_to_host() -> void:
	_hud.show_banner("CONNECTED TO SERVER — READY UP IN LOBBY!", 2.6, Color(0.36, 0.96, 0.60))


func _on_network_peer_connected(peer_id: int) -> void:
	if NetworkManager.is_host():
		_player_spawner.spawn_player_for_peer(peer_id)
		if _active_world_mode == GameState.COMBAT:
			EconomyManager.ensure_peer_initialized(peer_id)
		if not NetworkManager.is_dedicated_server_host():
			_hud.show_banner("SURVIVOR JOINED SQUAD (PEER %d)" % peer_id, 2.2, Color(0.42, 0.92, 1.0))


func _on_network_peer_disconnected(peer_id: int) -> void:
	if NetworkManager.is_host():
		_player_spawner.despawn_player_for_peer(peer_id)
		_revive_system.on_peer_disconnected(peer_id)
		if NetworkManager.is_dedicated_server_host() and NetworkManager.players.is_empty():
			if state != GameState.HUB:
				print("[SERVER] All players disconnected — resetting world back to Safe Hub standby.")
				enter_hub()
	if not NetworkManager.is_dedicated_server_host():
		_hud.show_banner("SURVIVOR DISCONNECTED (PEER %d)" % peer_id, 2.2, Color(1.0, 0.56, 0.28))


func _on_network_server_disconnected() -> void:
	_player_spawner.clear_all_players()
	_player = null
	enter_hub()
	_hud.show_banner("SERVER DISCONNECTED — RETURNED TO SAFE HUB", 3.0, Color(1.0, 0.42, 0.26))


func _on_network_session_closed() -> void:
	if NetworkManager.is_dedicated_server_host():
		return
	if _player == null or not is_instance_valid(_player):
		var spawn_xform: Transform3D = _hub_world.get_player_spawn_transform() if (_hub_world != null and is_instance_valid(_hub_world)) else Transform3D.IDENTITY
		_player_spawner.clear_all_players()
		var p: PlayerController = _player_spawner.spawn_player_for_peer(1, spawn_xform, true)
		_bind_local_player(p)
		if _active_world_mode == GameState.HUB:
			p.reset_for_hub(spawn_xform)
	else:
		_player_spawner.clear_remote_players()


func _on_network_lobby_updated() -> void:
	if _player_spawner != null:
		_player_spawner.refresh_player_nametags()


func _on_lobby_start_deployment_requested() -> void:
	NetworkManager.request_start_deployment(-1)


func _on_network_deployment_requested(zone_seed: int) -> void:
	begin_zone_deployment(zone_seed)


func _on_network_return_to_hub_requested(_summary: Dictionary) -> void:
	enter_hub()


func _on_hub_bus_board_requested() -> void:
	if NetworkManager != null and NetworkManager.is_multiplayer_active():
		if NetworkManager.can_local_player_start_deployment():
			if NetworkManager.are_all_players_ready():
				NetworkManager.request_start_deployment(-1)
			else:
				_open_lobby_menu()
				_hud.show_banner("ALL PLAYERS MUST READY UP IN LOBBY BEFORE DEPLOYING!", 2.8, Color(1.0, 0.80, 0.30))
		else:
			_open_lobby_menu()
			_hud.show_banner("CHECK READY UP IN LOBBY [M] TO DEPLOY!", 2.8, Color(0.45, 0.88, 1.0))
	else:
		begin_zone_deployment(-1)


func _request_return_to_hub() -> void:
	if NetworkManager != null and NetworkManager.is_multiplayer_active():
		if NetworkManager.can_local_player_start_deployment():
			NetworkManager.request_return_to_hub({})
		else:
			NetworkManager.disconnect_session()
			enter_hub()
	else:
		enter_hub()


# ------------------------------------------------------------------------------
# Server-Authoritative Combat Validation RPCs (Milestone 5 Section 5)
# ------------------------------------------------------------------------------

func _on_local_shot_validation_requested(payload: Dictionary) -> void:
	var origin: Vector3 = payload.get("origin", Vector3.ZERO)
	var dirs: PackedVector3Array = payload.get("directions", PackedVector3Array())
	var wid: StringName = payload.get("weapon_id", &"starter_pistol")
	var dmg: float = float(payload.get("damage", 30.0))
	var rng_m: float = float(payload.get("range_meters", 95.0))
	var pap: int = int(payload.get("pap_tier", 0))
	var elem: StringName = payload.get("elemental_mod", &"")
	var splash: float = float(payload.get("splash_radius", 0.0))
	var chains: int = int(payload.get("chain_targets", 0))
	rpc_validate_shot.rpc_id(1, origin, dirs, wid, dmg, rng_m, pap, elem, splash, chains)


func _on_local_melee_validation_requested(cam_pos: Vector3, cam_fwd: Vector3) -> void:
	rpc_validate_melee.rpc_id(1, cam_pos, cam_fwd)


func _on_local_grenade_throw_requested(spawn_pos: Vector3, launch_vel: Vector3) -> void:
	rpc_throw_grenade.rpc_id(1, spawn_pos, launch_vel)


@rpc("any_peer", "call_local", "reliable")
func rpc_validate_shot(
	origin: Vector3,
	directions: PackedVector3Array,
	_weapon_id: StringName,
	damage_val: float,
	range_m: float,
	_pap_tier: int,
	elemental_mod: StringName,
	splash_r: float,
	chain_n: int
) -> void:
	if NetworkManager != null and NetworkManager.is_multiplayer_active() and not NetworkManager.is_host():
		return

	var sender_id: int = multiplayer.get_remote_sender_id()
	if sender_id <= 0:
		sender_id = 1

	var world_3d: World3D = get_world_3d()
	if world_3d == null or directions.is_empty():
		return

	var space_state: PhysicsDirectSpaceState3D = world_3d.direct_space_state
	var clamped_damage: float = clampf(damage_val, 1.0, 2000.0)
	var clamped_range: float = clampf(range_m, 2.0, 220.0)
	var pellets: int = mini(directions.size(), 16)
	var per_pellet_dmg: float = clamped_damage / float(pellets) if pellets > 1 else clamped_damage
	var hit_zombies: Dictionary = {}

	for i in range(pellets):
		var dir: Vector3 = directions[i]
		if dir.length_squared() < 0.0001:
			continue
		dir = dir.normalized()
		var end_pt: Vector3 = origin + dir * clamped_range
		var query := PhysicsRayQueryParameters3D.create(origin, end_pt)
		query.collision_mask = 1 | 8 # World + EnemyHitbox
		query.collide_with_bodies = true
		query.collide_with_areas = true
		var hit: Dictionary = space_state.intersect_ray(query)
		if hit.is_empty():
			continue

		var hit_pos: Vector3 = hit["position"]
		var hit_normal: Vector3 = hit["normal"]
		var collider: Object = hit["collider"]

		if collider is ZombieHitbox:
			var hb := collider as ZombieHitbox
			var z: ZombieEnemy = hb.owner_zombie as ZombieEnemy
			if z == null or not is_instance_valid(z):
				continue
			var res: Dictionary = z.receive_damage(per_pellet_dmg, hb.damage_multiplier, hb.is_headshot(), hit_pos, hit_normal, sender_id)
			if bool(res.get("hit", false)):
				var is_head: bool = bool(res.get("is_headshot", false))
				var is_kill: bool = bool(res.get("is_kill", false))
				var dealt: float = float(res.get("damage", per_pellet_dmg))
				if not hit_zombies.has(z):
					hit_zombies[z] = {"is_head": is_head, "is_kill": is_kill, "damage": dealt, "pos": hit_pos}
				else:
					var e: Dictionary = hit_zombies[z]
					e["is_head"] = bool(e["is_head"]) or is_head
					e["is_kill"] = bool(e["is_kill"]) or is_kill
					e["damage"] = float(e["damage"]) + dealt
					e["pos"] = hit_pos
				if splash_r > 0.0:
					_server_apply_splash(hit_pos, splash_r, clamped_damage, z, sender_id)
				if chain_n > 0:
					_server_apply_chain(z, hit_pos, chain_n, clamped_damage * 0.75, sender_id)
		elif splash_r > 0.0:
			_server_apply_splash(hit_pos, splash_r, clamped_damage, null, sender_id)

	for z_key in hit_zombies.keys():
		var e: Dictionary = hit_zombies[z_key]
		var is_head: bool = bool(e["is_head"])
		var is_kill: bool = bool(e["is_kill"])
		var dealt: float = float(e["damage"])
		var hpos: Vector3 = e["pos"]

		EconomyManager.award_combat_event(is_head, is_kill, false, sender_id)
		if NetworkManager != null and NetworkManager.is_multiplayer_active():
			if sender_id == 1:
				rpc_confirm_combat_hit(is_head, is_kill, false, dealt)
			else:
				rpc_confirm_combat_hit.rpc_id(sender_id, is_head, is_kill, false, dealt)
		else:
			rpc_confirm_combat_hit(is_head, is_kill, false, dealt)

		if elemental_mod != &"" and z_key is ZombieEnemy and is_instance_valid(z_key):
			var z_obj := z_key as ZombieEnemy
			match elemental_mod:
				&"fire":
					if z_obj.is_alive():
						z_obj.apply_burn(maxf(20.0, clamped_damage * 0.28), 4.0)
				&"shock":
					if z_obj.is_alive():
						z_obj.apply_shock(1.8, 0.0)
					_server_apply_chain(z_obj, hpos, 2, clamped_damage * 0.35, sender_id)
				&"cryo":
					if z_obj.is_alive():
						z_obj.apply_cryo(0.55, 4.5)


func _server_apply_splash(blast_pos: Vector3, radius: float, base_dmg: float, exclude_z: ZombieEnemy, sender_id: int) -> void:
	for node in get_tree().get_nodes_in_group(&"zombies"):
		if not is_instance_valid(node) or not (node is ZombieEnemy) or node == exclude_z:
			continue
		var z := node as ZombieEnemy
		if not z.is_alive():
			continue
		var z_center: Vector3 = z.global_position + Vector3(0.0, 0.9, 0.0)
		var dist: float = blast_pos.distance_to(z_center)
		if dist <= radius:
			var falloff: float = lerpf(0.85, 0.35, clampf(dist / maxf(radius, 0.1), 0.0, 1.0))
			var res: Dictionary = z.receive_damage(base_dmg * falloff, 1.0, false, blast_pos, (blast_pos - z_center).normalized(), sender_id)
			if bool(res.get("hit", false)):
				var is_k: bool = bool(res.get("is_kill", false))
				EconomyManager.award_combat_event(false, is_k, false, sender_id)
				if sender_id == 1:
					rpc_confirm_combat_hit(false, is_k, false, float(res.get("damage", 0.0)))
				else:
					rpc_confirm_combat_hit.rpc_id(sender_id, false, is_k, false, float(res.get("damage", 0.0)))


func _server_apply_chain(source_z: ZombieEnemy, origin_pos: Vector3, max_hops: int, arc_dmg: float, sender_id: int) -> void:
	var candidates: Array[ZombieEnemy] = []
	for node in get_tree().get_nodes_in_group(&"zombies"):
		if not is_instance_valid(node) or not (node is ZombieEnemy) or node == source_z:
			continue
		var z := node as ZombieEnemy
		if not z.is_alive():
			continue
		if z.global_position.distance_to(origin_pos) <= 5.2:
			candidates.append(z)
	candidates.sort_custom(func(a: ZombieEnemy, b: ZombieEnemy) -> bool:
		return a.global_position.distance_to(origin_pos) < b.global_position.distance_to(origin_pos)
	)
	var hops: int = mini(max_hops, candidates.size())
	for i in range(hops):
		var tz: ZombieEnemy = candidates[i]
		tz.apply_shock(1.5, 0.0)
		var res: Dictionary = tz.receive_damage(arc_dmg, 1.0, false, tz.global_position + Vector3(0.0, 1.15, 0.0), Vector3.UP, sender_id)
		if bool(res.get("hit", false)):
			var is_k: bool = bool(res.get("is_kill", false))
			EconomyManager.award_combat_event(false, is_k, false, sender_id)


@rpc("any_peer", "call_local", "reliable")
func rpc_validate_melee(cam_pos: Vector3, cam_fwd: Vector3) -> void:
	if NetworkManager != null and NetworkManager.is_multiplayer_active() and not NetworkManager.is_host():
		return
	var sender_id: int = multiplayer.get_remote_sender_id()
	if sender_id <= 0:
		sender_id = 1

	var best_zombie: ZombieEnemy = null
	var best_dist: float = PlayerController.MELEE_REACH + 0.15
	for node in get_tree().get_nodes_in_group(&"zombies"):
		if not is_instance_valid(node) or not (node is ZombieEnemy):
			continue
		var z := node as ZombieEnemy
		if not z.is_alive():
			continue
		var z_chest: Vector3 = z.global_position + Vector3(0.0, 1.15, 0.0)
		var to_z: Vector3 = z_chest - cam_pos
		var dist: float = to_z.length()
		if dist <= PlayerController.MELEE_REACH + 0.15 and dist < best_dist:
			var dir: Vector3 = to_z / maxf(dist, 0.001)
			if cam_fwd.normalized().dot(dir) >= 0.40 or dist < 1.35:
				best_dist = dist
				best_zombie = z

	if best_zombie != null:
		var hit_point: Vector3 = best_zombie.global_position + Vector3(0.0, 1.15, 0.0)
		var res: Dictionary = best_zombie.receive_damage(PlayerController.MELEE_DAMAGE, 1.0, false, hit_point, -cam_fwd.normalized(), sender_id)
		if bool(res.get("hit", false)):
			var is_k: bool = bool(res.get("is_kill", false))
			EconomyManager.award_combat_event(false, is_k, true, sender_id)
			if sender_id == 1:
				rpc_confirm_combat_hit(false, is_k, true, float(res.get("damage", PlayerController.MELEE_DAMAGE)))
			else:
				rpc_confirm_combat_hit.rpc_id(sender_id, false, is_k, true, float(res.get("damage", PlayerController.MELEE_DAMAGE)))


@rpc("any_peer", "call_local", "reliable")
func rpc_throw_grenade(spawn_pos: Vector3, launch_vel: Vector3) -> void:
	if NetworkManager != null and NetworkManager.is_multiplayer_active() and not NetworkManager.is_host():
		return
	var sender_id: int = multiplayer.get_remote_sender_id()
	if sender_id <= 0:
		sender_id = 1
	var grenade := FragGrenade.new()
	grenade.detonated.connect(func(_wp: Vector3, hits: int, kills: int) -> void:
		var non_lethal: int = maxi(0, hits - kills)
		for _i in range(non_lethal):
			EconomyManager.award_bullet_hit(sender_id)
		for _k in range(kills):
			EconomyManager.award_body_kill(sender_id)
		if hits > 0:
			if sender_id == 1:
				rpc_confirm_combat_hit(false, kills > 0, false, 0.0)
			else:
				rpc_confirm_combat_hit.rpc_id(sender_id, false, kills > 0, false, 0.0)
	)
	_projectile_container.add_child(grenade)
	grenade.launch(spawn_pos, launch_vel)


@rpc("authority", "call_local", "reliable")
func rpc_confirm_combat_hit(is_headshot: bool, is_kill: bool, is_melee: bool, _damage: float) -> void:
	if is_melee:
		AudioManager.play_melee_hit()
	elif is_headshot:
		AudioManager.play_headshot_ping()
	else:
		AudioManager.play_hitmarker()
	_hud.show_hitmarker(is_headshot, is_kill)


# ------------------------------------------------------------------------------
# World Cleanup & Modals
# ------------------------------------------------------------------------------

func _clear_active_world() -> void:
	if _hub_world != null and is_instance_valid(_hub_world):
		_hub_world.queue_free()
		_hub_world = null
	if _zone != null and is_instance_valid(_zone):
		_zone.queue_free()
		_zone = null
	if _bus_extraction != null and is_instance_valid(_bus_extraction):
		_bus_extraction.queue_free()
		_bus_extraction = null
	for child in _world_container.get_children():
		child.queue_free()


func _clear_projectiles() -> void:
	if _projectile_container == null:
		return
	for child in _projectile_container.get_children():
		child.queue_free()


## Pauses SceneTree in single-player; in multiplayer releases/captures mouse without freezing ENet!
func _set_pause_mode_safe(paused: bool) -> void:
	if NetworkManager != null and NetworkManager.is_multiplayer_active():
		get_tree().paused = false
		if paused:
			InputHelper.release_mouse()
		else:
			InputHelper.capture_mouse()
	else:
		InputHelper.set_tree_paused(get_tree(), paused)


func _set_paused(paused: bool) -> void:
	if state == GameState.GAME_OVER or state == GameState.MERCHANT_UI or state == GameState.SAVE_UI or state == GameState.LOBBY_UI or state == GameState.DEPLOYING:
		return
	state = GameState.PAUSED if paused else _active_world_mode
	_set_pause_mode_safe(paused)
	_hud.set_pause_visible(paused)


func _open_merchant_ui() -> void:
	if state != GameState.HUB:
		return
	state = GameState.MERCHANT_UI
	_set_pause_mode_safe(true)
	_hud.set_modal_active(true)
	_merchant_ui.open()


func _on_merchant_closed() -> void:
	if state != GameState.MERCHANT_UI:
		return
	state = GameState.HUB
	_hud.set_modal_active(false)
	_hud.refresh_hub_profile()
	_set_pause_mode_safe(false)


func _open_lobby_menu() -> void:
	if state != GameState.HUB:
		return
	state = GameState.LOBBY_UI
	_set_pause_mode_safe(true)
	_hud.set_pause_visible(false)
	_hud.set_modal_active(true)
	_lobby_menu.open()


func _open_lobby_menu_from_pause() -> void:
	if state != GameState.PAUSED:
		return
	state = GameState.LOBBY_UI
	_hud.set_pause_visible(false)
	_hud.set_modal_active(true)
	_lobby_menu.open()


func _on_lobby_closed() -> void:
	if state != GameState.LOBBY_UI:
		return
	state = _active_world_mode
	_hud.set_modal_active(false)
	_set_pause_mode_safe(false)


func _open_save_data_ui() -> void:
	if state != GameState.PAUSED:
		return
	state = GameState.SAVE_UI
	_hud.set_pause_visible(false)
	_hud.set_modal_active(true)
	_save_data_ui.open()


func _on_save_data_closed() -> void:
	if state != GameState.SAVE_UI:
		return
	state = GameState.PAUSED
	_hud.set_modal_active(false)
	_hud.refresh_hub_profile()
	_hud.set_pause_visible(true)


func _on_debug_add_scraps() -> void:
	MetaProgression.add_scraps(500)
	AudioManager.play_purchase_confirm()
	_hud.refresh_hub_profile()
	_hud.show_banner("[DEBUG] +500 SKULL SCRAPS ADDED", 2.0, Color(1.0, 0.84, 0.32))


func _on_debug_add_points() -> void:
	if NetworkManager != null and NetworkManager.is_multiplayer_active() and not NetworkManager.is_host():
		return
	EconomyManager.add_points(5000, "DEBUG")
	AudioManager.play_purchase_confirm()
	_hud.show_banner("[DEBUG] +5000 RUN POINTS ADDED", 2.0, Color(1.0, 0.84, 0.32))


func _on_debug_summon_bus() -> void:
	if state == GameState.PAUSED and _active_world_mode == GameState.COMBAT:
		_set_paused(false)
	if _bus_extraction != null and is_instance_valid(_bus_extraction):
		if _bus_extraction.call_bus("DEBUG"):
			_hud.show_banner("[DEBUG] EXTRACTION BUS SUMMONED!", 2.4, Color(0.36, 0.96, 0.56))


func _handle_combat_interaction() -> void:
	if _zone == null or not is_instance_valid(_zone) or _player == null:
		return
	var itype: String = String(_active_interaction.get("type", ""))
	if itype == "beacon":
		_zone.activate_beacon()
	elif itype == "supply_crate":
		var idx: int = int(_active_interaction.get("index", -1))
		if _zone.loot_supply_crate(idx):
			_grant_local_supply_crate_reward()
	elif itype == "wall_buy":
		var wb: Object = _active_interaction.get("target")
		if wb != null and is_instance_valid(wb) and wb.has_method("interact"):
			var res: Dictionary = wb.call("interact", _player)
			if bool(res.get("success", false)) and String(res.get("mode", "")) != "pending_rpc":
				var wname: String = String(res.get("weapon_name", "WEAPON")).to_upper()
				if String(res.get("mode", "")) == "ammo":
					_hud.show_banner("%s AMMO REFILLED!" % wname, 1.8, Color(0.36, 0.96, 0.58))
				else:
					_hud.show_banner("EQUIPPED %s!" % wname, 2.0, Color(1.0, 0.88, 0.36))
			elif String(res.get("reason", "")) == "AMMO_FULL":
				_hud.show_banner("%s AMMO ALREADY FULL" % String(res.get("weapon_name", "WEAPON")).to_upper(), 1.5, Color(0.84, 0.86, 0.92))
	elif itype == "mystery_box":
		var mbox: Object = _active_interaction.get("target")
		if mbox != null and is_instance_valid(mbox) and mbox.has_method("interact"):
			var res: Dictionary = mbox.call("interact", _player)
			if bool(res.get("success", false)) and String(res.get("mode", "")) == "weapon_claimed":
				var wname: String = String(res.get("weapon_name", "WEAPON")).to_upper()
				var col: Color = Color(0.32, 1.0, 0.62) if bool(res.get("is_wonder", false)) else Color(0.45, 0.88, 1.0)
				_hud.show_banner("CLAIMED %s FROM MYSTERY BOX!" % wname, 2.4, col)
	elif itype == "pack_a_punch":
		var pap: Object = _active_interaction.get("target")
		if pap != null and is_instance_valid(pap) and pap.has_method("interact"):
			var res: Dictionary = pap.call("interact", _player)
			if bool(res.get("success", false)) and String(res.get("mode", "")) == "weapon_claimed":
				var wname: String = String(res.get("weapon_name", "WEAPON")).to_upper()
				_hud.show_banner("PACK-A-PUNCH EQUIPPED: %s!" % wname, 2.6, Color(1.0, 0.44, 0.96))


func _on_supply_crate_looted_by_peer(_index: int, looter_peer_id: int) -> void:
	if NetworkManager != null and looter_peer_id == NetworkManager.get_local_peer_id():
		_grant_local_supply_crate_reward()


func _grant_local_supply_crate_reward() -> void:
	if _player == null:
		return
	var ammo_bonus: int = CRATE_REVOLVER_AMMO if (_bound_weapon != null and _bound_weapon.weapon_id == &"heavy_revolver") else CRATE_PISTOL_AMMO
	_player.refill_weapon_reserve(ammo_bonus)
	_player.heal_health(CRATE_HEAL_AMOUNT)
	_player.add_grenades(1)
	_hud.show_banner("SUPPLY CRATE LOOTED: +%d AMMO  |  +%d HP" % [ammo_bonus, int(CRATE_HEAL_AMOUNT)], 2.2, Color(0.38, 0.96, 0.58))


func _update_survival_rewards() -> void:
	if _director == null:
		return
	var full_minutes: int = int(floor(_director.elapsed_time / 60.0))
	if full_minutes > _survival_minutes_awarded:
		var delta_mins: int = full_minutes - _survival_minutes_awarded
		_survival_minutes_awarded = full_minutes
		var bonus: int = delta_mins * MetaProgression.SCRAPS_PER_SURVIVAL_MINUTE
		backpack_scraps += bonus
		_hud.update_run_stats(total_kills, total_headshots, backpack_scraps, active_district_name, active_zone_seed)
		_hud.show_banner("SURVIVED %d MIN — +%d BACKPACK SCRAPS" % [full_minutes, bonus], 2.0, Color(1.0, 0.84, 0.32))


func _update_combat_hud_telemetry_and_waypoints() -> void:
	if _bus_extraction == null or _director == null or _zone == null or _player == null:
		return

	var obj_text: String = ""
	var obj_color := Color(0.98, 0.84, 0.34)

	match _bus_extraction.state:
		BusExtraction.BusState.STANDBY:
			if _zone.get_beacon_state() == ZoneGenerator.BeaconState.CHARGING:
				obj_text = "BEACON UPLINK: %d%%" % int(round(_beacon_progress * 100.0))
				obj_color = Color(0.32, 0.92, 1.0)
			else:
				var rem: float = _bus_extraction.get_time_until_scheduled_call()
				var mm: int = int(floor(rem / 60.0))
				var ss: int = int(floor(fmod(rem, 60.0)))
				obj_text = "EVAC BUS IN %02d:%02d" % [mm, ss]
		BusExtraction.BusState.INBOUND:
			obj_text = "EVAC BUS INBOUND — MOVE TO ROAD"
			obj_color = Color(0.42, 0.98, 0.62)
		BusExtraction.BusState.BOARDING:
			var sec_left: int = int(ceil(_bus_extraction.evac_time_remaining))
			obj_text = "BOARD EVAC BUS — %02ds LEFT!" % sec_left
			obj_color = Color(0.32, 1.0, 0.54) if sec_left > 15 else Color(1.0, 0.34, 0.24)
		BusExtraction.BusState.DEPARTING_SUCCESS:
			obj_text = "EXTRACTION LOCKED — DEPARTING!"
			obj_color = Color(0.32, 1.0, 0.56)
		BusExtraction.BusState.DEPARTING_MISSED:
			obj_text = "EVAC BUS DEPARTED!"
			obj_color = Color(0.98, 0.26, 0.22)
		_:
			obj_text = "EXTRACTION COMPLETE"

	_hud.update_zone_telemetry(
		obj_text,
		obj_color,
		_director.threat_ratio,
		_director.threat_label,
		_director.get_active_zombie_count()
	)

	var cam: Camera3D = _player.get_camera()
	var bus_active: bool = _bus_extraction.is_waypoint_active() and (not _bus_extraction.player_inside_bus)
	var bus_tag: String = "EVAC BUS" if _bus_extraction.state == BusExtraction.BusState.INBOUND else "BOARD BUS"
	_hud.update_bus_waypoint(cam, _bus_extraction.get_waypoint_world_position(), bus_active, bus_tag)

	var show_beacon_wp: bool = (_bus_extraction.state == BusExtraction.BusState.STANDBY) and (_zone.get_beacon_state() != ZoneGenerator.BeaconState.COMPLETED)
	var bcn_tag: String = "DEFEND BEACON" if _zone.get_beacon_state() == ZoneGenerator.BeaconState.CHARGING else "EVAC BEACON"
	_hud.update_beacon_waypoint(cam, _zone.get_beacon_position() + Vector3(0.0, 4.5, 0.0), show_beacon_wp, bcn_tag)


func _format_loadout_summary(loadout: Dictionary) -> String:
	var weapon_id: String = String(loadout.get("weapon_id", MetaProgression.WEAPON_STARTER_PISTOL))
	var wname: String = "VULTURE .44" if weapon_id == MetaProgression.WEAPON_HEAVY_REVOLVER else "KESTREL 9MM"
	var hp: int = int(loadout.get("max_health", 100.0))
	var frags: int = int(loadout.get("starting_grenades", 0))
	var reload_pct: int = int(round(float(loadout.get("reload_speed_bonus", 0.0)) * 100.0))
	return "%s  |  %d HP  |  %d FRAGS  |  +%d%% RELOAD" % [wname, hp, frags, reload_pct]


func _bind_weapon(weapon: WeaponBase) -> void:
	if _bound_weapon != null and is_instance_valid(_bound_weapon):
		if _bound_weapon.ammo_changed.is_connected(_on_weapon_ammo_changed):
			_bound_weapon.ammo_changed.disconnect(_on_weapon_ammo_changed)
		if _bound_weapon.reload_state_changed.is_connected(_on_weapon_reload_changed):
			_bound_weapon.reload_state_changed.disconnect(_on_weapon_reload_changed)
		if _bound_weapon.hit_confirmed.is_connected(_on_weapon_hit_confirmed):
			_bound_weapon.hit_confirmed.disconnect(_on_weapon_hit_confirmed)
		if _bound_weapon.upgraded_changed.is_connected(_on_weapon_upgraded_changed):
			_bound_weapon.upgraded_changed.disconnect(_on_weapon_upgraded_changed)

	_bound_weapon = weapon
	if _bound_weapon == null:
		_hud.update_weapon_info("UNARMED", -1, -1, 0, &"")
		return

	_bound_weapon.ammo_changed.connect(_on_weapon_ammo_changed)
	_bound_weapon.reload_state_changed.connect(_on_weapon_reload_changed)
	_bound_weapon.hit_confirmed.connect(_on_weapon_hit_confirmed)
	_bound_weapon.upgraded_changed.connect(_on_weapon_upgraded_changed)
	_hud.update_weapon_info(
		_bound_weapon.get_hud_display_name(),
		_bound_weapon.current_mag,
		_bound_weapon.current_reserve,
		_bound_weapon.pack_a_punch_tier,
		_bound_weapon.elemental_mod
	)


func _on_weapon_equipped(weapon: WeaponBase) -> void:
	_bind_weapon(weapon)


func _on_player_inventory_changed(slots_summary: Array, active_slot: int) -> void:
	_hud.update_weapon_slots(slots_summary, active_slot)


func _on_weapon_ammo_changed(mag_ammo: int, reserve_ammo: int) -> void:
	if _bound_weapon == null:
		return
	_hud.update_weapon_info(
		_bound_weapon.get_hud_display_name(),
		mag_ammo,
		reserve_ammo,
		_bound_weapon.pack_a_punch_tier,
		_bound_weapon.elemental_mod
	)


func _on_weapon_upgraded_changed(_pap_tier: int, _elemental_mod: StringName) -> void:
	if _bound_weapon == null:
		return
	_hud.update_weapon_info(
		_bound_weapon.get_hud_display_name(),
		_bound_weapon.current_mag,
		_bound_weapon.current_reserve,
		_bound_weapon.pack_a_punch_tier,
		_bound_weapon.elemental_mod
	)


func _on_weapon_reload_changed(is_reloading: bool, progress: float) -> void:
	_hud.update_reload_progress(is_reloading, progress)


func _on_weapon_hit_confirmed(is_headshot: bool, is_kill: bool, _damage: float) -> void:
	_hud.show_hitmarker(is_headshot, is_kill)
	EconomyManager.award_combat_event(is_headshot, is_kill, false)


func _on_melee_hit_confirmed(is_kill: bool, _damage: float) -> void:
	_hud.show_hitmarker(false, is_kill)
	EconomyManager.award_combat_event(false, is_kill, true)


func _on_player_grenades_changed(current_count: int, max_count: int) -> void:
	_hud.update_grenades(current_count, max_count)


func _on_grenade_hit_confirmed(is_headshot: bool, is_kill: bool, hits_count: int = 1, kills_count: int = 0) -> void:
	_hud.show_hitmarker(is_headshot, is_kill)
	var non_lethal: int = maxi(0, hits_count - kills_count)
	for _i in range(non_lethal):
		EconomyManager.award_bullet_hit()
	for _k in range(kills_count):
		EconomyManager.award_body_kill()


func _on_economy_points_changed(new_total: int, delta_amount: int, reason: String) -> void:
	if _hud != null:
		_hud.update_points(new_total, delta_amount, reason)


func _on_economy_purchase_failed(cost: int, current_points: int, item_name: String) -> void:
	if _hud != null:
		var label: String = item_name.to_upper() if not item_name.is_empty() else "PURCHASE"
		_hud.show_banner("NEED %d PTS FOR %s (HAVE %d)" % [cost, label, current_points], 1.8, Color(0.98, 0.34, 0.28))


func _on_mystery_box_revealed(_weapon_id: StringName, weapon_name: String, is_wonder: bool) -> void:
	if is_wonder:
		_hud.show_banner("WONDER WEAPON ROLLED: %s! PRESS [F] TO CLAIM!" % weapon_name.to_upper(), 3.2, Color(0.30, 1.0, 0.58))


func _on_mystery_box_teddy(_old_pos: Vector3, _new_pos: Vector3) -> void:
	_hud.show_banner("TEDDY BEAR! MYSTERY BOX IS RELOCATING...", 3.0, Color(1.0, 0.34, 0.26))


func _on_mystery_box_relocated(_new_index: int, _new_pos: Vector3) -> void:
	_hud.show_banner("MYSTERY BOX RELOCATED — FOLLOW THE BLUE SKY BEAM!", 2.8, Color(0.34, 0.86, 1.0))


func _on_pap_upgrade_started(weapon_name: String, is_repack: bool, _cost: int) -> void:
	var action: String = "RE-PACKING" if is_repack else "PACK-A-PUNCHING"
	_hud.show_banner("%s %s — WAIT 3 SECONDS..." % [action, weapon_name.to_upper()], 2.6, Color(0.98, 0.42, 0.96))


func _on_pap_upgrade_completed(weapon_name: String, is_repack: bool, elemental_mod: StringName) -> void:
	if is_repack and elemental_mod != &"":
		var elem_name: String = WeaponBase.get_elemental_label(elemental_mod)
		_hud.show_banner("ELEMENTAL RE-PACK READY: %s (%s AMMO) — PRESS [F]!" % [weapon_name.to_upper(), elem_name], 3.4, WeaponBase.get_elemental_color(elemental_mod))
	else:
		_hud.show_banner("PACK-A-PUNCH COMPLETE: %s — PRESS [F] TO CLAIM!" % weapon_name.to_upper(), 3.4, Color(1.0, 0.84, 0.32))


func _on_player_health_changed(current_hp: float, max_hp: float) -> void:
	_hud.update_health(current_hp, max_hp)


func _on_player_damaged(_amount: float, _source_pos: Vector3) -> void:
	_hud.flash_damage()


func _on_local_player_downed(pid: int) -> void:
	_revive_system.notify_local_player_downed(pid)


func _on_revive_player_downed_announced(target_peer_id: int, player_name: String) -> void:
	var is_me: bool = (NetworkManager != null and target_peer_id == NetworkManager.get_local_peer_id())
	if is_me:
		_hud.show_banner("YOU ARE DOWNED — 45s BLEEDOUT! CRAWL TO TEAMMATES!", 3.5, Color(1.0, 0.30, 0.22))
	else:
		_hud.show_banner("%s IS DOWNED! HOLD [F] NEARBY TO REVIVE!" % player_name.to_upper(), 3.5, Color(1.0, 0.44, 0.22))


func _on_revive_player_revived(target_peer_id: int, reviver_peer_id: int, _restored_hp: float) -> void:
	var tname: String = NetworkManager.get_player_name(target_peer_id) if NetworkManager != null else "SURVIVOR"
	var rname: String = NetworkManager.get_player_name(reviver_peer_id) if NetworkManager != null else "TEAMMATE"
	_hud.show_banner("%s REVIVED %s (50%% HP)!" % [rname.to_upper(), tname.to_upper()], 2.8, Color(0.36, 1.0, 0.58))


func _on_revive_player_bled_out(target_peer_id: int) -> void:
	var tname: String = NetworkManager.get_player_name(target_peer_id) if NetworkManager != null else "SURVIVOR"
	_hud.show_banner("%s BLED OUT!" % tname.to_upper(), 2.8, Color(0.98, 0.24, 0.20))


func _on_party_wiped() -> void:
	if state == GameState.GAME_OVER:
		return
	_finish_run(false, "PARTY_WIPE", 0.0)
	if NetworkManager != null and NetworkManager.is_multiplayer_active():
		_wipe_auto_return_timer = PARTY_WIPE_RETURN_DELAY
		_hud.show_banner("TOTAL PARTY WIPE — RETURNING SQUAD TO SAFE HUB...", PARTY_WIPE_RETURN_DELAY, Color(1.0, 0.28, 0.22))


func _on_zombie_killed(was_headshot: bool, _world_pos: Vector3, _killer_peer_id: int = 1) -> void:
	total_kills += 1
	backpack_scraps += MetaProgression.SCRAPS_PER_KILL
	if was_headshot:
		total_headshots += 1
		backpack_scraps += MetaProgression.SCRAPS_PER_HEADSHOT_BONUS
	_hud.update_run_stats(total_kills, total_headshots, backpack_scraps, active_district_name, active_zone_seed)


func _on_scavenge_ammo_triggered(_kills_milestone: int) -> void:
	if _player == null:
		return
	var amt: int = SCAVENGE_REVOLVER_AMMO if (_bound_weapon != null and _bound_weapon.weapon_id == &"heavy_revolver") else SCAVENGE_PISTOL_AMMO
	_player.refill_weapon_reserve(amt)
	AudioManager.play_ammo_pickup()


func _on_beacon_activated() -> void:
	_beacon_progress = 0.0
	if _director != null and _zone != null:
		_director.set_zone_state(Director.ZoneState.BEACON_CHARGE, _zone.get_beacon_position(), true)
	_hud.show_banner("EXTRACTION BEACON ACTIVATED — HOLD OUT FOR UPLINK!", 3.0, Color(0.32, 0.92, 1.0))


func _on_beacon_progress_changed(progress: float, _seconds_left: float) -> void:
	_beacon_progress = progress


func _on_beacon_completed() -> void:
	backpack_scraps += MetaProgression.SCRAPS_PER_BEACON_CLEAR
	_hud.update_run_stats(total_kills, total_headshots, backpack_scraps, active_district_name, active_zone_seed)
	if _player != null:
		var ammo_bonus: int = CRATE_REVOLVER_AMMO if (_bound_weapon != null and _bound_weapon.weapon_id == &"heavy_revolver") else CRATE_PISTOL_AMMO
		_player.refill_weapon_reserve(ammo_bonus)
	_hud.show_banner("BEACON UPLINK COMPLETE (+%d SCRAPS) — EVAC BUS DISPATCHED!" % MetaProgression.SCRAPS_PER_BEACON_CLEAR, 3.2, Color(0.32, 0.98, 0.56))
	if _bus_extraction != null and is_instance_valid(_bus_extraction):
		_bus_extraction.call_bus("BEACON")


func _on_bus_called(stop_pos: Vector3, _reason: String) -> void:
	if _zone != null and is_instance_valid(_zone):
		_zone.set_artery_gates_open(true)
	if _director != null:
		_director.set_zone_state(Director.ZoneState.EXTRACTION_INBOUND, stop_pos, true)
	_hud.show_banner("EXTRACTION BUS INBOUND — FOLLOW THE WAYPOINT!", 3.5, Color(0.42, 0.98, 0.62))


func _on_bus_arrived(evac_duration: float) -> void:
	if _director != null and _bus_extraction != null:
		_director.set_zone_state(Director.ZoneState.EXTRACTION_HORDE, _bus_extraction.global_position, true)
	_hud.show_banner("EVAC BUS PARKED — BOARD WITHIN %d SECONDS!" % int(evac_duration), 3.6, Color(1.0, 0.78, 0.22))


func _on_extraction_hold_updated(is_inside: bool, progress: float, seconds_remaining: float) -> void:
	_hud.update_extraction_hold(is_inside, progress, seconds_remaining)


func _on_extraction_succeeded(reward_multiplier: float) -> void:
	if state == GameState.GAME_OVER:
		return
	_finish_run(true, "EXTRACTED", reward_multiplier)


func _on_extraction_missed() -> void:
	if state == GameState.GAME_OVER:
		return
	_finish_run(false, "MISSED_BUS", 0.0)


func _on_player_died() -> void:
	if state == GameState.GAME_OVER:
		return
	if NetworkManager != null and NetworkManager.is_multiplayer_active():
		# In multiplayer, individual death only triggers game over on total party wipe via ReviveSystem
		return
	_finish_run(false, "OVERRUN", 0.0)


func _finish_run(extracted: bool, reason: String, multiplier: float) -> void:
	state = GameState.GAME_OVER
	var survival_sec: float = _director.elapsed_time if _director != null else 0.0
	var tier: int = _director.threat_tier if _director != null else 1
	if _director != null:
		_director.set_zone_state(Director.ZoneState.EXTRACTED if extracted else Director.ZoneState.IDLE)
		_director.stop_run()

	if NetworkManager != null and NetworkManager.is_dedicated_server_host():
		print("[SERVER] Run ended (%s | extracted=%s | kills=%d | time=%.1fs) — returning squad to Safe Hub in %.1fs" % [reason, str(extracted), total_kills, survival_sec, PARTY_WIPE_RETURN_DELAY])
		_wipe_auto_return_timer = PARTY_WIPE_RETURN_DELAY
		return

	var reward: Dictionary = MetaProgression.record_extraction_run(
		extracted,
		backpack_scraps,
		total_kills,
		total_headshots,
		tier,
		multiplier if extracted else 0.0
	)

	_set_pause_mode_safe(true)
	_hud.set_pause_visible(false)
	_hud.set_run_debrief_visible(true, {
		"extracted": extracted,
		"reason": reason,
		"district_name": active_district_name,
		"zone_seed": active_zone_seed,
		"survival_seconds": survival_sec,
		"kills": total_kills,
		"headshots": total_headshots,
		"base_scraps": int(reward.get("base_scraps", backpack_scraps)),
		"banked_scraps": int(reward.get("banked_scraps", 0)),
		"lost_scraps": int(reward.get("lost_scraps", 0)),
		"multiplier": float(reward.get("multiplier", multiplier)),
		"total_scraps": MetaProgression.skull_scraps,
		"saved_to_disk": bool(reward.get("saved_to_disk", false)),
	})


func _on_quit_requested() -> void:
	if NetworkManager != null:
		NetworkManager.disconnect_session()
	get_tree().quit()
