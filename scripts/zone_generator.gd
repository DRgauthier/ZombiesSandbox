class_name ZoneGenerator
extends Node3D

## Milestone 3 Procedural / Modular District Zone Generator.
## Assembles a deterministic or randomly seeded 5x5 low-poly town/industrial district
## from 6 modular building block types with randomized obstacle scattering, perimeter
## hazard boundaries, concealed zombie spawn anchors (VisibleOnScreenNotifier3D),
## a clear Main Road Artery for Extraction Bus pathing, an optional Primary Extraction
## Beacon objective, scavengeable Supply Crates, and a runtime-baked NavigationRegion3D.

signal beacon_activated()
signal beacon_progress_changed(progress: float, seconds_left: float)
signal beacon_completed()

enum BiomeType {
	OVERGROWN_SUBURB,
	INDUSTRIAL_HAZARD,
	MIDNIGHT_DOWNTOWN,
}

enum TileType {
	STRAIGHT_STREET,
	INTERSECTION,
	ALLEYWAY,
	ABANDONED_STOREFRONT,
	GAS_STATION,
	DEAD_END,
}

enum BeaconState {
	INACTIVE,
	CHARGING,
	COMPLETED,
}

const DIR_N: int = 1 # -Z
const DIR_S: int = 2 # +Z
const DIR_E: int = 4 # +X
const DIR_W: int = 8 # -X

const GRID_SIZE: int = 5
const TILE_SIZE: float = 14.0
const HALF_EXTENT: float = (GRID_SIZE * TILE_SIZE) * 0.5 # 35.0m -> 70x70m playable district
const BUS_LANE_CLEARANCE: float = 4.25
const BEACON_CHARGE_DURATION: float = 20.0
const BEACON_INTERACT_RADIUS: float = 3.4
const BEACON_LINK_RADIUS: float = 13.5
const CRATE_INTERACT_RADIUS: float = 2.6

const DISTRICT_PREFIXES: Array[String] = [
	"ASHFALL", "IRONWORKS", "REDLINE", "CINDER", "BLACKWATER", "RUSTBELT", "NORTHGATE", "DEADWOOD",
]
const DISTRICT_SUFFIXES: Array[String] = [
	"INDUSTRIAL", "TRANSIT WARD", "MARKET ROW", "DEPOT SECTOR", "FREIGHT DISTRICT", "QUARANTINE BLOCK",
]
const SUBURB_PREFIXES: Array[String] = [
	"MAPLEWOOD", "OAKRIDGE", "SUNCREST", "CEDAR LANE", "WILLOWBROOK", "BRIARWOOD",
]
const SUBURB_SUFFIXES: Array[String] = [
	"SUBURBS", "ESTATES", "HEIGHTS", "CUL-DE-SAC", "COMMONS",
]
const INDUSTRIAL_PREFIXES: Array[String] = [
	"IRONWORKS", "RUSTBELT", "ASHFALL", "SMELTER", "CINDER", "FOUNDRY",
]
const INDUSTRIAL_SUFFIXES: Array[String] = [
	"HAZARD ZONE", "REFINERY", "DEPOT SECTOR", "FREIGHT YARD", "INDUSTRIAL",
]
const DOWNTOWN_PREFIXES: Array[String] = [
	"MIDNIGHT", "REDLINE", "BLACKWATER", "NORTHGATE", "METRO", "DEADWOOD",
]
const DOWNTOWN_SUFFIXES: Array[String] = [
	"DOWNTOWN", "TRANSIT WARD", "MARKET ROW", "PLAZA BLOCK", "QUARANTINE BLOCK",
]

var zone_seed: int = 0
var biome_type: BiomeType = BiomeType.MIDNIGHT_DOWNTOWN
var district_name: String = "QUARANTINE SECTOR"

# Grid data: [gz][gx] -> Dictionary { "type": TileType, "mask": int, "is_artery": bool }
var _grid: Array = []
var _artery_axis: int = 0 # 0 = East-West (X), 1 = North-South (Z)
var _artery_index: int = 2 # Row (if axis 0) or Col (if axis 1)
var _bus_dir: int = 1 # +1 or -1 along artery axis
var _bus_stop_cell: Vector2i = Vector2i(2, 2)
var _player_spawn_cell: Vector2i = Vector2i(0, 0)
var _beacon_cell: Vector2i = Vector2i(4, 4)

var _bus_entry_pos: Vector3 = Vector3.ZERO
var _bus_stop_pos: Vector3 = Vector3.ZERO
var _bus_exit_pos: Vector3 = Vector3.ZERO

var _nav_region: NavigationRegion3D
var _geometry_root: Node3D
var _visual_root: Node3D
var _spawn_root: Node3D

var _player_spawn: Marker3D
var _spawn_anchors: Array[Dictionary] = [] # { "marker": Marker3D, "notifier": VisibleOnScreenNotifier3D }
var _tile_counts: Dictionary = {}

# Primary Beacon Objective
var _beacon_state: BeaconState = BeaconState.INACTIVE
var _beacon_root: Node3D
var _beacon_pos: Vector3 = Vector3.ZERO
var _beacon_light: OmniLight3D
var _beacon_orb: MeshInstance3D
var _beacon_ring: Node3D
var _beacon_charge_elapsed: float = 0.0

# Supply Crates
var _supply_crates: Array[Dictionary] = [] # { "node": Node3D, "lid": Node3D, "glow": MeshInstance3D, "pos": Vector3, "looted": bool }

# Milestone 4 Classic Zombies Economy Machines
const WALL_BUY_SCENE: PackedScene = preload("res://scenes/wall_buy.tscn")
const MYSTERY_BOX_SCENE: PackedScene = preload("res://scenes/mystery_box.tscn")
const PACK_A_PUNCH_SCENE: PackedScene = preload("res://scenes/pack_a_punch.tscn")

var _wall_mount_spots: Array[Dictionary] = [] # { "pos": Vector3, "rot_y": float, "cell": Vector2i }
var _wall_buys: Array[WallBuy] = []
var _mystery_box: MysteryBox
var _mystery_box_spawn_points: Array[Transform3D] = []
var _pack_a_punch: PackAPunch
var _pap_cell: Vector2i = Vector2i(0, 0)
var _pap_pos: Vector3 = Vector3.ZERO

# Artery quarantine gate animated bars
var _gate_bars: Array[Node3D] = []
var _gates_open: bool = false
var _gate_open_t: float = 0.0

# Milestone 6 animated flickering street lamps & fire barrels
var _flicker_lights: Array[Dictionary] = []

var _anim_time: float = 0.0
var _rng := RandomNumberGenerator.new()

# Shared low-poly materials
var _mat_asphalt: Material
var _mat_road_line: Material
var _mat_crosswalk: Material
var _mat_sidewalk: Material
var _mat_alley_floor: Material
var _mat_building_a: Material
var _mat_building_b: Material
var _mat_building_c: Material
var _mat_brick: Material
var _mat_corrugated: Material
var _mat_wood_board: Material
var _mat_dark_metal: Material
var _mat_steel: Material
var _mat_concrete: Material
var _mat_hazard: Material
var _mat_rubble: Material
var _mat_car_rust: Material
var _mat_car_char: Material
var _mat_window_dark: Material
var _mat_lamp_sodium: Material
var _mat_neon_cyan: Material
var _mat_neon_pink: Material
var _mat_beacon_red: Material
var _mat_beacon_cyan: Material
var _mat_beacon_green: Material
var _mat_crate_glow: Material

# Milestone 6 biome accent materials
var _mat_foliage: Material
var _mat_foliage_dark: Material
var _mat_picket_wood: Material
var _mat_barrel_hazard: Material
var _mat_fire_core: Material
var _mat_fire_tip: Material
var _mat_window_lit: Material


func _is_headless() -> bool:
	return DisplayServer.get_name() == "headless"


func get_biome_display_name() -> String:
	match biome_type:
		BiomeType.OVERGROWN_SUBURB:
			return "OVERGROWN SUBURB"
		BiomeType.INDUSTRIAL_HAZARD:
			return "INDUSTRIAL HAZARD ZONE"
		_:
			return "MIDNIGHT DOWNTOWN"


func generate_zone(seed_value: int = -1, biome_override: int = -1) -> int:
	_clear_existing_zone()

	if seed_value < 0:
		var seeder := RandomNumberGenerator.new()
		seeder.randomize()
		zone_seed = seeder.randi_range(100000, 999999999)
	else:
		zone_seed = seed_value

	_rng.seed = zone_seed
	if biome_override >= 0 and biome_override <= 2:
		biome_type = biome_override as BiomeType
	else:
		match _rng.randi() % 3:
			0:
				biome_type = BiomeType.OVERGROWN_SUBURB
			1:
				biome_type = BiomeType.INDUSTRIAL_HAZARD
			_:
				biome_type = BiomeType.MIDNIGHT_DOWNTOWN

	match biome_type:
		BiomeType.OVERGROWN_SUBURB:
			district_name = "%s %s" % [
				SUBURB_PREFIXES[_rng.randi() % SUBURB_PREFIXES.size()],
				SUBURB_SUFFIXES[_rng.randi() % SUBURB_SUFFIXES.size()],
			]
		BiomeType.INDUSTRIAL_HAZARD:
			district_name = "%s %s" % [
				INDUSTRIAL_PREFIXES[_rng.randi() % INDUSTRIAL_PREFIXES.size()],
				INDUSTRIAL_SUFFIXES[_rng.randi() % INDUSTRIAL_SUFFIXES.size()],
			]
		_:
			district_name = "%s %s" % [
				DOWNTOWN_PREFIXES[_rng.randi() % DOWNTOWN_PREFIXES.size()],
				DOWNTOWN_SUFFIXES[_rng.randi() % DOWNTOWN_SUFFIXES.size()],
			]

	_init_materials()
	_build_environment_and_lights()
	_generate_grid_layout()
	_compute_bus_route_and_key_cells()
	_build_world_containers()
	_build_base_ground_and_perimeter()
	_build_all_tiles()
	_build_player_spawn()
	_build_extraction_beacon()
	_build_pack_a_punch()
	_build_mystery_box()
	_build_wall_buys()
	_build_perk_set_pieces()
	_scatter_obstacles()
	_build_supply_crates()
	_bake_navigation()

	return zone_seed


func _process(delta: float) -> void:
	_anim_time += delta

	# Animate Quarantine Artery Gate bars opening for the Extraction Bus
	var target_gate: float = 1.0 if _gates_open else 0.0
	if not is_equal_approx(_gate_open_t, target_gate):
		_gate_open_t = move_toward(_gate_open_t, target_gate, delta * 1.4)
		for bar in _gate_bars:
			if is_instance_valid(bar):
				bar.rotation_degrees.z = lerpf(0.0, 78.0, _gate_open_t)

	# Animate Primary Extraction Beacon
	if _beacon_ring != null and is_instance_valid(_beacon_ring):
		var spin_speed: float = 0.85
		if _beacon_state == BeaconState.CHARGING:
			spin_speed = 4.6
		elif _beacon_state == BeaconState.COMPLETED:
			spin_speed = 2.0
		_beacon_ring.rotation.y += delta * spin_speed

	if _beacon_light != null and is_instance_valid(_beacon_light):
		if _beacon_state == BeaconState.INACTIVE:
			var pulse: float = 0.55 + 0.45 * sin(_anim_time * 3.0)
			_beacon_light.light_energy = 1.4 + pulse * 1.4
		elif _beacon_state == BeaconState.CHARGING:
			var fast_pulse: float = 0.5 + 0.5 * sin(_anim_time * 12.0)
			_beacon_light.light_energy = 2.2 + fast_pulse * 3.2
		else:
			_beacon_light.light_energy = 3.0

	if not _is_headless() and not _flicker_lights.is_empty():
		_update_flicker_lights()


func _update_flicker_lights() -> void:
	for entry in _flicker_lights:
		var mode: String = String(entry.get("mode", "lamp"))
		var base_e: float = float(entry.get("base_energy", 2.0))
		var ph: float = float(entry.get("phase", 0.0))
		var light_node: OmniLight3D = entry.get("light") as OmniLight3D
		if mode == "fire":
			var organic: float = 0.78 + 0.16 * sin(_anim_time * 11.5 + ph) + 0.10 * sin(_anim_time * 23.0 + ph * 1.7)
			if light_node != null and is_instance_valid(light_node):
				light_node.light_energy = base_e * organic
			var flame: Node3D = entry.get("flame") as Node3D
			if flame != null and is_instance_valid(flame):
				var sy: float = 0.85 + 0.25 * sin(_anim_time * 14.0 + ph)
				var sxz: float = 0.92 + 0.10 * cos(_anim_time * 18.0 + ph)
				flame.scale = Vector3(sxz, sy, sxz)
		else:
			# Subtle sodium/fluorescent streetlamp stutter
			var slow_wave: float = sin(_anim_time * 1.9 + ph)
			var stutter: float = sin(_anim_time * 37.0 + ph * 3.1)
			var mult: float = 1.0
			if slow_wave > 0.82 and stutter < -0.25:
				mult = 0.30
			elif slow_wave > 0.70:
				mult = 0.86 + 0.10 * stutter
			if light_node != null and is_instance_valid(light_node):
				light_node.light_energy = base_e * mult
			var bulb: MeshInstance3D = entry.get("bulb") as MeshInstance3D
			if bulb != null and is_instance_valid(bulb):
				bulb.visible = mult > 0.42


func update_objectives(delta: float, player_pos: Vector3, player_ref: PlayerController = null) -> Dictionary:
	# Update charging beacon progress
	if _beacon_state == BeaconState.CHARGING:
		var dist_to_beacon: float = Vector2(player_pos.x - _beacon_pos.x, player_pos.z - _beacon_pos.z).length()
		var rate: float = 1.0 if dist_to_beacon <= BEACON_LINK_RADIUS else 0.35
		_beacon_charge_elapsed = minf(BEACON_CHARGE_DURATION, _beacon_charge_elapsed + delta * rate)
		var progress: float = clampf(_beacon_charge_elapsed / BEACON_CHARGE_DURATION, 0.0, 1.0)
		var secs_left: float = maxf(0.0, BEACON_CHARGE_DURATION - _beacon_charge_elapsed)
		beacon_progress_changed.emit(progress, secs_left)
		if _beacon_charge_elapsed >= BEACON_CHARGE_DURATION:
			_complete_beacon()

	# Find the closest valid combat interactable across all machines and objectives
	var best_result: Dictionary = {}
	var best_dist: float = 9999.0

	if _pack_a_punch != null and is_instance_valid(_pack_a_punch) and _pack_a_punch.is_player_in_range(player_pos):
		var d_pap: float = Vector2(player_pos.x - _pack_a_punch.global_position.x, player_pos.z - _pack_a_punch.global_position.z).length()
		if d_pap < best_dist:
			best_dist = d_pap
			best_result = {
				"type": "pack_a_punch",
				"target": _pack_a_punch,
				"prompt": _pack_a_punch.get_interaction_prompt(player_ref),
			}

	if _mystery_box != null and is_instance_valid(_mystery_box) and _mystery_box.is_player_in_range(player_pos):
		var d_box: float = Vector2(player_pos.x - _mystery_box.global_position.x, player_pos.z - _mystery_box.global_position.z).length()
		if d_box < best_dist:
			best_dist = d_box
			best_result = {
				"type": "mystery_box",
				"target": _mystery_box,
				"prompt": _mystery_box.get_interaction_prompt(player_ref),
			}

	for wb in _wall_buys:
		if wb == null or not is_instance_valid(wb):
			continue
		if wb.is_player_in_range(player_pos):
			var d_wb: float = Vector2(player_pos.x - wb.global_position.x, player_pos.z - wb.global_position.z).length()
			if d_wb < best_dist:
				best_dist = d_wb
				best_result = {
					"type": "wall_buy",
					"target": wb,
					"prompt": wb.get_interaction_prompt(player_ref),
				}

	if _beacon_state == BeaconState.INACTIVE:
		var b_dist: float = Vector2(player_pos.x - _beacon_pos.x, player_pos.z - _beacon_pos.z).length()
		if b_dist <= BEACON_INTERACT_RADIUS and absf(player_pos.y - _beacon_pos.y) < 2.6 and b_dist < best_dist:
			best_dist = b_dist
			best_result = {
				"type": "beacon",
				"prompt": "[E / F] Activate Extraction Beacon (Call Bus Early)",
			}

	for idx in range(_supply_crates.size()):
		var crate: Dictionary = _supply_crates[idx]
		if bool(crate["looted"]):
			continue
		var cpos: Vector3 = crate["pos"]
		var c_dist: float = Vector2(player_pos.x - cpos.x, player_pos.z - cpos.z).length()
		if c_dist <= CRATE_INTERACT_RADIUS and absf(player_pos.y - cpos.y) < 2.4 and c_dist < best_dist:
			best_dist = c_dist
			best_result = {
				"type": "supply_crate",
				"index": idx,
				"prompt": "[E / F] Scavenge Supply Crate (Medkit & Scraps)",
			}

	return best_result


