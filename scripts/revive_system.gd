class_name ReviveSystem
extends Node

## Milestone 5 Downed & Revive System.
## - Player reaching 0 HP drops into a downed crawl state with a 45-second bleedout timer.
## - Teammates can revive by holding [F] nearby for 3 seconds, restoring 50% HP.
## - Total party wipe returns the lobby back to the Safe Hub with run loss penalties applied.

signal player_downed_announced(peer_id: int, player_name: String)
signal player_revived(target_peer_id: int, reviver_peer_id: int, restored_hp: float)
signal player_bled_out(peer_id: int)
signal party_wiped()

const BLEEDOUT_DURATION: float = 45.0
const REVIVE_DURATION: float = 3.0
const REVIVE_HEALTH_RATIO: float = 0.50
const REVIVE_RADIUS: float = 2.65

var active: bool = false
var _player_spawner: PlayerSpawner
# target_peer_id (int) -> { "bleedout": float, "revive_elapsed": float, "reviver_peer_id": int }
var _downed_entries: Dictionary = {}
var _wipe_triggered: bool = false
var _local_reviving_target: int = -1
var _sync_accum: float = 0.0


func setup(spawner: PlayerSpawner) -> void:
	_player_spawner = spawner


func reset_for_run() -> void:
	active = true
	_downed_entries.clear()
	_wipe_triggered = false
	_local_reviving_target = -1
	_sync_accum = 0.0


func stop_for_hub() -> void:
	active = false
	_downed_entries.clear()
	_wipe_triggered = false
	_local_reviving_target = -1


func notify_local_player_downed(peer_id: int) -> void:
	if not active:
		return
	if NetworkManager != null and NetworkManager.is_multiplayer_active():
		rpc_notify_player_downed.rpc_id(1, peer_id)
	else:
		_register_downed_on_host(peer_id)


func on_peer_disconnected(peer_id: int) -> void:
	if not active or not _is_host():
		return
	_downed_entries.erase(peer_id)
	for tid in _downed_entries.keys():
		if int(_downed_entries[tid].get("reviver_peer_id", -1)) == peer_id:
			_downed_entries[tid]["reviver_peer_id"] = -1
	_check_party_wipe()


func get_downed_entry(peer_id: int) -> Dictionary:
	return _downed_entries.get(peer_id, {})


func is_peer_downed(peer_id: int) -> bool:
	return _downed_entries.has(peer_id)


## Evaluates local player revive input (holding [F] near a downed teammate)
## and returns HUD telemetry for prompts, bars, and downed teammate waypoints.
func update_local_revive_hud_and_input(local_player: PlayerController, hold_revive_pressed: bool) -> Dictionary:
	var result: Dictionary = {
		"prompt": "",
		"is_reviving": false,
		"revive_progress": 0.0,
		"revive_seconds_left": REVIVE_DURATION,
		"revive_target_name": "",
		"is_local_downed": false,
		"local_bleedout": BLEEDOUT_DURATION,
		"local_being_revived": false,
		"local_revive_progress": 0.0,
		"downed_teammates": [],
	}
	if not active or local_player == null or not is_instance_valid(local_player) or _player_spawner == null:
		_set_local_reviving_target(-1)
		return result

	var all_players: Array[PlayerController] = _player_spawner.get_all_players()

	# Check local downed state
	if local_player.is_downed:
		result["is_local_downed"] = true
		var my_entry: Dictionary = _downed_entries.get(local_player.peer_id, {})
		var bleed: float = float(my_entry.get("bleedout", local_player.sync_bleedout_remaining))
		var rprog: float = clampf(float(my_entry.get("revive_elapsed", local_player.sync_revive_progress * REVIVE_DURATION)) / REVIVE_DURATION, 0.0, 1.0)
		result["local_bleedout"] = bleed
		result["local_revive_progress"] = rprog
		result["local_being_revived"] = int(my_entry.get("reviver_peer_id", -1)) > 0 or rprog > 0.01
		_set_local_reviving_target(-1)
		return result

	if local_player.is_dead:
		_set_local_reviving_target(-1)
		return result

	# Collect downed teammates and find the closest one within REVIVE_RADIUS
	var closest_downed: PlayerController = null
	var closest_dist: float = REVIVE_RADIUS + 0.01
	var downed_list: Array = []

	for p in all_players:
		if p == null or not is_instance_valid(p) or p == local_player:
			continue
		if p.is_downed and not p.is_dead:
			var entry: Dictionary = _downed_entries.get(p.peer_id, {})
			var bleed_rem: float = float(entry.get("bleedout", p.sync_bleedout_remaining))
			downed_list.append({
				"peer_id": p.peer_id,
				"name": p.display_name,
				"position": p.global_position + Vector3(0.0, 1.25, 0.0),
				"bleedout": bleed_rem,
			})
			var dist: float = local_player.global_position.distance_to(p.global_position)
			if dist <= REVIVE_RADIUS and dist < closest_dist:
				closest_dist = dist
				closest_downed = p

	result["downed_teammates"] = downed_list

	if closest_downed != null:
		var target_id: int = closest_downed.peer_id
		var t_entry: Dictionary = _downed_entries.get(target_id, {})
		var elapsed: float = float(t_entry.get("revive_elapsed", closest_downed.sync_revive_progress * REVIVE_DURATION))
		var prog: float = clampf(elapsed / REVIVE_DURATION, 0.0, 1.0)
		var secs_rem: float = maxf(0.0, REVIVE_DURATION - elapsed)
		result["revive_target_name"] = closest_downed.display_name
		result["revive_progress"] = prog
		result["revive_seconds_left"] = secs_rem

		if hold_revive_pressed:
			_set_local_reviving_target(target_id)
			result["is_reviving"] = true
			result["prompt"] = "Reviving %s... (%.1fs)" % [closest_downed.display_name, secs_rem]
		else:
			_set_local_reviving_target(-1)
			result["prompt"] = "Hold [F] to Revive %s (%.1fs)" % [closest_downed.display_name, REVIVE_DURATION]
	else:
		_set_local_reviving_target(-1)

	return result


