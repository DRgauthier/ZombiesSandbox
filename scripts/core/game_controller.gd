class_name GameController
extends Node3D

## Root Milestone 2 game state controller (attached to scenes/main.tscn).
## Orchestrates the HubWorld safe zone, SkullMerchant upgrade shop, SaveDataUI modal,
## ExtractionBus run launcher, Milestone 1 TestArena combat runs, PlayerController,
## WaveManager, and GameHUD.

enum GameState {
	HUB,
	MERCHANT_UI,
	COMBAT,
	PAUSED,
	SAVE_UI,
	GAME_OVER,
}

const WAVE_CLEAR_PISTOL_AMMO_BONUS: int = 24
const WAVE_CLEAR_REVOLVER_AMMO_BONUS: int = 12

var state: GameState = GameState.HUB
var total_kills: int = 0
var total_headshots: int = 0
var waves_cleared: int = 0

var _active_world_mode: GameState = GameState.HUB
var _active_interaction: Dictionary = {}

var _gameplay_world: Node3D
var _world_container: Node3D
var _enemy_container: Node3D
var _projectile_container: Node3D
var _hub_world: HubWorld
var _arena: TestArena
var _player: PlayerController
var _wave_manager: WaveManager
var _hud: GameHUD
var _merchant_ui: MerchantUI
var _save_data_ui: SaveDataUI
var _bound_weapon: WeaponBase


func _ready() -> void:
	# Root stays ALWAYS so ui_cancel & modals work cleanly while GameplayWorld pauses.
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


func _process(_delta: float) -> void:
	if state == GameState.COMBAT and _player != null and _hud != null:
		var reloading: bool = _bound_weapon != null and _bound_weapon.is_reloading
		_hud.update_crosshair(_player.get_crosshair_spread(), reloading)
	elif state == GameState.HUB and _hub_world != null and _player != null and _hud != null:
		_active_interaction = _hub_world.update_player_proximity(_player.global_position)
		_hud.set_interaction_prompt(String(_active_interaction.get("prompt", "")))


func enter_hub() -> void:
	_wave_manager.stop_run()
	_wave_manager.clear_all_enemies()
	_clear_projectiles()
	_clear_active_world()

	_hub_world = HubWorld.new()
	_hub_world.name = "HubWorld"
	_world_container.add_child(_hub_world)

	var merchant: SkullMerchant = _hub_world.get_merchant()
	if merchant != null:
		merchant.interacted.connect(_open_merchant_ui)
	var bus: ExtractionBus = _hub_world.get_extraction_bus()
	if bus != null:
		bus.board_requested.connect(start_combat_run)

	_active_interaction = {}
	state = GameState.HUB
	_active_world_mode = GameState.HUB

	_merchant_ui.visible = false
	_save_data_ui.visible = false
	_hud.set_modal_active(false)
	_hud.set_pause_visible(false)
	_hud.set_game_over_visible(false)
	_hud.set_mode(GameHUD.HUDMode.HUB)
	_hud.refresh_hub_profile()

	InputHelper.set_tree_paused(get_tree(), false)
	_player.reset_for_hub(_hub_world.get_player_spawn_transform())
	_hud.show_banner("EXTRACTION DEPOT — SAFE ZONE", 2.2, Color(0.42, 0.92, 0.72))


func start_combat_run() -> void:
	_wave_manager.stop_run()
	_wave_manager.clear_all_enemies()
	_clear_projectiles()
	_clear_active_world()

	_arena = TestArena.new()
	_arena.name = "TestArena"
	_world_container.add_child(_arena)

	_wave_manager.setup(_arena.get_spawn_points(), _enemy_container, _player)

	total_kills = 0
	total_headshots = 0
	waves_cleared = 0
	_active_interaction = {}

	state = GameState.COMBAT
	_active_world_mode = GameState.COMBAT

	_merchant_ui.visible = false
	_save_data_ui.visible = false
	_hud.set_modal_active(false)
	_hud.set_pause_visible(false)
	_hud.set_game_over_visible(false)
	_hud.set_mode(GameHUD.HUDMode.COMBAT)

	InputHelper.set_tree_paused(get_tree(), false)
	var loadout: Dictionary = MetaProgression.get_effective_loadout()
	_player.reset_for_new_run(_arena.get_player_spawn_transform(), loadout)
	_hud.update_wave_stats(1, 0, 0, 0)
	_wave_manager.start_run()


func get_hub_world() -> HubWorld:
	return _hub_world


func get_arena() -> TestArena:
	return _arena


func get_player() -> PlayerController:
	return _player


func get_hud() -> GameHUD:
	return _hud


func get_merchant_ui() -> MerchantUI:
	return _merchant_ui


func get_save_data_ui() -> SaveDataUI:
	return _save_data_ui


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

	_wave_manager = WaveManager.new()
	_wave_manager.name = "WaveManager"
	_gameplay_world.add_child(_wave_manager)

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
	_player.grenades_changed.connect(_on_player_grenades_changed)
	_player.grenade_hit_confirmed.connect(_on_grenade_hit_confirmed)

	_wave_manager.wave_intermission_started.connect(_on_wave_intermission_started)
	_wave_manager.wave_started.connect(_on_wave_started)
	_wave_manager.wave_cleared.connect(_on_wave_cleared)
	_wave_manager.enemies_remaining_changed.connect(_on_enemies_remaining_changed)
	_wave_manager.zombie_killed.connect(_on_zombie_killed)

	_hud.resume_requested.connect(func() -> void: _set_paused(false))
	_hud.save_data_requested.connect(_open_save_data_ui)
	_hud.return_to_hub_requested.connect(enter_hub)
	_hud.debug_add_scraps_requested.connect(_on_debug_add_scraps)
	_hud.quit_requested.connect(_on_quit_requested)

	_merchant_ui.closed.connect(_on_merchant_closed)
	_save_data_ui.closed.connect(_on_save_data_closed)

	_bind_weapon(_player.get_current_weapon())