func activate_beacon() -> bool:
	if _beacon_state != BeaconState.INACTIVE:
		return false
	if NetworkManager != null and NetworkManager.is_multiplayer_active():
		rpc_request_activate_beacon.rpc_id(1)
		return true
	return _apply_activate_beacon()


func _apply_activate_beacon() -> bool:
	if _beacon_state != BeaconState.INACTIVE:
		return false
	_beacon_state = BeaconState.CHARGING
	_beacon_charge_elapsed = 0.0
	if _beacon_light != null:
		_beacon_light.light_color = Color(1.0, 0.70, 0.18)
	if _beacon_orb != null:
		_beacon_orb.material_override = _mat_lamp_sodium
	AudioManager.play_beacon_activate()
	beacon_activated.emit()
	return true


@rpc("any_peer", "call_local", "reliable")
func rpc_request_activate_beacon() -> void:
	if NetworkManager == null or not NetworkManager.is_host():
		return
	if _beacon_state != BeaconState.INACTIVE:
		return
	rpc_sync_activate_beacon.rpc()


@rpc("authority", "call_local", "reliable")
func rpc_sync_activate_beacon() -> void:
	_apply_activate_beacon()


func loot_supply_crate(index: int) -> bool:
	if index < 0 or index >= _supply_crates.size():
		return false
	var crate: Dictionary = _supply_crates[index]
	if bool(crate["looted"]):
		return false
	if NetworkManager != null and NetworkManager.is_multiplayer_active():
		rpc_request_loot_crate.rpc_id(1, index)
		return false # Reward granted upon rpc_sync_crate_looted confirmation
	return _apply_loot_supply_crate(index)


func _apply_loot_supply_crate(index: int) -> bool:
	if index < 0 or index >= _supply_crates.size():
		return false
	var crate: Dictionary = _supply_crates[index]
	if bool(crate["looted"]):
		return false
	crate["looted"] = true
	var lid: Node3D = crate.get("lid")
	if lid != null and is_instance_valid(lid):
		lid.rotation_degrees.x = -72.0
		lid.position.y += 0.16
		lid.position.z -= 0.16
	var glow: MeshInstance3D = crate.get("glow")
	if glow != null and is_instance_valid(glow):
		glow.visible = false
	var light: OmniLight3D = crate.get("light")
	if light != null and is_instance_valid(light):
		light.visible = false
	AudioManager.play_ammo_pickup()
	return true


signal supply_crate_looted_by_peer(index: int, looter_peer_id: int)


@rpc("any_peer", "call_local", "reliable")
func rpc_request_loot_crate(index: int) -> void:
	if NetworkManager == null or not NetworkManager.is_host():
		return
	if index < 0 or index >= _supply_crates.size():
		return
	if bool(_supply_crates[index]["looted"]):
		return
	var sender_id: int = multiplayer.get_remote_sender_id()
	if sender_id <= 0:
		sender_id = 1
	rpc_sync_crate_looted.rpc(index, sender_id)


@rpc("authority", "call_local", "reliable")
func rpc_sync_crate_looted(index: int, looter_peer_id: int) -> void:
	if _apply_loot_supply_crate(index):
		supply_crate_looted_by_peer.emit(index, looter_peer_id)


func set_artery_gates_open(open: bool) -> void:
	_gates_open = open


func get_player_spawn_transform() -> Transform3D:
	if _player_spawn != null:
		return _player_spawn.global_transform
	return Transform3D(Basis.IDENTITY, Vector3(0.0, 0.15, 0.0))


func get_spawn_anchors() -> Array[Dictionary]:
	return _spawn_anchors


func get_bus_route() -> Dictionary:
	return {
		"entry": _bus_entry_pos,
		"stop": _bus_stop_pos,
		"exit": _bus_exit_pos,
		"artery_axis": _artery_axis,
		"bus_dir": _bus_dir,
	}


func get_beacon_position() -> Vector3:
	return _beacon_pos


func get_beacon_state() -> BeaconState:
	return _beacon_state


func get_wall_buys() -> Array[WallBuy]:
	return _wall_buys


func get_mystery_box() -> MysteryBox:
	return _mystery_box


func get_mystery_box_spawn_points() -> Array[Transform3D]:
	return _mystery_box_spawn_points


func get_pack_a_punch() -> PackAPunch:
	return _pack_a_punch


func get_tile_type_counts() -> Dictionary:
	return _tile_counts.duplicate()


func get_navigation_region() -> NavigationRegion3D:
	return _nav_region


func get_cell_world_center(gx: int, gz: int) -> Vector3:
	var half_grid: float = float(GRID_SIZE - 1) * 0.5
	return Vector3((float(gx) - half_grid) * TILE_SIZE, 0.0, (float(gz) - half_grid) * TILE_SIZE)


func _complete_beacon() -> void:
	_beacon_state = BeaconState.COMPLETED
	if _beacon_light != null:
		_beacon_light.light_color = Color(0.24, 0.96, 0.52)
	if _beacon_orb != null:
		_beacon_orb.material_override = _mat_beacon_green
	AudioManager.play_beacon_complete()
	beacon_completed.emit()


func _clear_existing_zone() -> void:
	for child in get_children():
		child.queue_free()
	_grid.clear()
	_spawn_anchors.clear()
	_supply_crates.clear()
	_wall_mount_spots.clear()
	_wall_buys.clear()
	_mystery_box = null
	_mystery_box_spawn_points.clear()
	_pack_a_punch = null
	_gate_bars.clear()
	_flicker_lights.clear()
	_tile_counts.clear()
	_beacon_light = null
	_beacon_orb = null
	_beacon_ring = null
	_beacon_state = BeaconState.INACTIVE
	_beacon_charge_elapsed = 0.0
	_gates_open = false
	_gate_open_t = 0.0


func _init_materials() -> void:
	var bk: String = "zg_%d_" % int(biome_type)

	# Base shared materials
	_mat_wood_board = MeshBuilder.create_flat_material(Color(0.36, 0.25, 0.16), 0.92, 0.02)
	_mat_dark_metal = GrimeMaterials.shared("zg_dark_metal", func() -> Material:
		return GrimeMaterials.rusted_metal(Color(0.16, 0.17, 0.18), 0.48, 0.82, GrimeMaterials.Space.WORLD, 1.2)
	)
	_mat_steel = GrimeMaterials.shared("zg_steel", func() -> Material:
		return GrimeMaterials.painted_metal(Color(0.24, 0.28, 0.31), 0.40, 0.55, GrimeMaterials.Space.WORLD, 1.3)
	)
	_mat_concrete = GrimeMaterials.shared(bk + "concrete", func() -> Material:
		var c := Color(0.32, 0.31, 0.28) if biome_type == BiomeType.OVERGROWN_SUBURB else GrimeMaterials.CONCRETE_GREY
		return GrimeMaterials.concrete(c, 0.78, 1.25, 0.55)
	)
	_mat_hazard = GrimeMaterials.shared(bk + "hazard", func() -> Material:
		var hc := Color(0.76, 0.54, 0.10) if biome_type == BiomeType.INDUSTRIAL_HAZARD else Color(0.68, 0.46, 0.10)
		return GrimeMaterials.painted_metal(hc, 0.38, 0.65, GrimeMaterials.Space.WORLD, 1.8)
	)
	_mat_rubble = MeshBuilder.create_flat_material(Color(0.26, 0.25, 0.23), 0.96, 0.02)
	_mat_car_rust = GrimeMaterials.shared("zg_car_rust", func() -> Material:
		return GrimeMaterials.rusted_metal(Color(0.32, 0.18, 0.13), 0.78, 0.70, GrimeMaterials.Space.WORLD, 1.4)
	)
	_mat_car_char = GrimeMaterials.shared("zg_car_char", func() -> Material:
		return GrimeMaterials.rusted_metal(Color(0.13, 0.14, 0.15), 0.45, 0.72, GrimeMaterials.Space.WORLD, 1.4)
	)
	_mat_window_dark = GrimeMaterials.shared("zg_window_dark", func() -> Material:
		return GrimeMaterials.grimy_glass(Color(0.05, 0.07, 0.08), 0.75, Color.BLACK, 0.0)
	)
	_mat_beacon_red = GrimeMaterials.shared("zg_beacon_red", func() -> Material:
		return GrimeMaterials.emissive_sign(Color(1.0, 0.14, 0.08), 3.4, 0.35, 1.1)
	)
	_mat_beacon_cyan = GrimeMaterials.shared("zg_beacon_cyan", func() -> Material:
		return GrimeMaterials.emissive_sign(Color(0.20, 0.86, 1.0), 3.6, 0.08, 2.2)
	)
	_mat_beacon_green = GrimeMaterials.shared("zg_beacon_green", func() -> Material:
		return GrimeMaterials.emissive_sign(Color(0.20, 0.95, 0.48), 3.4, 0.08, 3.3)
	)
	_mat_crate_glow = GrimeMaterials.shared("zg_crate_glow", func() -> Material:
		return GrimeMaterials.emissive_sign(Color(0.28, 0.92, 0.48), 2.6, 0.12, 4.4)
	)

	# Biome-specific accent materials
	_mat_foliage = MeshBuilder.create_flat_material(Color(0.20, 0.34, 0.15), 0.95, 0.0)
	_mat_foliage_dark = MeshBuilder.create_flat_material(Color(0.13, 0.23, 0.10), 0.96, 0.0)
	_mat_picket_wood = MeshBuilder.create_flat_material(Color(0.56, 0.52, 0.45), 0.92, 0.02)
	_mat_barrel_hazard = GrimeMaterials.shared("zg_barrel_hazard", func() -> Material:
		return GrimeMaterials.painted_metal(Color(0.20, 0.30, 0.18), 0.48, 0.65, GrimeMaterials.Space.WORLD, 1.8)
	)
	_mat_fire_core = MeshBuilder.create_flat_material(
		Color(1.0, 0.54, 0.12), 0.20, 0.0, Color(1.0, 0.42, 0.08), 3.4
	)
	_mat_fire_tip = MeshBuilder.create_flat_material(
		Color(1.0, 0.86, 0.28), 0.18, 0.0, Color(1.0, 0.72, 0.16), 3.8
	)
	_mat_window_lit = GrimeMaterials.shared("zg_window_lit", func() -> Material:
		return GrimeMaterials.grimy_glass(Color(0.12, 0.11, 0.08), 0.82, Color(0.92, 0.70, 0.34), 1.4)
	)

	# Biome-tailored district palette
	match biome_type:
		BiomeType.OVERGROWN_SUBURB:
			_mat_asphalt = GrimeMaterials.shared(bk + "asphalt", func() -> Material:
				return GrimeMaterials.wet_floor(Color(0.17, 0.17, 0.16), 0.45, 0.45)
			)
			_mat_road_line = MeshBuilder.create_flat_material(Color(0.68, 0.56, 0.22), 0.90, 0.02)
			_mat_crosswalk = MeshBuilder.create_flat_material(Color(0.64, 0.62, 0.58), 0.92, 0.02)
			_mat_sidewalk = GrimeMaterials.shared(bk + "sidewalk", func() -> Material:
				return GrimeMaterials.concrete(Color(0.32, 0.31, 0.28), 0.72, 0.0, 0.7)
			)
			_mat_alley_floor = GrimeMaterials.shared(bk + "alley_floor", func() -> Material:
				return GrimeMaterials.wet_floor(Color(0.20, 0.23, 0.17), 0.60, 0.55)
			)
			_mat_building_a = GrimeMaterials.shared(bk + "bld_a", func() -> Material:
				return GrimeMaterials.concrete(Color(0.36, 0.33, 0.28), 0.75, 1.4, 0.5)
			)
			_mat_building_b = GrimeMaterials.shared(bk + "bld_b", func() -> Material:
				return GrimeMaterials.concrete(Color(0.28, 0.32, 0.28), 0.75, 1.4, 0.5)
			)
			_mat_building_c = GrimeMaterials.shared(bk + "bld_c", func() -> Material:
				return GrimeMaterials.concrete(Color(0.35, 0.27, 0.23), 0.75, 1.4, 0.5)
			)
			_mat_brick = GrimeMaterials.shared(bk + "brick", func() -> Material:
				return GrimeMaterials.concrete(Color(0.38, 0.22, 0.17), 0.74, 0.42, 0.75)
			)
			_mat_corrugated = GrimeMaterials.shared(bk + "corrugated", func() -> Material:
				return GrimeMaterials.rusted_metal(Color(0.28, 0.30, 0.26), 0.48, 0.75, GrimeMaterials.Space.WORLD, 1.1)
			)
			_mat_lamp_sodium = GrimeMaterials.shared(bk + "lamp_sodium", func() -> Material:
				return GrimeMaterials.emissive_sign(Color(1.0, 0.72, 0.32), 2.8, 0.20, 5.1)
			)
			_mat_neon_cyan = GrimeMaterials.shared(bk + "neon_cyan", func() -> Material:
				return GrimeMaterials.emissive_sign(Color(0.36, 0.80, 0.70), 2.6, 0.30, 6.2)
			)
			_mat_neon_pink = GrimeMaterials.shared(bk + "neon_pink", func() -> Material:
				return GrimeMaterials.emissive_sign(Color(0.96, 0.42, 0.24), 2.6, 0.35, 7.3)
			)

		BiomeType.INDUSTRIAL_HAZARD:
			_mat_asphalt = GrimeMaterials.shared(bk + "asphalt", func() -> Material:
				return GrimeMaterials.wet_floor(Color(0.13, 0.15, 0.14), 0.65, 0.45)
			)
			_mat_road_line = MeshBuilder.create_flat_material(Color(0.76, 0.60, 0.14), 0.86, 0.04)
			_mat_crosswalk = MeshBuilder.create_flat_material(Color(0.52, 0.54, 0.48), 0.90, 0.04)
			_mat_sidewalk = GrimeMaterials.shared(bk + "sidewalk", func() -> Material:
				return GrimeMaterials.concrete(Color(0.22, 0.25, 0.22), 0.78, 0.0, 0.7)
			)
			_mat_alley_floor = GrimeMaterials.shared(bk + "alley_floor", func() -> Material:
				return GrimeMaterials.wet_floor(Color(0.14, 0.18, 0.14), 0.75, 0.55)
			)
			_mat_building_a = GrimeMaterials.shared(bk + "bld_a", func() -> Material:
				return GrimeMaterials.concrete(Color(0.22, 0.25, 0.23), 0.80, 1.35, 0.55)
			)
			_mat_building_b = GrimeMaterials.shared(bk + "bld_b", func() -> Material:
				return GrimeMaterials.concrete(Color(0.27, 0.22, 0.18), 0.80, 1.35, 0.55)
			)
			_mat_building_c = GrimeMaterials.shared(bk + "bld_c", func() -> Material:
				return GrimeMaterials.painted_metal(Color(0.18, 0.23, 0.21), 0.45, 0.60, GrimeMaterials.Space.WORLD, 1.1)
			)
			_mat_brick = GrimeMaterials.shared(bk + "brick", func() -> Material:
				return GrimeMaterials.concrete(Color(0.28, 0.19, 0.15), 0.78, 0.42, 0.75)
			)
			_mat_corrugated = GrimeMaterials.shared(bk + "corrugated", func() -> Material:
				return GrimeMaterials.rusted_metal(Color(0.22, 0.26, 0.24), 0.58, 0.80, GrimeMaterials.Space.WORLD, 1.1)
			)
			_mat_lamp_sodium = GrimeMaterials.shared(bk + "lamp_sodium", func() -> Material:
				return GrimeMaterials.emissive_sign(Color(0.76, 0.92, 0.38), 3.0, 0.22, 5.2)
			)
			_mat_neon_cyan = GrimeMaterials.shared(bk + "neon_cyan", func() -> Material:
				return GrimeMaterials.emissive_sign(Color(0.32, 0.92, 0.38), 3.0, 0.35, 6.3)
			)
			_mat_neon_pink = GrimeMaterials.shared(bk + "neon_pink", func() -> Material:
				return GrimeMaterials.emissive_sign(Color(1.0, 0.44, 0.12), 3.0, 0.40, 7.4)
			)

		_: # BiomeType.MIDNIGHT_DOWNTOWN
			_mat_asphalt = GrimeMaterials.shared(bk + "asphalt", func() -> Material:
				return GrimeMaterials.wet_floor(Color(0.11, 0.125, 0.14), 0.72, 0.45)
			)
			_mat_road_line = MeshBuilder.create_flat_material(Color(0.70, 0.58, 0.18), 0.86, 0.04)
			_mat_crosswalk = MeshBuilder.create_flat_material(Color(0.58, 0.60, 0.64), 0.88, 0.04)
			_mat_sidewalk = GrimeMaterials.shared(bk + "sidewalk", func() -> Material:
				return GrimeMaterials.concrete(Color(0.20, 0.22, 0.24), 0.78, 0.0, 0.7)
			)
			_mat_alley_floor = GrimeMaterials.shared(bk + "alley_floor", func() -> Material:
				return GrimeMaterials.wet_floor(Color(0.13, 0.15, 0.17), 0.78, 0.55)
			)
			_mat_building_a = GrimeMaterials.shared(bk + "bld_a", func() -> Material:
				return GrimeMaterials.concrete(Color(0.18, 0.21, 0.25), 0.78, 1.4, 0.5)
			)
			_mat_building_b = GrimeMaterials.shared(bk + "bld_b", func() -> Material:
				return GrimeMaterials.concrete(Color(0.22, 0.20, 0.22), 0.78, 1.4, 0.5)
			)
			_mat_building_c = GrimeMaterials.shared(bk + "bld_c", func() -> Material:
				return GrimeMaterials.concrete(Color(0.16, 0.19, 0.23), 0.78, 1.4, 0.5)
			)
			_mat_brick = GrimeMaterials.shared(bk + "brick", func() -> Material:
				return GrimeMaterials.concrete(Color(0.26, 0.17, 0.18), 0.76, 0.42, 0.75)
			)
			_mat_corrugated = GrimeMaterials.shared(bk + "corrugated", func() -> Material:
				return GrimeMaterials.rusted_metal(Color(0.18, 0.21, 0.25), 0.50, 0.78, GrimeMaterials.Space.WORLD, 1.1)
			)
			_mat_lamp_sodium = GrimeMaterials.shared(bk + "lamp_sodium", func() -> Material:
				return GrimeMaterials.emissive_sign(Color(1.0, 0.72, 0.30), 3.4, 0.20, 5.3)
			)
			_mat_neon_cyan = GrimeMaterials.shared(bk + "neon_cyan", func() -> Material:
				return GrimeMaterials.emissive_sign(Color(0.22, 0.88, 1.0), 3.8, 0.30, 6.4)
			)
			_mat_neon_pink = GrimeMaterials.shared(bk + "neon_pink", func() -> Material:
				return GrimeMaterials.emissive_sign(Color(1.0, 0.22, 0.48), 3.5, 0.38, 7.5)
			)


