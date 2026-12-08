class_name GameController
extends Node3D

## Root Milestone 3 game state controller (attached to scenes/main.tscn).
## Orchestrates the Safe Hub (HubWorld, SkullMerchant, Fortified ExtractionBus),
## Hub-to-Zone Deployment Transition, Procedural Modular District (ZoneGenerator),
## Dynamic Threat Spawner (Director), Fortified Transit Bus Extraction (BusExtraction),
## PlayerController, SaveDataUI, and GameHUD.

enum GameState {
	HUB,
	MERCHANT_UI,
	DEPLOYING,
	COMBAT,
	PAUSED,
	SAVE_UI,
	GAME_OVER,
}

const SCAVENGE_PISTOL_AMMO: int = 16
const SCAVENGE_REVOLVER_AMMO: int = 8
const CRATE_PISTOL_AMMO: int = 36
const CRATE_REVOLVER_AMMO: int = 18
const CRATE_HEAL_AMOUNT: float = 30.0

var state: GameState = GameState.HUB
var total_kills: int = 0
var total_headshots: int = 0
var backpack_scraps: int = 0
var active_zone_seed: int = 0
var active_district_name: String = ""

var _active_world_mode: GameState = GameState.HUB
var _active_interaction: Dictionary = {}
var _survival_minutes_awarded: int = 0
var _beacon_progress: float = 0.0

# Deployment transition state machine
var _deploy_timer: float = 0.0
var _deploy_world_built: bool = false
var _deploy_seed_override: int = -1
var _deploy_loadout_cache: Dictionary = {}
var _deploy_loadout_summary: String = ""

var _gameplay_world: Node3D
var _world_container: Node3D
var _enemy_container: Node3D
var _projectile_container: Node3D
var _hub_world: HubWorld
var _zone: ZoneGenerator
var _bus_extraction: BusExtraction
var _director: Director
var _player: PlayerController
var _hud: GameHUD
var _merchant_ui: MerchantUI
var _save_data_ui: SaveDataUI
var _bound_weapon: WeaponBase


func _ready() -> void:
	# Root stays ALWAYS so ui_cancel, transitions, & modals work cleanly while GameplayWorld pauses.
	process_mode = Node.PROCESS_MODE_ALWAYS
	InputHelper.ensure_input_actions()

	_build_scene_hierarchy()
	_wire_signals()
	enter_hub()


func _unhandled_input(event: InputEvent) -> void:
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
	elif state == GameState.HUB and event.is_action_pressed(&"interact"):
		if not _active_interaction.is_empty():
			var target: Object = _active_interaction.get("target")
			if target != null and is_instance_valid(target) and target.has_method("interact"):
				target.call("interact")
				get_viewport().set_input_as_handled()
	elif state == GameState.COMBAT and event.is_action_pressed(&"interact"):
		if not _active_interaction.is_empty():
			_handle_combat_interaction()
			get_viewport().set_input_as_handled()
	elif state == GameState.MERCHANT_UI and event.is_action_pressed(&"interact"):
		_merchant_ui.close()
		get_viewport().set_input_as_handled()
	elif state == GameState.GAME_OVER and event is InputEventKey:
		var key_ev := event as InputEventKey
		if key_ev.pressed and not key_ev.echo and (key_ev.keycode == KEY_ENTER or key_ev.keycode == KEY_KP_ENTER):
			enter_hub()
			get_viewport().set_input_as_handled()
	elif (state == GameState.HUB or state == GameState.COMBAT) and event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.pressed and not InputHelper.is_mouse_captured():
			InputHelper.capture_mouse()


func _process(delta: float) -> void:
	if state == GameState.DEPLOYING:
		_process_deploy_transition(delta)
		return

	if state == GameState.COMBAT and _player != null and _hud != null:
		var reloading: bool = _bound_weapon != null and _bound_weapon.is_reloading
		_hud.update_crosshair(_player.get_crosshair_spread(), reloading)

		if _zone != null and is_instance_valid(_zone):
			_active_interaction = _zone.update_objectives(delta, _player.global_position, _player)
			_hud.set_interaction_prompt(String(_active_interaction.get("prompt", "")))

		_update_survival_rewards()
		_update_combat_hud_telemetry_and_waypoints()

	elif state == GameState.HUB and _hub_world != null and _player != null and _hud != null:
		_active_interaction = _hub_world.update_player_proximity(_player.global_position)
		_hud.set_interaction_prompt(String(_active_interaction.get("prompt", "")))


