class_name PowerUpManager
extends Node3D

## Manages classic Zombies perk / power-up drops (Max Ammo, Insta-Kill, Nuke).
## Host-authoritative drop rolling, fair shuffle-bag distribution, proximity pickup,
## active Insta-Kill timer synchronization, and multiplayer RPC broadcast.

signal powerup_spawned(drop_type: int, world_pos: Vector3)
signal powerup_collected(drop_type: int, collector_peer_id: int)
signal insta_kill_changed(active: bool, seconds_remaining: float, max_duration: float)
signal max_ammo_triggered(collector_peer_id: int)
signal nuke_triggered(collector_peer_id: int)

const INSTA_KILL_DURATION: float = 30.0
const DROP_LIFETIME: float = 25.0
const BASE_DROP_CHANCE: float = 0.085
const DROUGHT_BONUS_PER_KILL: float = 0.018
const MAX_DROP_CHANCE: float = 0.30
const MIN_DROP_COOLDOWN: float = 10.0
const MAX_ACTIVE_DROPS: int = 4
const NUKE_BONUS_POINTS: int = 400

## Read by ZombieEnemy.receive_damage() so Insta-Kill makes every bullet/melee/grenade lethal.
static var is_insta_kill_active: bool = false

var insta_kill_remaining: float = 0.0

var _drops_by_id: Dictionary = {} # int -> PowerUpDrop
var _next_drop_id: int = 1
var _drop_bag: Array[int] = []
var _last_bag_type: int = -1
var _drop_cooldown: float = 0.0
var _kills_since_drop: int = 0
var _drops_this_wave: int = 0
var _max_drops_this_wave: int = 3
var _hud_tick_accum: float = 0.0
var _rng := RandomNumberGenerator.new()


func _ready() -> void:
	_rng.randomize()


func _exit_tree() -> void:
	is_insta_kill_active = false


func _is_host() -> bool:
	return NetworkManager == null or not NetworkManager.is_multiplayer_active() or NetworkManager.is_host()


func reset_for_run(run_seed: int = -1) -> void:
	clear_all()
	if run_seed >= 0:
		_rng.seed = run_seed ^ 0x7E4B29
	else:
		_rng.randomize()
	_drop_bag.clear()
	_last_bag_type = -1
	_next_drop_id = 1
	_drop_cooldown = 3.0
	_kills_since_drop = 0
	_drops_this_wave = 0
	_max_drops_this_wave = 3


func clear_all() -> void:
	for drop in _drops_by_id.values():
		if drop != null and is_instance_valid(drop):
			drop.queue_free()
	_drops_by_id.clear()
	for child in get_children():
		child.queue_free()

	insta_kill_remaining = 0.0
	is_insta_kill_active = false
	_hud_tick_accum = 0.0
	insta_kill_changed.emit(false, 0.0, INSTA_KILL_DURATION)


func on_wave_started(wave_number: int) -> void:
	_drops_this_wave = 0
	_max_drops_this_wave = 3 if wave_number < 5 else 4


func get_active_drop_count() -> int:
	return _drops_by_id.size()


## Host-authoritative roll when a zombie is killed by a player (not by Nuke).
func try_spawn_drop_at(world_pos: Vector3) -> bool:
	if not _is_host():
		return false
	if _drop_cooldown > 0.0:
		return false
	if _drops_this_wave >= _max_drops_this_wave:
		return false
	if _drops_by_id.size() >= MAX_ACTIVE_DROPS:
		return false

	_kills_since_drop += 1
	var chance: float = minf(BASE_DROP_CHANCE + float(maxi(0, _kills_since_drop - 1)) * DROUGHT_BONUS_PER_KILL, MAX_DROP_CHANCE)
	if _rng.randf() >= chance:
		return false

	var chosen_type: int = _draw_next_drop_type()
	_kills_since_drop = 0
	_drop_cooldown = MIN_DROP_COOLDOWN
	_drops_this_wave += 1
	spawn_drop(chosen_type, world_pos)
	return true


## Spawns a specific power-up drop at world_pos (replicated to all peers in multiplayer).
func spawn_drop(drop_type: int, world_pos: Vector3) -> int:
	if not _is_host():
		return -1
	var id: int = _next_drop_id
	_next_drop_id += 1
	var safe_pos := Vector3(world_pos.x, maxf(world_pos.y, 0.0), world_pos.z)
	if NetworkManager != null and NetworkManager.is_multiplayer_active():
		rpc_spawn_powerup.rpc(id, drop_type, safe_pos)
	else:
		_apply_spawn_powerup(id, drop_type, safe_pos)
	return id


