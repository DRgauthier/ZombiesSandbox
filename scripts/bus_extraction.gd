class_name BusExtraction
extends Node3D

## Milestone 3 Heavily Fortified Transit Bus Extraction System.
## Assembles a low-poly armored transit bus (welded front cowcatcher, reinforced window
## grates, flashing hazard lights, twin headlights, spinning wheels, animated boarding doors,
## and a walkable hollow interior with an Area3D Extraction Zone).
##
## Lifecycle:
##   STANDBY -> INBOUND (horn + HUD marker + road pathing) -> BOARDING (60s evac horde defense
##   + 3s interior hold meter) -> DEPARTING_SUCCESS (doors close, bus drives off with player,
##   1.5x reward debrief) OR DEPARTING_MISSED (bus departs without player -> failure reset).

signal bus_called(stop_position: Vector3, reason: String)
signal bus_arrived(evac_duration: float)
signal evac_countdown_tick(seconds_left: float)
signal extraction_hold_updated(is_inside: bool, progress: float, seconds_remaining: float)
signal extraction_succeeded(reward_multiplier: float)
signal extraction_missed()

enum BusState {
	STANDBY,
	INBOUND,
	BOARDING,
	DEPARTING_SUCCESS,
	DEPARTING_MISSED,
	COMPLETED,
}

@export var scheduled_call_time: float = 240.0 # Default: 4 minutes
@export var evac_countdown_duration: float = 60.0 # 60-second evac window on arrival
@export var extraction_hold_duration: float = 3.0 # 3-second hold inside bus interior
@export var extraction_reward_multiplier: float = 1.5
@export var cruise_speed: float = 13.5

var state: BusState = BusState.STANDBY
var survival_elapsed: float = 0.0
var evac_time_remaining: float = 60.0
var extraction_hold_elapsed: float = 0.0
var player_inside_bus: bool = false

var _entry_pos: Vector3 = Vector3.ZERO
var _stop_pos: Vector3 = Vector3.ZERO
var _exit_pos: Vector3 = Vector3.ZERO
var _travel_dir: Vector3 = Vector3.FORWARD
var _player_ref: PlayerController
var _player_cabin_local_offset: Vector3 = Vector3.ZERO

var _current_speed: float = 0.0
var _depart_elapsed: float = 0.0
var _door_open_t: float = 0.0
var _hazard_time: float = 0.0
var _last_hold_tick_sec: int = -1
var _last_evac_emit_sec: int = -1
var _area_player_inside: bool = false

# Rig & animated visual nodes
var _chassis_root: Node3D
var _door_leaf_front: Node3D
var _door_leaf_rear: Node3D
var _boarding_ramp_vis: Node3D
var _wheel_pivots: Array[Node3D] = []
var _hazard_meshes: Array[MeshInstance3D] = []
var _hazard_light: OmniLight3D
var _cabin_light: OmniLight3D
var _headlights: Array[SpotLight3D] = []
var _beacon_waypoint_marker: Marker3D

# Collision & extraction zone nodes
var _hull_body: StaticBody3D
var _hull_colliders: Array[CollisionShape3D] = []
var _door_blocker_col: CollisionShape3D
var _ramp_col: CollisionShape3D
var _extraction_area: Area3D

var _mat_hazard_on: Material
var _mat_hazard_off: Material
var _mat_evac_sign_on: Material
var _mat_evac_sign_off: Material
var _sign_mesh: MeshInstance3D


func _ready() -> void:
	_build_fortified_bus()
	_build_hollow_hull_collision()
	_build_extraction_area()
	_set_bus_active_in_world(false)


func setup_route(
	entry_pos: Vector3,
	stop_pos: Vector3,
	exit_pos: Vector3,
	player_ref: PlayerController,
	custom_call_time: float = -1.0
) -> void:
	_entry_pos = entry_pos
	_stop_pos = stop_pos
	_exit_pos = exit_pos
	_player_ref = player_ref
	if custom_call_time > 0.0:
		scheduled_call_time = custom_call_time

	var route_vec: Vector3 = _exit_pos - _entry_pos
	route_vec.y = 0.0
	_travel_dir = route_vec.normalized() if route_vec.length_squared() > 0.01 else Vector3.FORWARD

	# Reset state to STANDBY off-map
	state = BusState.STANDBY
	survival_elapsed = 0.0
	evac_time_remaining = evac_countdown_duration
	extraction_hold_elapsed = 0.0
	player_inside_bus = false
	_area_player_inside = false
	_current_speed = 0.0
	_depart_elapsed = 0.0
	_door_open_t = 0.0
	_last_hold_tick_sec = -1
	_last_evac_emit_sec = -1

	global_position = _entry_pos
	# Orient bus +Z forward along _travel_dir
	var yaw: float = atan2(_travel_dir.x, _travel_dir.z)
	rotation = Vector3(0.0, yaw, 0.0)
	_set_bus_active_in_world(false)


func call_bus(reason: String = "SCHEDULED") -> bool:
	if state != BusState.STANDBY:
		return false
	if NetworkManager != null and NetworkManager.is_multiplayer_active():
		if NetworkManager.is_host():
			rpc_sync_bus_called.rpc(reason)
			return true
		return false
	return _apply_call_bus(reason)


func _apply_call_bus(reason: String) -> bool:
	if state != BusState.STANDBY:
		return false
	state = BusState.INBOUND
	_current_speed = cruise_speed
	global_position = _entry_pos
	_set_bus_active_in_world(true)
	_set_door_locked(true)
	_set_ramp_enabled(false)
	AudioManager.play_bus_horn(_stop_pos, true)
	bus_called.emit(_stop_pos, reason)
	return true


@rpc("authority", "call_local", "reliable")
func rpc_sync_bus_called(reason: String) -> void:
	_apply_call_bus(reason)


@rpc("authority", "call_local", "reliable")
func rpc_sync_bus_departure(success: bool) -> void:
	_apply_begin_departure(success)