func _clear_active_world() -> void:
	if _hub_world != null and is_instance_valid(_hub_world):
		_hub_world.queue_free()
		_hub_world = null
	if _arena != null and is_instance_valid(_arena):
		_arena.queue_free()
		_arena = null
	for child in _world_container.get_children():
		child.queue_free()


func _clear_projectiles() -> void:
	if _projectile_container == null:
		return
	for child in _projectile_container.get_children():
		child.queue_free()


func _set_paused(paused: bool) -> void:
	if state == GameState.GAME_OVER or state == GameState.MERCHANT_UI or state == GameState.SAVE_UI:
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


func _bind_weapon(weapon: WeaponBase) -> void:
	if _bound_weapon != null and is_instance_valid(_bound_weapon):
		if _bound_weapon.ammo_changed.is_connected(_on_weapon_ammo_changed):
			_bound_weapon.ammo_changed.disconnect(_on_weapon_ammo_changed)
		if _bound_weapon.reload_state_changed.is_connected(_on_weapon_reload_changed):
			_bound_weapon.reload_state_changed.disconnect(_on_weapon_reload_changed)
		if _bound_weapon.hit_confirmed.is_connected(_on_weapon_hit_confirmed):
			_bound_weapon.hit_confirmed.disconnect(_on_weapon_hit_confirmed)

	_bound_weapon = weapon
	if _bound_weapon == null:
		return

	_bound_weapon.ammo_changed.connect(_on_weapon_ammo_changed)
	_bound_weapon.reload_state_changed.connect(_on_weapon_reload_changed)
	_bound_weapon.hit_confirmed.connect(_on_weapon_hit_confirmed)
	_hud.update_weapon_info(_bound_weapon.display_name, _bound_weapon.current_mag, _bound_weapon.current_reserve)


func _on_weapon_equipped(weapon: WeaponBase) -> void:
	_bind_weapon(weapon)


func _on_weapon_ammo_changed(mag_ammo: int, reserve_ammo: int) -> void:
	if _bound_weapon == null:
		return
	_hud.update_weapon_info(_bound_weapon.display_name, mag_ammo, reserve_ammo)


func _on_weapon_reload_changed(is_reloading: bool, progress: float) -> void:
	_hud.update_reload_progress(is_reloading, progress)


func _on_weapon_hit_confirmed(is_headshot: bool, is_kill: bool, _damage: float) -> void:
	_hud.show_hitmarker(is_headshot, is_kill)


func _on_player_grenades_changed(current_count: int, max_count: int) -> void:
	_hud.update_grenades(current_count, max_count)


func _on_grenade_hit_confirmed(is_headshot: bool, is_kill: bool) -> void:
	_hud.show_hitmarker(is_headshot, is_kill)


func _on_player_health_changed(current_hp: float, max_hp: float) -> void:
	_hud.update_health(current_hp, max_hp)


func _on_player_damaged(_amount: float, _source_pos: Vector3) -> void:
	_hud.flash_damage()


func _on_player_died() -> void:
	state = GameState.GAME_OVER
	_wave_manager.stop_run()

	var wave_reached: int = maxi(_wave_manager.current_wave, 1)
	var reward: Dictionary = MetaProgression.record_run_completion(
		wave_reached,
		waves_cleared,
		total_kills,
		total_headshots
	)
	var scraps_earned: int = int(reward.get("total", 0))

	InputHelper.set_tree_paused(get_tree(), true)
	_hud.set_pause_visible(false)
	_hud.set_game_over_visible(
		true,
		wave_reached,
		waves_cleared,
		total_kills,
		total_headshots,
		scraps_earned,
		MetaProgression.skull_scraps
	)


func _on_wave_intermission_started(next_wave: int, duration: float) -> void:
	if next_wave == 1:
		_hud.show_banner("GET READY — WAVE 1 INCOMING", duration, Color(0.98, 0.82, 0.34))
	else:
		var bonus: int = _get_wave_clear_ammo_bonus()
		_hud.show_banner("WAVE %d CLEARED — WAVE %d IN %ds (+%d AMMO)" % [next_wave - 1, next_wave, int(ceil(duration)), bonus], duration, Color(0.42, 0.92, 0.56))


func _on_wave_started(wave_number: int, total_zombies: int) -> void:
	_hud.update_wave_stats(wave_number, total_zombies, total_kills, total_headshots)
	_hud.show_banner("WAVE %d" % wave_number, 2.2, Color(0.98, 0.32, 0.24))


func _on_wave_cleared(_wave_number: int) -> void:
	waves_cleared += 1
	_player.refill_weapon_reserve(_get_wave_clear_ammo_bonus())


func _get_wave_clear_ammo_bonus() -> int:
	if _bound_weapon != null and _bound_weapon.weapon_id == &"heavy_revolver":
		return WAVE_CLEAR_REVOLVER_AMMO_BONUS
	return WAVE_CLEAR_PISTOL_AMMO_BONUS


func _on_enemies_remaining_changed(remaining: int, _total_in_wave: int) -> void:
	_hud.update_wave_stats(maxi(_wave_manager.current_wave, 1), remaining, total_kills, total_headshots)


func _on_zombie_killed(was_headshot: bool) -> void:
	total_kills += 1
	if was_headshot:
		total_headshots += 1
	_hud.update_wave_stats(maxi(_wave_manager.current_wave, 1), _wave_manager.get_remaining_enemies(), total_kills, total_headshots)


func _on_quit_requested() -> void:
	get_tree().quit()
