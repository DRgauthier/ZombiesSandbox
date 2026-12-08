extends Node

## In-Round Currency & Scoring Engine (Autoload: EconomyManager).
## Manages ephemeral run-session Points spent during combat on Wall Buys,
## the Mystery Box, and Pack-a-Punch upgrades. Strictly separated from persistent
## Hub Skull Scraps / Essence managed by MetaProgression.

signal points_changed(new_total: int, delta: int, reason: String)
signal purchase_failed(cost: int, current_points: int, item_name: String)
signal run_economy_reset(starting_points: int)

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


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS


func reset_for_run(starting_points: int = STARTING_RUN_POINTS) -> void:
	points = clampi(starting_points, 0, MAX_POINTS)
	total_points_earned = 0
	total_points_spent = 0
	run_active = true
	run_economy_reset.emit(points)
	points_changed.emit(points, 0, "RESET")


func clear_for_hub() -> void:
	run_active = false
	points = 0
	total_points_earned = 0
	total_points_spent = 0
	points_changed.emit(points, 0, "HUB")


func get_points() -> int:
	return points


func can_afford(cost: int) -> bool:
	return cost >= 0 and points >= cost


func add_points(amount: int, reason: String = "") -> int:
	if amount <= 0:
		return 0
	var prev: int = points
	points = mini(points + amount, MAX_POINTS)
	var gained: int = points - prev
	if gained > 0:
		total_points_earned += gained
		points_changed.emit(points, gained, reason)
	return gained


func spend_points(cost: int, item_name: String = "") -> bool:
	if cost < 0:
		return false
	if cost == 0:
		return true
	if points < cost:
		purchase_failed.emit(cost, points, item_name)
		return false
	points -= cost
	total_points_spent += cost
	points_changed.emit(points, -cost, item_name)
	return true


func award_bullet_hit() -> int:
	return add_points(POINTS_BULLET_HIT, "HIT")


func award_body_kill() -> int:
	return add_points(POINTS_BODY_KILL, "KILL")


func award_headshot_kill() -> int:
	return add_points(POINTS_HEADSHOT_KILL, "HEADSHOT")


func award_melee_kill() -> int:
	return add_points(POINTS_MELEE_KILL, "MELEE")


func award_combat_event(is_headshot: bool, is_kill: bool, is_melee: bool = false) -> int:
	if is_kill:
		if is_melee:
			return award_melee_kill()
		if is_headshot:
			return award_headshot_kill()
		return award_body_kill()
	return award_bullet_hit()
