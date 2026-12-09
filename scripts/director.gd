class_name Director
extends Node

## Wave-based Zombie Spawner & Threat Pacing Director.
## Host acts as authoritative simulation for wave progression, intermissions,
## concealed off-screen spawning, multi-player scaling, Nuke wipes, and distance recycling.
## Spawns res://scenes/zombie.tscn into the Enemies container watched by MultiplayerSpawner
## so all connected clients automatically receive synced zombies.

signal threat_updated(elapsed_time: float, threat_ratio: float, threat_tier: int, threat_label: String, active_zombies: int)
signal zombie_killed(was_headshot: bool, world_pos: Vector3, killer_peer_id: int, allow_powerup_drop: bool)
signal zone_state_changed(new_state: int)
signal wave_intermission_started(next_wave: int, duration: float)
signal wave_started(wave_number: int, total_zombies: int)
signal wave_cleared(wave_number: int)
signal wave_state_updated(
	wave_number: int,
	phase: int,
	zombies_remaining: int,
	total_in_wave: int,
	intermission_left: float,
	intermission_dur: float,
	active_spawned: int
)

enum ZoneState {
	IDLE,
	NORMAL,
	BEACON_CHARGE,
	EXTRACTION_INBOUND,
	EXTRACTION_HORDE,
	EXTRACTED,
}

enum WavePhase {
	IDLE,
	INTERMISSION,
	ACTIVE,
}

const ZOMBIE_SCENE: PackedScene = preload("res://scenes/zombie.tscn")

const INITIAL_GRACE_DURATION: float = 6.0
const INTERMISSION_DURATION: float = 10.0
const URGENT_INTERMISSION_DURATION: float = 3.5
const POST_NUKE_SPAWN_PAUSE: float = 3.0
const MIN_SPAWN_DISTANCE: float = 12.5
const MAX_SPAWN_DISTANCE: float = 44.0
const HARD_MIN_DISTANCE: float = 8.5
const RECYCLE_FAR_DISTANCE: float = 58.0

# Milestone 6 elite unlock wave thresholds
const VOLATILE_RUNNER_UNLOCK_WAVE: int = 3
const ARMORED_BRUTE_UNLOCK_WAVE: int = 5
const ACID_SPITTER_UNLOCK_WAVE: int = 6

var zone_state: ZoneState = ZoneState.IDLE
var wave_phase: WavePhase = WavePhase.IDLE
var current_wave: int = 0
var next_wave_number: int = 1
var wave_total_zombies: int = 0
var wave_to_spawn: int = 0
var wave_zombies_remaining: int = 0
var intermission_remaining: float = 0.0
var intermission_duration: float = INITIAL_GRACE_DURATION

var elapsed_time: float = 0.0
var threat_ratio: float = 0.0
var threat_tier: int = 1
var threat_label: String = "WAVE 1"
var total_spawned: int = 0
var total_kills_tracked: int = 0
var last_spawn_was_concealed: bool = true

var _spawn_anchors: Array[Dictionary] = []
var _enemy_container: Node3D
var _player_ref: PlayerController
var _active_zombies: Array[ZombieEnemy] = []
var _focus_position: Vector3 = Vector3.ZERO
var _has_focus_position: bool = false
var _synced_active_count: int = 0
var _next_zombie_uid: int = 1
var _suppress_drops_during_nuke: bool = false

var _spawn_timer: float = 0.0
var _hud_sync_timer: float = 0.0
var _recycle_timer: float = 0.0
var _rng := RandomNumberGenerator.new()


func _ready() -> void:
	_rng.randomize()


func _is_host() -> bool:
	return NetworkManager == null or not NetworkManager.is_multiplayer_active() or NetworkManager.is_host()


func setup(
	spawn_anchors: Array[Dictionary],
	enemy_container: Node3D,
	player_ref: PlayerController,
	run_seed: int = -1
) -> void:
	_spawn_anchors = spawn_anchors
	_enemy_container = enemy_container
	_player_ref = player_ref
	if run_seed >= 0:
		_rng.seed = run_seed ^ 0x51A7F3
	else:
		_rng.randomize()