func _process(delta: float) -> void:
	if _drop_cooldown > 0.0:
		_drop_cooldown = maxf(0.0, _drop_cooldown - delta)

	# Update Insta-Kill active timer
	if insta_kill_remaining > 0.0:
		insta_kill_remaining = maxf(0.0, insta_kill_remaining - delta)
		is_insta_kill_active = insta_kill_remaining > 0.0
		_hud_tick_accum += delta
		if not is_insta_kill_active or _hud_tick_accum >= 0.1:
			_hud_tick_accum = 0.0
			insta_kill_changed.emit(is_insta_kill_active, insta_kill_remaining, INSTA_KILL_DURATION)
	elif is_insta_kill_active:
		is_insta_kill_active = false
		insta_kill_changed.emit(false, 0.0, INSTA_KILL_DURATION)

	if not _is_host() or _drops_by_id.is_empty():
		return

	var standing_players: Array[PlayerController] = _get_standing_players()
	var ids: Array = _drops_by_id.keys()
	for raw_id in ids:
		var id: int = int(raw_id)
		var drop: PowerUpDrop = _drops_by_id.get(id) as PowerUpDrop
		if drop == null or not is_instance_valid(drop):
			_drops_by_id.erase(id)
			continue

		if drop.is_expired():
			if NetworkManager != null and NetworkManager.is_multiplayer_active():
				rpc_despawn_powerup.rpc(id)
			else:
				_apply_despawn_powerup(id)
			continue

		if not drop.can_be_collected():
			continue

		for p in standing_players:
			if drop.is_player_in_pickup_range(p.global_position):
				var ptype: int = int(drop.drop_type)
				var collector_id: int = p.peer_id
				if NetworkManager != null and NetworkManager.is_multiplayer_active():
					rpc_collect_powerup.rpc(id, ptype, collector_id)
				else:
					_apply_collect_powerup(id, ptype, collector_id)
				break


func _draw_next_drop_type() -> int:
	if _drop_bag.is_empty():
		_drop_bag = [
			PowerUpDrop.PowerUpType.MAX_AMMO,
			PowerUpDrop.PowerUpType.INSTA_KILL,
			PowerUpDrop.PowerUpType.NUKE,
		]
		# Fisher-Yates shuffle
		for i in range(_drop_bag.size() - 1, 0, -1):
			var j: int = _rng.randi() % (i + 1)
			var tmp: int = _drop_bag[i]
			_drop_bag[i] = _drop_bag[j]
			_drop_bag[j] = tmp
		# Avoid pulling the exact same drop back-to-back across bag boundaries
		if _drop_bag.size() > 1 and _drop_bag[0] == _last_bag_type:
			var swap_idx: int = 1 + (_rng.randi() % (_drop_bag.size() - 1))
			var t: int = _drop_bag[0]
			_drop_bag[0] = _drop_bag[swap_idx]
			_drop_bag[swap_idx] = t

	var picked: int = int(_drop_bag.pop_front())
	_last_bag_type = picked
	return picked


func _get_standing_players() -> Array[PlayerController]:
	var out: Array[PlayerController] = []
	var tree: SceneTree = get_tree()
	if tree == null:
		return out
	for node in tree.get_nodes_in_group(&"players"):
		if is_instance_valid(node) and node is PlayerController:
			var p := node as PlayerController
			if p.is_standing():
				out.append(p)
	return out


func _apply_spawn_powerup(drop_id: int, drop_type: int, world_pos: Vector3) -> void:
	if _drops_by_id.has(drop_id):
		return
	var drop := PowerUpDrop.new()
	drop.name = "PowerUpDrop_%d" % drop_id
	drop.configure(drop_id, drop_type, world_pos, DROP_LIFETIME)
	add_child(drop)
	_drops_by_id[drop_id] = drop
	AudioManager.play_powerup_spawn(world_pos + Vector3(0.0, 1.0, 0.0))
	powerup_spawned.emit(drop_type, world_pos)


func _apply_despawn_powerup(drop_id: int) -> void:
	var drop: PowerUpDrop = _drops_by_id.get(drop_id) as PowerUpDrop
	_drops_by_id.erase(drop_id)
	if drop != null and is_instance_valid(drop):
		drop.queue_free()


func _apply_collect_powerup(drop_id: int, drop_type: int, collector_peer_id: int) -> void:
	var drop: PowerUpDrop = _drops_by_id.get(drop_id) as PowerUpDrop
	_drops_by_id.erase(drop_id)
	if drop != null and is_instance_valid(drop):
		drop.collected = true
		drop.spawn_pickup_burst()
		drop.queue_free()

	match drop_type:
		PowerUpDrop.PowerUpType.MAX_AMMO:
			AudioManager.play_powerup_max_ammo()
			max_ammo_triggered.emit(collector_peer_id)
		PowerUpDrop.PowerUpType.INSTA_KILL:
			insta_kill_remaining = INSTA_KILL_DURATION
			is_insta_kill_active = true
			_hud_tick_accum = 0.0
			AudioManager.play_powerup_insta_kill()
			insta_kill_changed.emit(true, insta_kill_remaining, INSTA_KILL_DURATION)
		PowerUpDrop.PowerUpType.NUKE:
			AudioManager.play_powerup_nuke()
			nuke_triggered.emit(collector_peer_id)

	powerup_collected.emit(drop_type, collector_peer_id)


@rpc("authority", "call_local", "reliable")
func rpc_spawn_powerup(drop_id: int, drop_type: int, world_pos: Vector3) -> void:
	_apply_spawn_powerup(drop_id, drop_type, world_pos)


@rpc("authority", "call_local", "reliable")
func rpc_despawn_powerup(drop_id: int) -> void:
	_apply_despawn_powerup(drop_id)


@rpc("authority", "call_local", "reliable")
func rpc_collect_powerup(drop_id: int, drop_type: int, collector_peer_id: int) -> void:
	_apply_collect_powerup(drop_id, drop_type, collector_peer_id)