func get_waypoint_world_position() -> Vector3:
	if state == BusState.INBOUND or state == BusState.BOARDING:
		if _beacon_waypoint_marker != null and is_instance_valid(_beacon_waypoint_marker):
			return _beacon_waypoint_marker.global_position
		return global_position + Vector3(0.0, 4.2, 0.0)
	return _stop_pos + Vector3(0.0, 4.2, 0.0)


func is_waypoint_active() -> bool:
	return state == BusState.INBOUND or state == BusState.BOARDING


func get_time_until_scheduled_call() -> float:
	return maxf(0.0, scheduled_call_time - survival_elapsed)


func _physics_process(delta: float) -> void:
	match state:
		BusState.STANDBY:
			survival_elapsed += delta
			if survival_elapsed >= scheduled_call_time:
				if NetworkManager == null or not NetworkManager.is_multiplayer_active() or NetworkManager.is_host():
					call_bus("SCHEDULED")

		BusState.INBOUND:
			_process_inbound(delta)

		BusState.BOARDING:
			_process_boarding(delta)

		BusState.DEPARTING_SUCCESS:
			_process_departing(delta, true)

		BusState.DEPARTING_MISSED:
			_process_departing(delta, false)

		BusState.COMPLETED:
			pass

	_update_visual_animations(delta)


func _process_inbound(delta: float) -> void:
	var to_stop: Vector3 = _stop_pos - global_position
	to_stop.y = 0.0
	var dist: float = to_stop.length()

	var desired_speed: float = cruise_speed
	if dist < 11.0:
		desired_speed = maxf(2.4, cruise_speed * (dist / 11.0))
	_current_speed = move_toward(_current_speed, desired_speed, delta * 14.0)

	var step: float = _current_speed * delta
	if dist <= step + 0.12:
		global_position = _stop_pos
		_current_speed = 0.0
		_arrive_at_stop()
	else:
		global_position += _travel_dir * step
		_spin_wheels(step)
		_push_zombies_clear_of_front()


func _arrive_at_stop() -> void:
	state = BusState.BOARDING
	evac_time_remaining = evac_countdown_duration
	extraction_hold_elapsed = 0.0
	_last_hold_tick_sec = -1
	_last_evac_emit_sec = int(ceil(evac_time_remaining))
	_set_door_locked(false)
	_set_ramp_enabled(true)
	if _cabin_light != null:
		_cabin_light.visible = true
	if _sign_mesh != null:
		_sign_mesh.material_override = _mat_evac_sign_on
	AudioManager.play_bus_brakes(global_position, true)
	bus_arrived.emit(evac_countdown_duration)
	evac_countdown_tick.emit(evac_time_remaining)


func _process_boarding(delta: float) -> void:
	evac_time_remaining = maxf(0.0, evac_time_remaining - delta)
	var sec_ceil: int = int(ceil(evac_time_remaining))
	if sec_ceil != _last_evac_emit_sec:
		_last_evac_emit_sec = sec_ceil
		evac_countdown_tick.emit(evac_time_remaining)
		if sec_ceil == 10:
			AudioManager.play_bus_horn(global_position, true)

	player_inside_bus = _check_local_player_inside_cabin()
	var squad_ready_to_extract: bool = _check_squad_inside_cabin()

	if squad_ready_to_extract:
		extraction_hold_elapsed = minf(extraction_hold_duration, extraction_hold_elapsed + delta)
		var hold_sec: int = int(floor(extraction_hold_elapsed))
		if hold_sec > _last_hold_tick_sec and extraction_hold_elapsed < extraction_hold_duration:
			_last_hold_tick_sec = hold_sec
			AudioManager.play_extraction_tick()

		var prog: float = clampf(extraction_hold_elapsed / maxf(extraction_hold_duration, 0.1), 0.0, 1.0)
		var rem: float = maxf(0.0, extraction_hold_duration - extraction_hold_elapsed)
		extraction_hold_updated.emit(true, prog, rem)

		if extraction_hold_elapsed >= extraction_hold_duration:
			_begin_departure(true)
			return
	else:
		if extraction_hold_elapsed > 0.0 or _last_hold_tick_sec != -1:
			extraction_hold_elapsed = maxf(0.0, extraction_hold_elapsed - delta * 2.5)
			_last_hold_tick_sec = -1
		var prog_out: float = clampf(extraction_hold_elapsed / maxf(extraction_hold_duration, 0.1), 0.0, 1.0)
		extraction_hold_updated.emit(player_inside_bus, prog_out, extraction_hold_duration)

	if evac_time_remaining <= 0.0:
		_begin_departure(_check_any_player_inside_cabin())


func _begin_departure(success: bool) -> void:
	if NetworkManager != null and NetworkManager.is_multiplayer_active():
		if NetworkManager.is_host():
			rpc_sync_bus_departure.rpc(success)
		return
	_apply_begin_departure(success)


func _apply_begin_departure(success: bool) -> void:
	if state == BusState.DEPARTING_SUCCESS or state == BusState.DEPARTING_MISSED or state == BusState.COMPLETED:
		return
	state = BusState.DEPARTING_SUCCESS if success else BusState.DEPARTING_MISSED
	_depart_elapsed = 0.0
	_current_speed = 0.0
	_set_door_locked(true)
	_set_ramp_enabled(false)
	extraction_hold_updated.emit(false, 1.0 if success else 0.0, 0.0)

	AudioManager.play_bus_horn(global_position, true)
	AudioManager.play_bus_depart()

	if success and _player_ref != null and is_instance_valid(_player_ref):
		_player_ref.set_extraction_secured(true)
		var local_p: Vector3 = to_local(_player_ref.global_position)
		local_p.x = clampf(local_p.x, -1.05, 1.05)
		local_p.z = clampf(local_p.z, -4.0, 3.6)
		local_p.y = maxf(local_p.y, 0.24)
		_player_cabin_local_offset = local_p
		_player_ref.global_position = to_global(_player_cabin_local_offset)