func start_run() -> void:
	clear_all_enemies()
	elapsed_time = 0.0
	current_wave = 0
	next_wave_number = 1
	wave_total_zombies = 0
	wave_to_spawn = 0
	wave_zombies_remaining = 0
	total_spawned = 0
	total_kills_tracked = 0
	_synced_active_count = 0
	_next_zombie_uid = 1
	_has_focus_position = false
	_suppress_drops_during_nuke = false
	_spawn_timer = 0.0
	_hud_sync_timer = 0.0
	_recycle_timer = 0.0

	set_zone_state(ZoneState.NORMAL)
	if _is_host():
		_begin_intermission(1, INITIAL_GRACE_DURATION)
	else:
		wave_phase = WavePhase.INTERMISSION
		intermission_duration = INITIAL_GRACE_DURATION
		intermission_remaining = INITIAL_GRACE_DURATION
	_recompute_threat_metrics()
	_emit_hud_sync(true)


func stop_run() -> void:
	zone_state = ZoneState.IDLE
	wave_phase = WavePhase.IDLE


func set_zone_state(new_state: ZoneState, focus_pos: Vector3 = Vector3.ZERO, use_focus: bool = false) -> void:
	if zone_state == new_state and _has_focus_position == use_focus:
		return
	zone_state = new_state
	_has_focus_position = use_focus
	_focus_position = focus_pos

	# Keep beacon / final extraction boarding intense if we were mid-intermission
	if _is_host() and wave_phase == WavePhase.INTERMISSION:
		if zone_state == ZoneState.BEACON_CHARGE or zone_state == ZoneState.EXTRACTION_HORDE:
			intermission_remaining = minf(intermission_remaining, URGENT_INTERMISSION_DURATION)

	_recompute_threat_metrics()
	zone_state_changed.emit(int(zone_state))
	_emit_hud_sync(false)


func clear_all_enemies() -> void:
	for z in _active_zombies:
		if is_instance_valid(z):
			z.queue_free()
	_active_zombies.clear()
	if _is_host() and _enemy_container != null and is_instance_valid(_enemy_container):
		for child in _enemy_container.get_children():
			child.queue_free()
	wave_to_spawn = 0
	wave_zombies_remaining = 0


func get_active_zombie_count() -> int:
	if not _is_host():
		return _synced_active_count
	_prune_freed_zombies()
	return _active_zombies.size()


func get_wave_zombies_remaining() -> int:
	if not _is_host():
		return wave_zombies_remaining
	_prune_freed_zombies()
	wave_zombies_remaining = wave_to_spawn + _active_zombies.size()
	return wave_zombies_remaining


## Wipes all currently spawned/alive zombies on the map (triggered by Nuke power-up).
## Remaining unspawned zombies of the wave pause briefly before resuming; if none remain
## to spawn, the wave clears immediately.
func nuke_all_spawned_zombies() -> int:
	if not _is_host():
		return 0
	_prune_freed_zombies()
	var snapshot: Array[ZombieEnemy] = _active_zombies.duplicate()
	var wiped: int = 0
	_suppress_drops_during_nuke = true
	for z in snapshot:
		if is_instance_valid(z) and z.is_alive():
			if z.kill_by_nuke():
				wiped += 1
	_suppress_drops_during_nuke = false

	if wave_phase == WavePhase.ACTIVE and wave_to_spawn > 0:
		_spawn_timer = maxf(_spawn_timer, POST_NUKE_SPAWN_PAUSE)

	_emit_hud_sync(true)
	return wiped


func get_current_spawn_interval() -> float:
	var w: int = maxi(current_wave, 1)
	var extra_players: int = maxi(0, _get_standing_players().size() - 1)
	# Gentle start on Wave 1 (3.4s) tapering smoothly down toward 0.65s on high waves
	var base: float = maxf(0.65, 3.40 - float(w - 1) * 0.38)
	base /= (1.0 + float(extra_players) * 0.18)
	match zone_state:
		ZoneState.BEACON_CHARGE:
			return maxf(0.55, base * 0.85)
		ZoneState.EXTRACTION_INBOUND:
			return maxf(0.55, base * 0.88)
		ZoneState.EXTRACTION_HORDE:
			return maxf(0.45, base * 0.72)
		_:
			return base