func _set_local_reviving_target(target_peer_id: int) -> void:
	if _local_reviving_target == target_peer_id:
		return
	var prev_target: int = _local_reviving_target
	_local_reviving_target = target_peer_id
	if NetworkManager != null and NetworkManager.is_multiplayer_active():
		if prev_target > 0:
			rpc_set_reviving.rpc_id(1, prev_target, false)
		if target_peer_id > 0:
			rpc_set_reviving.rpc_id(1, target_peer_id, true)
	else:
		if prev_target > 0:
			_set_reviving_on_host(1, prev_target, false)
		if target_peer_id > 0:
			_set_reviving_on_host(1, target_peer_id, true)


func _process(delta: float) -> void:
	if not active or not _is_host() or _wipe_triggered or _player_spawner == null:
		return

	if _downed_entries.is_empty():
		return

	var to_revive: Array[Dictionary] = []
	var to_bleed_out: Array[int] = []

	for target_id_var in _downed_entries.keys():
		var target_id: int = int(target_id_var)
		var entry: Dictionary = _downed_entries[target_id]
		var target_player: PlayerController = _player_spawner.get_player_by_peer_id(target_id)
		if target_player == null or not is_instance_valid(target_player) or target_player.is_dead:
			_downed_entries.erase(target_id)
			continue

		var reviver_id: int = int(entry.get("reviver_peer_id", -1))
		var reviver_valid: bool = false
		if reviver_id > 0 and reviver_id != target_id:
			var rev_player: PlayerController = _player_spawner.get_player_by_peer_id(reviver_id)
			if rev_player == null or not is_instance_valid(rev_player) or not rev_player.is_standing():
				entry["reviver_peer_id"] = -1
			elif rev_player.global_position.distance_to(target_player.global_position) <= REVIVE_RADIUS + 0.85:
				reviver_valid = true

		if reviver_valid:
			entry["revive_elapsed"] = minf(REVIVE_DURATION, float(entry["revive_elapsed"]) + delta)
			if float(entry["revive_elapsed"]) >= REVIVE_DURATION:
				var restored_hp: float = target_player.max_health * REVIVE_HEALTH_RATIO
				to_revive.append({"target": target_id, "reviver": reviver_id, "hp": restored_hp})
		else:
			entry["revive_elapsed"] = maxf(0.0, float(entry["revive_elapsed"]) - delta * 1.5)
			entry["bleedout"] = maxf(0.0, float(entry["bleedout"]) - delta)
			if float(entry["bleedout"]) <= 0.0:
				to_bleed_out.append(target_id)

		target_player.set_downed_timers(float(entry["bleedout"]), float(entry["revive_elapsed"]) / REVIVE_DURATION)

	for rev_info in to_revive:
		var tid: int = int(rev_info["target"])
		var rid: int = int(rev_info["reviver"])
		var hp: float = float(rev_info["hp"])
		_downed_entries.erase(tid)
		if NetworkManager != null and NetworkManager.is_multiplayer_active():
			rpc_complete_revive.rpc(tid, rid, hp)
		else:
			rpc_complete_revive(tid, rid, hp)

	for bleed_tid in to_bleed_out:
		_downed_entries.erase(bleed_tid)
		if NetworkManager != null and NetworkManager.is_multiplayer_active():
			rpc_player_bled_out.rpc(bleed_tid)
		else:
			rpc_player_bled_out(bleed_tid)

	if not to_bleed_out.is_empty():
		_check_party_wipe()

	# Periodically sync authoritative bleedout & revive timers to all clients
	_sync_accum += delta
	if _sync_accum >= 0.10:
		_sync_accum = 0.0
		if NetworkManager != null and NetworkManager.is_multiplayer_active():
			rpc_sync_downed_table.rpc(_downed_entries)


