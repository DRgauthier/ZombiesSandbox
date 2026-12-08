class_name WaveManager
extends Node

## Escalating zombie wave director for Milestone 1.
## Decoupled from arena geometry and enemy visuals so future milestones can swap spawn tables,
## special enemy archetypes, or extraction wave modifiers cleanly.

signal wave_intermission_started(next_wave: int, duration: float)
signal wave_intermission_tick(next_wave: int, seconds_left: float)
signal wave_started(wave_number: int, total_zombies: int)
signal wave_cleared(wave_number: int)
signal enemies_remaining_changed(remaining: int, total_in_wave: int)
signal zombie_killed(was_headshot: bool)

enum Phase {
	IDLE,
	INTERMISSION,
	ACTIVE,
}

const FIRST_WAVE_DELAY: float = 2.0
const INTERMISSION_DURATION: float = 4.5
const MAX_CONCURRENT_ZOMBIES: int = 18

var current_wave: int = 0
var phase: Phase = Phase.IDLE

var _spawn_points: Array[Marker3D] = []
var _enemy_container: Node3D
var _player_ref: Node3D
var _active_zombies: Array[ZombieEnemy] = []

var _total_in_wave: int = 0
var _to_spawn_remaining: int = 0
var _alive_remaining: int = 0

var _phase_timer: float = 0.0
var _spawn_timer: float = 0.0
var _spawn_interval: float = 1.6
var _rng := RandomNumberGenerator.new()


func _ready() -> void:
	_rng.randomize()


func setup(spawn_points: Array[Marker3D], enemy_container: Node3D, player_ref: Node3D) -> void:
	_spawn_points = spawn_points
	_enemy_container = enemy_container
	_player_ref = player_ref


func start_run() -> void:
	clear_all_enemies()
	current_wave = 0
	_begin_intermission(1, FIRST_WAVE_DELAY)


func stop_run() -> void:
	phase = Phase.IDLE


func clear_all_enemies() -> void:
	for z in _active_zombies:
		if is_instance_valid(z):
			z.queue_free()
	_active_zombies.clear()
	if _enemy_container != null:
		for child in _enemy_container.get_children():
			child.queue_free()
	_to_spawn_remaining = 0
	_alive_remaining = 0
	_total_in_wave = 0


func get_remaining_enemies() -> int:
	return _alive_remaining


func _process(delta: float) -> void:
	match phase:
		Phase.INTERMISSION:
			_phase_timer -= delta
			wave_intermission_tick.emit(current_wave + 1, maxf(_phase_timer, 0.0))
			if _phase_timer <= 0.0:
				_start_next_wave()
		Phase.ACTIVE:
			_prune_freed_zombies()
			if _to_spawn_remaining > 0 and _active_zombies.size() < MAX_CONCURRENT_ZOMBIES:
				_spawn_timer -= delta
				if _spawn_timer <= 0.0:
					_spawn_one_zombie()
					_spawn_timer = _spawn_interval


func _begin_intermission(next_wave: int, duration: float) -> void:
	phase = Phase.INTERMISSION
	_phase_timer = duration
	wave_intermission_started.emit(next_wave, duration)


func _start_next_wave() -> void:
	current_wave += 1
	phase = Phase.ACTIVE

	# Classic escalating zombie curve
	_total_in_wave = 6 + (current_wave - 1) * 4
	_to_spawn_remaining = _total_in_wave
	_alive_remaining = _total_in_wave
	_spawn_interval = maxf(0.45, 1.70 - float(current_wave - 1) * 0.14)
	_spawn_timer = 0.25

	AudioManager.play_wave_start()
	wave_started.emit(current_wave, _total_in_wave)
	enemies_remaining_changed.emit(_alive_remaining, _total_in_wave)


func _spawn_one_zombie() -> void:
	if _enemy_container == null or _spawn_points.is_empty():
		return

	var spawn_marker: Marker3D = _pick_spawn_marker()
	var zombie := ZombieEnemy.new()

	# Wave stat escalation (health, speed, and slight melee threat scaling)
	var hp: float = 95.0 + float(current_wave - 1) * 28.0
	var base_speed: float = minf(3.05 + float(current_wave - 1) * 0.24, 6.2)
	var speed: float = base_speed * _rng.randf_range(0.92, 1.12)
	var dmg: float = minf(18.0 + float(current_wave - 1) * 2.0, 32.0)

	zombie.configure_stats(hp, speed, dmg, _player_ref)
	zombie.died.connect(_on_zombie_died)

	var jitter := Vector3(_rng.randf_range(-0.85, 0.85), 0.0, _rng.randf_range(-0.85, 0.85))
	_enemy_container.add_child(zombie)
	zombie.global_position = spawn_marker.global_position + jitter

	_active_zombies.append(zombie)
	_to_spawn_remaining -= 1


func _pick_spawn_marker() -> Marker3D:
	# Prefer perimeter spawn points at least 11m away from the player so zombies don't pop in on top of them
	if _player_ref != null and is_instance_valid(_player_ref):
		var far_markers: Array[Marker3D] = []
		var player_pos: Vector3 = _player_ref.global_position
		for marker in _spawn_points:
			if marker.global_position.distance_to(player_pos) >= 11.0:
				far_markers.append(marker)
		if not far_markers.is_empty():
			return far_markers[_rng.randi() % far_markers.size()]
	return _spawn_points[_rng.randi() % _spawn_points.size()]


func _on_zombie_died(zombie: ZombieEnemy, was_headshot: bool) -> void:
	_active_zombies.erase(zombie)
	_alive_remaining = maxi(0, _alive_remaining - 1)
	zombie_killed.emit(was_headshot)
	enemies_remaining_changed.emit(_alive_remaining, _total_in_wave)

	if phase == Phase.ACTIVE and _alive_remaining <= 0 and _to_spawn_remaining <= 0:
		AudioManager.play_wave_clear()
		wave_cleared.emit(current_wave)
		_begin_intermission(current_wave + 1, INTERMISSION_DURATION)


func _prune_freed_zombies() -> void:
	for i in range(_active_zombies.size() - 1, -1, -1):
		if not is_instance_valid(_active_zombies[i]):
			_active_zombies.remove_at(i)