func get_max_concurrent_zombies() -> int:
	var w: int = maxi(current_wave, 1)
	var extra_players: int = maxi(0, _get_standing_players().size() - 1)
	# Wave 1 starts with at most 4 active zombies at once for solo players
	var base: int = mini(4 + (w - 1) * 2, 22) + extra_players * 3
	match zone_state:
		ZoneState.BEACON_CHARGE:
			return mini(base + 2, 30)
		ZoneState.EXTRACTION_INBOUND:
			return mini(base + 2, 30)
		ZoneState.EXTRACTION_HORDE:
			return mini(base + 4, 34)
		_:
			return mini(base, 30)


func _compute_wave_total(wave_num: int) -> int:
	var w: int = maxi(wave_num, 1)
	var extra_players: int = maxi(0, _get_standing_players().size() - 1)
	# W1: 6, W2: 9, W3: 13, W4: 17, W5: 23, W6: 30, W7: 37, W8: 46 ...
	var solo_total: int = 6 + (w - 1) * 3 + int(floor(float(w - 1) * float(w - 2) * 0.45))
	return solo_total + extra_players * (2 + w)


func _process(delta: float) -> void:
	if zone_state == ZoneState.IDLE or zone_state == ZoneState.EXTRACTED:
		return

	elapsed_time += delta

	if not _is_host():
		# Smooth client countdown interpolation between host sync ticks
		if wave_phase == WavePhase.INTERMISSION and intermission_remaining > 0.0:
			intermission_remaining = maxf(0.0, intermission_remaining - delta)
		return

	_recompute_threat_metrics()
	_prune_freed_zombies()

	match wave_phase:
		WavePhase.INTERMISSION:
			intermission_remaining = maxf(0.0, intermission_remaining - delta)
			if intermission_remaining <= 0.0:
				_start_next_wave()
		WavePhase.ACTIVE:
			_recycle_timer += delta
			if _recycle_timer >= 2.5:
				_recycle_timer = 0.0
				_recycle_distant_zombies()

			wave_zombies_remaining = wave_to_spawn + _active_zombies.size()
			if wave_to_spawn <= 0 and _active_zombies.is_empty():
				_complete_current_wave()
			else:
				var max_concurrent: int = get_max_concurrent_zombies()
				if wave_to_spawn > 0 and _active_zombies.size() < max_concurrent:
					_spawn_timer -= delta
					if _spawn_timer <= 0.0:
						var spawned: bool = _spawn_one_zombie()
						if spawned:
							_spawn_timer = get_current_spawn_interval() * _rng.randf_range(0.88, 1.12)
						else:
							_spawn_timer = 0.50

	_hud_sync_timer += delta
	if _hud_sync_timer >= 0.25:
		_hud_sync_timer = 0.0
		_emit_hud_sync(true)


func _begin_intermission(target_next_wave: int, duration: float) -> void:
	wave_phase = WavePhase.INTERMISSION
	next_wave_number = target_next_wave
	intermission_duration = maxf(duration, 0.5)
	intermission_remaining = intermission_duration
	wave_to_spawn = 0
	wave_zombies_remaining = 0

	if NetworkManager != null and NetworkManager.is_multiplayer_active():
		rpc_notify_intermission_started.rpc(next_wave_number, intermission_duration)
	else:
		wave_intermission_started.emit(next_wave_number, intermission_duration)
	_emit_hud_sync(true)


func _start_next_wave() -> void:
	current_wave = maxi(current_wave + 1, next_wave_number)
	next_wave_number = current_wave + 1
	wave_phase = WavePhase.ACTIVE
	intermission_remaining = 0.0

	wave_total_zombies = _compute_wave_total(current_wave)
	wave_to_spawn = wave_total_zombies
	wave_zombies_remaining = wave_total_zombies
	# Brief pause before the very first zombie of the wave steps out
	_spawn_timer = 0.85
	_recompute_threat_metrics()

	if NetworkManager != null and NetworkManager.is_multiplayer_active():
		rpc_notify_wave_started.rpc(current_wave, wave_total_zombies)
	else:
		AudioManager.play_wave_start()
		wave_started.emit(current_wave, wave_total_zombies)
	_emit_hud_sync(true)


