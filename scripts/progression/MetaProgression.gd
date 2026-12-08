extends Node

## Meta-Progression state and permanent upgrade tree (Autoload: MetaProgression).
## Tracks Skull Scraps currency, permanent starter upgrade tiers, unlocked/selected
## starter sidearms, lifetime stats, and computes effective starting stats for runs.

signal progression_changed()
signal scraps_changed(new_amount: int)
signal upgrade_purchased(upgrade_id: String, new_tier: int)
signal starter_weapon_changed(weapon_id: String)

const WEAPON_STARTER_PISTOL: String = "starter_pistol"
const WEAPON_HEAVY_REVOLVER: String = "heavy_revolver"

const VALID_STARTER_WEAPONS: Array[String] = [
	WEAPON_STARTER_PISTOL,
	WEAPON_HEAVY_REVOLVER,
]

const UPGRADE_TOUGHNESS: String = "toughness"
const UPGRADE_AMMO_HOARDER: String = "ammo_hoarder"
const UPGRADE_QUICK_FINGERS: String = "quick_fingers"
const UPGRADE_POCKET_ORDINANCE: String = "pocket_ordinance"
const UPGRADE_STARTER_ARSENAL: String = "starter_arsenal"

const UPGRADE_ORDER: Array[String] = [
	UPGRADE_TOUGHNESS,
	UPGRADE_AMMO_HOARDER,
	UPGRADE_QUICK_FINGERS,
	UPGRADE_POCKET_ORDINANCE,
	UPGRADE_STARTER_ARSENAL,
]

const UPGRADE_DEFS: Dictionary = {
	UPGRADE_TOUGHNESS: {
		"name": "TOUGHNESS",
		"description": "Permanently increases starting max health for every run.",
		"max_tier": 5,
		"costs": [75, 140, 220, 320, 450],
	},
	UPGRADE_AMMO_HOARDER: {
		"name": "AMMO HOARDER",
		"description": "Increases starting sidearm reserve ammo capacity (Pistol: 96 -> 144 -> 192 -> 240).",
		"max_tier": 3,
		"costs": [80, 160, 260],
	},
	UPGRADE_QUICK_FINGERS: {
		"name": "QUICK FINGERS",
		"description": "Passive starting reload speed bonus (+10% per tier, up to +30%).",
		"max_tier": 3,
		"costs": [90, 180, 300],
	},
	UPGRADE_POCKET_ORDINANCE: {
		"name": "POCKET ORDINANCE",
		"description": "Start runs with 1 to 3 low-poly Frag Grenades ([G] to throw).",
		"max_tier": 3,
		"costs": [100, 190, 310],
	},
	UPGRADE_STARTER_ARSENAL: {
		"name": "STARTER ARSENAL: VULTURE .44",
		"description": "Unlocks the Heavy Revolver (6-shot cylinder, high damage, slower fire rate) as an alternative starter sidearm.",
		"max_tier": 1,
		"costs": [220],
	},
}

const SCRAPS_PER_KILL: int = 8
const SCRAPS_PER_HEADSHOT_BONUS: int = 4
const SCRAPS_PER_WAVE_CLEARED: int = 25

var skull_scraps: int = 0
var upgrades: Dictionary = {}
var selected_starter_weapon: String = WEAPON_STARTER_PISTOL

var runs_completed: int = 0
var lifetime_kills: int = 0
var best_wave: int = 0

var _suppress_autosave: bool = false


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_init_default_state()


func _init_default_state() -> void:
	skull_scraps = 0
	upgrades = {
		UPGRADE_TOUGHNESS: 0,
		UPGRADE_AMMO_HOARDER: 0,
		UPGRADE_QUICK_FINGERS: 0,
		UPGRADE_POCKET_ORDINANCE: 0,
		UPGRADE_STARTER_ARSENAL: 0,
	}
	selected_starter_weapon = WEAPON_STARTER_PISTOL
	runs_completed = 0
	lifetime_kills = 0
	best_wave = 0


func reset_to_defaults(save_after: bool = true) -> void:
	_init_default_state()
	scraps_changed.emit(skull_scraps)
	starter_weapon_changed.emit(selected_starter_weapon)
	progression_changed.emit()
	if save_after and not _suppress_autosave:
		_trigger_autosave()


func get_upgrade_tier(upgrade_id: String) -> int:
	return int(upgrades.get(upgrade_id, 0))


func get_upgrade_max_tier(upgrade_id: String) -> int:
	if not UPGRADE_DEFS.has(upgrade_id):
		return 0
	return int(UPGRADE_DEFS[upgrade_id]["max_tier"])


func get_upgrade_cost(upgrade_id: String) -> int:
	if not UPGRADE_DEFS.has(upgrade_id):
		return -1
	var tier: int = get_upgrade_tier(upgrade_id)
	var max_tier: int = get_upgrade_max_tier(upgrade_id)
	if tier >= max_tier:
		return -1
	var costs: Array = UPGRADE_DEFS[upgrade_id]["costs"]
	if tier < 0 or tier >= costs.size():
		return -1
	return int(costs[tier])