func _build_environment_and_lights() -> void:
	# Consume one deterministic yaw roll before headless early-out so RNG never diverges
	var light_yaw: float = _rng.randf_range(-45.0, 45.0)
	if _is_headless():
		return

	var profile: Atmosphere.Profile
	var moon_energy: float = 0.6
	var moon_color := Color(0.55, 0.68, 0.70)
	var moon_pitch: float = -52.0

	match biome_type:
		BiomeType.OVERGROWN_SUBURB:
			profile = Atmosphere.Profile.DUSK
			moon_energy = 0.7
			moon_color = Color(0.75, 0.66, 0.52)
			moon_pitch = -32.0
		BiomeType.INDUSTRIAL_HAZARD:
			profile = Atmosphere.Profile.TOXIC
			moon_energy = 0.6
			moon_color = Color(0.56, 0.68, 0.55)
			moon_pitch = -54.0
		_: # BiomeType.MIDNIGHT_DOWNTOWN
			profile = Atmosphere.Profile.MIDNIGHT
			moon_energy = 0.55
			moon_color = Color(0.48, 0.60, 0.72)
			moon_pitch = -52.0

	add_child(Atmosphere.create_world_environment(profile, "ZoneWorldEnvironment"))
	var moon := Atmosphere.create_moon_light(moon_energy, moon_color, moon_pitch, light_yaw)
	moon.name = "DistrictSunMoonLight"
	add_child(moon)


func _generate_grid_layout() -> void:
	_grid.clear()
	for gz in range(GRID_SIZE):
		var row: Array = []
		for gx in range(GRID_SIZE):
			row.append({
				"gx": gx,
				"gz": gz,
				"type": TileType.STRAIGHT_STREET,
				"mask": 0,
				"is_artery": false,
			})
		_grid.append(row)

	# 1) Pick Main Road Artery (straight corridor spanning the 5x5 district for the Extraction Bus)
	_artery_axis = _rng.randi() % 2 # 0: East-West row, 1: North-South col
	_artery_index = _rng.randi_range(1, GRID_SIZE - 2) # Keep inside [1..3] so districts flank both sides
	_bus_dir = 1 if (_rng.randi() % 2 == 0) else -1

	var artery_cells: Array[Vector2i] = []
	for i in range(GRID_SIZE):
		var c: Vector2i = Vector2i(i, _artery_index) if _artery_axis == 0 else Vector2i(_artery_index, i)
		artery_cells.append(c)
		_grid[c.y][c.x]["is_artery"] = true

	# Connect consecutive artery tiles
	for i in range(GRID_SIZE - 1):
		_connect_cells(artery_cells[i], artery_cells[i + 1])

	# Open perimeter gate ends along the artery axis
	if _artery_axis == 0:
		_grid[_artery_index][0]["mask"] |= DIR_W
		_grid[_artery_index][GRID_SIZE - 1]["mask"] |= DIR_E
	else:
		_grid[0][_artery_index]["mask"] |= DIR_N
		_grid[GRID_SIZE - 1][_artery_index]["mask"] |= DIR_S

	# 2) Build guaranteed connected spanning tree from the artery into every off-artery tile
	var visited: Dictionary = {}
	var frontier: Array[Vector2i] = []
	for c in artery_cells:
		visited[c] = true
		frontier.append(c)

	while visited.size() < GRID_SIZE * GRID_SIZE:
		# Pick a random visited node that has at least one unvisited orthogonal neighbor
		var candidates: Array[Vector2i] = []
		for cell in frontier:
			var unvisited_nb: Array[Vector2i] = _get_unvisited_neighbors(cell, visited)
			if not unvisited_nb.is_empty():
				candidates.append(cell)
		if candidates.is_empty():
			break
		var src: Vector2i = candidates[_rng.randi() % candidates.size()]
		var nbs: Array[Vector2i] = _get_unvisited_neighbors(src, visited)
		var dst: Vector2i = nbs[_rng.randi() % nbs.size()]
		_connect_cells(src, dst)
		visited[dst] = true
		frontier.append(dst)

	# 3) Add tactical kiting loop connections (~38% of remaining internal edges) while leaving some dead-ends!
	var loop_budget: int = 8
	for gz in range(GRID_SIZE):
		for gx in range(GRID_SIZE):
			if loop_budget <= 0:
				break
			var a := Vector2i(gx, gz)
			for nb in [Vector2i(gx + 1, gz), Vector2i(gx, gz + 1)]:
				if nb.x >= GRID_SIZE or nb.y >= GRID_SIZE:
					continue
				if _are_connected(a, nb):
					continue
				# Keep at least a couple leaf cells so DEAD_END tiles naturally occur
				var deg_a: int = _count_bits(int(_grid[a.y][a.x]["mask"]))
				var deg_b: int = _count_bits(int(_grid[nb.y][nb.x]["mask"]))
				if deg_a == 1 and deg_b == 1 and _rng.randf() < 0.65:
					continue
				if _rng.randf() < 0.36:
					_connect_cells(a, nb)
					loop_budget -= 1

	# 4) Assign modular building block types across all 25 tiles
	_assign_tile_types()


func _assign_tile_types() -> void:
	_tile_counts.clear()
	for t_id in TileType.values():
		_tile_counts[t_id] = 0

	for gz in range(GRID_SIZE):
		for gx in range(GRID_SIZE):
			var cell: Dictionary = _grid[gz][gx]
			var mask: int = int(cell["mask"])
			var deg: int = _count_bits(mask)
			var is_artery: bool = bool(cell["is_artery"])
			var tile_type: TileType = TileType.STRAIGHT_STREET

			if is_artery:
				if deg >= 3:
					tile_type = TileType.INTERSECTION
				else:
					tile_type = TileType.STRAIGHT_STREET
			else:
				if deg <= 1:
					var r1: float = _rng.randf()
					if r1 < 0.65:
						tile_type = TileType.DEAD_END
					elif r1 < 0.85:
						tile_type = TileType.ABANDONED_STOREFRONT
					else:
						tile_type = TileType.GAS_STATION
				elif deg == 2:
					var straight_ns: bool = (mask == (DIR_N | DIR_S))
					var straight_ew: bool = (mask == (DIR_E | DIR_W))
					if straight_ns or straight_ew:
						var r2: float = _rng.randf()
						if r2 < 0.48:
							tile_type = TileType.ALLEYWAY
						elif r2 < 0.78:
							tile_type = TileType.ABANDONED_STOREFRONT
						else:
							tile_type = TileType.STRAIGHT_STREET
					else:
						var r_corner: float = _rng.randf()
						if r_corner < 0.42:
							tile_type = TileType.ABANDONED_STOREFRONT
						elif r_corner < 0.74:
							tile_type = TileType.GAS_STATION
						else:
							tile_type = TileType.ALLEYWAY
				else:
					var r3: float = _rng.randf()
					if r3 < 0.38:
						tile_type = TileType.INTERSECTION
					elif r3 < 0.72:
						tile_type = TileType.GAS_STATION
					else:
						tile_type = TileType.ABANDONED_STOREFRONT

			cell["type"] = tile_type
			_tile_counts[tile_type] = int(_tile_counts.get(tile_type, 0)) + 1

	# Ensure every single one of the 6 modular tile types is present in every district
	var non_artery_cells: Array[Vector2i] = []
	for gz in range(GRID_SIZE):
		for gx in range(GRID_SIZE):
			if not bool(_grid[gz][gx]["is_artery"]):
				non_artery_cells.append(Vector2i(gx, gz))

	for required_type in [
		TileType.DEAD_END,
		TileType.GAS_STATION,
		TileType.ABANDONED_STOREFRONT,
		TileType.ALLEYWAY,
		TileType.INTERSECTION,
		TileType.STRAIGHT_STREET,
	]:
		if int(_tile_counts.get(required_type, 0)) > 0:
			continue
		if non_artery_cells.is_empty():
			continue
		# Pick a non-artery tile whose current type has > 1 copy
		var chosen := non_artery_cells[_rng.randi() % non_artery_cells.size()]
		for cand in non_artery_cells:
			var cur_t: int = int(_grid[cand.y][cand.x]["type"])
			if int(_tile_counts.get(cur_t, 0)) > 1:
				chosen = cand
				break
		var old_t: int = int(_grid[chosen.y][chosen.x]["type"])
		_tile_counts[old_t] = maxi(0, int(_tile_counts.get(old_t, 0)) - 1)
		_grid[chosen.y][chosen.x]["type"] = required_type
		_tile_counts[required_type] = int(_tile_counts.get(required_type, 0)) + 1


func _compute_bus_route_and_key_cells() -> void:
	# Bus stop is placed at an interior tile along the Main Road Artery (index 1, 2, or 3)
	var stop_idx: int = _rng.randi_range(1, GRID_SIZE - 2)
	if _artery_axis == 0:
		_bus_stop_cell = Vector2i(stop_idx, _artery_index)
		_bus_stop_pos = get_cell_world_center(_bus_stop_cell.x, _bus_stop_cell.y)
		var entry_x: float = -HALF_EXTENT - 14.0 if _bus_dir > 0 else HALF_EXTENT + 14.0
		var exit_x: float = HALF_EXTENT + 16.0 if _bus_dir > 0 else -HALF_EXTENT - 16.0
		_bus_entry_pos = Vector3(entry_x, 0.0, _bus_stop_pos.z)
		_bus_exit_pos = Vector3(exit_x, 0.0, _bus_stop_pos.z)
	else:
		_bus_stop_cell = Vector2i(_artery_index, stop_idx)
		_bus_stop_pos = get_cell_world_center(_bus_stop_cell.x, _bus_stop_cell.y)
		var entry_z: float = -HALF_EXTENT - 14.0 if _bus_dir > 0 else HALF_EXTENT + 14.0
		var exit_z: float = HALF_EXTENT + 16.0 if _bus_dir > 0 else -HALF_EXTENT - 16.0
		_bus_entry_pos = Vector3(_bus_stop_pos.x, 0.0, entry_z)
		_bus_exit_pos = Vector3(_bus_stop_pos.x, 0.0, exit_z)

	# Player spawns on a non-artery tile at least 2 grid steps from the bus stop
	var spawn_candidates: Array[Vector2i] = []
	for gz in range(GRID_SIZE):
		for gx in range(GRID_SIZE):
			if bool(_grid[gz][gx]["is_artery"]):
				continue
			var d: int = abs(gx - _bus_stop_cell.x) + abs(gz - _bus_stop_cell.y)
			if d >= 2:
				spawn_candidates.append(Vector2i(gx, gz))
	if spawn_candidates.is_empty():
		_player_spawn_cell = Vector2i(0, 0)
	else:
		_player_spawn_cell = spawn_candidates[_rng.randi() % spawn_candidates.size()]

	# Primary Extraction Beacon placed on an open non-artery tile far from Player Spawn
	var beacon_candidates: Array[Vector2i] = []
	var best_cell := Vector2i(GRID_SIZE - 1, GRID_SIZE - 1)
	var best_dist: int = -1
	for gz in range(GRID_SIZE):
		for gx in range(GRID_SIZE):
			var c := Vector2i(gx, gz)
			if bool(_grid[gz][gx]["is_artery"]) or c == _player_spawn_cell:
				continue
			var d_spawn: int = abs(gx - _player_spawn_cell.x) + abs(gz - _player_spawn_cell.y)
			if d_spawn > best_dist:
				best_dist = d_spawn
				best_cell = c
			if d_spawn >= 3:
				beacon_candidates.append(c)
	_beacon_cell = beacon_candidates[_rng.randi() % beacon_candidates.size()] if not beacon_candidates.is_empty() else best_cell
	_beacon_pos = get_cell_world_center(_beacon_cell.x, _beacon_cell.y)


func _build_world_containers() -> void:
	_nav_region = NavigationRegion3D.new()
	_nav_region.name = "DistrictNavigation"
	add_child(_nav_region)

	_geometry_root = Node3D.new()
	_geometry_root.name = "DistrictGeometry"
	_nav_region.add_child(_geometry_root)

	_visual_root = Node3D.new()
	_visual_root.name = "DistrictVisuals"
	add_child(_visual_root)

	_spawn_root = Node3D.new()
	_spawn_root.name = "ZombieSpawnAnchors"
	add_child(_spawn_root)