func enter_hub() -> void:
	_director.stop_run()
	_director.clear_all_enemies()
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
		bus.board_requested.connect(func() -> void: begin_zone_deployment(-1))

	_active_interaction = {}
	state = GameState.HUB
	_active_world_mode = GameState.HUB

	_merchant_ui.visible = false
	_save_data_ui.visible = false
	_hud.hide_deploy_transition()
	_hud.set_modal_active(false)
	_hud.set_pause_visible(false)
	_hud.set_run_debrief_visible(false)
	_hud.set_mode(GameHUD.HUDMode.HUB)
	_hud.refresh_hub_profile()

	InputHelper.set_tree_paused(get_tree(), false)
	_player.reset_for_hub(_hub_world.get_player_spawn_transform())
	_hud.show_banner("EXTRACTION DEPOT — SAFE ZONE", 2.2, Color(0.42, 0.92, 0.72))


## Initiates the Hub-to-Zone deployment fade transition, packaging active meta-loadout
## and generating a fresh (or deterministic) modular combat district.
func begin_zone_deployment(seed_override: int = -1) -> void:
	if state == GameState.DEPLOYING:
		return

	_deploy_seed_override = seed_override
	_deploy_loadout_cache = MetaProgression.get_effective_loadout()
	_deploy_loadout_summary = _format_loadout_summary(_deploy_loadout_cache)
	_deploy_timer = 0.0
	_deploy_world_built = false
	_active_interaction = {}

	state = GameState.DEPLOYING
	_merchant_ui.visible = false
	_save_data_ui.visible = false
	_hud.set_pause_visible(false)
	_hud.set_run_debrief_visible(false)
	_hud.set_interaction_prompt("")
	InputHelper.set_tree_paused(get_tree(), true)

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


func get_hud() -> GameHUD:
	return _hud


func get_merchant_ui() -> MerchantUI:
	return _merchant_ui


func get_save_data_ui() -> SaveDataUI:
	return _save_data_ui


func _process_deploy_transition(delta: float) -> void:
	_deploy_timer += delta

	# Phase 1 (0.00s - 0.42s): Fade out from Safe Hub to black
	if _deploy_timer < 0.42:
		var a: float = clampf(_deploy_timer / 0.42, 0.0, 1.0)
		_hud.update_deploy_transition_alpha(a, "TRANSIT BUS DEPARTING DEPOT — ENGINE ENGAGED...")
		return

	# Phase 2 (at 0.42s): Build procedural district & bake navmesh under full dark screen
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

	# Phase 3 (0.42s - 1.05s): Display sector seed & packaged loadout briefly
	if _deploy_timer < 1.05:
		_hud.update_deploy_transition_alpha(1.0, "NAV-MESH ONLINE — SECURING DROP POINT...")
		return

	# Phase 4 (1.05s - 1.50s): Fade cleanly into active combat zone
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

	var mbox: MysteryBox = _zone.get_mystery_box()
	if mbox != null:
		mbox.weapon_revealed.connect(_on_mystery_box_revealed)
		mbox.teddy_bear_triggered.connect(_on_mystery_box_teddy)
		mbox.box_relocated.connect(_on_mystery_box_relocated)

	var pap: PackAPunch = _zone.get_pack_a_punch()
	if pap != null:
		pap.upgrade_started.connect(_on_pap_upgrade_started)
		pap.upgrade_completed.connect(_on_pap_upgrade_completed)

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

	total_kills = 0
	total_headshots = 0
	backpack_scraps = 0
	_survival_minutes_awarded = 0
	_beacon_progress = 0.0
	_active_interaction = {}
	EconomyManager.reset_for_run()

	_player.reset_for_new_run(_zone.get_player_spawn_transform(), _deploy_loadout_cache)


func _finalize_enter_combat() -> void:
	state = GameState.COMBAT
	_active_world_mode = GameState.COMBAT

	_merchant_ui.visible = false
	_save_data_ui.visible = false
	_hud.hide_deploy_transition()
	_hud.set_modal_active(false)
	_hud.set_pause_visible(false)
	_hud.set_run_debrief_visible(false)
	_hud.set_mode(GameHUD.HUDMode.COMBAT)
	_hud.update_run_stats(0, 0, 0, active_district_name, active_zone_seed)

	InputHelper.set_tree_paused(get_tree(), false)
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

	_enemy_container = Node3D.new()
	_enemy_container.name = "Enemies"
	_gameplay_world.add_child(_enemy_container)

	_projectile_container = Node3D.new()
	_projectile_container.name = "Projectiles"
	_gameplay_world.add_child(_projectile_container)

	_player = PlayerController.new()
	_player.name = "Player"
	_player.set_projectile_container(_projectile_container)
	_gameplay_world.add_child(_player)

	_director = Director.new()
	_director.name = "Director"
	_gameplay_world.add_child(_director)

	_hud = GameHUD.new()
	_hud.name = "GameHUD"
	add_child(_hud)

	_merchant_ui = MerchantUI.new()
	_merchant_ui.name = "MerchantUI"
	add_child(_merchant_ui)

	_save_data_ui = SaveDataUI.new()
	_save_data_ui.name = "SaveDataUI"
	add_child(_save_data_ui)