func _process_departing(delta: float, success: bool) -> void:
	_depart_elapsed += delta
	if _depart_elapsed > 0.45:
		_current_speed = move_toward(_current_speed, cruise_speed * 1.15, delta * 11.5)
		var step: float = _current_speed * delta
		global_position += _travel_dir * step
		_spin_wheels(step)
		_push_zombies_clear_of_front()

	if success and _player_ref != null and is_instance_valid(_player_ref):
		_player_ref.global_position = to_global(_player_cabin_local_offset)

	var depart_duration: float = 2.35 if success else 2.10
	if _depart_elapsed >= depart_duration:
		state = BusState.COMPLETED
		if success:
			AudioManager.play_extraction_victory()
			extraction_succeeded.emit(extraction_reward_multiplier)
		else:
			extraction_missed.emit()


func _is_point_in_cabin(world_pos: Vector3) -> bool:
	var lp: Vector3 = to_local(world_pos)
	return absf(lp.x) <= 1.48 and lp.z >= -4.8 and lp.z <= 4.55 and lp.y >= -0.15 and lp.y <= 2.9


func _check_local_player_inside_cabin() -> bool:
	if _player_ref == null or not is_instance_valid(_player_ref) or _player_ref.is_dead:
		return false
	if _area_player_inside and not (NetworkManager != null and NetworkManager.is_multiplayer_active()):
		return true
	return _is_point_in_cabin(_player_ref.global_position)


func _check_squad_inside_cabin() -> bool:
	if NetworkManager == null or not NetworkManager.is_multiplayer_active():
		return _check_local_player_inside_cabin()
	var tree: SceneTree = get_tree()
	if tree == null:
		return _check_local_player_inside_cabin()
	var standing_total: int = 0
	var standing_inside: int = 0
	for node in tree.get_nodes_in_group(&"players"):
		if node is PlayerController and is_instance_valid(node):
			var p := node as PlayerController
			if p.is_standing():
				standing_total += 1
				if _is_point_in_cabin(p.global_position):
					standing_inside += 1
	return standing_total > 0 and standing_inside == standing_total


func _check_any_player_inside_cabin() -> bool:
	if NetworkManager == null or not NetworkManager.is_multiplayer_active():
		return _check_local_player_inside_cabin()
	var tree: SceneTree = get_tree()
	if tree == null:
		return _check_local_player_inside_cabin()
	for node in tree.get_nodes_in_group(&"players"):
		if node is PlayerController and is_instance_valid(node):
			var p := node as PlayerController
			if (not p.is_dead) and _is_point_in_cabin(p.global_position):
				return true
	return false


func _push_zombies_clear_of_front() -> void:
	if not is_inside_tree():
		return
	var zombies: Array[Node] = get_tree().get_nodes_in_group(&"zombies")
	var bus_right: Vector3 = global_transform.basis.x
	for node in zombies:
		if not (node is ZombieEnemy):
			continue
		var z := node as ZombieEnemy
		if not z.is_alive():
			continue
		var lp: Vector3 = to_local(z.global_position)
		if absf(lp.x) < 2.25 and lp.z > -5.5 and lp.z < 6.6:
			var side: float = 1.0 if lp.x >= 0.0 else -1.0
			z.global_position += bus_right * (side * 2.8)


func _spin_wheels(distance_moved: float) -> void:
	var angle_rad: float = distance_moved / 0.56 # Wheel radius = 0.56m
	for wp in _wheel_pivots:
		if is_instance_valid(wp):
			wp.rotation.x += angle_rad


func _update_visual_animations(delta: float) -> void:
	if not visible:
		return
	_hazard_time += delta

	# Engine idle/drive chassis vibration
	if _chassis_root != null:
		var freq: float = 44.0 if _current_speed > 0.5 else 30.0
		var amp: float = 0.014 if _current_speed > 0.5 else 0.008
		_chassis_root.position.y = sin(_hazard_time * freq) * amp

	# Smoothly open/close armored boarding doors
	var door_target: float = 1.0 if state == BusState.BOARDING else 0.0
	_door_open_t = move_toward(_door_open_t, door_target, delta * 3.2)
	if _door_leaf_front != null and _door_leaf_rear != null:
		_door_leaf_front.position.z = lerpf(3.08, 4.18, _door_open_t)
		_door_leaf_rear.position.z = lerpf(1.72, 0.62, _door_open_t)
	if _boarding_ramp_vis != null:
		_boarding_ramp_vis.rotation_degrees.z = lerpf(72.0, 0.0, _door_open_t)

	# Flashing amber hazard lights (rapid blink during BOARDING, steady during INBOUND/DEPARTING)
	var blink_period: float = 0.42 if state == BusState.BOARDING else 0.72
	var blink_on: bool = fmod(_hazard_time, blink_period) < (blink_period * 0.52)
	var h_mat: Material = _mat_hazard_on if blink_on else _mat_hazard_off
	for hm in _hazard_meshes:
		if is_instance_valid(hm):
			hm.material_override = h_mat
	if _hazard_light != null:
		_hazard_light.light_energy = 3.2 if blink_on else 0.25


func _set_bus_active_in_world(active: bool) -> void:
	visible = active
	for col in _hull_colliders:
		if is_instance_valid(col):
			col.set_deferred("disabled", not active)
	if _extraction_area != null:
		_extraction_area.set_deferred("monitoring", active)
	for spot in _headlights:
		if is_instance_valid(spot):
			spot.visible = active
	if _hazard_light != null:
		_hazard_light.visible = active
	if _cabin_light != null:
		_cabin_light.visible = active and (state == BusState.BOARDING)
	if not active:
		_set_door_locked(false)
		_set_ramp_enabled(false)


func _set_door_locked(locked: bool) -> void:
	if _door_blocker_col != null:
		_door_blocker_col.set_deferred("disabled", not locked)


func _set_ramp_enabled(enabled: bool) -> void:
	if _ramp_col != null:
		_ramp_col.set_deferred("disabled", not enabled)


