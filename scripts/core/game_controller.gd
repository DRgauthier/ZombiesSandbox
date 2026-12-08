class_name GameController
extends Node3D

## Root Milestone 1 game state controller (attached to scenes/main.tscn).
## Orchestrates the TestArena, PlayerController, WaveManager, and GameHUD cleanly
## so future milestones can swap arenas, inject hub/merchant phases, or hook multiplayer.

enum GameState {
	PLAYING,
	PAUSED,
	GAME_OVER,
}

const WAVE_CLEAR_AMMO_BONUS: int = 24

var state: GameState = GameState.PLAYING
var total_kills: int = 0
var total_headshots: int = 0

var _gameplay_world: Node3D
var _arena: TestArena
var _enemy_container: Node3D
var _player: PlayerController
var _wave_manager: WaveManager
var _hud: GameHUD
var _bound_weapon: WeaponBase


func _ready() -> void:
	# Root stays ALWAYS so ui_cancel can unpause; GameplayWorld is PAUSABLE so combat freezes cleanly.
	process_mode = Node.PROCESS_MODE_ALWAYS
	InputHelper.ensure_input_actions()

	_build_scene_hierarchy()
	_wire_signals()
	_start_new_run()


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed(&"ui_cancel"):
		if state == GameState.PLAYING:
			_set_paused(true)
			get_viewport().set_input_as_handled()
		elif state == GameState.PAUSED:
			_set_paused(false)
			get_viewport().set_input_as_handled()
	elif state == GameState.GAME_OVER and event is InputEventKey:
		var key_ev := event as InputEventKey
		if key_ev.pressed and not key_ev.echo and (key_ev.physical_keycode == KEY_R or key_ev.keycode == KEY_ENTER):
			_start_new_run()
			get_viewport().set_input_as_handled()
	elif state == GameState.PLAYING and event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.pressed and not InputHelper.is_mouse_captured():
			InputHelper.capture_mouse()


func _process(_delta: float) -> void:
	if state == GameState.PLAYING and _player != null and _hud != null:
		var reloading: bool = _bound_weapon != null and _bound_weapon.is_reloading
		_hud.update_crosshair(_player.get_crosshair_spread(), reloading)


func _build_scene_hierarchy() -> void:
	_gameplay_world = Node3D.new()
	_gameplay_world.name = "GameplayWorld"
	_gameplay_world.process_mode = Node.PROCESS_MODE_PAUSABLE
	add_child(_gameplay_world)

	_arena = TestArena.new()
	_arena.name = "TestArena"
	_gameplay_world.add_child(_arena)

	_enemy_container = Node3D.new()
	_enemy_container.name = "Enemies"
	_gameplay_world.add_child(_enemy_container)

	_player = PlayerController.new()
	_player.name = "Player"
	_gameplay_world.add_child(_player)

	_wave_manager = WaveManager.new()
	_wave_manager.name = "WaveManager"
	_gameplay_world.add_child(_wave_manager)

	_hud = GameHUD.new()
	_hud.name = "GameHUD"
	add_child(_hud)


func _wire_signals() -> void:
	_player.health_changed.connect(_on_player_health_changed)
	_player.player_damaged.connect(_on_player_damaged)
	_player.player_died.connect(_on_player_died)
	_player.weapon_equipped.connect(_on_weapon_equipped)

	_wave_manager.wave_intermission_started.connect(_on_wave_intermission_started)
	_wave_manager.wave_started.connect(_on_wave_started)
	_wave_manager.wave_cleared.connect(_on_wave_cleared)
	_wave_manager.enemies_remaining_changed.connect(_on_enemies_remaining_changed)
	_wave_manager.zombie_killed.connect(_on_zombie_killed)

	_hud.resume_requested.connect(func() -> void: _set_paused(false))
	_hud.restart_requested.connect(_start_new_run)
	_hud.quit_requested.connect(_on_quit_requested)

	_bind_weapon(_player.get_current_weapon())
	_wave_manager.setup(_arena.get_spawn_points(), _enemy_container, _player)


func _start_new_run() -> void:
	state = GameState.PLAYING
	total_kills = 0
	total_headshots = 0

	InputHelper.set_tree_paused(get_tree(), false)
	_hud.set_pause_visible(false)
	_hud.set_game_over_visible(false)

	_player.reset_for_new_run(_arena.get_player_spawn_transform())
	_hud.update_wave_stats(1, 0, 0, 0)
	_wave_manager.start_run()


func _set_paused(paused: bool) -> void:
	if state == GameState.GAME_OVER:
		return
	state = GameState.PAUSED if paused else GameState.PLAYING
	InputHelper.set_tree_paused(get_tree(), paused)
	_hud.set_pause_visible(paused)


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


func _on_player_health_changed(current_hp: float, max_hp: float) -> void:
	_hud.update_health(current_hp, max_hp)


func _on_player_damaged(_amount: float, _source_pos: Vector3) -> void:
	_hud.flash_damage()


func _on_player_died() -> void:
	state = GameState.GAME_OVER
	_wave_manager.stop_run()
	InputHelper.set_tree_paused(get_tree(), true)
	_hud.set_pause_visible(false)
	_hud.set_game_over_visible(true, maxi(_wave_manager.current_wave, 1), total_kills, total_headshots)


func _on_wave_intermission_started(next_wave: int, duration: float) -> void:
	if next_wave == 1:
		_hud.show_banner("GET READY — WAVE 1 INCOMING", duration, Color(0.98, 0.82, 0.34))
	else:
		_hud.show_banner("WAVE %d CLEARED — WAVE %d IN %ds (+%d AMMO)" % [next_wave - 1, next_wave, int(ceil(duration)), WAVE_CLEAR_AMMO_BONUS], duration, Color(0.42, 0.92, 0.56))


func _on_wave_started(wave_number: int, total_zombies: int) -> void:
	_hud.update_wave_stats(wave_number, total_zombies, total_kills, total_headshots)
	_hud.show_banner("WAVE %d" % wave_number, 2.2, Color(0.98, 0.32, 0.24))


func _on_wave_cleared(_wave_number: int) -> void:
	# Reward wave survival with reserve pistol ammo so multi-wave runs stay playable in Milestone 1
	_player.refill_weapon_reserve(WAVE_CLEAR_AMMO_BONUS)


func _on_enemies_remaining_changed(remaining: int, _total_in_wave: int) -> void:
	_hud.update_wave_stats(maxi(_wave_manager.current_wave, 1), remaining, total_kills, total_headshots)


func _on_zombie_killed(was_headshot: bool) -> void:
	total_kills += 1
	if was_headshot:
		total_headshots += 1
	_hud.update_wave_stats(maxi(_wave_manager.current_wave, 1), _wave_manager.get_remaining_enemies(), total_kills, total_headshots)


func _on_quit_requested() -> void:
	get_tree().quit()