func _build_base_ground_and_perimeter() -> void:
	var full_span: float = HALF_EXTENT * 2.0 + 4.0
	# Continuous solid ground slab (includes extra apron under perimeter so nothing ever falls through)
	MeshBuilder.add_static_box(
		_geometry_root,
		"DistrictGroundSlab",
		Vector3(full_span + 28.0, 1.0, full_span + 28.0),
		_mat_asphalt,
		Vector3(0.0, -0.5, 0.0),
		Vector3.ZERO,
		1
	)

	# Perimeter hazard walls, collapsed road barricades, corrugated fences & red warning beacons
	var wall_h: float = 5.4
	var wall_t: float = 1.6
	var wy: float = wall_h * 0.5
	var edge_off: float = HALF_EXTENT + wall_t * 0.5

	# Build each perimeter side segmented around the Main Road Artery gate openings
	_build_perimeter_edge(DIR_N, Vector3(0.0, 0.0, -edge_off), wall_h, wall_t)
	_build_perimeter_edge(DIR_S, Vector3(0.0, 0.0, edge_off), wall_h, wall_t)
	_build_perimeter_edge(DIR_W, Vector3(-edge_off, 0.0, 0.0), wall_h, wall_t)
	_build_perimeter_edge(DIR_E, Vector3(edge_off, 0.0, 0.0), wall_h, wall_t)


func _build_perimeter_edge(dir_bit: int, edge_center: Vector3, wall_h: float, wall_t: float) -> void:
	var is_ns: bool = (dir_bit == DIR_N or dir_bit == DIR_S)
	var has_gate: bool = (is_ns and _artery_axis == 1) or ((not is_ns) and _artery_axis == 0)
	var gate_coord: float = (float(_artery_index) - float(GRID_SIZE - 1) * 0.5) * TILE_SIZE
	var gate_half_w: float = 4.4

	if not has_gate:
		var span: float = HALF_EXTENT * 2.0 + wall_t * 2.0
		var sz: Vector3 = Vector3(span, wall_h, wall_t) if is_ns else Vector3(wall_t, wall_h, span)
		MeshBuilder.add_static_box(
			_geometry_root, "PerimeterWall_%d" % dir_bit, sz, _mat_concrete,
			edge_center + Vector3(0.0, wall_h * 0.5, 0.0), Vector3.ZERO, 1
		)
		_decorate_perimeter_strip(dir_bit, -HALF_EXTENT, HALF_EXTENT, edge_center)
	else:
		# Left segment: -HALF_EXTENT .. (gate_coord - gate_half_w)
		var left_start: float = -HALF_EXTENT - wall_t
		var left_end: float = gate_coord - gate_half_w
		var left_len: float = left_end - left_start
		if left_len > 0.5:
			var lmid: float = (left_start + left_end) * 0.5
			var lpos: Vector3 = Vector3(lmid, wall_h * 0.5, edge_center.z) if is_ns else Vector3(edge_center.x, wall_h * 0.5, lmid)
			var lsz: Vector3 = Vector3(left_len, wall_h, wall_t) if is_ns else Vector3(wall_t, wall_h, left_len)
			MeshBuilder.add_static_box(_geometry_root, "PerimeterWallL_%d" % dir_bit, lsz, _mat_concrete, lpos, Vector3.ZERO, 1)
			_decorate_perimeter_strip(dir_bit, left_start, left_end, edge_center)

		# Right segment: (gate_coord + gate_half_w) .. HALF_EXTENT
		var right_start: float = gate_coord + gate_half_w
		var right_end: float = HALF_EXTENT + wall_t
		var right_len: float = right_end - right_start
		if right_len > 0.5:
			var rmid: float = (right_start + right_end) * 0.5
			var rpos: Vector3 = Vector3(rmid, wall_h * 0.5, edge_center.z) if is_ns else Vector3(edge_center.x, wall_h * 0.5, rmid)
			var rsz: Vector3 = Vector3(right_len, wall_h, wall_t) if is_ns else Vector3(wall_t, wall_h, right_len)
			MeshBuilder.add_static_box(_geometry_root, "PerimeterWallR_%d" % dir_bit, rsz, _mat_concrete, rpos, Vector3.ZERO, 1)
			_decorate_perimeter_strip(dir_bit, right_start, right_end, edge_center)

		# Invisible boundary collider across the artery gate gap so player & zombies NEVER exit the map,
		# while the kinematic Extraction Bus drives right through the visual archway!
		var blocker := StaticBody3D.new()
		blocker.name = "ArteryBoundaryBlocker_%d" % dir_bit
		blocker.collision_layer = 1
		blocker.collision_mask = 0
		var bcol := CollisionShape3D.new()
		var bbox := BoxShape3D.new()
		bbox.size = Vector3(gate_half_w * 2.0 + 0.4, wall_h, 0.8) if is_ns else Vector3(0.8, wall_h, gate_half_w * 2.0 + 0.4)
		bcol.shape = bbox
		blocker.add_child(bcol)
		blocker.position = Vector3(gate_coord, wall_h * 0.5, edge_center.z) if is_ns else Vector3(edge_center.x, wall_h * 0.5, gate_coord)
		_geometry_root.add_child(blocker)

		# Industrial Quarantine Gate Archway + animated barrier arm
		var arch := Node3D.new()
		arch.name = "QuarantineGateArch_%d" % dir_bit
		arch.position = Vector3(gate_coord, 0.0, edge_center.z) if is_ns else Vector3(edge_center.x, 0.0, gate_coord)
		if not is_ns:
			arch.rotation_degrees.y = 90.0
		_visual_root.add_child(arch)

		var pillar_m := MeshBuilder.create_faceted_box(Vector3(1.1, 6.2, 1.4))
		MeshBuilder.add_mesh_part(arch, "PillarL", pillar_m, _mat_dark_metal, Vector3(-gate_half_w - 0.3, 3.1, 0.0))
		MeshBuilder.add_mesh_part(arch, "PillarR", pillar_m, _mat_dark_metal, Vector3(gate_half_w + 0.3, 3.1, 0.0))
		MeshBuilder.add_mesh_part(arch, "HeaderBeam", MeshBuilder.create_faceted_box(Vector3(gate_half_w * 2.0 + 1.8, 0.9, 1.5)), _mat_steel, Vector3(0.0, 5.75, 0.0))
		MeshBuilder.add_mesh_part(arch, "HeaderHazard", MeshBuilder.create_faceted_box(Vector3(gate_half_w * 2.0 + 1.4, 0.24, 1.62)), _mat_hazard, Vector3(0.0, 5.42, 0.0))
		MeshBuilder.add_mesh_part(arch, "BeaconL", MeshBuilder.create_faceted_box(Vector3(0.36, 0.36, 0.36)), _mat_beacon_red, Vector3(-gate_half_w - 0.3, 6.38, 0.0), Vector3.ZERO, false)
		MeshBuilder.add_mesh_part(arch, "BeaconR", MeshBuilder.create_faceted_box(Vector3(0.36, 0.36, 0.36)), _mat_beacon_red, Vector3(gate_half_w + 0.3, 6.38, 0.0), Vector3.ZERO, false)

		# Retractable hazard barrier arm (raises when Extraction Bus approaches!)
		var arm_pivot := Node3D.new()
		arm_pivot.name = "GateArmPivot"
		arm_pivot.position = Vector3(-gate_half_w + 0.2, 1.15, 0.0)
		arch.add_child(arm_pivot)
		MeshBuilder.add_mesh_part(arm_pivot, "ArmBar", MeshBuilder.create_faceted_box(Vector3(gate_half_w * 2.0 - 0.5, 0.18, 0.18)), _mat_hazard, Vector3(gate_half_w - 0.25, 0.0, 0.0))
		_gate_bars.append(arm_pivot)


func _decorate_perimeter_strip(dir_bit: int, start_c: float, end_c: float, edge_center: Vector3) -> void:
	var is_ns: bool = (dir_bit == DIR_N or dir_bit == DIR_S)
	var inward_sign: float = 1.0 if (dir_bit == DIR_N or dir_bit == DIR_W) else -1.0
	var length: float = end_c - start_c
	var steps: int = maxi(1, int(floor(length / 7.0)))
	var post_m := MeshBuilder.create_faceted_box(Vector3(0.45, 6.2, 0.45))
	var hazard_m := MeshBuilder.create_faceted_box(Vector3(5.4, 0.36, 0.22))
	var beacon_m := MeshBuilder.create_faceted_box(Vector3(0.30, 0.24, 0.30))

	for i in range(steps):
		var c: float = lerpf(start_c + 2.5, end_c - 2.5, float(i) / float(maxi(steps - 1, 1)))
		var pos: Vector3
		var rot_y: float = 0.0
		if is_ns:
			pos = Vector3(c, 0.0, edge_center.z + inward_sign * 0.92)
		else:
			pos = Vector3(edge_center.x + inward_sign * 0.92, 0.0, c)
			rot_y = 90.0
		var holder := Node3D.new()
		holder.position = pos
		holder.rotation_degrees.y = rot_y
		_visual_root.add_child(holder)
		MeshBuilder.add_mesh_part(holder, "Post", post_m, _mat_dark_metal, Vector3(0.0, 3.1, 0.0))
		MeshBuilder.add_mesh_part(holder, "HazardBand", hazard_m, _mat_hazard, Vector3(0.0, 1.35, 0.0))
		if i % 2 == 0:
			MeshBuilder.add_mesh_part(holder, "WarnLamp", beacon_m, _mat_beacon_red, Vector3(0.0, 6.32, 0.0), Vector3.ZERO, false)


func _build_all_tiles() -> void:
	for gz in range(GRID_SIZE):
		for gx in range(GRID_SIZE):
			var cell: Dictionary = _grid[gz][gx]
			var center: Vector3 = get_cell_world_center(gx, gz)
			var tile_type: TileType = cell["type"]
			var mask: int = int(cell["mask"])
			var is_artery: bool = bool(cell["is_artery"])

			match tile_type:
				TileType.STRAIGHT_STREET:
					_build_tile_straight_street(gx, gz, center, mask, is_artery)
				TileType.INTERSECTION:
					_build_tile_intersection(gx, gz, center, mask, is_artery)
				TileType.ALLEYWAY:
					_build_tile_alleyway(gx, gz, center, mask)
				TileType.ABANDONED_STOREFRONT:
					_build_tile_storefront(gx, gz, center, mask)
				TileType.GAS_STATION:
					_build_tile_gas_station(gx, gz, center, mask)
				TileType.DEAD_END:
					_build_tile_dead_end(gx, gz, center, mask)

			# Biome-specific decorative props, silhouettes, foliage, and fire barrels (visual-only, navmesh-safe)
			if not _is_headless():
				_decorate_tile_for_biome(gx, gz, center, tile_type, mask, is_artery)

			# Register concealed zombie spawn anchors for non-player-spawn tiles
			if Vector2i(gx, gz) != _player_spawn_cell:
				_register_tile_spawn_anchors(gx, gz, center, tile_type, mask, is_artery)


func _build_tile_straight_street(gx: int, gz: int, center: Vector3, mask: int, is_artery: bool) -> void:
	var vis := _make_tile_visual_node("StraightStreet_%d_%d" % [gx, gz], center)
	var ew: bool = (mask & (DIR_E | DIR_W)) != 0
	if is_artery:
		ew = (_artery_axis == 0)

	# Road markings (dashed yellow centerline)
	var dash_mesh := MeshBuilder.create_faceted_box(Vector3(2.4, 0.02, 0.22) if ew else Vector3(0.22, 0.02, 2.4))
	for off in [-4.0, 0.0, 4.0]:
		var p: Vector3 = Vector3(off, 0.015, 0.0) if ew else Vector3(0.0, 0.015, off)
		MeshBuilder.add_mesh_part(vis, "Dash_%d" % int(off), dash_mesh, _mat_road_line, p, Vector3.ZERO, false)

	# Sidewalks & low-poly apartment/warehouse facades on closed edges
	_build_closed_edge_structures(gx, gz, center, mask, 2.8, false)

	# Streetlamp on one corner sidewalk
	var lamp_pos: Vector3 = Vector3(4.2, 0.0, -4.6) if ew else Vector3(-4.6, 0.0, 4.2)
	_add_streetlamp(vis, lamp_pos, (gx + gz) % 2 == 0)


func _build_tile_intersection(gx: int, gz: int, center: Vector3, mask: int, is_artery: bool) -> void:
	var vis := _make_tile_visual_node("Intersection_%d_%d" % [gx, gz], center)

	# Crosswalk stripes on every open arm
	var stripe_ns := MeshBuilder.create_faceted_box(Vector3(0.55, 0.02, 1.5))
	var stripe_ew := MeshBuilder.create_faceted_box(Vector3(1.5, 0.02, 0.55))
	if (mask & DIR_N) != 0:
		for sx in [-2.2, -0.75, 0.75, 2.2]:
			MeshBuilder.add_mesh_part(vis, "CW_N_%d" % int(sx * 10), stripe_ns, _mat_crosswalk, Vector3(sx, 0.016, -5.2), Vector3.ZERO, false)
	if (mask & DIR_S) != 0:
		for sx in [-2.2, -0.75, 0.75, 2.2]:
			MeshBuilder.add_mesh_part(vis, "CW_S_%d" % int(sx * 10), stripe_ns, _mat_crosswalk, Vector3(sx, 0.016, 5.2), Vector3.ZERO, false)
	if (mask & DIR_W) != 0:
		for sz in [-2.2, -0.75, 0.75, 2.2]:
			MeshBuilder.add_mesh_part(vis, "CW_W_%d" % int(sz * 10), stripe_ew, _mat_crosswalk, Vector3(-5.2, 0.016, sz), Vector3.ZERO, false)
	if (mask & DIR_E) != 0:
		for sz in [-2.2, -0.75, 0.75, 2.2]:
			MeshBuilder.add_mesh_part(vis, "CW_E_%d" % int(sz * 10), stripe_ew, _mat_crosswalk, Vector3(5.2, 0.016, sz), Vector3.ZERO, false)

	# 4 solid corner building pilasters/curbs leaving a generous 8.4m-wide open junction
	var corner_offsets: Array[Vector3] = [
		Vector3(-5.3, 0.0, -5.3),
		Vector3(5.3, 0.0, -5.3),
		Vector3(-5.3, 0.0, 5.3),
		Vector3(5.3, 0.0, 5.3),
	]
	for idx in range(corner_offsets.size()):
		var cp: Vector3 = corner_offsets[idx]
		var h: float = _rng.randf_range(4.4, 7.2)
		var mat: Material = _pick_building_mat()
		MeshBuilder.add_static_box(
			_geometry_root, "IntCorner_%d_%d_%d" % [gx, gz, idx],
			Vector3(3.2, h, 3.2), mat, center + cp + Vector3(0.0, h * 0.5, 0.0), Vector3.ZERO, 1
		)
		MeshBuilder.add_mesh_part(vis, "CornerTrim_%d" % idx, MeshBuilder.create_faceted_box(Vector3(3.38, 0.30, 3.38)), _mat_dark_metal, cp + Vector3(0.0, h + 0.12, 0.0))

	# Any closed edges on a T-intersection get a recessed facade wall
	_build_closed_edge_structures(gx, gz, center, mask, 2.2, false)

	# Overhead intersection streetlamp & glowing amber traffic caution beacon
	_add_streetlamp(vis, Vector3(-3.9, 0.0, -3.9), true)
	if is_artery and Vector2i(gx, gz) == _bus_stop_cell:
		# Painted EVAC BUS STOP bay strip on the ground so players can visually spot the bus lane
		var stop_strip := MeshBuilder.create_faceted_box(Vector3(7.5, 0.025, 0.55) if _artery_axis == 0 else Vector3(0.55, 0.025, 7.5))
		var off1: Vector3 = Vector3(0.0, 0.018, -3.5) if _artery_axis == 0 else Vector3(-3.5, 0.018, 0.0)
		var off2: Vector3 = Vector3(0.0, 0.018, 3.5) if _artery_axis == 0 else Vector3(3.5, 0.018, 0.0)
		MeshBuilder.add_mesh_part(vis, "BusBayA", stop_strip, _mat_hazard, off1, Vector3.ZERO, false)
		MeshBuilder.add_mesh_part(vis, "BusBayB", stop_strip, _mat_hazard, off2, Vector3.ZERO, false)