func _register_downed_on_host(target_peer_id: int) -> void:
	if not active or _wipe_triggered:
		return
	if _downed_entries.has(target_peer_id):
		return
	_downed_entries[target_peer_id] = {
		"bleedout": BLEEDOUT_DURATION,
		"revive_elapsed": 0.0,
		"reviver_peer_id": -1,
	}
	var pname: String = NetworkManager.get_player_name(target_peer_id) if NetworkManager != null else "Survivor"
	if NetworkManager != null and NetworkManager.is_multiplayer_active():
		rpc_announce_player_downed.rpc(target_peer_id, pname)
		rpc_sync_downed_table.rpc(_downed_entries)
	else:
		rpc_announce_player_downed(target_peer_id, pname)

	_check_party_wipe()


func _set_reviving_on_host(reviver_peer_id: int, target_peer_id: int, is_active: bool) -> void:
	if not _downed_entries.has(target_peer_id):
		return
	var entry: Dictionary = _downed_entries[target_peer_id]
	if is_active:
		if int(entry.get("reviver_peer_id", -1)) <= 0 or int(entry.get("reviver_peer_id", -1)) == reviver_peer_id:
			entry["reviver_peer_id"] = reviver_peer_id
	else:
		if int(entry.get("reviver_peer_id", -1)) == reviver_peer_id:
			entry["reviver_peer_id"] = -1


func _check_party_wipe() -> void:
	if not active or _wipe_triggered or _player_spawner == null:
		return
	var all_players: Array[PlayerController] = _player_spawner.get_all_players()
	if all_players.is_empty():
		return

	var standing_count: int = 0
	for p in all_players:
		if p == null or not is_instance_valid(p):
			continue
		if (not p.is_dead) and (not p.is_downed) and (not _downed_entries.has(p.peer_id)):
			standing_count += 1

	if standing_count == 0:
		_wipe_triggered = true
		if NetworkManager != null and NetworkManager.is_multiplayer_active():
			rpc_trigger_party_wipe.rpc()
		else:
			rpc_trigger_party_wipe()


func _is_host() -> bool:
	return NetworkManager == null or NetworkManager.is_host()


# ------------------------------------------------------------------------------
# Godot 4.7 RPC Endpoints
# ------------------------------------------------------------------------------

@rpc("any_peer", "call_local", "reliable")
func rpc_notify_player_downed(target_peer_id: int) -> void:
	if not _is_host():
		return
	var sender: int = multiplayer.get_remote_sender_id()
	if sender > 0 and sender != target_peer_id and sender != 1:
		return
	_register_downed_on_host(target_peer_id)


@rpc("any_peer", "call_local", "reliable")
func rpc_set_reviving(target_peer_id: int, is_active: bool) -> void:
	if not _is_host():
		return
	var sender: int = multiplayer.get_remote_sender_id()
	if sender <= 0:
		sender = 1
	_set_reviving_on_host(sender, target_peer_id, is_active)


@rpc("authority", "call_local", "unreliable")
func rpc_sync_downed_table(table: Dictionary) -> void:
	if not _is_host():
		_downed_entries = table.duplicate(true)
		if _player_spawner != null:
			for tid_var in _downed_entries.keys():
				var tid: int = int(tid_var)
				var p: PlayerController = _player_spawner.get_player_by_peer_id(tid)
				if p != null and is_instance_valid(p):
					var e: Dictionary = _downed_entries[tid]
					p.set_downed_timers(float(e.get("bleedout", 45.0)), float(e.get("revive_elapsed", 0.0)) / REVIVE_DURATION)


@rpc("authority", "call_local", "reliable")
func rpc_announce_player_downed(target_peer_id: int, player_name: String) -> void:
	if _player_spawner != null:
		var p: PlayerController = _player_spawner.get_player_by_peer_id(target_peer_id)
		if p != null and is_instance_valid(p) and not p.is_downed:
			p.enter_downed_state(BLEEDOUT_DURATION)
	player_downed_announced.emit(target_peer_id, player_name)


@rpc("authority", "call_local", "reliable")
func rpc_complete_revive(target_peer_id: int, reviver_peer_id: int, restored_hp: float) -> void:
	_downed_entries.erase(target_peer_id)
	if _local_reviving_target == target_peer_id:
		_local_reviving_target = -1
	if _player_spawner != null:
		var p: PlayerController = _player_spawner.get_player_by_peer_id(target_peer_id)
		if p != null and is_instance_valid(p):
			p.revive_from_downed(restored_hp)
	player_revived.emit(target_peer_id, reviver_peer_id, restored_hp)


@rpc("authority", "call_local", "reliable")
func rpc_player_bled_out(target_peer_id: int) -> void:
	_downed_entries.erase(target_peer_id)
	if _local_reviving_target == target_peer_id:
		_local_reviving_target = -1
	if _player_spawner != null:
		var p: PlayerController = _player_spawner.get_player_by_peer_id(target_peer_id)
		if p != null and is_instance_valid(p):
			p.enter_dead_state()
	player_bled_out.emit(target_peer_id)


@rpc("authority", "call_local", "reliable")
func rpc_trigger_party_wipe() -> void:
	_wipe_triggered = true
	party_wiped.emit()