func _complete_current_wave() -> void:
	if wave_phase != WavePhase.ACTIVE:
		return
	var cleared_wave: int = current_wave
	var break_duration: float = INTERMISSION_DURATION
	if zone_state == ZoneState.BEACON_CHARGE or zone_state == ZoneState.EXTRACTION_HORDE:
		break_duration = URGENT_INTERMISSION_DURATION

	if NetworkManager != null and NetworkManager.is_multiplayer_active():
		rpc_notify_wave_cleared.rpc(cleared_wave)
	else:
		AudioManager.play_wave_clear()
		wave_cleared.emit(cleared_wave)

	_begin_intermission(cleared_wave + 1, break_duration)


func _emit_hud_sync(broadcast_rpc: bool) -> void:
	var active_count: int = _active_zombies.size() if _is_host() else _synced_active_count
	if _is_host():
		wave_zombies_remaining = wave_to_spawn + active_count
	threat_updated.emit(elapsed_time, threat_ratio, threat_tier, threat_label, active_count)
	wave_state_updated.emit(
		current_wave,
		int(wave_phase),
		wave_zombies_remaining,
		wave_total_zombies,
		intermission_remaining,
		intermission_duration,
		active_count
	)
	if broadcast_rpc and _is_host() and NetworkManager != null and NetworkManager.is_multiplayer_active():
		rpc_sync_wave_state.rpc(
			elapsed_time,
			current_wave,
			next_wave_number,
			int(wave_phase),
			wave_zombies_remaining,
			wave_total_zombies,
			intermission_remaining,
			intermission_duration,
			active_count,
			threat_ratio,
			threat_tier,
			threat_label
		)


@rpc("authority", "call_remote", "unreliable")
func rpc_sync_wave_state(
	host_elapsed: float,
	host_wave: int,
	host_next_wave: int,
	host_phase: int,
	host_remaining: int,
	host_total: int,
	host_intermission: float,
	host_intermission_dur: float,
	host_active_count: int,
	host_ratio: float,
	host_tier: int,
	host_label: String
) -> void:
	elapsed_time = host_elapsed
	current_wave = host_wave
	next_wave_number = host_next_wave
	match host_phase:
		WavePhase.INTERMISSION:
			wave_phase = WavePhase.INTERMISSION
		WavePhase.ACTIVE:
			wave_phase = WavePhase.ACTIVE
		_:
			wave_phase = WavePhase.IDLE
	wave_zombies_remaining = host_remaining
	wave_total_zombies = host_total
	intermission_remaining = host_intermission
	intermission_duration = maxf(host_intermission_dur, 0.5)
	_synced_active_count = host_active_count
	threat_ratio = host_ratio
	threat_tier = host_tier
	threat_label = host_label
	threat_updated.emit(elapsed_time, threat_ratio, threat_tier, threat_label, _synced_active_count)
	wave_state_updated.emit(
		current_wave,
		int(wave_phase),
		wave_zombies_remaining,
		wave_total_zombies,
		intermission_remaining,
		intermission_duration,
		_synced_active_count
	)


@rpc("authority", "call_local", "reliable")
func rpc_notify_intermission_started(target_next_wave: int, duration: float) -> void:
	wave_phase = WavePhase.INTERMISSION
	next_wave_number = target_next_wave
	intermission_duration = maxf(duration, 0.5)
	intermission_remaining = intermission_duration
	wave_intermission_started.emit(target_next_wave, duration)


@rpc("authority", "call_local", "reliable")
func rpc_notify_wave_started(wave_num: int, total_z: int) -> void:
	current_wave = wave_num
	next_wave_number = wave_num + 1
	wave_phase = WavePhase.ACTIVE
	wave_total_zombies = total_z
	wave_zombies_remaining = total_z
	intermission_remaining = 0.0
	AudioManager.play_wave_start()
	wave_started.emit(wave_num, total_z)