func _build_tile_alleyway(gx: int, gz: int, center: Vector3, mask: int) -> void:
	var vis := _make_tile_visual_node("Alleyway_%d_%d" % [gx, gz], center)
	MeshBuilder.add_mesh_part(vis, "AlleyFloor", MeshBuilder.create_faceted_box(Vector3(13.8, 0.02, 13.8)), _mat_alley_floor, Vector3(0.0, 0.012, 0.0), Vector3.ZERO, false)

	# Thicker industrial brick/corrugated walls narrowing the alley to a tense ~4.8m corridor
	_build_closed_edge_structures(gx, gz, center, mask, 4.1, true)

	# Overhead industrial pipe bridges & ribbed air duct for distinct alleyway silhouette
	var pipe_ew: bool = (mask & (DIR_N | DIR_S)) != 0
	var pipe_mesh := MeshBuilder.create_faceted_cylinder(0.18, 0.18, 9.2, 6)
	var rot: Vector3 = Vector3(0.0, 0.0, 90.0) if pipe_ew else Vector3(90.0, 0.0, 0.0)
	MeshBuilder.add_mesh_part(vis, "Pipe1", pipe_mesh, _mat_steel, Vector3(0.0, 4.3, -1.6 if pipe_ew else 0.0), rot)
	MeshBuilder.add_mesh_part(vis, "Pipe2", pipe_mesh, _mat_dark_metal, Vector3(0.0, 4.7, 1.8 if pipe_ew else 0.0), rot)
	var duct_sz := Vector3(9.0, 0.48, 0.52) if pipe_ew else Vector3(0.52, 0.48, 9.0)
	MeshBuilder.add_mesh_part(vis, "AlleyDuct", MeshBuilder.create_faceted_box(duct_sz), _mat_steel, Vector3(0.0, 4.85, 0.0))

	# Moody caged alley bulb
	if not _is_headless() and (gx + gz) % 2 == 0:
		var bulb := Atmosphere.add_caged_bulb(vis, Vector3(0.0, 4.15, 0.0), 1.85, 9.5, 0.35)
		var bl := bulb.get_node_or_null("BulbLight") as OmniLight3D
		if bl != null:
			bl.shadow_enabled = ((gx + gz) % 4 == 0)


func _build_tile_storefront(gx: int, gz: int, center: Vector3, mask: int) -> void:
	var vis := _make_tile_visual_node("Storefront_%d_%d" % [gx, gz], center)
	MeshBuilder.add_mesh_part(vis, "SidewalkPad", MeshBuilder.create_faceted_box(Vector3(13.6, 0.025, 13.6)), _mat_sidewalk, Vector3(0.0, 0.012, 0.0), Vector3.ZERO, false)

	# Build closed sides, turning the first closed side into a detailed Abandoned Storefront facade!
	var built_shop: bool = false
	for dir_bit in [DIR_N, DIR_S, DIR_E, DIR_W]:
		if (mask & dir_bit) != 0:
			continue
		if not built_shop:
			built_shop = true
			_build_storefront_facade(gx, gz, center, vis, dir_bit)
		else:
			_build_single_closed_wall(gx, gz, center, dir_bit, 2.8, false)

	# If all 4 edges are open (rare), place a small central kiosk/newsstand cover structure
	if not built_shop:
		MeshBuilder.add_static_box(
			_geometry_root, "Kiosk_%d_%d" % [gx, gz],
			Vector3(3.2, 2.8, 2.4), _mat_brick, center + Vector3(0.0, 1.4, 0.0), Vector3.ZERO, 1
		)
		MeshBuilder.add_mesh_part(vis, "KioskRoof", MeshBuilder.create_faceted_box(Vector3(3.8, 0.24, 3.0)), _mat_corrugated, Vector3(0.0, 2.92, 0.0))


func _build_storefront_facade(gx: int, gz: int, center: Vector3, vis: Node3D, dir_bit: int) -> void:
	var shop_depth: float = 3.6
	var shop_h: float = 5.4
	var offset_mag: float = TILE_SIZE * 0.5 - shop_depth * 0.5
	var local_pos: Vector3
	var rot_y: float = 0.0
	match dir_bit:
		DIR_N:
			local_pos = Vector3(0.0, 0.0, -offset_mag)
			rot_y = 0.0
		DIR_S:
			local_pos = Vector3(0.0, 0.0, offset_mag)
			rot_y = 180.0
		DIR_W:
			local_pos = Vector3(-offset_mag, 0.0, 0.0)
			rot_y = 90.0
		DIR_E:
			local_pos = Vector3(offset_mag, 0.0, 0.0)
			rot_y = -90.0

	var size_world: Vector3 = Vector3(13.2, shop_h, shop_depth) if (dir_bit == DIR_N or dir_bit == DIR_S) else Vector3(shop_depth, shop_h, 13.2)
	MeshBuilder.add_static_box(
		_geometry_root, "StorefrontBody_%d_%d_%d" % [gx, gz, dir_bit],
		size_world, _mat_brick, center + local_pos + Vector3(0.0, shop_h * 0.5, 0.0), Vector3.ZERO, 1
	)

	var facade := Node3D.new()
	facade.position = local_pos
	facade.rotation_degrees.y = rot_y
	vis.add_child(facade)

	# Dark shop windows + splintered diagonal wooden barricade planks across them
	var front_z: float = shop_depth * 0.5 + 0.04
	var win_mesh := MeshBuilder.create_faceted_box(Vector3(3.2, 2.0, 0.08))
	var plank_mesh := MeshBuilder.create_faceted_box(Vector3(3.5, 0.22, 0.10))
	var plank_short := MeshBuilder.create_faceted_box(Vector3(2.2, 0.18, 0.09))
	for wx in [-3.4, 3.4]:
		MeshBuilder.add_mesh_part(facade, "ShopWin_%d" % int(wx), win_mesh, _mat_window_dark, Vector3(wx, 1.75, front_z), Vector3.ZERO, false)
		MeshBuilder.add_mesh_part(facade, "PlankA_%d" % int(wx), plank_mesh, _mat_wood_board, Vector3(wx, 1.25, front_z + 0.06), Vector3(0.0, 0.0, 9.0))
		MeshBuilder.add_mesh_part(facade, "PlankB_%d" % int(wx), plank_mesh, _mat_wood_board, Vector3(wx, 1.82, front_z + 0.08), Vector3(0.0, 0.0, -7.0))
		MeshBuilder.add_mesh_part(facade, "PlankC_%d" % int(wx), plank_short, _mat_wood_board, Vector3(wx + 0.35, 2.35, front_z + 0.06), Vector3(0.0, 0.0, 14.0))

	# Recessed dark entry doorway + boarded plank + small rubble cluster
	MeshBuilder.add_mesh_part(facade, "ShopDoor", MeshBuilder.create_faceted_box(Vector3(1.8, 2.4, 0.12)), _mat_window_dark, Vector3(0.0, 1.2, front_z), Vector3.ZERO, false)
	MeshBuilder.add_mesh_part(facade, "DoorPlank", plank_short, _mat_wood_board, Vector3(0.0, 1.45, front_z + 0.08), Vector3(0.0, 0.0, -11.0))
	MeshBuilder.add_mesh_part(facade, "DoorDebrisA", MeshBuilder.create_faceted_box(Vector3(0.36, 0.16, 0.28)), _mat_rubble, Vector3(-0.7, 0.08, front_z + 0.25), Vector3(5.0, 22.0, 0.0), false)
	MeshBuilder.add_mesh_part(facade, "DoorDebrisB", MeshBuilder.create_faceted_box(Vector3(0.24, 0.12, 0.22)), _mat_rubble, Vector3(0.65, 0.06, front_z + 0.22), Vector3(-6.0, -18.0, 4.0), false)
	# Sloped storefront awning canopy
	MeshBuilder.add_mesh_part(facade, "Awning", MeshBuilder.create_faceted_box(Vector3(11.6, 0.18, 2.1)), _mat_corrugated, Vector3(0.0, 3.35, front_z + 0.9), Vector3(16.0, 0.0, 0.0))
	# Broken glowing neon shop sign bar
	var neon_mat: Material = _mat_neon_pink if ((gx + gz) % 2 == 0) else _mat_neon_cyan
	MeshBuilder.add_mesh_part(facade, "NeonBack", MeshBuilder.create_faceted_box(Vector3(5.6, 0.65, 0.18)), _mat_dark_metal, Vector3(0.0, 4.35, front_z + 0.08))
	MeshBuilder.add_mesh_part(facade, "NeonTube", MeshBuilder.create_faceted_box(Vector3(4.9, 0.24, 0.10)), neon_mat, Vector3(0.0, 4.35, front_z + 0.20), Vector3(0.0, 0.0, 3.0), false)

	if not _is_headless():
		var sign_light := OmniLight3D.new()
		sign_light.position = Vector3(0.0, 3.9, front_z + 1.4)
		sign_light.light_color = Color(1.0, 0.36, 0.52) if neon_mat == _mat_neon_pink else Color(0.32, 0.90, 1.0)
		sign_light.light_energy = 1.85 if biome_type == BiomeType.MIDNIGHT_DOWNTOWN else 1.45
		sign_light.omni_range = 11.5
		sign_light.omni_attenuation = 1.4
		sign_light.light_volumetric_fog_energy = 1.4
		sign_light.shadow_enabled = false
		facade.add_child(sign_light)


func _build_tile_gas_station(gx: int, gz: int, center: Vector3, mask: int) -> void:
	var vis := _make_tile_visual_node("GasStation_%d_%d" % [gx, gz], center)
	# Concrete forecourt pad
	MeshBuilder.add_mesh_part(vis, "ForecourtPad", MeshBuilder.create_faceted_box(Vector3(13.4, 0.03, 13.4)), _mat_sidewalk, Vector3(0.0, 0.015, 0.0), Vector3.ZERO, false)

	# Low perimeter fencing/kiosk walls only on closed edges (keeps forecourt spacious for kiting)
	_build_closed_edge_structures(gx, gz, center, mask, 2.0, false)

	# Tall steel Gas Station Fuel Canopy on 4 slim structural columns (easy to kite around!)
	var canopy_h: float = 4.55
	MeshBuilder.add_mesh_part(vis, "CanopyRoof", MeshBuilder.create_faceted_box(Vector3(7.8, 0.65, 6.2)), _mat_steel, Vector3(0.0, canopy_h, 0.0))
	MeshBuilder.add_mesh_part(vis, "CanopyTrim", MeshBuilder.create_faceted_box(Vector3(8.0, 0.20, 6.4)), _mat_hazard, Vector3(0.0, canopy_h - 0.12, 0.0))
	# Glowing canopy underside fluorescent fixture
	if not _is_headless():
		var fluor_col := Color(0.84, 0.96, 0.58) if biome_type == BiomeType.INDUSTRIAL_HAZARD else Color(0.92, 0.94, 0.78)
		Atmosphere.add_fluorescent_fixture(
			vis, Vector3(0.0, canopy_h - 0.34, 0.0), 3.6, 0.0,
			fluor_col, 2.4, 15.0, FlickerLight.Mode.FLUORESCENT, true, 0.05
		)

	# 4 slim canopy support pillars + 2 ruined fuel pump islands
	for px in [-2.7, 2.7]:
		for pz in [-2.0, 2.0]:
			MeshBuilder.add_static_box(
				_geometry_root, "GasPillar_%d_%d_%d_%d" % [gx, gz, int(px * 10), int(pz * 10)],
				Vector3(0.55, canopy_h, 0.55), _mat_dark_metal,
				center + Vector3(px, canopy_h * 0.5, pz), Vector3.ZERO, 1
			)

	# Fuel pump islands (waist/chest high cover blocks)
	for pump_x in [-2.7, 2.7]:
		MeshBuilder.add_static_box(
			_geometry_root, "FuelPump_%d_%d_%d" % [gx, gz, int(pump_x * 10)],
			Vector3(0.95, 1.55, 1.65), _mat_car_rust,
			center + Vector3(pump_x, 0.775, 0.0), Vector3.ZERO, 1
		)
		MeshBuilder.add_mesh_part(vis, "PumpTop_%d" % int(pump_x * 10), MeshBuilder.create_faceted_box(Vector3(1.02, 0.22, 1.72)), _mat_hazard, Vector3(pump_x, 1.62, 0.0))


func _build_tile_dead_end(gx: int, gz: int, center: Vector3, mask: int) -> void:
	var vis := _make_tile_visual_node("DeadEnd_%d_%d" % [gx, gz], center)
	MeshBuilder.add_mesh_part(vis, "CrackedLot", MeshBuilder.create_faceted_box(Vector3(13.6, 0.02, 13.6)), _mat_alley_floor, Vector3(0.0, 0.012, 0.0), Vector3.ZERO, false)

	# Heavy collapsed walls & hazard blockades on all closed edges
	_build_closed_edge_structures(gx, gz, center, mask, 3.2, true)

	# Collapsed road jersey barrier + rubble pile + red warning flasher opposite the open entrance
	var rubble_off := Vector3.ZERO
	var yaw: float = 0.0
	if (mask & DIR_N) != 0:
		rubble_off = Vector3(0.0, 0.0, 2.6)
		yaw = 0.0
	elif (mask & DIR_S) != 0:
		rubble_off = Vector3(0.0, 0.0, -2.6)
		yaw = 180.0
	elif (mask & DIR_W) != 0:
		rubble_off = Vector3(2.6, 0.0, 0.0)
		yaw = -90.0
	else:
		rubble_off = Vector3(-2.6, 0.0, 0.0)
		yaw = 90.0

	MeshBuilder.add_static_box(
		_geometry_root, "DeadEndBlockade_%d_%d" % [gx, gz],
		Vector3(4.2, 1.25, 1.15), _mat_rubble,
		center + rubble_off + Vector3(0.0, 0.625, 0.0), Vector3(0.0, yaw, 0.0), 1
	)
	var holder := Node3D.new()
	holder.position = rubble_off
	holder.rotation_degrees.y = yaw
	vis.add_child(holder)
	MeshBuilder.add_mesh_part(holder, "HazardBar", MeshBuilder.create_faceted_box(Vector3(4.3, 0.24, 0.72)), _mat_hazard, Vector3(0.0, 1.32, 0.0))
	if not _is_headless():
		Atmosphere.add_emergency_strobe(holder, Vector3(0.0, 1.56, 0.0), 2.4, 7.0)
	else:
		MeshBuilder.add_mesh_part(holder, "WarnRed", MeshBuilder.create_faceted_box(Vector3(0.32, 0.28, 0.32)), _mat_beacon_red, Vector3(0.0, 1.56, 0.0), Vector3.ZERO, false)


func _build_closed_edge_structures(gx: int, gz: int, center: Vector3, mask: int, depth: float, tall_industrial: bool) -> void:
	for dir_bit in [DIR_N, DIR_S, DIR_E, DIR_W]:
		if (mask & dir_bit) == 0:
			_build_single_closed_wall(gx, gz, center, dir_bit, depth, tall_industrial)