func _wire_signals() -> void:
	_player.health_changed.connect(_on_player_health_changed)
	_player.player_damaged.connect(_on_player_damaged)
	_player.player_died.connect(_on_player_died)
	_player.weapon_equipped.connect(_on_weapon_equipped)
	_player.inventory_changed.connect(_on_player_inventory_changed)
	_player.grenades_changed.connect(_on_player_grenades_changed)
	_player.grenade_hit_confirmed.connect(_on_grenade_hit_confirmed)
	_player.melee_hit_confirmed.connect(_on_melee_hit_confirmed)

	_director.zombie_killed.connect(_on_zombie_killed)
	_director.scavenge_ammo_triggered.connect(_on_scavenge_ammo_triggered)

	EconomyManager.points_changed.connect(_on_economy_points_changed)
	EconomyManager.purchase_failed.connect(_on_economy_purchase_failed)

	_hud.resume_requested.connect(func() -> void: _set_paused(false))
	_hud.save_data_requested.connect(_open_save_data_ui)
	_hud.return_to_hub_requested.connect(enter_hub)
	_hud.debug_add_scraps_requested.connect(_on_debug_add_scraps)
	_hud.debug_add_points_requested.connect(_on_debug_add_points)
	_hud.debug_summon_bus_requested.connect(_on_debug_summon_bus)
	_hud.quit_requested.connect(_on_quit_requested)

	_merchant_ui.closed.connect(_on_merchant_closed)
	_save_data_ui.closed.connect(_on_save_data_closed)

	_bind_weapon(_player.get_current_weapon())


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


func _set_paused(paused: bool) -> void:
	if state == GameState.GAME_OVER or state == GameState.MERCHANT_UI or state == GameState.SAVE_UI or state == GameState.DEPLOYING:
		return
	state = GameState.PAUSED if paused else _active_world_mode
	InputHelper.set_tree_paused(get_tree(), paused)
	_hud.set_pause_visible(paused)


func _open_merchant_ui() -> void:
	if state != GameState.HUB:
		return
	state = GameState.MERCHANT_UI
	InputHelper.set_tree_paused(get_tree(), true)
	_hud.set_modal_active(true)
	_merchant_ui.open()


func _on_merchant_closed() -> void:
	if state != GameState.MERCHANT_UI:
		return
	state = GameState.HUB
	_hud.set_modal_active(false)
	_hud.refresh_hub_profile()
	InputHelper.set_tree_paused(get_tree(), false)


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
	if _zone == null or not is_instance_valid(_zone):
		return
	var itype: String = String(_active_interaction.get("type", ""))
	if itype == "beacon":
		_zone.activate_beacon()
	elif itype == "supply_crate":
		var idx: int = int(_active_interaction.get("index", -1))
		if _zone.loot_supply_crate(idx):
			var ammo_bonus: int = CRATE_REVOLVER_AMMO if (_bound_weapon != null and _bound_weapon.weapon_id == &"heavy_revolver") else CRATE_PISTOL_AMMO
			_player.refill_weapon_reserve(ammo_bonus)
			_player.heal_health(CRATE_HEAL_AMOUNT)
			_player.add_grenades(1)
			_hud.show_banner("SUPPLY CRATE LOOTED: +%d AMMO  |  +%d HP" % [ammo_bonus, int(CRATE_HEAL_AMOUNT)], 2.2, Color(0.38, 0.96, 0.58))
	elif itype == "wall_buy":
		var wb: Object = _active_interaction.get("target")
		if wb != null and is_instance_valid(wb) and wb.has_method("interact"):
			var res: Dictionary = wb.call("interact", _player)
			if bool(res.get("success", false)):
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
	if _bus_extraction == null or _director == null or _zone == null:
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


func _on_zombie_killed(was_headshot: bool, _world_pos: Vector3) -> void:
	total_kills += 1
	backpack_scraps += MetaProgression.SCRAPS_PER_KILL
	if was_headshot:
		total_headshots += 1
		backpack_scraps += MetaProgression.SCRAPS_PER_HEADSHOT_BONUS
	_hud.update_run_stats(total_kills, total_headshots, backpack_scraps, active_district_name, active_zone_seed)


func _on_scavenge_ammo_triggered(_kills_milestone: int) -> void:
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
	_finish_run(false, "OVERRUN", 0.0)


func _finish_run(extracted: bool, reason: String, multiplier: float) -> void:
	state = GameState.GAME_OVER
	var survival_sec: float = _director.elapsed_time if _director != null else 0.0
	var tier: int = _director.threat_tier if _director != null else 1
	if _director != null:
		_director.set_zone_state(Director.ZoneState.EXTRACTED if extracted else Director.ZoneState.IDLE)
		_director.stop_run()

	var reward: Dictionary = MetaProgression.record_extraction_run(
		extracted,
		backpack_scraps,
		total_kills,
		total_headshots,
		tier,
		multiplier if extracted else 0.0
	)

	InputHelper.set_tree_paused(get_tree(), true)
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
	get_tree().quit()