@rpc("authority", "call_local", "reliable")
func rpc_notify_wave_cleared(wave_num: int) -> void:
	AudioManager.play_wave_clear()
	wave_cleared.emit(wave_num)


func _recompute_threat_metrics() -> void:
	var w: int = maxi(current_wave, 1)
	var wave_factor: float = clampf(float(w - 1) / 7.0, 0.0, 1.0)
	var state_bonus: float = 0.0
	match zone_state:
		ZoneState.BEACON_CHARGE:
			state_bonus = 0.15
		ZoneState.EXTRACTION_INBOUND:
			state_bonus = 0.12
		ZoneState.EXTRACTION_HORDE:
			state_bonus = 0.25
		_:
			state_bonus = 0.0

	threat_ratio = clampf(wave_factor + state_bonus, 0.0, 1.0)
	threat_tier = clampi(w, 1, 99)
	if w <= 1:
		threat_label = "LOW"
	elif w <= 3:
		threat_label = "ELEVATED"
	elif w <= 5:
		threat_label = "HIGH"
	elif w <= 7:
		threat_label = "CRITICAL"
	else:
		threat_label = "OVERRUN"


func _get_standing_players() -> Array[PlayerController]:
	var out: Array[PlayerController] = []
	var tree: SceneTree = get_tree()
	if tree != null:
		for node in tree.get_nodes_in_group(&"players"):
			if is_instance_valid(node) and node is PlayerController:
				var p := node as PlayerController
				if p.is_standing():
					out.append(p)
	if out.is_empty() and _player_ref != null and is_instance_valid(_player_ref):
		out.append(_player_ref)
	return out


func get_active_elite_count() -> int:
	_prune_freed_zombies()
	var count: int = 0
	for z in _active_zombies:
		if is_instance_valid(z) and z.is_alive() and z.is_elite():
			count += 1
	return count


func get_active_archetype_count(arch: ZombieEnemy.Archetype) -> int:
	_prune_freed_zombies()
	var count: int = 0
	for z in _active_zombies:
		if is_instance_valid(z) and z.is_alive() and z.archetype == arch:
			count += 1
	return count


func get_max_concurrent_elites() -> int:
	var w: int = maxi(current_wave, 1)
	if w < VOLATILE_RUNNER_UNLOCK_WAVE:
		return 0
	var extra_players: int = maxi(0, _get_standing_players().size() - 1)
	var base_cap: int = 1
	if w >= 7:
		base_cap = 4
	elif w >= 5:
		base_cap = 3
	elif w >= 4:
		base_cap = 2
	var max_by_share: int = maxi(1, int(floor(float(get_max_concurrent_zombies()) * 0.35)))
	return mini(base_cap + extra_players, mini(6, max_by_share))


func _get_archetype_concurrent_cap(arch: ZombieEnemy.Archetype, wave_num: int) -> int:
	var extra_players: int = maxi(0, _get_standing_players().size() - 1)
	match arch:
		ZombieEnemy.Archetype.VOLATILE_RUNNER:
			if wave_num < VOLATILE_RUNNER_UNLOCK_WAVE:
				return 0
			if wave_num == 3:
				return 1
			if wave_num <= 5:
				return 2
			return mini(3 + (1 if extra_players >= 2 else 0), 4)
		ZombieEnemy.Archetype.ARMORED_BRUTE:
			if wave_num < ARMORED_BRUTE_UNLOCK_WAVE:
				return 0
			return 1 if wave_num <= 6 else 2
		ZombieEnemy.Archetype.ACID_SPITTER:
			if wave_num < ACID_SPITTER_UNLOCK_WAVE:
				return 0
			return 1 if wave_num <= 7 else 2
		_:
			return 999