func _build_single_closed_wall(gx: int, gz: int, center: Vector3, dir_bit: int, depth: float, tall_industrial: bool) -> void:
	var h: float = _rng.randf_range(5.4, 7.6) if tall_industrial else _rng.randf_range(4.2, 6.4)
	var offset_mag: float = TILE_SIZE * 0.5 - depth * 0.5
	var pos: Vector3
	var sz: Vector3
	match dir_bit:
		DIR_N:
			pos = center + Vector3(0.0, h * 0.5, -offset_mag)
			sz = Vector3(13.6, h, depth)
		DIR_S:
			pos = center + Vector3(0.0, h * 0.5, offset_mag)
			sz = Vector3(13.6, h, depth)
		DIR_W:
			pos = center + Vector3(-offset_mag, h * 0.5, 0.0)
			sz = Vector3(depth, h, 13.6)
		_:
			pos = center + Vector3(offset_mag, h * 0.5, 0.0)
			sz = Vector3(depth, h, 13.6)

	var mat: Material = _mat_corrugated if tall_industrial else _pick_building_mat()
	MeshBuilder.add_static_box(
		_geometry_root, "Wall_%d_%d_%d" % [gx, gz, dir_bit],
		sz, mat, pos, Vector3.ZERO, 1
	)
	# Visual rooftop parapet trim
	MeshBuilder.add_mesh_part(
		_visual_root, "Parapet_%d_%d_%d" % [gx, gz, dir_bit],
		MeshBuilder.create_faceted_box(Vector3(sz.x + 0.2, 0.28, sz.z + 0.2)),
		_mat_dark_metal, Vector3(pos.x, h + 0.14, pos.z)
	)

	# Record flush inner wall surface spot for Milestone 4 Chalk Wall Buys (+Z faces street)
	var inner_dist: float = TILE_SIZE * 0.5 - depth - 0.03
	var mount_pos: Vector3
	var mount_rot_y: float = 0.0
	match dir_bit:
		DIR_N:
			mount_pos = center + Vector3(0.0, 1.55, -inner_dist)
			mount_rot_y = 0.0
		DIR_S:
			mount_pos = center + Vector3(0.0, 1.55, inner_dist)
			mount_rot_y = 180.0
		DIR_W:
			mount_pos = center + Vector3(-inner_dist, 1.55, 0.0)
			mount_rot_y = 90.0
		_:
			mount_pos = center + Vector3(inner_dist, 1.55, 0.0)
			mount_rot_y = -90.0

	# Visual-only wall storytelling details (pilasters, horizontal conduit, debris tucked at wall base)
	if not _is_headless():
		var wall_deco := Node3D.new()
		wall_deco.position = Vector3(mount_pos.x, 0.0, mount_pos.z)
		wall_deco.rotation_degrees.y = mount_rot_y
		_visual_root.add_child(wall_deco)
		var pil_m := MeshBuilder.create_faceted_box(Vector3(0.52, h, 0.28))
		MeshBuilder.add_mesh_part(wall_deco, "PilL", pil_m, _mat_concrete, Vector3(-4.6, h * 0.5, 0.10))
		MeshBuilder.add_mesh_part(wall_deco, "PilR", pil_m, _mat_concrete, Vector3(4.6, h * 0.5, 0.10))
		var cond_m := MeshBuilder.create_faceted_cylinder(0.055, 0.055, 10.4, 5)
		MeshBuilder.add_mesh_part(wall_deco, "ConduitA", cond_m, _mat_dark_metal, Vector3(0.0, 2.95, 0.08), Vector3(0.0, 0.0, 90.0))
		MeshBuilder.add_mesh_part(wall_deco, "ConduitB", cond_m, _mat_dark_metal, Vector3(0.0, 3.22, 0.08), Vector3(0.0, 0.0, 90.0))
		if tall_industrial:
			MeshBuilder.add_mesh_part(wall_deco, "WallDuct", MeshBuilder.create_faceted_box(Vector3(8.0, 0.42, 0.34)), _mat_steel, Vector3(0.0, 4.05, 0.15))
		if (gx + gz + dir_bit) % 2 == 0:
			MeshBuilder.add_mesh_part(wall_deco, "BaseDebrisA", MeshBuilder.create_faceted_box(Vector3(0.45, 0.16, 0.32)), _mat_rubble, Vector3(-3.1, 0.08, 0.20), Vector3(4.0, 18.0, -5.0), false)
			MeshBuilder.add_mesh_part(wall_deco, "BaseDebrisB", MeshBuilder.create_faceted_box(Vector3(0.32, 0.13, 0.24)), _mat_rubble, Vector3(2.9, 0.065, 0.18), Vector3(-5.0, -24.0, 6.0), false)

	_wall_mount_spots.append({
		"pos": mount_pos,
		"rot_y": mount_rot_y,
		"cell": Vector2i(gx, gz),
	})


func _scatter_obstacles() -> void:
	var player_spawn_world: Vector3 = get_cell_world_center(_player_spawn_cell.x, _player_spawn_cell.y)

	for gz in range(GRID_SIZE):
		for gx in range(GRID_SIZE):
			var cell: Dictionary = _grid[gz][gx]
			var center: Vector3 = get_cell_world_center(gx, gz)
			var tile_type: TileType = cell["type"]
			var is_artery: bool = bool(cell["is_artery"])

			# Candidate local anchor offsets tailored per tile layout
			var anchors: Array[Vector3] = []
			match tile_type:
				TileType.STRAIGHT_STREET:
					if is_artery and _artery_axis == 0:
						anchors = [Vector3(-3.2, 0.0, -4.4), Vector3(3.2, 0.0, 4.4)]
					elif is_artery and _artery_axis == 1:
						anchors = [Vector3(-4.4, 0.0, -3.2), Vector3(4.4, 0.0, 3.2)]
					else:
						anchors = [Vector3(-2.4, 0.0, -2.0), Vector3(2.4, 0.0, 2.2)]
				TileType.INTERSECTION:
					anchors = [Vector3(-3.2, 0.0, 2.8), Vector3(3.2, 0.0, -2.8)]
				TileType.ALLEYWAY:
					anchors = [Vector3(-1.4, 0.0, -3.4), Vector3(1.4, 0.0, 3.4)]
				TileType.ABANDONED_STOREFRONT:
					anchors = [Vector3(-2.4, 0.0, 1.8), Vector3(2.8, 0.0, -1.6)]
				TileType.GAS_STATION:
					anchors = [Vector3(0.0, 0.0, -4.4), Vector3(0.0, 0.0, 4.4)]
				TileType.DEAD_END:
					anchors = [Vector3(-2.2, 0.0, -0.5), Vector3(2.2, 0.0, 0.8)]

			for a_idx in range(anchors.size()):
				if _rng.randf() > 0.62:
					continue
				var world_pos: Vector3 = center + anchors[a_idx] + Vector3(_rng.randf_range(-0.45, 0.45), 0.0, _rng.randf_range(-0.45, 0.45))

				# Never block the Main Road Artery lane so the Extraction Bus drives cleanly!
				if _is_inside_bus_corridor(world_pos):
					continue
				# Keep clear around Player Spawn, Extraction Beacon, Pack-a-Punch, Mystery Box pads, and Wall Buys
				if world_pos.distance_to(player_spawn_world) < 4.2:
					continue
				if world_pos.distance_to(_beacon_pos) < 3.8:
					continue
				if _pack_a_punch != null and world_pos.distance_to(_pap_pos) < 4.4:
					continue
				var near_economy_prop: bool = false
				for pad in _mystery_box_spawn_points:
					if world_pos.distance_to(pad.origin) < 3.8:
						near_economy_prop = true
						break
				if not near_economy_prop:
					for wb in _wall_buys:
						if wb != null and Vector2(world_pos.x - wb.position.x, world_pos.z - wb.position.z).length() < 3.2:
							near_economy_prop = true
							break
				if near_economy_prop:
					continue

				var yaw_deg: float = _rng.randf_range(-35.0, 35.0) + (90.0 if _rng.randf() > 0.5 else 0.0)
				var roll: float = _rng.randf()
				var obs_tag: String = "%d_%d_%d" % [gx, gz, a_idx]
				if roll < 0.34:
					_spawn_burned_out_car(obs_tag, world_pos, yaw_deg)
				elif roll < 0.66:
					_spawn_concrete_barrier(obs_tag, world_pos, yaw_deg)
				else:
					_spawn_wood_barricade(obs_tag, world_pos, yaw_deg)


func _spawn_burned_out_car(tag: String, pos: Vector3, yaw_deg: float) -> void:
	# Low-poly charred/rusted sedan wreck providing solid cover and LOS break
	MeshBuilder.add_static_box(
		_geometry_root, "CarHull_%s" % tag,
		Vector3(1.85, 1.15, 3.85), _mat_car_rust if _rng.randf() > 0.45 else _mat_car_char,
		pos + Vector3(0.0, 0.58, 0.0), Vector3(0.0, yaw_deg, 0.0), 1
	)
	var car_vis := Node3D.new()
	car_vis.position = pos
	car_vis.rotation_degrees.y = yaw_deg
	_visual_root.add_child(car_vis)
	MeshBuilder.add_mesh_part(car_vis, "Cabin", MeshBuilder.create_faceted_box(Vector3(1.62, 0.65, 1.95)), _mat_car_char, Vector3(0.0, 1.38, -0.15))
	MeshBuilder.add_mesh_part(car_vis, "Windshield", MeshBuilder.create_faceted_box(Vector3(1.52, 0.44, 0.08)), _mat_window_dark, Vector3(0.0, 1.38, 0.84), Vector3(-16.0, 0.0, 0.0), false)
	var wheel_m := MeshBuilder.create_faceted_cylinder(0.32, 0.32, 0.22, 8)
	for wx in [-0.90, 0.90]:
		for wz in [-1.18, 1.18]:
			MeshBuilder.add_mesh_part(car_vis, "Wheel_%d_%d" % [int(wx * 10), int(wz * 10)], wheel_m, _mat_dark_metal, Vector3(wx, 0.32, wz), Vector3(0.0, 0.0, 90.0))


func _spawn_concrete_barrier(tag: String, pos: Vector3, yaw_deg: float) -> void:
	MeshBuilder.add_static_box(
		_geometry_root, "Barrier_%s" % tag,
		Vector3(2.8, 1.05, 0.72), _mat_concrete,
		pos + Vector3(0.0, 0.525, 0.0), Vector3(0.0, yaw_deg, 0.0), 1
	)
	var vis := Node3D.new()
	vis.position = pos
	vis.rotation_degrees.y = yaw_deg
	_visual_root.add_child(vis)
	MeshBuilder.add_mesh_part(vis, "TopStripe", MeshBuilder.create_faceted_box(Vector3(2.84, 0.16, 0.48)), _mat_hazard, Vector3(0.0, 1.08, 0.0), Vector3.ZERO, false)


func _spawn_wood_barricade(tag: String, pos: Vector3, yaw_deg: float) -> void:
	MeshBuilder.add_static_box(
		_geometry_root, "Barricade_%s" % tag,
		Vector3(2.4, 1.35, 0.65), _mat_wood_board,
		pos + Vector3(0.0, 0.675, 0.0), Vector3(0.0, yaw_deg, 0.0), 1
	)
	var vis := Node3D.new()
	vis.position = pos
	vis.rotation_degrees.y = yaw_deg
	_visual_root.add_child(vis)
	MeshBuilder.add_mesh_part(vis, "CrossBeam", MeshBuilder.create_faceted_box(Vector3(2.55, 0.22, 0.76)), _mat_dark_metal, Vector3(0.0, 0.96, 0.0), Vector3(0.0, 0.0, 6.0))


func _register_tile_spawn_anchors(gx: int, gz: int, center: Vector3, tile_type: TileType, mask: int, is_artery: bool) -> void:
	var local_spots: Array[Vector3] = []
	match tile_type:
		TileType.ALLEYWAY:
			local_spots = [Vector3(0.0, 0.1, -2.5), Vector3(0.0, 0.1, 2.5)]
		TileType.DEAD_END:
			local_spots = [Vector3(-1.8, 0.1, 0.0), Vector3(1.8, 0.1, 0.0)]
		TileType.ABANDONED_STOREFRONT:
			local_spots = [Vector3(-2.6, 0.1, 0.0), Vector3(2.6, 0.1, 0.0)]
		TileType.GAS_STATION:
			local_spots = [Vector3(-4.2, 0.1, -3.2), Vector3(4.2, 0.1, 3.2)]
		TileType.INTERSECTION:
			local_spots = [Vector3(-2.4, 0.1, -2.4), Vector3(2.4, 0.1, 2.4)]
		_:
			local_spots = [Vector3(0.0, 0.1, 0.0)]

	# Pick 1–2 anchors per tile, keeping clear of closed walls
	var chosen_count: int = mini(local_spots.size(), 2 if not is_artery else 1)
	for i in range(chosen_count):
		var local_p: Vector3 = local_spots[i]
		# Keep safely inside open passage away from closed walls
		if (mask & DIR_N) == 0 and local_p.z < -1.8:
			local_p.z = -1.2
		if (mask & DIR_S) == 0 and local_p.z > 1.8:
			local_p.z = 1.2
		if (mask & DIR_W) == 0 and local_p.x < -1.8:
			local_p.x = -1.2
		if (mask & DIR_E) == 0 and local_p.x > 1.8:
			local_p.x = 1.2

		var marker := Marker3D.new()
		marker.name = "ZombieAnchor_%d_%d_%d" % [gx, gz, i]
		marker.position = center + local_p
		_spawn_root.add_child(marker)

		var notifier := VisibleOnScreenNotifier3D.new()
		notifier.name = "VisNotifier"
		notifier.aabb = AABB(Vector3(-0.65, 0.0, -0.65), Vector3(1.3, 2.1, 1.3))
		marker.add_child(notifier)

		_spawn_anchors.append({
			"marker": marker,
			"notifier": notifier,
			"cell": Vector2i(gx, gz),
			"is_artery": is_artery,
		})


func _build_player_spawn() -> void:
	_player_spawn = Marker3D.new()
	_player_spawn.name = "DistrictPlayerSpawn"
	var pos: Vector3 = get_cell_world_center(_player_spawn_cell.x, _player_spawn_cell.y)
	_player_spawn.position = pos + Vector3(0.0, 0.18, 0.0)
	# Face toward district center (0, 0, 0)
	var to_center: Vector3 = Vector3(-pos.x, 0.0, -pos.z)
	if to_center.length_squared() > 0.1:
		var yaw: float = atan2(-to_center.x, -to_center.z)
		_player_spawn.rotation = Vector3(0.0, yaw, 0.0)
	add_child(_player_spawn)


func _build_extraction_beacon() -> void:
	_beacon_root = Node3D.new()
	_beacon_root.name = "ExtractionBeacon"
	_beacon_root.position = _beacon_pos
	_visual_root.add_child(_beacon_root)

	# Solid base console inside navmesh geometry so zombies route cleanly around the beacon
	MeshBuilder.add_static_box(
		_geometry_root, "BeaconPedestal",
		Vector3(1.25, 1.2, 1.25), _mat_steel,
		_beacon_pos + Vector3(0.0, 0.6, 0.0), Vector3.ZERO, 1
	)

	# Tall radio mast + rotating radar ring + glowing beacon emitter
	MeshBuilder.add_mesh_part(_beacon_root, "HazardBase", MeshBuilder.create_faceted_box(Vector3(1.42, 0.18, 1.42)), _mat_hazard, Vector3(0.0, 0.12, 0.0))
	MeshBuilder.add_mesh_part(_beacon_root, "ConsoleScreen", MeshBuilder.create_faceted_box(Vector3(0.75, 0.42, 0.08)), _mat_beacon_cyan, Vector3(0.0, 0.96, 0.65), Vector3(-18.0, 0.0, 0.0), false)
	MeshBuilder.add_mesh_part(_beacon_root, "MastPole", MeshBuilder.create_faceted_cylinder(0.10, 0.16, 4.6, 8), _mat_dark_metal, Vector3(0.0, 3.4, 0.0))

	_beacon_ring = Node3D.new()
	_beacon_ring.name = "RadarSpinner"
	_beacon_ring.position = Vector3(0.0, 5.1, 0.0)
	_beacon_root.add_child(_beacon_ring)
	MeshBuilder.add_mesh_part(_beacon_ring, "DishArm", MeshBuilder.create_faceted_box(Vector3(1.65, 0.14, 0.16)), _mat_steel, Vector3.ZERO)
	MeshBuilder.add_mesh_part(_beacon_ring, "DishPlate", MeshBuilder.create_faceted_box(Vector3(0.18, 0.65, 0.95)), _mat_concrete, Vector3(0.82, 0.0, 0.0))

	_beacon_orb = MeshBuilder.add_mesh_part(_beacon_root, "BeaconOrb", MeshBuilder.create_faceted_sphere(0.32, 8, 5), _mat_beacon_cyan, Vector3(0.0, 5.85, 0.0), Vector3.ZERO, false)

	if not _is_headless():
		_beacon_light = OmniLight3D.new()
		_beacon_light.name = "BeaconLight"
		_beacon_light.position = Vector3(0.0, 6.0, 0.0)
		_beacon_light.light_color = Color(0.24, 0.90, 1.0)
		_beacon_light.light_energy = 2.4
		_beacon_light.omni_range = 18.0
		_beacon_light.omni_attenuation = 1.25
		_beacon_light.shadow_enabled = false
		_beacon_root.add_child(_beacon_light)


