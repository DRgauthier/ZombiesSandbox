class_name Director
extends Node

## Milestone 3/5 Dynamic Zombie Spawner & Threat Pacing Director.
## Host acts as authoritative simulation for zombie spawning, threat pacing,
## multi-player concealment checks, and distance recycling.
## Spawns res://scenes/zombie.tscn into the Enemies container watched by MultiplayerSpawner
## so all connected clients automatically receive synced zombies.

signal threat_updated(elapsed_time: float, threat_ratio: float, threat_tier: int, threat_label: String, active_zombies: int)
signal zombie_killed(was_headshot: bool, world_pos: Vector3, killer_peer_id: int)
signal zone_state_changed(new_state: int)
signal scavenge_ammo_triggered(kills_milestone: int)

enum ZoneState {
	IDLE,
	NORMAL,
	BEACON_CHARGE,
	EXTRACTION_INBOUND,
	EXTRACTION_HORDE,
	EXTRACTED,
}

const ZOMBIE_SCENE: PackedScene = preload("res://scenes/zombie.tscn")

const THREAT_RAMP_DURATION: float = 240.0
const INITIAL_SPAWN_DELAY: float = 2.0
const MIN_SPAWN_DISTANCE: float = 12.5
const MAX_SPAWN_DISTANCE: float = 44.0
const HARD_MIN_DISTANCE: float = 8.5
const RECYCLE_FAR_DISTANCE: float = 58.0
const SCAVENGE_KILL_INTERVAL: int = 6

var zone_state: ZoneState = ZoneState.IDLE
var elapsed_time: float = 0.0
var threat_ratio: float = 0.0
var threat_tier: int = 1
var threat_label: String = "LOW"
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

var _spawn_timer: float = 0.0
var _hud_sync_timer: float = 0.0
var _recycle_timer: float = 0.0
var _rng := RandomNumberGenerator.new()


func _ready() -> void:
	_rng.randomize()


func _is_host() -> bool:
	return NetworkManager == null or NetworkManager.is_host()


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
	total_spawned = 0
	total_kills_tracked = 0
	_synced_active_count = 0
	_next_zombie_uid = 1
	_has_focus_position = false
	_spawn_timer = INITIAL_SPAWN_DELAY
	_hud_sync_timer = 0.0
	_recycle_timer = 0.0
	set_zone_state(ZoneState.NORMAL)
	_recompute_threat_metrics()
	threat_updated.emit(elapsed_time, threat_ratio, threat_tier, threat_label, get_active_zombie_count())


func stop_run() -> void:
	zone_state = ZoneState.IDLE


func set_zone_state(new_state: ZoneState, focus_pos: Vector3 = Vector3.ZERO, use_focus: bool = false) -> void:
	if zone_state == new_state and _has_focus_position == use_focus:
		return
	zone_state = new_state
	_has_focus_position = use_focus
	_focus_position = focus_pos
	_recompute_threat_metrics()
	zone_state_changed.emit(int(zone_state))
	threat_updated.emit(elapsed_time, threat_ratio, threat_tier, threat_label, get_active_zombie_count())


func clear_all_enemies() -> void:
	for z in _active_zombies:
		if is_instance_valid(z):
			z.queue_free()
	_active_zombies.clear()
	if _is_host() and _enemy_container != null and is_instance_valid(_enemy_container):
		for child in _enemy_container.get_children():
			child.queue_free()


func get_active_zombie_count() -> int:
	if not _is_host():
		return _synced_active_count
	_prune_freed_zombies()
	return _active_zombies.size()


func get_current_spawn_interval() -> float:
	var base: float = lerpf(2.35, 0.62, clampf(threat_ratio, 0.0, 1.0))
	var player_scale: float = 1.0 / (1.0 + maxf(0.0, float(_get_standing_players().size() - 1)) * 0.25)
	base *= player_scale
	match zone_state:
		ZoneState.BEACON_CHARGE:
			return maxf(0.40, base * 0.70)
		ZoneState.EXTRACTION_INBOUND:
			return maxf(0.42, base * 0.75)
		ZoneState.EXTRACTION_HORDE:
			return maxf(0.32, base * 0.55)
		_:
			return base


func get_max_concurrent_zombies() -> int:
	var extra_players: int = maxi(0, _get_standing_players().size() - 1)
	var base: int = int(round(lerpf(8.0, 20.0, clampf(threat_ratio, 0.0, 1.0)))) + extra_players * 4
	match zone_state:
		ZoneState.BEACON_CHARGE:
			return mini(base + 4, 32)
		ZoneState.EXTRACTION_INBOUND:
			return mini(base + 3, 32)
		ZoneState.EXTRACTION_HORDE:
			return mini(base + 8, 36)
		_:
			return mini(base, 32)