func can_purchase_upgrade(upgrade_id: String) -> bool:
	var cost: int = get_upgrade_cost(upgrade_id)
	return cost >= 0 and skull_scraps >= cost


func purchase_upgrade(upgrade_id: String) -> bool:
	if not can_purchase_upgrade(upgrade_id):
		return false
	var cost: int = get_upgrade_cost(upgrade_id)
	skull_scraps -= cost
	var next_tier: int = get_upgrade_tier(upgrade_id) + 1
	upgrades[upgrade_id] = next_tier

	# Auto-equip the Heavy Revolver on first unlock for immediate gratification
	if upgrade_id == UPGRADE_STARTER_ARSENAL and next_tier >= 1:
		selected_starter_weapon = WEAPON_HEAVY_REVOLVER
		starter_weapon_changed.emit(selected_starter_weapon)

	scraps_changed.emit(skull_scraps)
	upgrade_purchased.emit(upgrade_id, next_tier)
	progression_changed.emit()
	if not _suppress_autosave:
		_trigger_autosave()
	return true


func is_weapon_unlocked(weapon_id: String) -> bool:
	if weapon_id == WEAPON_STARTER_PISTOL:
		return true
	if weapon_id == WEAPON_HEAVY_REVOLVER:
		return get_upgrade_tier(UPGRADE_STARTER_ARSENAL) >= 1
	return false


func select_starter_weapon(weapon_id: String) -> bool:
	if not is_weapon_unlocked(weapon_id):
		return false
	if selected_starter_weapon == weapon_id:
		return true
	selected_starter_weapon = weapon_id
	starter_weapon_changed.emit(selected_starter_weapon)
	progression_changed.emit()
	if not _suppress_autosave:
		_trigger_autosave()
	return true


func add_scraps(amount: int) -> void:
	if amount <= 0:
		return
	skull_scraps = mini(skull_scraps + amount, 99999999)
	scraps_changed.emit(skull_scraps)
	progression_changed.emit()
	if not _suppress_autosave:
		_trigger_autosave()


func calculate_run_scraps(kills: int, headshots: int, waves_cleared: int) -> Dictionary:
	var kill_scraps: int = maxi(kills, 0) * SCRAPS_PER_KILL
	var headshot_scraps: int = maxi(headshots, 0) * SCRAPS_PER_HEADSHOT_BONUS
	var wave_scraps: int = maxi(waves_cleared, 0) * SCRAPS_PER_WAVE_CLEARED
	var total: int = kill_scraps + headshot_scraps + wave_scraps
	return {
		"kill_scraps": kill_scraps,
		"headshot_scraps": headshot_scraps,
		"wave_scraps": wave_scraps,
		"total": total,
	}


const EXTRACTION_BONUS_MULTIPLIER: float = 1.5
const SCRAPS_PER_BEACON_CLEAR: int = 60
const SCRAPS_PER_SURVIVAL_MINUTE: int = 20


func record_run_completion(wave_reached: int, waves_cleared: int, kills: int, headshots: int) -> Dictionary:
	var reward: Dictionary = calculate_run_scraps(kills, headshots, waves_cleared)
	var earned: int = int(reward["total"])
	skull_scraps = mini(skull_scraps + earned, 99999999)
	runs_completed += 1
	lifetime_kills += maxi(kills, 0)
	best_wave = maxi(best_wave, maxi(wave_reached, 1))

	scraps_changed.emit(skull_scraps)
	progression_changed.emit()
	if not _suppress_autosave:
		_trigger_autosave()
	return reward


## Records a Milestone 3 extraction zone run.
## Safe extraction multiplies collected run backpack scraps by bonus_multiplier (default 1.5x)
## and writes securely to disk. Death or missed extraction loses unbanked run backpack loot
## while preserving all permanent Hub meta-upgrades and previously banked currency.
func record_extraction_run(
	extracted: bool,
	base_backpack_scraps: int,
	kills: int,
	headshots: int,
	threat_tier: int,
	bonus_multiplier: float = EXTRACTION_BONUS_MULTIPLIER
) -> Dictionary:
	var clean_base: int = maxi(base_backpack_scraps, 0)
	var banked_total: int = 0
	var bonus_amount: int = 0
	var lost_amount: int = 0

	if extracted:
		var mult: float = maxf(bonus_multiplier, 1.0)
		banked_total = int(round(float(clean_base) * mult))
		bonus_amount = maxi(0, banked_total - clean_base)
		skull_scraps = mini(skull_scraps + banked_total, 99999999)
	else:
		lost_amount = clean_base

	runs_completed += 1
	lifetime_kills += maxi(kills, 0)
	best_wave = maxi(best_wave, maxi(threat_tier, 1))

	scraps_changed.emit(skull_scraps)
	progression_changed.emit()
	var saved_to_disk: bool = false
	if not _suppress_autosave:
		var save_mgr: Node = get_node_or_null("/root/SaveManager")
		if save_mgr != null and save_mgr.has_method("save_game"):
			saved_to_disk = bool(save_mgr.call("save_game"))

	return {
		"extracted": extracted,
		"base_scraps": clean_base,
		"multiplier": bonus_multiplier if extracted else 0.0,
		"bonus_scraps": bonus_amount,
		"banked_scraps": banked_total,
		"lost_scraps": lost_amount,
		"saved_to_disk": saved_to_disk,
	}