func _build_pack_a_punch() -> void:
	# Place Pack-a-Punch in a high-risk area (prefer DEAD_END or narrow ALLEYWAY far from player spawn)
	var best_cell := Vector2i(0, 0)
	var best_score: float = -9999.0

	for gz in range(GRID_SIZE):
		for gx in range(GRID_SIZE):
			var c := Vector2i(gx, gz)
			if bool(_grid[gz][gx]["is_artery"]) or c == _player_spawn_cell or c == _beacon_cell:
				continue
			var tile_type: TileType = _grid[gz][gx]["type"]
			var dist_spawn: float = float(abs(gx - _player_spawn_cell.x) + abs(gz - _player_spawn_cell.y))
			var risk_bonus: float = 0.0
			if tile_type == TileType.DEAD_END:
				risk_bonus = 6.0
			elif tile_type == TileType.ALLEYWAY:
				risk_bonus = 3.5
			elif tile_type == TileType.ABANDONED_STOREFRONT:
				risk_bonus = 1.5
			var score: float = risk_bonus + dist_spawn * 1.25 + _rng.randf_range(0.0, 0.4)
			if score > best_score:
				best_score = score
				best_cell = c

	_pap_cell = best_cell
	var center: Vector3 = get_cell_world_center(_pap_cell.x, _pap_cell.y)
	var mask: int = int(_grid[_pap_cell.y][_pap_cell.x]["mask"])
	var tile_type: TileType = _grid[_pap_cell.y][_pap_cell.x]["type"]

	# Face Pack-a-Punch toward the open street entrance, recessed cleanly away from center traffic
	var yaw_deg: float = 0.0
	var local_offset := Vector3.ZERO
	if tile_type == TileType.DEAD_END:
		if (mask & DIR_N) != 0:
			local_offset = Vector3(0.0, 0.0, 0.8)
			yaw_deg = 180.0
		elif (mask & DIR_S) != 0:
			local_offset = Vector3(0.0, 0.0, -0.8)
			yaw_deg = 0.0
		elif (mask & DIR_W) != 0:
			local_offset = Vector3(0.8, 0.0, 0.0)
			yaw_deg = -90.0
		else:
			local_offset = Vector3(-0.8, 0.0, 0.0)
			yaw_deg = 90.0
	else:
		if (mask & DIR_N) == 0:
			local_offset = Vector3(0.0, 0.0, -2.0)
			yaw_deg = 0.0
		elif (mask & DIR_S) == 0:
			local_offset = Vector3(0.0, 0.0, 2.0)
			yaw_deg = 180.0
		elif (mask & DIR_W) == 0:
			local_offset = Vector3(-2.0, 0.0, 0.0)
			yaw_deg = 90.0
		else:
			local_offset = Vector3(2.0, 0.0, 0.0)
			yaw_deg = -90.0

	_pap_pos = center + local_offset
	var pap_inst := PACK_A_PUNCH_SCENE.instantiate() as PackAPunch
	pap_inst.name = "PackAPunch"
	pap_inst.position = _pap_pos
	pap_inst.rotation_degrees.y = yaw_deg
	_geometry_root.add_child(pap_inst)
	_pack_a_punch = pap_inst


func _build_mystery_box() -> void:
	_mystery_box_spawn_points.clear()
	var candidate_cells: Array[Vector2i] = []

	for gz in range(GRID_SIZE):
		for gx in range(GRID_SIZE):
			var c := Vector2i(gx, gz)
			if bool(_grid[gz][gx]["is_artery"]) or c == _player_spawn_cell or c == _beacon_cell or c == _pap_cell:
				continue
			candidate_cells.append(c)

	# Deterministically shuffle and select up to 4 well-spaced Mystery Box spawn pads
	for i in range(candidate_cells.size() - 1, 0, -1):
		var j: int = _rng.randi() % (i + 1)
		var tmp: Vector2i = candidate_cells[i]
		candidate_cells[i] = candidate_cells[j]
		candidate_cells[j] = tmp

	# Put a medium-distance tile first so the initial box is discoverable without being right on spawn
	candidate_cells.sort_custom(func(a: Vector2i, b: Vector2i) -> bool:
		var da: int = abs(a.x - _player_spawn_cell.x) + abs(a.y - _player_spawn_cell.y)
		var db: int = abs(b.x - _player_spawn_cell.x) + abs(b.y - _player_spawn_cell.y)
		return abs(da - 2) < abs(db - 2)
	)

	var chosen_cells: Array[Vector2i] = []
	for c in candidate_cells:
		if chosen_cells.size() >= 4:
			break
		var too_close: bool = false
		for existing in chosen_cells:
			if abs(c.x - existing.x) + abs(c.y - existing.y) < 2:
				too_close = true
				break
		if not too_close:
			chosen_cells.append(c)

	# Fill up to 4 even if grid is tight
	for c in candidate_cells:
		if chosen_cells.size() >= 4:
			break
		if not chosen_cells.has(c):
			chosen_cells.append(c)

	var mat_pad := MeshBuilder.create_flat_material(Color(0.14, 0.24, 0.34), 0.72, 0.2, Color(0.14, 0.55, 0.85), 0.8)
	for idx in range(chosen_cells.size()):
		var c: Vector2i = chosen_cells[idx]
		var center: Vector3 = get_cell_world_center(c.x, c.y)
		var mask: int = int(_grid[c.y][c.x]["mask"])
		var local_off := Vector3(0.0, 0.0, 0.0)
		var yaw_deg: float = 0.0
		if (mask & DIR_N) == 0:
			local_off = Vector3(0.0, 0.0, -1.8)
			yaw_deg = 0.0
		elif (mask & DIR_S) == 0:
			local_off = Vector3(0.0, 0.0, 1.8)
			yaw_deg = 180.0
		elif (mask & DIR_W) == 0:
			local_off = Vector3(-1.8, 0.0, 0.0)
			yaw_deg = 90.0
		elif (mask & DIR_E) == 0:
			local_off = Vector3(1.8, 0.0, 0.0)
			yaw_deg = -90.0

		var pad_pos: Vector3 = center + local_off
		if _is_inside_bus_corridor(pad_pos):
			pad_pos = center

		var xform := Transform3D(Basis(Vector3.UP, deg_to_rad(yaw_deg)), pad_pos)
		_mystery_box_spawn_points.append(xform)

		# Subtle glowing blue chalk pad marking every designated Mystery Box location
		MeshBuilder.add_mesh_part(
			_visual_root, "MysteryBoxPad_%d" % idx,
			MeshBuilder.create_faceted_box(Vector3(2.30, 0.04, 1.15)),
			mat_pad, pad_pos + Vector3(0.0, 0.025, 0.0), Vector3(0.0, yaw_deg, 0.0), false
		)

	var box_inst := MYSTERY_BOX_SCENE.instantiate() as MysteryBox
	box_inst.name = "MysteryBox"
	_visual_root.add_child(box_inst)
	box_inst.configure_spawn_points(_mystery_box_spawn_points, 0, zone_seed)
	_mystery_box = box_inst


func _build_wall_buys() -> void:
	_wall_buys.clear()
	if _wall_mount_spots.is_empty():
		return

	var spawn_world: Vector3 = get_cell_world_center(_player_spawn_cell.x, _player_spawn_cell.y)
	var valid_spots: Array[Dictionary] = []
	for spot in _wall_mount_spots:
		var pos: Vector3 = spot["pos"]
		var c: Vector2i = spot["cell"]
		if c == _pap_cell:
			continue
		if _is_inside_bus_corridor(pos):
			continue
		if pos.distance_to(_beacon_pos) < 3.6:
			continue
		var too_close_pad: bool = false
		for pad in _mystery_box_spawn_points:
			if pos.distance_to(pad.origin) < 3.2:
				too_close_pad = true
				break
		if too_close_pad:
			continue
		valid_spots.append(spot)

	if valid_spots.is_empty():
		valid_spots = _wall_mount_spots.duplicate()

	# Sort spots by distance from player spawn so M1 Garand (500 pts) is placed right near spawn,
	# followed by MP-40, Trench Shotgun, and STG-44 progressively deeper across the district!
	valid_spots.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		return (a["pos"] as Vector3).distance_to(spawn_world) < (b["pos"] as Vector3).distance_to(spawn_world)
	)

	var used_cells: Dictionary = {}
	var chosen_spots: Array[Dictionary] = []

	# Pick spot #0 closest to player spawn for M1 Garand
	if not valid_spots.is_empty():
		chosen_spots.append(valid_spots[0])
		used_cells[valid_spots[0]["cell"]] = true

	# Pick remaining 3 wall buy spots spread across different cells & distances
	var target_count: int = WeaponCatalog.WALL_BUY_ORDER.size()
	for idx in range(1, valid_spots.size()):
		if chosen_spots.size() >= target_count:
			break
		var cand: Dictionary = valid_spots[idx]
		var c: Vector2i = cand["cell"]
		if used_cells.has(c):
			continue
		var min_sep_ok: bool = true
		for prev in chosen_spots:
			if (cand["pos"] as Vector3).distance_to(prev["pos"] as Vector3) < 13.0:
				min_sep_ok = false
				break
		if min_sep_ok or idx >= valid_spots.size() - (target_count - chosen_spots.size()):
			chosen_spots.append(cand)
			used_cells[c] = true

	for i in range(mini(chosen_spots.size(), WeaponCatalog.WALL_BUY_ORDER.size())):
		var spot: Dictionary = chosen_spots[i]
		var weapon_id: StringName = WeaponCatalog.WALL_BUY_ORDER[i]
		var wb := WALL_BUY_SCENE.instantiate() as WallBuy
		wb.name = "WallBuy_%s" % String(weapon_id)
		wb.position = spot["pos"]
		wb.rotation_degrees.y = float(spot["rot_y"])
		_visual_root.add_child(wb)
		wb.configure(weapon_id)
		_wall_buys.append(wb)


func _build_perk_set_pieces() -> void:
	if _is_headless():
		return
	var styles: Array[int] = [
		PerkMachineProp.Style.JUGGERNOG_RED,
		PerkMachineProp.Style.SPEED_GREEN,
		PerkMachineProp.Style.DOUBLE_AMBER,
	]
	var placed: int = 0
	var used_cells: Dictionary = {}
	for spot in _wall_mount_spots:
		if placed >= styles.size():
			break
		var c: Vector2i = spot["cell"]
		if used_cells.has(c) or c == _player_spawn_cell or c == _beacon_cell or c == _pap_cell:
			continue
		var pos: Vector3 = spot["pos"]
		var rot_y: float = float(spot["rot_y"])
		# Offset slightly along the wall and step forward 0.45m so it doesn't overlap chalk wall buys
		var fwd := Vector3(sin(deg_to_rad(rot_y)), 0.0, cos(deg_to_rad(rot_y)))
		var right := Vector3(cos(deg_to_rad(rot_y)), 0.0, -sin(deg_to_rad(rot_y)))
		var perk_pos: Vector3 = Vector3(pos.x, 0.0, pos.z) + right * 2.6 + fwd * 0.45
		if _is_inside_bus_corridor(perk_pos) or perk_pos.distance_to(_beacon_pos) < 3.5:
			continue
		var too_close: bool = false
		for wb in _wall_buys:
			if wb != null and Vector2(perk_pos.x - wb.position.x, perk_pos.z - wb.position.z).length() < 2.2:
				too_close = true
				break
		if too_close:
			continue
		var perk := PerkMachineProp.create(styles[placed])
		perk.position = perk_pos
		perk.rotation_degrees.y = rot_y
		_visual_root.add_child(perk)
		used_cells[c] = true
		placed += 1


func _build_supply_crates() -> void:
	_supply_crates.clear()
	var crate_cells: Array[Vector2i] = []
	for gz in range(GRID_SIZE):
		for gx in range(GRID_SIZE):
			var c := Vector2i(gx, gz)
			if bool(_grid[gz][gx]["is_artery"]) or c == _player_spawn_cell or c == _beacon_cell or c == _pap_cell:
				continue
			var t: TileType = _grid[gz][gx]["type"]
			if t == TileType.DEAD_END or t == TileType.ABANDONED_STOREFRONT or t == TileType.GAS_STATION or t == TileType.ALLEYWAY:
				crate_cells.append(c)

	# Deterministically shuffle and spawn up to 4 field supply crates
	for i in range(crate_cells.size() - 1, 0, -1):
		var j: int = _rng.randi() % (i + 1)
		var tmp: Vector2i = crate_cells[i]
		crate_cells[i] = crate_cells[j]
		crate_cells[j] = tmp

	var count: int = mini(4, crate_cells.size())
	for idx in range(count):
		var c: Vector2i = crate_cells[idx]
		var pos: Vector3 = get_cell_world_center(c.x, c.y) + Vector3(_rng.randf_range(-1.4, 1.4), 0.0, _rng.randf_range(-1.4, 1.4))
		if _is_inside_bus_corridor(pos):
			continue

		var crate_node := Node3D.new()
		crate_node.name = "SupplyCrate_%d" % idx
		crate_node.position = pos
		crate_node.rotation_degrees.y = _rng.randf_range(-30.0, 30.0)
		_visual_root.add_child(crate_node)

		MeshBuilder.add_mesh_part(crate_node, "CrateBase", MeshBuilder.create_faceted_box(Vector3(1.15, 0.62, 0.72)), _mat_steel, Vector3(0.0, 0.31, 0.0))
		var lid := Node3D.new()
		lid.name = "CrateLid"
		lid.position = Vector3(0.0, 0.66, 0.0)
		crate_node.add_child(lid)
		MeshBuilder.add_mesh_part(lid, "LidMesh", MeshBuilder.create_faceted_box(Vector3(1.20, 0.14, 0.76)), _mat_dark_metal, Vector3.ZERO)
		var glow := MeshBuilder.add_mesh_part(crate_node, "SupplyStrip", MeshBuilder.create_faceted_box(Vector3(0.95, 0.10, 0.78)), _mat_crate_glow, Vector3(0.0, 0.56, 0.0), Vector3.ZERO, false)

		var light: OmniLight3D = null
		if not _is_headless():
			light = OmniLight3D.new()
			light.position = Vector3(0.0, 1.15, 0.0)
			light.light_color = Color(0.32, 0.95, 0.54)
			light.light_energy = 1.25
			light.omni_range = 6.5
			light.omni_attenuation = 1.5
			light.shadow_enabled = false
			crate_node.add_child(light)

		_supply_crates.append({
			"node": crate_node,
			"lid": lid,
			"glow": glow,
			"light": light,
			"pos": pos,
			"looted": false,
		})