func _choose_spawn_archetype(wave_num: int) -> ZombieEnemy.Archetype:
	# Waves 1-2 stay focused on standard walkers so early waves are approachable
	if wave_num < VOLATILE_RUNNER_UNLOCK_WAVE:
		return ZombieEnemy.Archetype.WALKER

	var active_elites: int = get_active_elite_count()
	if active_elites >= get_max_concurrent_elites():
		return ZombieEnemy.Archetype.WALKER

	# Overall chance for a spawn to be an elite scales modestly by wave
	var elite_chance: float = clampf(0.14 + float(wave_num - 3) * 0.04, 0.14, 0.34)
	if zone_state == ZoneState.EXTRACTION_HORDE:
		elite_chance = minf(elite_chance + 0.08, 0.42)
	if _rng.randf() >= elite_chance:
		return ZombieEnemy.Archetype.WALKER

	# Build weighted pool of eligible elites that are currently under their strict caps
	var pool: Array[Dictionary] = []
	if wave_num >= VOLATILE_RUNNER_UNLOCK_WAVE:
		if get_active_archetype_count(ZombieEnemy.Archetype.VOLATILE_RUNNER) < _get_archetype_concurrent_cap(ZombieEnemy.Archetype.VOLATILE_RUNNER, wave_num):
			pool.append({"arch": ZombieEnemy.Archetype.VOLATILE_RUNNER, "weight": 0.52})
	if wave_num >= ARMORED_BRUTE_UNLOCK_WAVE:
		if get_active_archetype_count(ZombieEnemy.Archetype.ARMORED_BRUTE) < _get_archetype_concurrent_cap(ZombieEnemy.Archetype.ARMORED_BRUTE, wave_num):
			pool.append({"arch": ZombieEnemy.Archetype.ARMORED_BRUTE, "weight": 0.28})
	if wave_num >= ACID_SPITTER_UNLOCK_WAVE:
		if get_active_archetype_count(ZombieEnemy.Archetype.ACID_SPITTER) < _get_archetype_concurrent_cap(ZombieEnemy.Archetype.ACID_SPITTER, wave_num):
			pool.append({"arch": ZombieEnemy.Archetype.ACID_SPITTER, "weight": 0.26})

	if pool.is_empty():
		return ZombieEnemy.Archetype.WALKER

	var total_w: float = 0.0
	for entry in pool:
		total_w += float(entry["weight"])
	var roll: float = _rng.randf() * total_w
	var accum: float = 0.0
	for entry in pool:
		accum += float(entry["weight"])
		if roll <= accum:
			return entry["arch"] as ZombieEnemy.Archetype
	return pool[0]["arch"] as ZombieEnemy.Archetype