func _build_fortified_bus() -> void:
	# Bus faces +Z locally. Width = 3.2m (-1.6..+1.6), Length = 11.0m (-5.5..+5.5), Height = 3.4m
	# Curbside open boarding bay is on -X side (z from +1.0 to +3.8, width 2.8m)
	_chassis_root = Node3D.new()
	_chassis_root.name = "FortifiedBusChassis"
	add_child(_chassis_root)

	var mat_armor_dark := GrimeMaterials.shared(
		"ebus_armor_dark",
		func() -> Material:
			return GrimeMaterials.painted_metal(Color(0.16, 0.21, 0.25), 0.48, 0.60, GrimeMaterials.Space.OBJECT, 1.2)
	)
	var mat_hull_upper := GrimeMaterials.shared(
		"ebus_hull_upper",
		func() -> Material:
			return GrimeMaterials.painted_metal(Color(0.48, 0.47, 0.42), 0.40, 0.56, GrimeMaterials.Space.OBJECT, 1.2)
	)
	var mat_stripe := GrimeMaterials.shared(
		"ebus_stripe",
		func() -> Material:
			return GrimeMaterials.painted_metal(Color(0.74, 0.46, 0.10), 0.42, 0.62, GrimeMaterials.Space.OBJECT, 1.5)
	)
	var mat_steel := GrimeMaterials.shared(
		"ebus_steel",
		func() -> Material:
			return GrimeMaterials.rusted_metal(Color(0.24, 0.26, 0.28), 0.56, 0.82, GrimeMaterials.Space.OBJECT, 1.8)
	)
	var mat_dark_metal := GrimeMaterials.shared(
		"ebus_dark_metal",
		func() -> Material:
			return GrimeMaterials.rusted_metal(Color(0.13, 0.14, 0.15), 0.54, 0.80, GrimeMaterials.Space.OBJECT, 2.0)
	)
	var mat_rust_plate := GrimeMaterials.shared(
		"ebus_rust_plate",
		func() -> Material:
			return GrimeMaterials.rusted_metal(Color(0.28, 0.20, 0.16), 0.72, 0.78, GrimeMaterials.Space.OBJECT, 2.0)
	)
	var mat_interior_floor := GrimeMaterials.shared(
		"ebus_floor",
		func() -> Material:
			return GrimeMaterials.rusted_metal(Color(0.17, 0.18, 0.19), 0.45, 0.65, GrimeMaterials.Space.OBJECT, 2.2)
	)
	var mat_seat := GrimeMaterials.shared(
		"ebus_seat",
		func() -> Material:
			return GrimeMaterials.leather(Color(0.20, 0.26, 0.32), 0.65)
	)
	var mat_tire := GrimeMaterials.shared(
		"ebus_tire",
		func() -> Material:
			return GrimeMaterials.leather(Color(0.07, 0.07, 0.075), 0.78)
	)
	var mat_hub := GrimeMaterials.shared(
		"ebus_hub",
		func() -> Material:
			return GrimeMaterials.rusted_metal(Color(0.36, 0.38, 0.40), 0.42, 0.85, GrimeMaterials.Space.OBJECT, 2.6)
	)
	var mat_glass_tint := GrimeMaterials.shared(
		"ebus_glass",
		func() -> Material:
			return GrimeMaterials.grimy_glass(Color(0.09, 0.13, 0.14), 0.38, Color(0.25, 0.42, 0.30), 0.25)
	)
	var mat_headlight := GrimeMaterials.shared(
		"ebus_headlight",
		func() -> Material:
			return GrimeMaterials.emissive_sign(Color(1.0, 0.90, 0.68), 4.0, 0.12, 5.2, Color(0.22, 0.20, 0.14))
	)
	var mat_taillight := GrimeMaterials.shared(
		"ebus_taillight",
		func() -> Material:
			return GrimeMaterials.emissive_sign(Color(1.0, 0.14, 0.10), 2.8, 0.10, 9.1, Color(0.18, 0.03, 0.02))
	)
	_mat_hazard_on = GrimeMaterials.shared(
		"ebus_hazard_on",
		func() -> Material:
			return GrimeMaterials.emissive_sign(Color(1.0, 0.56, 0.06), 4.0, 0.15, 3.3, Color(0.22, 0.10, 0.02))
	)
	_mat_hazard_off = GrimeMaterials.shared(
		"ebus_hazard_off",
		func() -> Material:
			return GrimeMaterials.painted_metal(Color(0.28, 0.16, 0.05), 0.35, 0.4, GrimeMaterials.Space.OBJECT, 3.0)
	)
	_mat_evac_sign_on = GrimeMaterials.shared(
		"ebus_evac_on",
		func() -> Material:
			return GrimeMaterials.emissive_sign(Color(0.20, 0.94, 0.48), 3.2, 0.18, 14.3, Color(0.04, 0.14, 0.07))
	)
	_mat_evac_sign_off = GrimeMaterials.shared(
		"ebus_evac_off",
		func() -> Material:
			return GrimeMaterials.painted_metal(Color(0.12, 0.28, 0.18), 0.35, 0.4, GrimeMaterials.Space.OBJECT, 3.0)
	)

	# --- 1) Floor Deck, Roof Slab, Front & Rear Bulkheads (hollow walkable cabin!) ---
	MeshBuilder.add_mesh_part(_chassis_root, "CabinFloor", MeshBuilder.create_faceted_box(Vector3(3.12, 0.22, 10.7)), mat_interior_floor, Vector3(0.0, 0.11, 0.0))
	MeshBuilder.add_mesh_part(_chassis_root, "CabinRoof", MeshBuilder.create_faceted_box(Vector3(3.16, 0.24, 10.8)), mat_hull_upper, Vector3(0.0, 3.16, 0.0))
	MeshBuilder.add_mesh_part(_chassis_root, "RoofArmorCap", MeshBuilder.create_faceted_box(Vector3(2.84, 0.16, 10.1)), mat_armor_dark, Vector3(0.0, 3.34, -0.05))
	# Rear wall (closed)
	MeshBuilder.add_mesh_part(_chassis_root, "RearWallLower", MeshBuilder.create_faceted_box(Vector3(3.12, 1.55, 0.24)), mat_armor_dark, Vector3(0.0, 0.98, -5.26))
	MeshBuilder.add_mesh_part(_chassis_root, "RearWallUpper", MeshBuilder.create_faceted_box(Vector3(3.12, 1.35, 0.24)), mat_hull_upper, Vector3(0.0, 2.40, -5.26))
	# Front dash / cab lower bulkhead + windshield header
	MeshBuilder.add_mesh_part(_chassis_root, "FrontLowerHull", MeshBuilder.create_faceted_box(Vector3(3.12, 1.48, 0.32)), mat_armor_dark, Vector3(0.0, 0.96, 5.24))
	MeshBuilder.add_mesh_part(_chassis_root, "FrontHeader", MeshBuilder.create_faceted_box(Vector3(3.12, 0.56, 0.32)), mat_hull_upper, Vector3(0.0, 2.86, 5.24))
	MeshBuilder.add_mesh_part(_chassis_root, "WindshieldGlass", MeshBuilder.create_faceted_box(Vector3(2.74, 0.98, 0.06)), mat_glass_tint, Vector3(0.0, 2.15, 5.32), Vector3.ZERO, false)

	# --- 2) Left Side Wall (+X, continuous) & Right Side Wall (-X, split around open doorway z=1.0..3.8) ---
	# Left wall lower armor + upper window pillars
	MeshBuilder.add_mesh_part(_chassis_root, "LeftWallLower", MeshBuilder.create_faceted_box(Vector3(0.20, 1.38, 10.6)), mat_armor_dark, Vector3(1.50, 0.92, 0.0))
	MeshBuilder.add_mesh_part(_chassis_root, "LeftStripe", MeshBuilder.create_faceted_box(Vector3(0.24, 0.20, 10.64)), mat_stripe, Vector3(1.52, 1.62, 0.0))
	MeshBuilder.add_mesh_part(_chassis_root, "LeftTopRail", MeshBuilder.create_faceted_box(Vector3(0.20, 0.44, 10.6)), mat_hull_upper, Vector3(1.50, 2.88, 0.0))
	# Right wall behind doorway (z = -5.3 .. +1.0 -> len 6.3, center -2.15)
	MeshBuilder.add_mesh_part(_chassis_root, "RightRearLower", MeshBuilder.create_faceted_box(Vector3(0.20, 1.38, 6.3)), mat_armor_dark, Vector3(-1.50, 0.92, -2.15))
	MeshBuilder.add_mesh_part(_chassis_root, "RightRearStripe", MeshBuilder.create_faceted_box(Vector3(0.24, 0.20, 6.34)), mat_stripe, Vector3(-1.52, 1.62, -2.15))
	# Right wall ahead of doorway (z = +3.8 .. +5.3 -> len 1.5, center +4.55)
	MeshBuilder.add_mesh_part(_chassis_root, "RightFrontLower", MeshBuilder.create_faceted_box(Vector3(0.20, 1.38, 1.5)), mat_armor_dark, Vector3(-1.50, 0.92, 4.55))
	MeshBuilder.add_mesh_part(_chassis_root, "RightFrontUpper", MeshBuilder.create_faceted_box(Vector3(0.20, 1.48, 1.5)), mat_hull_upper, Vector3(-1.50, 2.34, 4.55))
	MeshBuilder.add_mesh_part(_chassis_root, "RightTopRail", MeshBuilder.create_faceted_box(Vector3(0.20, 0.44, 10.6)), mat_hull_upper, Vector3(-1.50, 2.88, 0.0))

	# Window pillars + Reinforced Steel Window Grates on all side windows & windshield!
	var pillar_m := MeshBuilder.create_faceted_box(Vector3(0.22, 1.06, 0.28))
	var grate_h_bar := MeshBuilder.create_faceted_box(Vector3(0.06, 0.06, 1.62))
	var grate_v_bar := MeshBuilder.create_faceted_box(Vector3(0.06, 0.96, 0.06))
	var win_z_slots: Array[float] = [-4.1, -2.1, -0.1, 1.9, 3.9]
	for idx in range(win_z_slots.size()):
		var wz: float = win_z_slots[idx]
		# Left (+X) window pillars + bolted window grate cage
		MeshBuilder.add_mesh_part(_chassis_root, "PillarL_%d" % idx, pillar_m, mat_hull_upper, Vector3(1.50, 2.15, wz - 0.92))
		for gy in [1.92, 2.18, 2.44]:
			MeshBuilder.add_mesh_part(_chassis_root, "GrateLH_%d_%d" % [idx, int(gy * 10)], grate_h_bar, mat_dark_metal, Vector3(1.63, gy, wz))
		for gv in [-0.55, 0.0, 0.55]:
			MeshBuilder.add_mesh_part(_chassis_root, "GrateLV_%d_%d" % [idx, int(gv * 10)], grate_v_bar, mat_dark_metal, Vector3(1.63, 2.18, wz + gv))

		# Right (-X) window grates (skip slots overlapping the open doorway z=1.0..3.8)
		if idx <= 2:
			MeshBuilder.add_mesh_part(_chassis_root, "PillarR_%d" % idx, pillar_m, mat_hull_upper, Vector3(-1.50, 2.15, wz - 0.92))
			for gy in [1.92, 2.18, 2.44]:
				MeshBuilder.add_mesh_part(_chassis_root, "GrateRH_%d_%d" % [idx, int(gy * 10)], grate_h_bar, mat_dark_metal, Vector3(-1.63, gy, wz))
			for gv in [-0.55, 0.0, 0.55]:
				MeshBuilder.add_mesh_part(_chassis_root, "GrateRV_%d_%d" % [idx, int(gv * 10)], grate_v_bar, mat_dark_metal, Vector3(-1.63, 2.18, wz + gv))

	# Front Windshield Reinforced Armored Visor Grate
	var visor_h := MeshBuilder.create_faceted_box(Vector3(2.86, 0.08, 0.08))
	var visor_v := MeshBuilder.create_faceted_box(Vector3(0.08, 1.02, 0.08))
	for vy in [1.85, 2.15, 2.45]:
		MeshBuilder.add_mesh_part(_chassis_root, "WindGrateH_%d" % int(vy * 10), visor_h, mat_dark_metal, Vector3(0.0, vy, 5.44))
	for vx in [-1.1, -0.55, 0.0, 0.55, 1.1]:
		MeshBuilder.add_mesh_part(_chassis_root, "WindGrateV_%d" % int(vx * 10), visor_v, mat_dark_metal, Vector3(vx, 2.15, 5.44))

	# Side Welded Armor Skirts
	MeshBuilder.add_mesh_part(_chassis_root, "ArmorSkirtL", MeshBuilder.create_faceted_box(Vector3(0.12, 0.55, 5.4)), mat_rust_plate, Vector3(1.64, 0.68, 0.4))
	MeshBuilder.add_mesh_part(_chassis_root, "ArmorSkirtR", MeshBuilder.create_faceted_box(Vector3(0.12, 0.55, 4.2)), mat_rust_plate, Vector3(-1.64, 0.68, -1.5))

	# --- 3) Heavy Welded Steel Cowcatcher / Ram Plow on Front Grill ---
	var cowcatcher := Node3D.new()
	cowcatcher.name = "FrontCowcatcher"
	cowcatcher.position = Vector3(0.0, 0.0, 5.42)
	_chassis_root.add_child(cowcatcher)

	# Heavy steel bumper beam
	MeshBuilder.add_mesh_part(cowcatcher, "RamBeam", MeshBuilder.create_faceted_box(Vector3(3.26, 0.36, 0.34)), mat_dark_metal, Vector3(0.0, 0.62, 0.14))
	# Angled V-plow wedge wings
	MeshBuilder.add_mesh_part(cowcatcher, "PlowWingL", MeshBuilder.create_faceted_box(Vector3(1.85, 0.96, 0.16)), mat_steel, Vector3(-0.78, 0.66, 0.62), Vector3(-18.0, 26.0, 0.0))
	MeshBuilder.add_mesh_part(cowcatcher, "PlowWingR", MeshBuilder.create_faceted_box(Vector3(1.85, 0.96, 0.16)), mat_steel, Vector3(0.78, 0.66, 0.62), Vector3(-18.0, -26.0, 0.0))
	# Reinforced center prow spine + diagonal ram teeth
	MeshBuilder.add_mesh_part(cowcatcher, "ProwSpine", MeshBuilder.create_faceted_prism(Vector3(0.55, 1.05, 0.95)), mat_rust_plate, Vector3(0.0, 0.68, 0.96), Vector3(-14.0, 0.0, 0.0))
	var tooth_m := MeshBuilder.create_faceted_box(Vector3(0.10, 0.92, 0.14))
	for tx in [-1.25, -0.82, -0.40, 0.40, 0.82, 1.25]:
		var z_off: float = 0.88 - absf(tx) * 0.36
		MeshBuilder.add_mesh_part(cowcatcher, "Tooth_%d" % int(tx * 10), tooth_m, mat_dark_metal, Vector3(tx, 0.64, z_off), Vector3(-22.0, 0.0, 0.0))
	# Hazard stripe along top cowcatcher rail
	MeshBuilder.add_mesh_part(cowcatcher, "PlowHazardL", MeshBuilder.create_faceted_box(Vector3(1.75, 0.14, 0.20)), mat_stripe, Vector3(-0.78, 1.10, 0.56), Vector3(0.0, 26.0, 0.0))
	MeshBuilder.add_mesh_part(cowcatcher, "PlowHazardR", MeshBuilder.create_faceted_box(Vector3(1.75, 0.14, 0.20)), mat_stripe, Vector3(0.78, 1.10, 0.56), Vector3(0.0, -26.0, 0.0))

	# --- 4) Animated Armored Sliding Boarding Doors & Deployable Ramp (-X side, z = 1.0..3.8) ---
	_door_leaf_front = Node3D.new()
	_door_leaf_front.name = "DoorLeafFront"
	_door_leaf_front.position = Vector3(-1.54, 1.46, 3.08)
	_chassis_root.add_child(_door_leaf_front)
	MeshBuilder.add_mesh_part(_door_leaf_front, "Panel", MeshBuilder.create_faceted_box(Vector3(0.14, 2.48, 1.38)), mat_steel, Vector3.ZERO)
	MeshBuilder.add_mesh_part(_door_leaf_front, "Stripe", MeshBuilder.create_faceted_box(Vector3(0.18, 0.22, 1.34)), mat_stripe, Vector3(0.0, 0.14, 0.0))

	_door_leaf_rear = Node3D.new()
	_door_leaf_rear.name = "DoorLeafRear"
	_door_leaf_rear.position = Vector3(-1.54, 1.46, 1.72)
	_chassis_root.add_child(_door_leaf_rear)
	MeshBuilder.add_mesh_part(_door_leaf_rear, "Panel", MeshBuilder.create_faceted_box(Vector3(0.14, 2.48, 1.38)), mat_steel, Vector3.ZERO)
	MeshBuilder.add_mesh_part(_door_leaf_rear, "Stripe", MeshBuilder.create_faceted_box(Vector3(0.18, 0.22, 1.34)), mat_stripe, Vector3(0.0, 0.14, 0.0))

	# Visual boarding ramp folding out from doorway threshold
	_boarding_ramp_vis = Node3D.new()
	_boarding_ramp_vis.name = "BoardingRampVisual"
	_boarding_ramp_vis.position = Vector3(-1.56, 0.20, 2.40)
	_chassis_root.add_child(_boarding_ramp_vis)
	MeshBuilder.add_mesh_part(_boarding_ramp_vis, "RampPlate", MeshBuilder.create_faceted_box(Vector3(1.15, 0.08, 2.70)), mat_steel, Vector3(-0.56, -0.09, 0.0), Vector3(0.0, 0.0, 10.0))
	MeshBuilder.add_mesh_part(_boarding_ramp_vis, "RampGlow", MeshBuilder.create_faceted_box(Vector3(0.95, 0.04, 2.40)), _mat_evac_sign_on, Vector3(-0.56, -0.04, 0.0), Vector3(0.0, 0.0, 10.0), false)

	# --- 5) Walkable Interior Details (Seats, Grab Poles, Green EVAC Floor Zone, Cabin Light) ---
	MeshBuilder.add_mesh_part(_chassis_root, "EvacFloorStrip", MeshBuilder.create_faceted_box(Vector3(1.25, 0.03, 7.2)), _mat_evac_sign_on, Vector3(0.0, 0.23, -0.4), Vector3.ZERO, false)
	var seat_m := MeshBuilder.create_faceted_box(Vector3(0.55, 0.45, 1.15))
	for sz in [-3.8, -2.2, -0.6, 1.0]:
		MeshBuilder.add_mesh_part(_chassis_root, "SeatL_%d" % int(sz * 10), seat_m, mat_seat, Vector3(1.06, 0.45, sz))
	for sz in [-3.8, -2.2, -0.6]:
		MeshBuilder.add_mesh_part(_chassis_root, "SeatR_%d" % int(sz * 10), seat_m, mat_seat, Vector3(-1.06, 0.45, sz))
	var pole_m := MeshBuilder.create_faceted_cylinder(0.04, 0.04, 2.8, 6)
	MeshBuilder.add_mesh_part(_chassis_root, "GrabPole1", pole_m, mat_stripe, Vector3(0.62, 1.62, 0.8))
	MeshBuilder.add_mesh_part(_chassis_root, "GrabPole2", pole_m, mat_stripe, Vector3(-0.62, 1.62, -2.0))

	_cabin_light = OmniLight3D.new()
	_cabin_light.name = "EvacCabinLight"
	_cabin_light.position = Vector3(0.0, 2.75, 1.2)
	_cabin_light.light_color = Color(0.50, 1.0, 0.68)
	_cabin_light.light_energy = 3.2
	_cabin_light.omni_range = 11.0
	_cabin_light.omni_attenuation = 1.25
	_cabin_light.shadow_enabled = false
	_chassis_root.add_child(_cabin_light)

	# --- 6) Destination Sign, Roof AC, Headlights, Taillights & Flashing Hazards ---
	MeshBuilder.add_mesh_part(_chassis_root, "DestSignBox", MeshBuilder.create_faceted_box(Vector3(2.15, 0.36, 0.24)), mat_dark_metal, Vector3(0.0, 3.04, 5.26))
	_sign_mesh = MeshBuilder.add_mesh_part(_chassis_root, "DestSignGlow", MeshBuilder.create_faceted_box(Vector3(1.88, 0.22, 0.06)), _mat_evac_sign_on, Vector3(0.0, 3.04, 5.40), Vector3.ZERO, false)
	MeshBuilder.add_mesh_part(_chassis_root, "RoofAC", MeshBuilder.create_faceted_box(Vector3(1.85, 0.34, 2.4)), mat_dark_metal, Vector3(0.0, 3.55, -1.6))
	MeshBuilder.add_mesh_part(_chassis_root, "ExhaustStack", MeshBuilder.create_faceted_cylinder(0.10, 0.12, 2.6, 6), mat_dark_metal, Vector3(1.62, 2.0, -4.95))

	# Headlights & twin forward SpotLight3D beams
	var hl_mesh := MeshBuilder.create_faceted_box(Vector3(0.46, 0.26, 0.10))
	for sx in [-1.08, 1.08]:
		MeshBuilder.add_mesh_part(_chassis_root, "Headlight_%s" % ("L" if sx < 0 else "R"), hl_mesh, mat_headlight, Vector3(sx, 1.18, 5.40), Vector3.ZERO, false)
		MeshBuilder.add_mesh_part(_chassis_root, "Taillight_%s" % ("L" if sx < 0 else "R"), hl_mesh, mat_taillight, Vector3(sx, 1.18, -5.40), Vector3.ZERO, false)

		var spot := SpotLight3D.new()
		spot.position = Vector3(sx, 1.20, 5.58)
		spot.rotation_degrees = Vector3(-11.0, 180.0, 0.0)
		spot.light_color = Color(1.0, 0.93, 0.74)
		spot.light_energy = 7.0
		spot.spot_range = 28.0
		spot.spot_angle = 38.0
		spot.spot_attenuation = 1.1
		spot.shadow_enabled = false
		_chassis_root.add_child(spot)
		_headlights.append(spot)

	# 4 Corner Flashing Hazard Lamps + 2 Roof Amber Strobe Beacons
	_hazard_meshes.clear()
	var hz_mesh := MeshBuilder.create_faceted_box(Vector3(0.32, 0.22, 0.12))
	var hz_coords: Array[Vector3] = [
		Vector3(-1.38, 1.48, 5.38),
		Vector3(1.38, 1.48, 5.38),
		Vector3(-1.38, 1.48, -5.38),
		Vector3(1.38, 1.48, -5.38),
	]
	for idx in range(hz_coords.size()):
		_hazard_meshes.append(MeshBuilder.add_mesh_part(_chassis_root, "HazardLamp_%d" % idx, hz_mesh, _mat_hazard_on, hz_coords[idx], Vector3.ZERO, false))

	var strobe_m := MeshBuilder.create_faceted_cylinder(0.18, 0.22, 0.28, 8)
	_hazard_meshes.append(MeshBuilder.add_mesh_part(_chassis_root, "RoofStrobeFront", strobe_m, _mat_hazard_on, Vector3(0.0, 3.55, 4.35), Vector3.ZERO, false))
	_hazard_meshes.append(MeshBuilder.add_mesh_part(_chassis_root, "RoofStrobeRear", strobe_m, _mat_hazard_on, Vector3(0.0, 3.55, -4.35), Vector3.ZERO, false))

	_hazard_light = OmniLight3D.new()
	_hazard_light.name = "HazardStrobeLight"
	_hazard_light.position = Vector3(0.0, 4.15, 2.2)
	_hazard_light.light_color = Color(1.0, 0.64, 0.14)
	_hazard_light.light_energy = 3.0
	_hazard_light.omni_range = 19.0
	_hazard_light.omni_attenuation = 1.25
	_hazard_light.shadow_enabled = false
	_chassis_root.add_child(_hazard_light)

	# HUD Waypoint Anchor above bus roof
	_beacon_waypoint_marker = Marker3D.new()
	_beacon_waypoint_marker.name = "BusWaypointAnchor"
	_beacon_waypoint_marker.position = Vector3(0.0, 4.4, 1.0)
	add_child(_beacon_waypoint_marker)

	# --- 7) 6 Spinning Smooth Wheels ---
	_wheel_pivots.clear()
	var tire_m := CylinderMesh.new()
	tire_m.top_radius = 0.56
	tire_m.bottom_radius = 0.56
	tire_m.height = 0.38
	tire_m.radial_segments = 16
	var hub_m := CylinderMesh.new()
	hub_m.top_radius = 0.28
	hub_m.bottom_radius = 0.28
	hub_m.height = 0.42
	hub_m.radial_segments = 12
	var wheel_coords: Array[Vector3] = [
		Vector3(-1.54, 0.56, 3.55),
		Vector3(1.54, 0.56, 3.55),
		Vector3(-1.54, 0.56, -2.55),
		Vector3(1.54, 0.56, -2.55),
		Vector3(-1.54, 0.56, -3.85),
		Vector3(1.54, 0.56, -3.85),
	]
	for w_idx in range(wheel_coords.size()):
		var pivot := Node3D.new()
		pivot.name = "WheelPivot_%d" % w_idx
		pivot.position = wheel_coords[w_idx]
		add_child(pivot)
		MeshBuilder.add_mesh_part(pivot, "Tire", tire_m, mat_tire, Vector3.ZERO, Vector3(0.0, 0.0, 90.0))
		MeshBuilder.add_mesh_part(pivot, "Hub", hub_m, mat_hub, Vector3.ZERO, Vector3(0.0, 0.0, 90.0))
		_wheel_pivots.append(pivot)