func _add_streetlamp(parent: Node3D, local_pos: Vector3, with_light: bool) -> void:
	var lamp := Node3D.new()
	lamp.position = local_pos
	parent.add_child(lamp)
	MeshBuilder.add_mesh_part(lamp, "Pole", MeshBuilder.create_faceted_cylinder(0.10, 0.15, 5.8, 6), _mat_dark_metal, Vector3(0.0, 2.9, 0.0))
	MeshBuilder.add_mesh_part(lamp, "Arm", MeshBuilder.create_faceted_box(Vector3(1.2, 0.12, 0.12)), _mat_dark_metal, Vector3(0.55, 5.75, 0.0))
	var bulb: MeshInstance3D = MeshBuilder.add_mesh_part(lamp, "Bulb", MeshBuilder.create_faceted_box(Vector3(0.45, 0.10, 0.24)), _mat_lamp_sodium, Vector3(1.05, 5.65, 0.0), Vector3.ZERO, false)

	if with_light and not _is_headless():
		var omni := OmniLight3D.new()
		omni.position = Vector3(1.05, 5.2, 0.0)
		var base_e: float = 2.0
		match biome_type:
			BiomeType.OVERGROWN_SUBURB:
				omni.light_color = Color(1.0, 0.80, 0.44)
				base_e = 1.65
			BiomeType.INDUSTRIAL_HAZARD:
				omni.light_color = Color(0.84, 0.96, 0.52)
				base_e = 1.90
			_:
				omni.light_color = Color(1.0, 0.80, 0.50)
				base_e = 2.25
		omni.light_energy = base_e
		omni.omni_range = 13.0
		omni.omni_attenuation = 1.5
		omni.light_volumetric_fog_energy = 1.4
		omni.shadow_enabled = false
		lamp.add_child(omni)

		# Deterministic subtle flicker on roughly 1/3 of streetlamps
		var hash_val: int = int(abs(round(parent.position.x * 3.0 + parent.position.z * 7.0)))
		if hash_val % 3 == 0:
			_flicker_lights.append({
				"mode": "lamp",
				"light": omni,
				"bulb": bulb,
				"base_energy": base_e,
				"phase": float(hash_val % 19) * 0.73,
			})


func _decorate_tile_for_biome(
	gx: int,
	gz: int,
	center: Vector3,
	tile_type: TileType,
	mask: int,
	is_artery: bool
) -> void:
	var deco := _make_tile_visual_node("BiomeDeco_%d_%d" % [gx, gz], center)
	var tile_hash: int = (gx * 37 + gz * 91 + abs(zone_seed) % 97) % 100

	match biome_type:
		BiomeType.OVERGROWN_SUBURB:
			# Low-poly overgrown grass/weed clusters tucked along sidewalk corners & building bases
			var tuft_mesh := MeshBuilder.create_faceted_prism(Vector3(0.55, 0.48, 0.55))
			var shrub_mesh := MeshBuilder.create_faceted_sphere(0.52, 6, 4)
			for corner in [Vector3(-5.2, 0.0, -5.2), Vector3(5.2, 0.0, 5.2), Vector3(-5.2, 0.0, 5.2), Vector3(5.2, 0.0, -5.2)]:
				var wp: Vector3 = center + corner
				if _is_inside_bus_corridor(wp):
					continue
				if ((int(corner.x) + int(corner.z) + tile_hash) & 1) == 0:
					MeshBuilder.add_mesh_part(deco, "WeedA_%d_%d" % [int(corner.x), int(corner.z)], tuft_mesh, _mat_foliage, corner + Vector3(0.0, 0.22, 0.0), Vector3(0.0, float(tile_hash * 7), 0.0), false)
					MeshBuilder.add_mesh_part(deco, "WeedB_%d_%d" % [int(corner.x), int(corner.z)], tuft_mesh, _mat_foliage_dark, corner + Vector3(0.32, 0.18, -0.22), Vector3(0.0, float(tile_hash * 13), 0.0), false)
				else:
					MeshBuilder.add_mesh_part(deco, "Shrub_%d_%d" % [int(corner.x), int(corner.z)], shrub_mesh, _mat_foliage_dark, corner + Vector3(0.0, 0.34, 0.0), Vector3.ZERO, false)

			# Suburban picket fence trim & mailbox accents on closed non-artery tile edges
			if not is_artery and tile_type != TileType.ALLEYWAY:
				if (mask & DIR_N) == 0 and not _is_inside_bus_corridor(center + Vector3(0.0, 0.0, -4.0)):
					var picket_m := MeshBuilder.create_faceted_box(Vector3(0.14, 0.86, 0.06))
					for px in [-2.6, -2.1, -1.6, 1.6, 2.1, 2.6]:
						MeshBuilder.add_mesh_part(deco, "Picket_%d" % int(px * 10), picket_m, _mat_picket_wood, Vector3(px, 0.43, -4.05), Vector3(0.0, 0.0, 4.0 if px < 0.0 else -3.0), false)
					# Weathered suburban mailbox
					if tile_hash % 2 == 0:
						MeshBuilder.add_mesh_part(deco, "MailboxPost", MeshBuilder.create_faceted_box(Vector3(0.10, 1.05, 0.10)), _mat_wood_board, Vector3(-3.3, 0.52, -3.9), Vector3.ZERO, false)
						MeshBuilder.add_mesh_part(deco, "MailboxBox", MeshBuilder.create_faceted_box(Vector3(0.24, 0.22, 0.44)), _mat_steel, Vector3(-3.3, 1.08, -3.9), Vector3.ZERO, false)

		BiomeType.INDUSTRIAL_HAZARD:
			# Corrugated hazard barrels, exhaust stacks, and flickering warm fire barrels
			var barrel_m := MeshBuilder.create_faceted_cylinder(0.32, 0.32, 0.92, 8)
			var stripe_m := MeshBuilder.create_faceted_cylinder(0.335, 0.335, 0.16, 8)
			var spot := Vector3(4.3, 0.0, -4.3) if (tile_hash % 2 == 0) else Vector3(-4.3, 0.0, 4.3)
			var world_spot: Vector3 = center + spot
			if not _is_inside_bus_corridor(world_spot) and world_spot.distance_to(_beacon_pos) > 3.5:
				if (gx + gz) % 3 == 0 and tile_type != TileType.GAS_STATION:
					_add_fire_barrel(deco, spot, float(tile_hash) * 0.41)
				else:
					MeshBuilder.add_mesh_part(deco, "HazBarrelA", barrel_m, _mat_barrel_hazard, spot + Vector3(0.0, 0.46, 0.0), Vector3.ZERO, false)
					MeshBuilder.add_mesh_part(deco, "HazBandA", stripe_m, _mat_hazard, spot + Vector3(0.0, 0.50, 0.0), Vector3.ZERO, false)
					MeshBuilder.add_mesh_part(deco, "HazBarrelB", barrel_m, _mat_car_rust, spot + Vector3(0.72, 0.46, 0.18), Vector3.ZERO, false)

			# Industrial chimney/vent stack rising above closed edges
			if (mask & DIR_W) == 0:
				MeshBuilder.add_mesh_part(deco, "VentStack", MeshBuilder.create_faceted_cylinder(0.38, 0.46, 8.6, 7), _mat_steel, Vector3(-5.8, 4.3, -2.4))
				MeshBuilder.add_mesh_part(deco, "VentCap", MeshBuilder.create_faceted_cylinder(0.52, 0.40, 0.32, 7), _mat_hazard, Vector3(-5.8, 8.65, -2.4), Vector3.ZERO, false)

		_: # BiomeType.MIDNIGHT_DOWNTOWN
			# Tall urban building silhouettes, glowing high-rise window accents & muted neon trim
			for dir_bit in [DIR_N, DIR_S, DIR_E, DIR_W]:
				if (mask & dir_bit) != 0:
					continue
				if ((gx * 5 + gz * 3 + dir_bit) % 3) != 0:
					continue
				var tower_h: float = 5.5 + float((tile_hash + dir_bit * 7) % 5) * 1.4
				var tower_pos: Vector3
				var tower_sz: Vector3
				var win_off: Vector3
				var win_sz: Vector3
				match dir_bit:
					DIR_N:
						tower_pos = Vector3(0.0, 5.2 + tower_h * 0.5, -5.8)
						tower_sz = Vector3(8.5, tower_h, 2.6)
						win_off = Vector3(0.0, 6.8, -4.46)
						win_sz = Vector3(1.1, 0.7, 0.08)
					DIR_S:
						tower_pos = Vector3(0.0, 5.2 + tower_h * 0.5, 5.8)
						tower_sz = Vector3(8.5, tower_h, 2.6)
						win_off = Vector3(0.0, 6.8, 4.46)
						win_sz = Vector3(1.1, 0.7, 0.08)
					DIR_W:
						tower_pos = Vector3(-5.8, 5.2 + tower_h * 0.5, 0.0)
						tower_sz = Vector3(2.6, tower_h, 8.5)
						win_off = Vector3(-4.46, 6.8, 0.0)
						win_sz = Vector3(0.08, 0.7, 1.1)
					_:
						tower_pos = Vector3(5.8, 5.2 + tower_h * 0.5, 0.0)
						tower_sz = Vector3(2.6, tower_h, 8.5)
						win_off = Vector3(4.46, 6.8, 0.0)
						win_sz = Vector3(0.08, 0.7, 1.1)

				MeshBuilder.add_mesh_part(deco, "SkylineTower_%d" % dir_bit, MeshBuilder.create_faceted_box(tower_sz), _mat_building_c, tower_pos)
				# Sparse lit apartment/office windows on upper silhouettes
				var w_mesh := MeshBuilder.create_faceted_box(win_sz)
				for idx_w in [-2.2, 0.0, 2.2]:
					if ((int(idx_w * 10) + tile_hash) % 2) == 0:
						var shift := Vector3(idx_w, 0.0, 0.0) if (dir_bit == DIR_N or dir_bit == DIR_S) else Vector3(0.0, 0.0, idx_w)
						MeshBuilder.add_mesh_part(deco, "LitWin_%d_%d" % [dir_bit, int(idx_w * 10)], w_mesh, _mat_window_lit, win_off + shift, Vector3.ZERO, false)
						MeshBuilder.add_mesh_part(deco, "LitWinUp_%d_%d" % [dir_bit, int(idx_w * 10)], w_mesh, _mat_window_lit, win_off + shift + Vector3(0.0, 2.1, 0.0), Vector3.ZERO, false)
				# Subtle neon roof accent stripe
				var neon_m: Material = _mat_neon_cyan if ((gx + gz) % 2 == 0) else _mat_neon_pink
				var trim_sz := Vector3(7.6, 0.14, 0.14) if (dir_bit == DIR_N or dir_bit == DIR_S) else Vector3(0.14, 0.14, 7.6)
				MeshBuilder.add_mesh_part(deco, "RoofNeon_%d" % dir_bit, MeshBuilder.create_faceted_box(trim_sz), neon_m, Vector3(win_off.x, 5.2 + tower_h - 0.35, win_off.z), Vector3.ZERO, false)


func _add_fire_barrel(parent: Node3D, local_pos: Vector3, phase_offset: float) -> void:
	var barrel := Node3D.new()
	barrel.name = "FireBarrel"
	barrel.position = local_pos
	parent.add_child(barrel)

	MeshBuilder.add_mesh_part(barrel, "DrumBody", MeshBuilder.create_faceted_cylinder(0.36, 0.34, 0.94, 8), _mat_car_rust, Vector3(0.0, 0.47, 0.0), Vector3.ZERO, false)
	MeshBuilder.add_mesh_part(barrel, "DrumBand", MeshBuilder.create_faceted_cylinder(0.375, 0.375, 0.14, 8), _mat_hazard, Vector3(0.0, 0.48, 0.0), Vector3.ZERO, false)
	MeshBuilder.add_mesh_part(barrel, "EmberBed", MeshBuilder.create_faceted_cylinder(0.30, 0.30, 0.10, 7), _mat_fire_core, Vector3(0.0, 0.90, 0.0), Vector3.ZERO, false)

	var flame_pivot := Node3D.new()
	flame_pivot.name = "FlamePivot"
	flame_pivot.position = Vector3(0.0, 0.94, 0.0)
	barrel.add_child(flame_pivot)
	MeshBuilder.add_mesh_part(flame_pivot, "FlameOuter", MeshBuilder.create_faceted_prism(Vector3(0.40, 0.62, 0.40)), _mat_fire_core, Vector3(0.0, 0.28, 0.0), Vector3.ZERO, false)
	MeshBuilder.add_mesh_part(flame_pivot, "FlameInner", MeshBuilder.create_faceted_prism(Vector3(0.22, 0.44, 0.22)), _mat_fire_tip, Vector3(0.0, 0.22, 0.0), Vector3(0.0, 45.0, 0.0), false)

	if not _is_headless():
		var fire_light := OmniLight3D.new()
		fire_light.position = Vector3(0.0, 1.45, 0.0)
		fire_light.light_color = Color(1.0, 0.54, 0.18)
		fire_light.light_energy = 2.15
		fire_light.omni_range = 10.5
		fire_light.omni_attenuation = 1.45
		fire_light.light_volumetric_fog_energy = 1.4
		fire_light.shadow_enabled = false
		barrel.add_child(fire_light)
		_flicker_lights.append({
			"mode": "fire",
			"light": fire_light,
			"flame": flame_pivot,
			"base_energy": 2.15,
			"phase": phase_offset,
		})


func _bake_navigation() -> void:
	var nav_mesh := NavigationMesh.new()
	nav_mesh.geometry_parsed_geometry_type = NavigationMesh.PARSED_GEOMETRY_STATIC_COLLIDERS
	nav_mesh.geometry_source_geometry_mode = NavigationMesh.SOURCE_GEOMETRY_ROOT_NODE_CHILDREN
	nav_mesh.geometry_collision_mask = 1
	nav_mesh.agent_radius = 0.60
	nav_mesh.agent_height = 2.0
	nav_mesh.agent_max_climb = 0.25
	nav_mesh.agent_max_slope = 35.0
	nav_mesh.cell_size = 0.30
	nav_mesh.cell_height = 0.25

	_nav_region.navigation_mesh = nav_mesh
	_nav_region.bake_navigation_mesh(false)


func _make_tile_visual_node(node_name: String, center: Vector3) -> Node3D:
	var n := Node3D.new()
	n.name = node_name
	n.position = center
	_visual_root.add_child(n)
	return n


func _pick_building_mat() -> Material:
	var idx: int = _rng.randi() % 3
	if idx == 0:
		return _mat_building_a
	elif idx == 1:
		return _mat_building_b
	return _mat_building_c


func _is_inside_bus_corridor(world_pos: Vector3) -> bool:
	var artery_center_coord: float = (float(_artery_index) - float(GRID_SIZE - 1) * 0.5) * TILE_SIZE
	if _artery_axis == 0:
		return absf(world_pos.z - artery_center_coord) < BUS_LANE_CLEARANCE
	return absf(world_pos.x - artery_center_coord) < BUS_LANE_CLEARANCE


func _connect_cells(a: Vector2i, b: Vector2i) -> void:
	var dx: int = b.x - a.x
	var dz: int = b.y - a.y
	if dx == 1 and dz == 0:
		_grid[a.y][a.x]["mask"] |= DIR_E
		_grid[b.y][b.x]["mask"] |= DIR_W
	elif dx == -1 and dz == 0:
		_grid[a.y][a.x]["mask"] |= DIR_W
		_grid[b.y][b.x]["mask"] |= DIR_E
	elif dz == 1 and dx == 0:
		_grid[a.y][a.x]["mask"] |= DIR_S
		_grid[b.y][b.x]["mask"] |= DIR_N
	elif dz == -1 and dx == 0:
		_grid[a.y][a.x]["mask"] |= DIR_N
		_grid[b.y][b.x]["mask"] |= DIR_S


func _are_connected(a: Vector2i, b: Vector2i) -> bool:
	var dx: int = b.x - a.x
	var dz: int = b.y - a.y
	var mask_a: int = int(_grid[a.y][a.x]["mask"])
	if dx == 1 and dz == 0:
		return (mask_a & DIR_E) != 0
	if dx == -1 and dz == 0:
		return (mask_a & DIR_W) != 0
	if dz == 1 and dx == 0:
		return (mask_a & DIR_S) != 0
	if dz == -1 and dx == 0:
		return (mask_a & DIR_N) != 0
	return false


func _get_unvisited_neighbors(cell: Vector2i, visited: Dictionary) -> Array[Vector2i]:
	var result: Array[Vector2i] = []
	for d in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
		var nb: Vector2i = cell + d
		if nb.x >= 0 and nb.x < GRID_SIZE and nb.y >= 0 and nb.y < GRID_SIZE:
			if not visited.has(nb):
				result.append(nb)
	return result


func _count_bits(mask: int) -> int:
	var count: int = 0
	var v: int = mask
	while v > 0:
		count += v & 1
		v >>= 1
	return count