func _spawn_one_zombie() -> bool:
	if _enemy_container == null or _spawn_anchors.is_empty() or wave_to_spawn <= 0:
		return false

	var pick: Dictionary = _pick_concealed_spawn_anchor()
	if pick.is_empty():
		return false

	var marker: Marker3D = pick["marker"]
	last_spawn_was_concealed = bool(pick["concealed"])

	var zombie := ZOMBIE_SCENE.instantiate() as ZombieEnemy
	zombie.name = "Zombie_%d" % _next_zombie_uid
	_next_zombie_uid += 1

	var w: int = maxi(current_wave, 1)
	var chosen_arch: ZombieEnemy.Archetype = _choose_spawn_archetype(w)

	# Wave-scaled baseline walker stats
	var base_hp: float = 75.0 + float(w - 1) * 24.0
	var base_speed: float = minf(2.55 + float(w - 1) * 0.24, 5.10)
	var base_dmg: float = minf(14.0 + float(w - 1) * 2.0, 30.0)

	var hp: float = base_hp
	var speed: float = base_speed
	var dmg: float = base_dmg

	match chosen_arch:
		ZombieEnemy.Archetype.VOLATILE_RUNNER:
			hp = base_hp * 0.58
			speed = clampf(base_speed * 1.75 * _rng.randf_range(0.96, 1.06), 4.65, 7.60)
			dmg = base_dmg * 0.85
		ZombieEnemy.Archetype.ARMORED_BRUTE:
			hp = base_hp * 3.75
			speed = clampf(base_speed * 0.68 * _rng.randf_range(0.95, 1.05), 1.85, 3.35)
			dmg = minf(base_dmg * 1.65, 48.0)
		ZombieEnemy.Archetype.ACID_SPITTER:
			hp = base_hp * 0.90
			speed = clampf(base_speed * 0.96 * _rng.randf_range(0.95, 1.05), 2.30, 4.60)
			dmg = base_dmg * 0.80
		_:
			var sprinter_chance: float = 0.0 if w <= 2 else clampf(float(w - 2) * 0.08, 0.0, 0.42)
			if zone_state == ZoneState.EXTRACTION_HORDE and w >= 2:
				sprinter_chance = minf(sprinter_chance + 0.12, 0.54)
			var is_fast_walker: bool = _rng.randf() < sprinter_chance
			speed = clampf(base_speed * (1.18 if is_fast_walker else 1.0) * _rng.randf_range(0.93, 1.08), 2.35, 5.95)

	var jitter := Vector3(_rng.randf_range(-0.65, 0.65), 0.0, _rng.randf_range(-0.65, 0.65))
	var spawn_pos: Vector3 = marker.global_position + jitter
	var initial_target: PlayerController = _find_nearest_player_to(spawn_pos)

	# Configure archetype BEFORE add_child so MultiplayerSpawner replicates sync_archetype on spawn
	zombie.configure_archetype(chosen_arch)
	zombie.configure_stats(hp, speed, dmg, initial_target)
	zombie.died.connect(_on_zombie_died)
	zombie.position = spawn_pos
	zombie.sync_position = spawn_pos

	_enemy_container.add_child(zombie, true)
	zombie.global_position = spawn_pos
	zombie.sync_position = spawn_pos

	_active_zombies.append(zombie)
	wave_to_spawn = maxi(0, wave_to_spawn - 1)
	wave_zombies_remaining = wave_to_spawn + _active_zombies.size()
	total_spawned += 1
	return true


func _find_nearest_player_to(world_pos: Vector3) -> PlayerController:
	var players: Array[PlayerController] = _get_standing_players()
	if players.is_empty():
		return _player_ref
	var best: PlayerController = players[0]
	var best_d2: float = world_pos.distance_squared_to(best.global_position)
	for i in range(1, players.size()):
		var d2: float = world_pos.distance_squared_to(players[i].global_position)
		if d2 < best_d2:
			best_d2 = d2
			best = players[i]
	return best


func _pick_concealed_spawn_anchor() -> Dictionary:
	var players: Array[PlayerController] = _get_standing_players()
	if players.is_empty():
		var fallback_a: Dictionary = _spawn_anchors[_rng.randi() % _spawn_anchors.size()]
		return {"marker": fallback_a["marker"], "concealed": true}

	var ref_player: PlayerController = players[0]
	var space_state: PhysicsDirectSpaceState3D = ref_player.get_world_3d().direct_space_state if ref_player.is_inside_tree() else null

	var tier1_ideal: Array[Dictionary] = []
	var tier2_concealed: Array[Dictionary] = []
	var tier3_far: Array[Dictionary] = []

	var max_dist: float = 34.0 if zone_state == ZoneState.EXTRACTION_HORDE else MAX_SPAWN_DISTANCE

	for anchor in _spawn_anchors:
		var marker: Marker3D = anchor.get("marker")
		if marker == null or not is_instance_valid(marker):
			continue
		var mpos: Vector3 = marker.global_position
		var nearest_dist: float = INF
		var concealed_from_all: bool = true

		for p in players:
			var d: float = mpos.distance_to(p.global_position)
			if d < nearest_dist:
				nearest_dist = d
			if concealed_from_all:
				var eye_pos: Vector3 = p.global_position + Vector3(0.0, 1.62, 0.0)
				if not _is_anchor_concealed(anchor, eye_pos, space_state, p == _player_ref):
					concealed_from_all = false

		if nearest_dist < HARD_MIN_DISTANCE:
			continue

		if concealed_from_all:
			var in_band: bool = (nearest_dist >= MIN_SPAWN_DISTANCE and nearest_dist <= max_dist)
			if zone_state == ZoneState.EXTRACTION_HORDE and _has_focus_position:
				var dist_bus: float = mpos.distance_to(_focus_position)
				in_band = in_band or (nearest_dist >= MIN_SPAWN_DISTANCE and dist_bus <= 32.0)
			if in_band:
				tier1_ideal.append({"marker": marker, "concealed": true})
			else:
				tier2_concealed.append({"marker": marker, "concealed": true})
		elif nearest_dist >= 18.0:
			tier3_far.append({"marker": marker, "concealed": false})

	if not tier1_ideal.is_empty():
		return tier1_ideal[_rng.randi() % tier1_ideal.size()]
	if not tier2_concealed.is_empty():
		return tier2_concealed[_rng.randi() % tier2_concealed.size()]
	if not tier3_far.is_empty():
		return tier3_far[_rng.randi() % tier3_far.size()]

	var farthest_marker: Marker3D = null
	var best_d: float = -1.0
	for anchor in _spawn_anchors:
		var m: Marker3D = anchor.get("marker")
		if m == null or not is_instance_valid(m):
			continue
		var d: float = m.global_position.distance_to(ref_player.global_position)
		if d > best_d:
			best_d = d
			farthest_marker = m
	if farthest_marker != null:
		return {"marker": farthest_marker, "concealed": false}
	return {}