func _build_hollow_hull_collision() -> void:
	# Multi-box StaticBody3D leaving a completely walkable hollow interior and wide open -X doorway!
	_hull_body = StaticBody3D.new()
	_hull_body.name = "BusHollowHullCollider"
	_hull_body.collision_layer = 1 # World geometry
	_hull_body.collision_mask = 0
	add_child(_hull_body)

	_hull_colliders.clear()
	var specs: Array[Dictionary] = [
		# Floor slab (walkable deck at y = 0.22)
		{"name": "ColFloor", "size": Vector3(3.16, 0.22, 10.8), "pos": Vector3(0.0, 0.11, 0.0)},
		# Roof slab
		{"name": "ColRoof", "size": Vector3(3.20, 0.28, 10.9), "pos": Vector3(0.0, 3.20, 0.0)},
		# Front cab bulkhead + cowcatcher nose
		{"name": "ColFront", "size": Vector3(3.20, 3.00, 1.15), "pos": Vector3(0.0, 1.60, 5.45)},
		# Rear wall
		{"name": "ColRear", "size": Vector3(3.20, 3.00, 0.34), "pos": Vector3(0.0, 1.60, -5.28)},
		# Left continuous wall (+X)
		{"name": "ColLeftWall", "size": Vector3(0.28, 3.00, 10.7), "pos": Vector3(1.52, 1.60, 0.0)},
		# Right wall rear section (-X, z = -5.3..+1.0)
		{"name": "ColRightRear", "size": Vector3(0.28, 3.00, 6.30), "pos": Vector3(-1.52, 1.60, -2.15)},
		# Right wall front section (-X, z = +3.8..+5.3)
		{"name": "ColRightFront", "size": Vector3(0.28, 3.00, 1.50), "pos": Vector3(-1.52, 1.60, 4.55)},
	]
	for s in specs:
		var col := CollisionShape3D.new()
		col.name = s["name"]
		var box := BoxShape3D.new()
		box.size = s["size"]
		col.shape = box
		col.position = s["pos"]
		_hull_body.add_child(col)
		_hull_colliders.append(col)

	# Doorway blocker collider (disabled during BOARDING, enabled during INBOUND/DEPARTING)
	_door_blocker_col = CollisionShape3D.new()
	_door_blocker_col.name = "ColDoorBlocker"
	var dbox := BoxShape3D.new()
	dbox.size = Vector3(0.28, 2.85, 2.82)
	_door_blocker_col.shape = dbox
	_door_blocker_col.position = Vector3(-1.52, 1.55, 2.40)
	_hull_body.add_child(_door_blocker_col)

	# Low sloped boarding ramp collider outside doorway so player walks smoothly onto floor deck
	_ramp_col = CollisionShape3D.new()
	_ramp_col.name = "ColBoardingRamp"
	var rbox := BoxShape3D.new()
	rbox.size = Vector3(1.25, 0.14, 2.72)
	_ramp_col.shape = rbox
	_ramp_col.position = Vector3(-2.12, 0.08, 2.40)
	_ramp_col.rotation_degrees = Vector3(0.0, 0.0, 10.0)
	_hull_body.add_child(_ramp_col)


func _build_extraction_area() -> void:
	_extraction_area = Area3D.new()
	_extraction_area.name = "BusExtractionZone"
	_extraction_area.position = Vector3(0.0, 1.48, -0.15)
	_extraction_area.collision_layer = 16 # Layer 5: Interactable
	_extraction_area.collision_mask = 2   # Layer 2: Player
	_extraction_area.monitoring = true
	_extraction_area.monitorable = true

	var col := CollisionShape3D.new()
	col.name = "ExtractionZoneShape"
	var box := BoxShape3D.new()
	box.size = Vector3(2.85, 2.55, 9.20)
	col.shape = box
	_extraction_area.add_child(col)

	_extraction_area.body_entered.connect(_on_extraction_body_entered)
	_extraction_area.body_exited.connect(_on_extraction_body_exited)
	add_child(_extraction_area)


func _on_extraction_body_entered(body: Node3D) -> void:
	if body is PlayerController:
		_area_player_inside = true


func _on_extraction_body_exited(body: Node3D) -> void:
	if body is PlayerController:
		_area_player_inside = false