# --- Effective starting stat calculators ---

func get_starting_max_health() -> float:
	# Tier 0: 100 HP -> Tier 5: 200 HP (+20 HP per tier)
	return 100.0 + float(get_upgrade_tier(UPGRADE_TOUGHNESS)) * 20.0


func get_ammo_reserve_multiplier() -> float:
	# Pistol base 96 -> Tier 0: 96 (1.0x), Tier 1: 144 (1.5x), Tier 2: 192 (2.0x), Tier 3: 240 (2.5x)
	return 1.0 + float(get_upgrade_tier(UPGRADE_AMMO_HOARDER)) * 0.5


func get_pistol_starting_reserve() -> int:
	return int(round(96.0 * get_ammo_reserve_multiplier()))


func get_revolver_starting_reserve() -> int:
	return int(round(48.0 * get_ammo_reserve_multiplier()))


func get_reload_speed_bonus() -> float:
	# Tier 0: 0.0, Tier 1: +10%, Tier 2: +20%, Tier 3: +30%
	return float(get_upgrade_tier(UPGRADE_QUICK_FINGERS)) * 0.10


func get_starting_grenades() -> int:
	# Tier 0: 0, Tier 1: 1, Tier 2: 2, Tier 3: 3
	return get_upgrade_tier(UPGRADE_POCKET_ORDINANCE)


func get_selected_weapon_display_name() -> String:
	if selected_starter_weapon == WEAPON_HEAVY_REVOLVER:
		return "VULTURE .44"
	return "KESTREL 9MM"


func get_effective_loadout() -> Dictionary:
	return {
		"max_health": get_starting_max_health(),
		"ammo_reserve_multiplier": get_ammo_reserve_multiplier(),
		"reload_speed_bonus": get_reload_speed_bonus(),
		"starting_grenades": get_starting_grenades(),
		"weapon_id": selected_starter_weapon if is_weapon_unlocked(selected_starter_weapon) else WEAPON_STARTER_PISTOL,
	}


func get_total_upgrade_tiers() -> int:
	var total: int = 0
	for key in UPGRADE_ORDER:
		total += get_upgrade_tier(key)
	return total


func get_upgrade_effect_summary(upgrade_id: String, tier: int) -> String:
	match upgrade_id:
		UPGRADE_TOUGHNESS:
			return "%d HP" % int(100 + tier * 20)
		UPGRADE_AMMO_HOARDER:
			var pistol_res: int = int(round(96.0 * (1.0 + float(tier) * 0.5)))
			var rev_res: int = int(round(48.0 * (1.0 + float(tier) * 0.5)))
			return "%d Pistol / %d Rev" % [pistol_res, rev_res]
		UPGRADE_QUICK_FINGERS:
			return "+%d%% Reload" % (tier * 10)
		UPGRADE_POCKET_ORDINANCE:
			return "%d Frag%s" % [tier, "" if tier == 1 else "s"]
		UPGRADE_STARTER_ARSENAL:
			return "Unlocked" if tier >= 1 else "Locked"
		_:
			return "Tier %d" % tier


func to_profile_dict() -> Dictionary:
	var upgrades_copy: Dictionary = {}
	for key in UPGRADE_ORDER:
		upgrades_copy[key] = get_upgrade_tier(key)

	return {
		"skull_scraps": skull_scraps,
		"upgrades": upgrades_copy,
		"selected_starter_weapon": selected_starter_weapon,
		"stats": {
			"runs_completed": runs_completed,
			"total_kills": lifetime_kills,
			"best_wave": best_wave,
		},
	}


func apply_profile_dict(profile: Dictionary, suppress_autosave: bool = true) -> void:
	var prev_suppress: bool = _suppress_autosave
	_suppress_autosave = suppress_autosave

	skull_scraps = int(profile["skull_scraps"])
	var incoming_upgrades: Dictionary = profile["upgrades"]
	for key in UPGRADE_ORDER:
		var max_t: int = get_upgrade_max_tier(key)
		upgrades[key] = clampi(int(incoming_upgrades.get(key, 0)), 0, max_t)

	var weapon_id: String = String(profile.get("selected_starter_weapon", WEAPON_STARTER_PISTOL))
	selected_starter_weapon = weapon_id if is_weapon_unlocked(weapon_id) else WEAPON_STARTER_PISTOL

	var stats: Dictionary = profile.get("stats", {})
	runs_completed = maxi(0, int(stats.get("runs_completed", 0)))
	lifetime_kills = maxi(0, int(stats.get("total_kills", 0)))
	best_wave = maxi(0, int(stats.get("best_wave", 0)))

	_suppress_autosave = prev_suppress

	scraps_changed.emit(skull_scraps)
	starter_weapon_changed.emit(selected_starter_weapon)
	progression_changed.emit()


func _trigger_autosave() -> void:
	var save_mgr: Node = get_node_or_null("/root/SaveManager")
	if save_mgr != null and save_mgr.has_method("save_game"):
		save_mgr.call("save_game")