func _is_anchor_concealed(
	anchor: Dictionary,
	eye_pos: Vector3,
	space_state: PhysicsDirectSpaceState3D,
	use_screen_notifier: bool = true
) -> bool:
	if use_screen_notifier:
		var notifier: VisibleOnScreenNotifier3D = anchor.get("notifier")
		if notifier != null and is_instance_valid(notifier):
			if not notifier.is_on_screen():
				return true

	var marker: Marker3D = anchor.get("marker")
	if marker == null or space_state == null:
		return false

	var target_pos: Vector3 = marker.global_position + Vector3(0.0, 1.25, 0.0)
	var query := PhysicsRayQueryParameters3D.create(eye_pos, target_pos)
	query.collision_mask = 1
	query.collide_with_areas = false
	query.collide_with_bodies = true
	var hit: Dictionary = space_state.intersect_ray(query)
	return not hit.is_empty()


func _recycle_distant_zombies() -> void:
	var players: Array[PlayerController] = _get_standing_players()
	if players.is_empty():
		return
	for i in range(_active_zombies.size() - 1, -1, -1):
		var z: ZombieEnemy = _active_zombies[i]
		if not is_instance_valid(z) or not z.is_alive():
			_active_zombies.remove_at(i)
			continue
		var min_d: float = INF
		for p in players:
			min_d = minf(min_d, z.global_position.distance_to(p.global_position))
		if min_d > RECYCLE_FAR_DISTANCE:
			# Return recycled zombie to the current wave's spawn queue so waves never soft-lock
			z.queue_free()
			_active_zombies.remove_at(i)
			if wave_phase == WavePhase.ACTIVE:
				wave_to_spawn += 1


func _on_zombie_died(zombie: ZombieEnemy, was_headshot: bool) -> void:
	var death_pos: Vector3 = zombie.global_position if is_instance_valid(zombie) else Vector3.ZERO
	var killer_id: int = zombie.last_attacker_peer_id if is_instance_valid(zombie) else 1
	_active_zombies.erase(zombie)
	total_kills_tracked += 1
	wave_zombies_remaining = wave_to_spawn + _active_zombies.size()

	var allow_drop: bool = not _suppress_drops_during_nuke
	zombie_killed.emit(was_headshot, death_pos, killer_id, allow_drop)
	_emit_hud_sync(true)

	if wave_phase == WavePhase.ACTIVE and wave_to_spawn <= 0 and _active_zombies.is_empty():
		_complete_current_wave()


func _prune_freed_zombies() -> void:
	for i in range(_active_zombies.size() - 1, -1, -1):
		var z: ZombieEnemy = _active_zombies[i]
		if not is_instance_valid(z) or not z.is_alive():
			_active_zombies.remove_at(i)
