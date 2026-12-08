extends Node

## In-Round Currency & Scoring Engine (Autoload: EconomyManager).
## Manages ephemeral run-session Points spent during combat on Wall Buys,
## the Mystery Box, and Pack-a-Punch upgrades. Strictly separated from persistent
## Hub Skull Scraps / Essence managed by MetaProgression.
## Milestone 5: Supports server-authoritative per-peer point balances synced via RPC
## so each player's purchases deduct exclusively from their own points.

signal points_changed(new_total: int, delta: int, reason: String)
signal purchase_failed(cost: int, current_points: int, item_name: String)
signal run_economy_reset(starting_points: int)
signal peer_points_updated(peer_id: int, new_total: int)

const STARTING_RUN_POINTS: int = 500
const MAX_POINTS: int = 9999990

const POINTS_BULLET_HIT: int = 10
const POINTS_BODY_KILL: int = 60
const POINTS_HEADSHOT_KILL: int = 100
const POINTS_MELEE_KILL: int = 130

var points: int = STARTING_RUN_POINTS
var total_points_earned: int = 0
var total_points_spent: int = 0
var run_active: bool = false

# Host-authoritative per-peer balance map: peer_id (int) -> points (int)
var peer_points: Dictionary = {}


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS


func reset_for_run(starting_points: int = STARTING_RUN_POINTS) -> void:
	var start_val: int = clampi(starting_points, 0, MAX_POINTS)
	points = start_val
	total_points_earned = 0
	total_points_spent = 0
	run_active = true
	peer_points.clear()

	var local_id: int = _get_local_peer_id()
	peer_points[local_id] = start_val

	if NetworkManager != null and NetworkManager.is_multiplayer_active() and NetworkManager.is_host():
		for pid in NetworkManager.players.keys():
			peer_points[int(pid)] = start_val
		rpc_sync_all_peer_points.rpc(peer_points, "RESET")

	run_economy_reset.emit(points)
	points_changed.emit(points, 0, "RESET")


func clear_for_hub() -> void:
	run_active = false
	points = 0
	total_points_earned = 0
	total_points_spent = 0
	peer_points.clear()
	points_changed.emit(points, 0, "HUB")


func ensure_peer_initialized(peer_id: int, starting_points: int = STARTING_RUN_POINTS) -> void:
	if not peer_points.has(peer_id):
		peer_points[peer_id] = clampi(starting_points, 0, MAX_POINTS)
		if NetworkManager != null and NetworkManager.is_multiplayer_active() and NetworkManager.is_host():
			rpc_sync_peer_points.rpc(peer_id, int(peer_points[peer_id]), 0, "RESET")


func get_points() -> int:
	return points


func get_peer_points(peer_id: int) -> int:
	if peer_points.has(peer_id):
		return int(peer_points[peer_id])
	if peer_id == _get_local_peer_id():
		return points
	return STARTING_RUN_POINTS if run_active else 0


func can_afford(cost: int) -> bool:
	return cost >= 0 and points >= cost


func can_peer_afford(peer_id: int, cost: int) -> bool:
	return cost >= 0 and get_peer_points(peer_id) >= cost


func add_points(amount: int, reason: String = "") -> int:
	return add_points_for_peer(_get_local_peer_id(), amount, reason)


func add_points_for_peer(peer_id: int, amount: int, reason: String = "") -> int:
	if amount <= 0:
		return 0
	ensure_peer_initialized(peer_id)
	var prev: int = int(peer_points[peer_id])
	var next_val: int = mini(prev + amount, MAX_POINTS)
	var gained: int = next_val - prev
	if gained <= 0:
		return 0

	peer_points[peer_id] = next_val
	if NetworkManager != null and NetworkManager.is_multiplayer_active() and NetworkManager.is_host():
		rpc_sync_peer_points.rpc(peer_id, next_val, gained, reason)
	else:
		_apply_local_balance_update(peer_id, next_val, gained, reason)
	return gained