func _process(delta: float) -> void:
	if zone_state == ZoneState.IDLE or zone_state == ZoneState.EXTRACTED:
		return

	if not _is_host():
		# Clients receive authoritative threat & zombie count via rpc_sync_threat
		elapsed_time += delta
		return

	elapsed_time += delta
	_recompute_threat_metrics()
	_prune_freed_zombies()

	_recycle_timer += delta
	if _recycle_timer >= 2.5:
		_recycle_timer = 0.0
		_recycle_distant_zombies()

	var max_concurrent: int = get_max_concurrent_zombies()
	if _active_zombies.size() < max_concurrent:
		_spawn_timer -= delta
		if _spawn_timer <= 0.0:
			var spawned: bool = _spawn_one_zombie()
			if spawned:
				_spawn_timer = get_current_spawn_interval() * _rng.randf_range(0.85, 1.15)
			else:
				_spawn_timer = 0.45

	_hud_sync_timer += delta
	if _hud_sync_timer >= 0.25:
		_hud_sync_timer = 0.0
		var count: int = _active_zombies.size()
		threat_updated.emit(elapsed_time, threat_ratio, threat_tier, threat_label, count)
		if NetworkManager != null and NetworkManager.is_multiplayer_active():
			rpc_sync_threat.rpc(elapsed_time, threat_ratio, threat_tier, threat_label, count)


@rpc("authority", "call_remote", "unreliable")
func rpc_sync_threat(
	host_elapsed: float,
	host_ratio: float,
	host_tier: int,
	host_label: String,
	host_active_count: int
) -> void:
	elapsed_time = host_elapsed
	threat_ratio = host_ratio
	threat_tier = host_tier
	threat_label = host_label
	_synced_active_count = host_active_count
	threat_updated.emit(elapsed_time, threat_ratio, threat_tier, threat_label, _synced_active_count)


func _recompute_threat_metrics() -> void:
	var time_factor: float = clampf(elapsed_time / THREAT_RAMP_DURATION, 0.0, 1.15)
	var state_bonus: float = 0.0
	match zone_state:
		ZoneState.BEACON_CHARGE:
			state_bonus = 0.22
		ZoneState.EXTRACTION_INBOUND:
			state_bonus = 0.16
		ZoneState.EXTRACTION_HORDE:
			state_bonus = 0.38
		_:
			state_bonus = 0.0

	threat_ratio = clampf(time_factor + state_bonus, 0.0, 1.35)
	if threat_ratio < 0.20:
		threat_tier = 1
		threat_label = "LOW"
	elif threat_ratio < 0.45:
		threat_tier = 2
		threat_label = "ELEVATED"
	elif threat_ratio < 0.72:
		threat_tier = 3
		threat_label = "HIGH"
	elif threat_ratio < 0.98:
		threat_tier = 4
		threat_label = "CRITICAL"
	else:
		threat_tier = 5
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


func _spawn_one_zombie() -> bool:
	if _enemy_container == null or _spawn_anchors.is_empty():
		return false

	var pick: Dictionary = _pick_concealed_spawn_anchor()
	if pick.is_empty():
		return false

	var marker: Marker3D = pick["marker"]
	last_spawn_was_concealed = bool(pick["concealed"])

	var zombie := ZOMBIE_SCENE.instantiate() as ZombieEnemy
	zombie.name = "Zombie_%d" % _next_zombie_uid
	_next_zombie_uid += 1

	var t_norm: float = clampf(threat_ratio, 0.0, 1.15)
	var hp: float = lerpf(85.0, 178.0, clampf(t_norm, 0.0, 1.0))
	var base_speed: float = lerpf(2.95, 5.10, clampf(t_norm, 0.0, 1.0))
	var sprinter_chance: float = lerpf(0.04, 0.46, clampf(t_norm, 0.0, 1.0))
	if zone_state == ZoneState.EXTRACTION_HORDE:
		sprinter_chance = minf(sprinter_chance + 0.15, 0.65)
	var is_sprinter: bool = _rng.randf() < sprinter_chance
	var speed: float = base_speed * (1.22 if is_sprinter else 1.0) * _rng.randf_range(0.92, 1.10)
	speed = clampf(speed, 2.75, 6.45)
	var dmg: float = lerpf(16.0, 28.0, clampf(t_norm, 0.0, 1.0))

	var jitter := Vector3(_rng.randf_range(-0.65, 0.65), 0.0, _rng.randf_range(-0.65, 0.65))
	var spawn_pos: Vector3 = marker.global_position + jitter
	var initial_target: PlayerController = _find_nearest_player_to(spawn_pos)

	zombie.configure_stats(hp, speed, dmg, initial_target)
	zombie.died.connect(_on_zombie_died)
	zombie.position = spawn_pos
	zombie.sync_position = spawn_pos

	_enemy_container.add_child(zombie, true)
	zombie.global_position = spawn_pos
	zombie.sync_position = spawn_pos

	_active_zombies.append(zombie)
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
			z.queue_free()
			_active_zombies.remove_at(i)


func _on_zombie_died(zombie: ZombieEnemy, was_headshot: bool) -> void:
	var death_pos: Vector3 = zombie.global_position if is_instance_valid(zombie) else Vector3.ZERO
	var killer_id: int = zombie.last_attacker_peer_id if is_instance_valid(zombie) else 1
	_active_zombies.erase(zombie)
	total_kills_tracked += 1
	zombie_killed.emit(was_headshot, death_pos, killer_id)
	threat_updated.emit(elapsed_time, threat_ratio, threat_tier, threat_label, _active_zombies.size())

	if total_kills_tracked % SCAVENGE_KILL_INTERVAL == 0:
		scavenge_ammo_triggered.emit(total_kills_tracked)


func _prune_freed_zombies() -> void:
	for i in range(_active_zombies.size() - 1, -1, -1):
		if not is_instance_valid(_active_zombies[i]):
			_active_zombies.remove_at(i)