func spend_points(cost: int, item_name: String = "") -> bool:
	return spend_points_for_peer(_get_local_peer_id(), cost, item_name)


func spend_points_for_peer(peer_id: int, cost: int, item_name: String = "") -> bool:
	if cost < 0:
		return false
	if cost == 0:
		return true
	ensure_peer_initialized(peer_id)
	var current: int = int(peer_points[peer_id])
	if current < cost:
		if NetworkManager != null and NetworkManager.is_multiplayer_active() and NetworkManager.is_host():
			if peer_id == 1:
				purchase_failed.emit(cost, current, item_name)
			else:
				rpc_notify_purchase_failed.rpc_id(peer_id, cost, current, item_name)
		else:
			purchase_failed.emit(cost, current, item_name)
		return false

	var next_val: int = current - cost
	peer_points[peer_id] = next_val
	if NetworkManager != null and NetworkManager.is_multiplayer_active() and NetworkManager.is_host():
		rpc_sync_peer_points.rpc(peer_id, next_val, -cost, item_name)
	else:
		_apply_local_balance_update(peer_id, next_val, -cost, item_name)
	return true


func award_bullet_hit(peer_id: int = -1) -> int:
	var pid: int = _get_local_peer_id() if peer_id <= 0 else peer_id
	return add_points_for_peer(pid, POINTS_BULLET_HIT, "HIT")


func award_body_kill(peer_id: int = -1) -> int:
	var pid: int = _get_local_peer_id() if peer_id <= 0 else peer_id
	return add_points_for_peer(pid, POINTS_BODY_KILL, "KILL")


func award_headshot_kill(peer_id: int = -1) -> int:
	var pid: int = _get_local_peer_id() if peer_id <= 0 else peer_id
	return add_points_for_peer(pid, POINTS_HEADSHOT_KILL, "HEADSHOT")


func award_melee_kill(peer_id: int = -1) -> int:
	var pid: int = _get_local_peer_id() if peer_id <= 0 else peer_id
	return add_points_for_peer(pid, POINTS_MELEE_KILL, "MELEE")


func award_combat_event(is_headshot: bool, is_kill: bool, is_melee: bool = false, peer_id: int = -1) -> int:
	if is_kill:
		if is_melee:
			return award_melee_kill(peer_id)
		if is_headshot:
			return award_headshot_kill(peer_id)
		return award_body_kill(peer_id)
	return award_bullet_hit(peer_id)


@rpc("authority", "call_local", "reliable")
func rpc_sync_peer_points(target_peer_id: int, new_total: int, delta_amount: int, reason: String) -> void:
	peer_points[target_peer_id] = new_total
	_apply_local_balance_update(target_peer_id, new_total, delta_amount, reason)


@rpc("authority", "call_local", "reliable")
func rpc_sync_all_peer_points(all_points: Dictionary, reason: String) -> void:
	peer_points = all_points.duplicate(true)
	var local_id: int = _get_local_peer_id()
	if peer_points.has(local_id):
		var val: int = int(peer_points[local_id])
		points = val
		points_changed.emit(points, 0, reason)
	for pid in peer_points.keys():
		peer_points_updated.emit(int(pid), int(peer_points[pid]))


@rpc("authority", "call_local", "reliable")
func rpc_notify_purchase_failed(cost: int, current_points: int, item_name: String) -> void:
	purchase_failed.emit(cost, current_points, item_name)


func _apply_local_balance_update(target_peer_id: int, new_total: int, delta_amount: int, reason: String) -> void:
	peer_points_updated.emit(target_peer_id, new_total)
	if target_peer_id == _get_local_peer_id():
		points = new_total
		if delta_amount > 0:
			total_points_earned += delta_amount
		elif delta_amount < 0:
			total_points_spent += (-delta_amount)
		points_changed.emit(points, delta_amount, reason)


func _get_local_peer_id() -> int:
	if NetworkManager != null:
		return NetworkManager.get_local_peer_id()
	return 1
