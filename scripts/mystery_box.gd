class_name MysteryBox
extends Node3D

## Milestone 4 Mystery Box Machine.
## Modular low-poly chest with glowing blue accents, vertical sky beam, open/close lid animation,
## 4-second weapon cycling roll from a weighted loot table (including rare Wonder Weapons),
## 10-second pickup claim window locked to the rolling player, and Teddy Bear relocation.

signal roll_started(user: Node)
signal weapon_revealed(weapon_id: StringName, weapon_name: String, is_wonder: bool)
signal weapon_claimed(weapon_id: StringName, weapon_name: String, user: Node)
signal roll_expired(weapon_id: StringName)
signal teddy_bear_triggered(old_pos: Vector3, new_pos: Vector3)
signal box_relocated(new_index: int, new_pos: Vector3)

enum BoxState {
	IDLE,
	ROLLING,
	READY_FOR_PICKUP,
	TEDDY_BEAR,
	RELOCATING,
}

const ROLL_COST: int = 950
const ROLL_DURATION: float = 4.0
const CLAIM_DURATION: float = 10.0
const TEDDY_MIN_ROLLS: int = 4
const TEDDY_BASE_CHANCE: float = 0.08
const TEDDY_LAUGH_DURATION: float = 2.6
const RELOCATE_DURATION: float = 0.65
const INTERACT_RADIUS: float = 3.2

var state: BoxState = BoxState.IDLE
var rolls_at_current_spot: int = 0
var rolled_weapon_id: StringName = &""
var force_teddy_next_roll: bool = false

var _active_user: Node = null
var _active_user_peer_id: int = -1
var _state_timer: float = 0.0
var _cycle_timer: float = 0.0
var _lid_angle_deg: float = 0.0
var _anim_time: float = 0.0
var _rng := RandomNumberGenerator.new()

var _spawn_points: Array[Transform3D] = []
var _current_spawn_index: int = 0
var _pending_spawn_index: int = -1
var _cycle_pool: Array[StringName] = []

# Visual references
var _lid_pivot: Node3D
var _display_pivot: Node3D
var _current_display_mesh: Node3D
var _inner_light: OmniLight3D
var _sky_beam: MeshInstance3D
var _sky_beam_mat: StandardMaterial3D
var _status_label: Label3D


func _ready() -> void:
	add_to_group(&"mystery_boxes")
	_rng.randomize()
	_cycle_pool = WeaponCatalog.get_mystery_box_pool()
	_build_box_mesh()
	_update_status_label()


func configure_spawn_points(points: Array[Transform3D], initial_index: int = 0, run_seed: int = -1) -> void:
	_spawn_points = points.duplicate()
	if run_seed >= 0:
		_rng.seed = run_seed ^ 0x4B09C7
	if not _spawn_points.is_empty():
		_current_spawn_index = clampi(initial_index, 0, _spawn_points.size() - 1)
		global_transform = _spawn_points[_current_spawn_index]


func get_current_spawn_index() -> int:
	return _current_spawn_index


func get_active_user() -> Node:
	return _active_user


func is_player_in_range(player_pos: Vector3) -> bool:
	var flat_dist: float = Vector2(player_pos.x - global_position.x, player_pos.z - global_position.z).length()
	return flat_dist <= INTERACT_RADIUS and absf(player_pos.y - global_position.y) < 2.6


func get_interaction_prompt(player: Node) -> String:
	match state:
		BoxState.IDLE:
			return "Press [F] for Mystery Box [Cost: %d]" % ROLL_COST
		BoxState.ROLLING:
			return "Mystery Box cycling..."
		BoxState.READY_FOR_PICKUP:
			var p_id: int = (player as PlayerController).peer_id if (player is PlayerController) else 1
			if (_active_user != null and player != _active_user) or (_active_user_peer_id > 0 and p_id != _active_user_peer_id):
				return "Mystery Box reserved by another survivor..."
			var wname: String = WeaponCatalog.get_weapon_name(rolled_weapon_id)
			var secs: int = maxi(1, int(ceil(_state_timer)))
			return "Press [F] to take %s (%ds)" % [wname, secs]
		BoxState.TEDDY_BEAR:
			return "BYE BYE!"
		BoxState.RELOCATING:
			return "Mystery Box relocating..."
	return ""


func interact(player: Node) -> Dictionary:
	if player == null or not is_instance_valid(player):
		return {"success": false, "reason": "NO_PLAYER"}

	if NetworkManager != null and NetworkManager.is_multiplayer_active():
		var owned_ids: Array[StringName] = []
		if player is PlayerController:
			owned_ids = (player as PlayerController).get_owned_weapon_ids()
		rpc_request_box_interact.rpc_id(1, owned_ids)
		return {"success": true, "mode": "pending_rpc"}

	# Single-player direct path
	if state == BoxState.ROLLING or state == BoxState.TEDDY_BEAR or state == BoxState.RELOCATING:
		AudioManager.play_ui_error()
		return {"success": false, "reason": "BOX_BUSY"}

	if state == BoxState.READY_FOR_PICKUP:
		if _active_user != null and player != _active_user:
			AudioManager.play_ui_error()
			return {"success": false, "reason": "LOCKED_TO_OTHER_PLAYER"}
		return _claim_rolled_weapon(player)

	var eco: Node = get_node_or_null("/root/EconomyManager")
	if eco == null:
		return {"success": false, "reason": "NO_ECONOMY"}

	if not bool(eco.call("spend_points", ROLL_COST, "Mystery Box")):
		AudioManager.play_ui_error()
		return {"success": false, "reason": "INSUFFICIENT_POINTS", "cost": ROLL_COST}

	_begin_roll(player)
	return {"success": true, "mode": "roll_started", "cost": ROLL_COST}


@rpc("any_peer", "call_local", "reliable")
func rpc_request_box_interact(owned_weapon_ids: Array) -> void:
	if NetworkManager == null or not NetworkManager.is_host():
		return
	var sender_id: int = multiplayer.get_remote_sender_id()
	if sender_id <= 0:
		sender_id = 1

	if state == BoxState.ROLLING or state == BoxState.TEDDY_BEAR or state == BoxState.RELOCATING:
		rpc_box_error.rpc_id(sender_id)
		return

	if state == BoxState.READY_FOR_PICKUP:
		if _active_user_peer_id > 0 and sender_id != _active_user_peer_id:
			rpc_box_error.rpc_id(sender_id)
			return
		var claimed: StringName = rolled_weapon_id
		rpc_sync_box_claimed.rpc(sender_id, claimed)
		return

	# IDLE -> validate and deduct 950 PTS for sender_id only
	if not EconomyManager.spend_points_for_peer(sender_id, ROLL_COST, "Mystery Box"):
		rpc_box_error.rpc_id(sender_id)
		return

	var excluded: Array[StringName] = []
	for wid in owned_weapon_ids:
		excluded.append(StringName(wid))
	var chosen_id: StringName = WeaponCatalog.roll_mystery_box_weapon(_rng, excluded)
	rpc_sync_box_roll_started.rpc(sender_id, chosen_id)


@rpc("authority", "call_local", "reliable")
func rpc_box_error() -> void:
	AudioManager.play_ui_error()


@rpc("authority", "call_local", "reliable")
func rpc_sync_box_roll_started(roller_peer_id: int, chosen_weapon_id: StringName) -> void:
	_active_user_peer_id = roller_peer_id
	_active_user = _find_player_by_peer_id(roller_peer_id)
	state = BoxState.ROLLING
	_state_timer = ROLL_DURATION
	_cycle_timer = 0.0
	rolls_at_current_spot += 1
	rolled_weapon_id = chosen_weapon_id

	_show_cycle_weapon(_pick_random_cycle_weapon())
	if _display_pivot != null:
		_display_pivot.position = Vector3(0.0, 0.56, 0.0)
		_display_pivot.rotation = Vector3.ZERO
	AudioManager.play_mystery_box_jingle(global_position, true)
	_update_status_label()
	roll_started.emit(_active_user)


@rpc("authority", "call_local", "reliable")
func rpc_sync_box_revealed(chosen_weapon_id: StringName) -> void:
	rolled_weapon_id = chosen_weapon_id
	state = BoxState.READY_FOR_PICKUP
	_state_timer = CLAIM_DURATION
	_show_cycle_weapon(rolled_weapon_id)
	if _display_pivot != null:
		_display_pivot.position.y = 1.66
	AudioManager.play_mystery_box_reveal(global_position, true)
	_update_status_label()
	weapon_revealed.emit(
		rolled_weapon_id,
		WeaponCatalog.get_weapon_name(rolled_weapon_id),
		WeaponCatalog.is_wonder_weapon_id(rolled_weapon_id)
	)


@rpc("authority", "call_local", "reliable")
func rpc_sync_box_claimed(claimer_peer_id: int, claimed_id: StringName) -> void:
	var wname: String = WeaponCatalog.get_weapon_name(claimed_id)
	var claimer: PlayerController = _find_player_by_peer_id(claimer_peer_id)
	if NetworkManager != null and claimer_peer_id == NetworkManager.get_local_peer_id() and claimer != null:
		claimer.give_weapon(WeaponCatalog.create_weapon(claimed_id), true)
		AudioManager.play_purchase_confirm()
	_reset_to_idle()
	weapon_claimed.emit(claimed_id, wname, claimer)


@rpc("authority", "call_local", "reliable")
func rpc_sync_box_expired(expired_id: StringName) -> void:
	_reset_to_idle()
	roll_expired.emit(expired_id)


@rpc("authority", "call_local", "reliable")
func rpc_sync_box_teddy(target_spawn_index: int) -> void:
	state = BoxState.TEDDY_BEAR
	_state_timer = TEDDY_LAUGH_DURATION
	rolled_weapon_id = &""
	_pending_spawn_index = target_spawn_index
	_show_teddy_bear()
	AudioManager.play_teddy_laugh(global_position, true)
	_update_status_label()
	var target_pos: Vector3 = _spawn_points[_pending_spawn_index].origin if (_pending_spawn_index >= 0 and _pending_spawn_index < _spawn_points.size()) else global_position
	teddy_bear_triggered.emit(global_position, target_pos)


@rpc("authority", "call_local", "reliable")
func rpc_sync_box_relocated(new_spawn_index: int) -> void:
	if new_spawn_index >= 0 and new_spawn_index < _spawn_points.size():
		_current_spawn_index = new_spawn_index
		global_transform = _spawn_points[_current_spawn_index]
	_pending_spawn_index = -1
	rolls_at_current_spot = 0
	_reset_to_idle()
	box_relocated.emit(_current_spawn_index, global_position)


func _find_player_by_peer_id(pid: int) -> PlayerController:
	var tree: SceneTree = get_tree()
	if tree == null:
		return null
	for node in tree.get_nodes_in_group(&"players"):
		if node is PlayerController and (node as PlayerController).peer_id == pid:
			return node as PlayerController
	return null


func _process(delta: float) -> void:
	_anim_time += delta
	_update_lid_and_glow(delta)

	match state:
		BoxState.ROLLING:
			_process_rolling(delta)
		BoxState.READY_FOR_PICKUP:
			_process_ready_for_pickup(delta)
		BoxState.TEDDY_BEAR:
			_process_teddy_bear(delta)
		BoxState.RELOCATING:
			_process_relocating(delta)


func _begin_roll(user: Node) -> void:
	_active_user = user
	state = BoxState.ROLLING
	_state_timer = ROLL_DURATION
	_cycle_timer = 0.0
	rolls_at_current_spot += 1

	# Determine final roll outcome upfront (excluding weapons the user already owns)
	var excluded: Array[StringName] = []
	if user is PlayerController:
		excluded = (user as PlayerController).get_owned_weapon_ids()
	rolled_weapon_id = WeaponCatalog.roll_mystery_box_weapon(_rng, excluded)

	_show_cycle_weapon(_pick_random_cycle_weapon())
	if _display_pivot != null:
		_display_pivot.position = Vector3(0.0, 0.56, 0.0)
		_display_pivot.rotation = Vector3.ZERO

	AudioManager.play_mystery_box_jingle(global_position, true)
	_update_status_label()
	roll_started.emit(user)


func _process_rolling(delta: float) -> void:
	_state_timer -= delta
	var progress: float = clampf(1.0 - (_state_timer / ROLL_DURATION), 0.0, 1.0)
	var eased: float = 1.0 - pow(1.0 - progress, 2.2)

	if _display_pivot != null:
		_display_pivot.position.y = lerpf(0.56, 1.66, eased)
		_display_pivot.rotation.y += delta * lerpf(5.2, 1.6, progress)

	_cycle_timer -= delta
	if _cycle_timer <= 0.0 and _state_timer > 0.12:
		# Decelerate cycling speed toward the end of the 4-second roll
		_cycle_timer = lerpf(0.085, 0.28, progress * progress)
		_show_cycle_weapon(_pick_random_cycle_weapon())

	if _state_timer <= 0.0:
		if NetworkManager != null and NetworkManager.is_multiplayer_active():
			if NetworkManager.is_host():
				_finish_roll_cycle_host_mp()
		else:
			_finish_roll_cycle()


func _finish_roll_cycle_host_mp() -> void:
	var can_move: bool = _spawn_points.size() >= 2
	var teddy_chance: float = 0.0
	if can_move and rolls_at_current_spot >= TEDDY_MIN_ROLLS:
		teddy_chance = minf(TEDDY_BASE_CHANCE + float(rolls_at_current_spot - TEDDY_MIN_ROLLS) * 0.04, 0.35)
	var trigger_teddy: bool = force_teddy_next_roll or (can_move and _rng.randf() < teddy_chance)
	force_teddy_next_roll = false

	if trigger_teddy:
		var target_idx: int = _current_spawn_index
		if _spawn_points.size() >= 2:
			var candidates: Array[int] = []
			for i in range(_spawn_points.size()):
				if i != _current_spawn_index:
					candidates.append(i)
			target_idx = candidates[_rng.randi() % candidates.size()]
		rpc_sync_box_teddy.rpc(target_idx)
		return

	rpc_sync_box_revealed.rpc(rolled_weapon_id)


func _finish_roll_cycle() -> void:
	# Evaluate Teddy Bear trigger (small chance after 4+ rolls when alternate spawn points exist)
	var can_move: bool = _spawn_points.size() >= 2
	var teddy_chance: float = 0.0
	if can_move and rolls_at_current_spot >= TEDDY_MIN_ROLLS:
		teddy_chance = minf(TEDDY_BASE_CHANCE + float(rolls_at_current_spot - TEDDY_MIN_ROLLS) * 0.04, 0.35)

	var trigger_teddy: bool = force_teddy_next_roll or (can_move and _rng.randf() < teddy_chance)
	force_teddy_next_roll = false

	if trigger_teddy:
		_enter_teddy_bear_state()
		return

	state = BoxState.READY_FOR_PICKUP
	_state_timer = CLAIM_DURATION
	_show_cycle_weapon(rolled_weapon_id)
	if _display_pivot != null:
		_display_pivot.position.y = 1.66

	AudioManager.play_mystery_box_reveal(global_position, true)
	_update_status_label()
	weapon_revealed.emit(
		rolled_weapon_id,
		WeaponCatalog.get_weapon_name(rolled_weapon_id),
		WeaponCatalog.is_wonder_weapon_id(rolled_weapon_id)
	)


func _process_ready_for_pickup(delta: float) -> void:
	_state_timer -= delta
	if _display_pivot != null:
		var sink_y: float = 1.66
		if _state_timer < 2.8:
			var sink_u: float = 1.0 - clampf(_state_timer / 2.8, 0.0, 1.0)
			sink_y = lerpf(1.66, 0.62, sink_u)
		_display_pivot.position.y = sink_y + sin(_anim_time * 3.4) * 0.05
		_display_pivot.rotation.y += delta * 1.45

	if _state_timer <= 0.0:
		var expired_id: StringName = rolled_weapon_id
		if NetworkManager != null and NetworkManager.is_multiplayer_active():
			if NetworkManager.is_host():
				rpc_sync_box_expired.rpc(expired_id)
		else:
			_reset_to_idle()
			roll_expired.emit(expired_id)


func _claim_rolled_weapon(player: Node) -> Dictionary:
	var claimed_id: StringName = rolled_weapon_id
	var wname: String = WeaponCatalog.get_weapon_name(claimed_id)
	var is_wonder: bool = WeaponCatalog.is_wonder_weapon_id(claimed_id)

	if player is PlayerController:
		var new_weapon: WeaponBase = WeaponCatalog.create_weapon(claimed_id)
		(player as PlayerController).give_weapon(new_weapon, true)

	AudioManager.play_purchase_confirm()
	_reset_to_idle()
	weapon_claimed.emit(claimed_id, wname, player)
	return {
		"success": true,
		"mode": "weapon_claimed",
		"weapon_id": claimed_id,
		"weapon_name": wname,
		"is_wonder": is_wonder,
	}


func _enter_teddy_bear_state() -> void:
	state = BoxState.TEDDY_BEAR
	_state_timer = TEDDY_LAUGH_DURATION
	rolled_weapon_id = &""
	_show_teddy_bear()
	AudioManager.play_teddy_laugh(global_position, true)
	_update_status_label()

	# Pick a distinct target spawn point
	_pending_spawn_index = _current_spawn_index
	if _spawn_points.size() >= 2:
		var candidates: Array[int] = []
		for i in range(_spawn_points.size()):
			if i != _current_spawn_index:
				candidates.append(i)
		_pending_spawn_index = candidates[_rng.randi() % candidates.size()]

	var target_pos: Vector3 = _spawn_points[_pending_spawn_index].origin if (_pending_spawn_index >= 0 and _pending_spawn_index < _spawn_points.size()) else global_position
	teddy_bear_triggered.emit(global_position, target_pos)


func _process_teddy_bear(delta: float) -> void:
	_state_timer -= delta
	if _display_pivot != null:
		var u: float = clampf(1.0 - (_state_timer / TEDDY_LAUGH_DURATION), 0.0, 1.0)
		_display_pivot.position.y = lerpf(1.45, 2.85, u * u) + absf(sin(_anim_time * 12.0)) * 0.14
		_display_pivot.rotation.y += delta * 6.5

	if _state_timer <= 0.0:
		state = BoxState.RELOCATING
		_state_timer = RELOCATE_DURATION
		_clear_display_mesh()
		_update_status_label()


func _process_relocating(delta: float) -> void:
	_state_timer -= delta
	if _state_timer <= 0.0:
		if NetworkManager != null and NetworkManager.is_multiplayer_active():
			if NetworkManager.is_host():
				rpc_sync_box_relocated.rpc(_pending_spawn_index)
		else:
			if _pending_spawn_index >= 0 and _pending_spawn_index < _spawn_points.size():
				_current_spawn_index = _pending_spawn_index
				global_transform = _spawn_points[_current_spawn_index]
			_pending_spawn_index = -1
			rolls_at_current_spot = 0
			_reset_to_idle()
			box_relocated.emit(_current_spawn_index, global_position)


func _reset_to_idle() -> void:
	state = BoxState.IDLE
	_active_user = null
	_active_user_peer_id = -1
	rolled_weapon_id = &""
	_state_timer = 0.0
	_clear_display_mesh()
	_update_status_label()


func _pick_random_cycle_weapon() -> StringName:
	if _cycle_pool.is_empty():
		return &"galil_rifle"
	return _cycle_pool[_rng.randi() % _cycle_pool.size()]


func _show_cycle_weapon(weapon_id: StringName) -> void:
	_clear_display_mesh()
	if _display_pivot == null:
		return
	_current_display_mesh = WeaponCatalog.build_display_mesh(weapon_id, 0, &"")
	_display_pivot.add_child(_current_display_mesh)


func _show_teddy_bear() -> void:
	_clear_display_mesh()
	if _display_pivot == null:
		return
	_current_display_mesh = _build_teddy_bear_mesh()
	_display_pivot.add_child(_current_display_mesh)


func _clear_display_mesh() -> void:
	if _current_display_mesh != null and is_instance_valid(_current_display_mesh):
		_current_display_mesh.queue_free()
		_current_display_mesh = null


func _update_lid_and_glow(delta: float) -> void:
	var target_lid: float = -96.0 if (state == BoxState.ROLLING or state == BoxState.READY_FOR_PICKUP or state == BoxState.TEDDY_BEAR) else 0.0
	_lid_angle_deg = move_toward(_lid_angle_deg, target_lid, delta * 260.0)
	if _lid_pivot != null:
		_lid_pivot.rotation_degrees.x = _lid_angle_deg

	if _inner_light != null:
		if state == BoxState.TEDDY_BEAR:
			_inner_light.light_color = Color(1.0, 0.24, 0.22)
			_inner_light.light_energy = 4.6 + sin(_anim_time * 18.0) * 1.6
		elif state == BoxState.ROLLING or state == BoxState.READY_FOR_PICKUP:
			var is_wonder: bool = (state == BoxState.READY_FOR_PICKUP and WeaponCatalog.is_wonder_weapon_id(rolled_weapon_id))
			_inner_light.light_color = Color(0.28, 1.0, 0.62) if is_wonder else Color(0.26, 0.80, 1.0)
			_inner_light.light_energy = 4.2 + sin(_anim_time * 7.5) * 0.8
		else:
			_inner_light.light_color = Color(0.22, 0.72, 1.0)
			_inner_light.light_energy = 1.8 + sin(_anim_time * 2.4) * 0.45

	if _sky_beam_mat != null:
		if state == BoxState.TEDDY_BEAR:
			_sky_beam_mat.albedo_color = Color(1.0, 0.26, 0.22, 0.24)
		elif state == BoxState.ROLLING or state == BoxState.READY_FOR_PICKUP:
			_sky_beam_mat.albedo_color = Color(0.28, 0.86, 1.0, 0.24)
		else:
			_sky_beam_mat.albedo_color = Color(0.22, 0.74, 1.0, 0.13)


func _update_status_label() -> void:
	if _status_label == null:
		return
	match state:
		BoxState.IDLE:
			_status_label.text = "MYSTERY BOX\n[950 PTS]"
			_status_label.modulate = Color(0.45, 0.88, 1.0)
		BoxState.ROLLING:
			_status_label.text = "MYSTERY BOX\nCYCLING..."
			_status_label.modulate = Color(0.65, 0.94, 1.0)
		BoxState.READY_FOR_PICKUP:
			var wname: String = WeaponCatalog.get_weapon_name(rolled_weapon_id).to_upper()
			_status_label.text = "CLAIM: %s\n[PRESS F]" % wname
			_status_label.modulate = Color(0.35, 1.0, 0.62) if WeaponCatalog.is_wonder_weapon_id(rolled_weapon_id) else Color(1.0, 0.90, 0.36)
		BoxState.TEDDY_BEAR:
			_status_label.text = "BYE BYE!"
			_status_label.modulate = Color(1.0, 0.32, 0.26)
		BoxState.RELOCATING:
			_status_label.text = "RELOCATING..."
			_status_label.modulate = Color(0.60, 0.82, 1.0)


func _build_box_mesh() -> void:
	var mat_wood := GrimeMaterials.shared(
		"mbox_wood",
		func() -> Material:
			return GrimeMaterials.leather(Color(0.21, 0.125, 0.075), 0.68)
	)
	var mat_wood_dark := GrimeMaterials.shared(
		"mbox_wood_dark",
		func() -> Material:
			return GrimeMaterials.leather(Color(0.14, 0.085, 0.052), 0.78)
	)
	var mat_iron := GrimeMaterials.shared(
		"mbox_iron",
		func() -> Material:
			return GrimeMaterials.rusted_metal(Color(0.20, 0.21, 0.22), 0.62, 0.82, GrimeMaterials.Space.OBJECT, 2.5)
	)
	var mat_brass := GrimeMaterials.shared(
		"mbox_brass",
		func() -> Material:
			return GrimeMaterials.painted_metal(Color(0.62, 0.46, 0.16), 0.35, 0.58, GrimeMaterials.Space.OBJECT, 2.8)
	)
	var mat_blue_glow := GrimeMaterials.shared(
		"mbox_blue_glow",
		func() -> Material:
			return GrimeMaterials.emissive_sign(Color(0.20, 0.78, 1.0), 3.0, 0.18, 11.7, Color(0.05, 0.14, 0.22))
	)

	# Solid chest base collider (Layer 1: World) — kept intact for gameplay & navmesh
	MeshBuilder.add_static_box(
		self, "ChestCollisionBase",
		Vector3(2.05, 0.76, 0.92), mat_wood_dark,
		Vector3(0.0, 0.38, 0.0), Vector3.ZERO, 1
	)

	var chest_vis := Node3D.new()
	chest_vis.name = "ChestVisuals"
	add_child(chest_vis)

	# Heavy rusted base plinth + horizontal plank siding along front/back/ends
	MeshBuilder.add_mesh_part(chest_vis, "BasePlinth", _mbox_box(Vector3(2.16, 0.12, 1.02)), mat_iron, Vector3(0.0, 0.06, 0.0))
	for py in [0.22, 0.42, 0.62]:
		MeshBuilder.add_mesh_part(chest_vis, "FrontPlank_%d" % int(py * 100), _mbox_box(Vector3(1.98, 0.17, 0.04)), mat_wood, Vector3(0.0, py, 0.465))
		MeshBuilder.add_mesh_part(chest_vis, "BackPlank_%d" % int(py * 100), _mbox_box(Vector3(1.98, 0.17, 0.04)), mat_wood, Vector3(0.0, py, -0.465))
	for side_x in [-1.025, 1.025]:
		for py in [0.22, 0.42, 0.62]:
			MeshBuilder.add_mesh_part(chest_vis, "SidePlank", _mbox_box(Vector3(0.04, 0.17, 0.88)), mat_wood, Vector3(side_x, py, 0.0))

	# Rusted iron corner brackets, vertical reinforcement straps & rivet studs
	for sx in [-0.98, 0.98]:
		MeshBuilder.add_mesh_part(chest_vis, "CornerStrap_%d" % int(sx * 10), _mbox_box(Vector3(0.14, 0.74, 0.98)), mat_iron, Vector3(sx, 0.39, 0.0))
		for sz in [-0.47, 0.47]:
			MeshBuilder.add_mesh_part(chest_vis, "CornerBracket", _mbox_box(Vector3(0.18, 0.12, 0.07)), mat_iron, Vector3(sx, 0.14, sz))
			MeshBuilder.add_mesh_part(chest_vis, "CornerBracketTop", _mbox_box(Vector3(0.18, 0.10, 0.07)), mat_iron, Vector3(sx, 0.72, sz))
			MeshBuilder.add_mesh_part(chest_vis, "Rivet", _mbox_box(Vector3(0.03, 0.03, 0.03)), mat_brass, Vector3(sx, 0.42, sz + (0.025 if sz > 0 else -0.025)))
	# Center iron belly band
	MeshBuilder.add_mesh_part(chest_vis, "CenterIronBand", _mbox_box(Vector3(0.10, 0.72, 0.96)), mat_iron, Vector3(0.0, 0.38, 0.0))

	# Eerie glowing cyan interior bed + glowing seam slits along front & sides
	MeshBuilder.add_mesh_part(chest_vis, "GlowingInterior", _mbox_box(Vector3(1.86, 0.06, 0.76)), mat_blue_glow, Vector3(0.0, 0.75, 0.0), Vector3.ZERO, false)
	MeshBuilder.add_mesh_part(chest_vis, "FrontGlowSlit", _mbox_box(Vector3(1.64, 0.032, 0.03)), mat_blue_glow, Vector3(0.0, 0.74, 0.475), Vector3.ZERO, false)
	MeshBuilder.add_mesh_part(chest_vis, "FrontLowerSlit", _mbox_box(Vector3(1.52, 0.04, 0.03)), mat_blue_glow, Vector3(0.0, 0.32, 0.48), Vector3.ZERO, false)
	for sx in [-0.98, 0.98]:
		MeshBuilder.add_mesh_part(chest_vis, "BlueCornerSlit_%d" % int(sx * 10), _mbox_box(Vector3(0.045, 0.54, 1.00)), mat_blue_glow, Vector3(sx, 0.40, 0.0), Vector3.ZERO, false)

	# Heavy front latch, padlock hasp & stenciled brass emblem
	MeshBuilder.add_mesh_part(chest_vis, "LatchPlate", _mbox_box(Vector3(0.28, 0.26, 0.05)), mat_iron, Vector3(0.0, 0.62, 0.49))
	MeshBuilder.add_mesh_part(chest_vis, "LatchHasp", _mbox_box(Vector3(0.12, 0.16, 0.05)), mat_brass, Vector3(0.0, 0.64, 0.515))
	MeshBuilder.add_mesh_part(chest_vis, "PadlockBody", _mbox_box(Vector3(0.09, 0.10, 0.04)), mat_brass, Vector3(0.0, 0.51, 0.525))

	# Hinged Lid Pivot mounted on back top edge (z = -0.46, y = 0.76)
	_lid_pivot = Node3D.new()
	_lid_pivot.name = "LidPivot"
	_lid_pivot.position = Vector3(0.0, 0.76, -0.46)
	chest_vis.add_child(_lid_pivot)

	MeshBuilder.add_mesh_part(_lid_pivot, "LidBody", _mbox_box(Vector3(2.08, 0.16, 0.94)), mat_wood, Vector3(0.0, 0.08, 0.46))
	MeshBuilder.add_mesh_part(_lid_pivot, "LidPlankCap", _mbox_box(Vector3(1.92, 0.05, 0.78)), mat_wood_dark, Vector3(0.0, 0.175, 0.46))
	MeshBuilder.add_mesh_part(_lid_pivot, "LidIronRim", _mbox_box(Vector3(2.14, 0.06, 0.98)), mat_iron, Vector3(0.0, 0.03, 0.46))
	for hx in [-0.62, 0.62]:
		MeshBuilder.add_mesh_part(_lid_pivot, "LidStrap", _mbox_box(Vector3(0.12, 0.21, 0.97)), mat_iron, Vector3(hx, 0.09, 0.46))
		# Rear mechanical hinge barrel
		var hinge := CylinderMesh.new()
		hinge.top_radius = 0.042
		hinge.bottom_radius = 0.042
		hinge.height = 0.18
		hinge.radial_segments = 10
		MeshBuilder.add_mesh_part(_lid_pivot, "RearHinge", hinge, mat_iron, Vector3(hx, 0.0, -0.02), Vector3(0.0, 0.0, 90.0))
	MeshBuilder.add_mesh_part(_lid_pivot, "LidGlowBarL", _mbox_box(Vector3(0.48, 0.03, 0.10)), mat_blue_glow, Vector3(-0.34, 0.195, 0.46), Vector3.ZERO, false)
	MeshBuilder.add_mesh_part(_lid_pivot, "LidGlowBarR", _mbox_box(Vector3(0.48, 0.03, 0.10)), mat_blue_glow, Vector3(0.34, 0.195, 0.46), Vector3.ZERO, false)
	MeshBuilder.add_mesh_part(_lid_pivot, "LidGoldCenter", _mbox_box(Vector3(0.20, 0.05, 0.20)), mat_brass, Vector3(0.0, 0.20, 0.46))

	# Floating display weapon pivot
	_display_pivot = Node3D.new()
	_display_pivot.name = "FloatingWeaponPivot"
	_display_pivot.position = Vector3(0.0, 0.60, 0.0)
	add_child(_display_pivot)

	# Inner glowing cyan-blue Mystery Box light
	_inner_light = OmniLight3D.new()
	_inner_light.name = "MysteryGlowLight"
	_inner_light.position = Vector3(0.0, 1.35, 0.0)
	_inner_light.light_color = Color(0.22, 0.74, 1.0)
	_inner_light.light_energy = 2.0
	_inner_light.omni_range = 12.5
	_inner_light.omni_attenuation = 1.3
	_inner_light.light_volumetric_fog_energy = 1.5
	_inner_light.shadow_enabled = false
	add_child(_inner_light)

	# Tall vertical translucent blue Sky Beam so the box can always be spotted across the district
	_sky_beam = MeshInstance3D.new()
	_sky_beam.name = "MysterySkyBeam"
	_sky_beam.mesh = MeshBuilder.create_faceted_cylinder(0.26, 0.42, 34.0, 8)
	_sky_beam.position = Vector3(0.0, 17.6, 0.0)
	_sky_beam.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_sky_beam_mat = MeshBuilder.create_unshaded_material(Color(0.22, 0.74, 1.0), 0.14)
	_sky_beam.material_override = _sky_beam_mat
	add_child(_sky_beam)

	# Billboarded 3D status label above the box
	_status_label = Label3D.new()
	_status_label.name = "BoxStatusLabel"
	_status_label.position = Vector3(0.0, 2.35, 0.0)
	_status_label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	_status_label.pixel_size = 0.0062
	_status_label.font_size = 38
	_status_label.outline_size = 10
	_status_label.outline_modulate = Color(0.03, 0.05, 0.09)
	add_child(_status_label)


func _build_teddy_bear_mesh() -> Node3D:
	var bear := Node3D.new()
	bear.name = "TeddyBear"
	var mat_fur := GrimeMaterials.shared(
		"teddy_fur",
		func() -> Material:
			return GrimeMaterials.leather(Color(0.36, 0.21, 0.12), 0.58)
	)
	var mat_snout := GrimeMaterials.shared(
		"teddy_snout",
		func() -> Material:
			return GrimeMaterials.leather(Color(0.54, 0.39, 0.26), 0.45)
	)
	var mat_bow := GrimeMaterials.shared(
		"teddy_bow",
		func() -> Material:
			return GrimeMaterials.ragged_cloth(Color(0.55, 0.08, 0.09), 0.45, 0.0, -1.0, 1.0, 2.0, 0.1)
	)
	var mat_eye := GrimeMaterials.shared(
		"teddy_eye",
		func() -> Material:
			return GrimeMaterials.glow(Color(1.0, 0.14, 0.08), 4.5, true)
	)
	var mat_nose := GrimeMaterials.shared(
		"teddy_nose",
		func() -> Material:
			return GrimeMaterials.leather(Color(0.06, 0.05, 0.05), 0.3)
	)

	var torso := SphereMesh.new()
	torso.radius = 0.17
	torso.height = 0.38
	torso.radial_segments = 12
	torso.rings = 8
	MeshBuilder.add_mesh_part(bear, "Torso", torso, mat_fur, Vector3(0.0, 0.0, 0.0))

	var head := SphereMesh.new()
	head.radius = 0.18
	head.height = 0.34
	head.radial_segments = 14
	head.rings = 8
	MeshBuilder.add_mesh_part(bear, "Head", head, mat_fur, Vector3(0.0, 0.31, 0.0))

	var ear := SphereMesh.new()
	ear.radius = 0.065
	ear.height = 0.12
	ear.radial_segments = 10
	ear.rings = 6
	MeshBuilder.add_mesh_part(bear, "EarL", ear, mat_fur, Vector3(-0.145, 0.45, 0.0))
	MeshBuilder.add_mesh_part(bear, "EarR", ear, mat_fur, Vector3(0.145, 0.45, 0.0))

	var snout := SphereMesh.new()
	snout.radius = 0.075
	snout.height = 0.12
	snout.radial_segments = 10
	snout.rings = 6
	MeshBuilder.add_mesh_part(bear, "Snout", snout, mat_snout, Vector3(0.0, 0.275, 0.145))

	var nose := SphereMesh.new()
	nose.radius = 0.025
	nose.height = 0.04
	nose.radial_segments = 8
	nose.rings = 5
	MeshBuilder.add_mesh_part(bear, "Nose", nose, mat_nose, Vector3(0.0, 0.295, 0.205))

	var eye := SphereMesh.new()
	eye.radius = 0.024
	eye.height = 0.048
	eye.radial_segments = 8
	eye.rings = 5
	MeshBuilder.add_mesh_part(bear, "EyeL", eye, mat_eye, Vector3(-0.068, 0.345, 0.152), Vector3.ZERO, false)
	MeshBuilder.add_mesh_part(bear, "EyeR", eye, mat_eye, Vector3(0.068, 0.345, 0.152), Vector3.ZERO, false)

	MeshBuilder.add_mesh_part(bear, "BowtieL", _mbox_box(Vector3(0.08, 0.055, 0.04)), mat_bow, Vector3(-0.045, 0.16, 0.13), Vector3(0.0, 0.0, 14.0))
	MeshBuilder.add_mesh_part(bear, "BowtieR", _mbox_box(Vector3(0.08, 0.055, 0.04)), mat_bow, Vector3(0.045, 0.16, 0.13), Vector3(0.0, 0.0, -14.0))
	MeshBuilder.add_mesh_part(bear, "BowtieKnot", _mbox_box(Vector3(0.036, 0.04, 0.048)), mat_bow, Vector3(0.0, 0.16, 0.135))

	var limb := CapsuleMesh.new()
	limb.radius = 0.055
	limb.height = 0.24
	limb.radial_segments = 10
	MeshBuilder.add_mesh_part(bear, "ArmL", limb, mat_fur, Vector3(-0.20, 0.04, 0.05), Vector3(-25.0, 0.0, 24.0))
	MeshBuilder.add_mesh_part(bear, "ArmR", limb, mat_fur, Vector3(0.20, 0.04, 0.05), Vector3(-25.0, 0.0, -24.0))
	MeshBuilder.add_mesh_part(bear, "LegL", limb, mat_fur, Vector3(-0.10, -0.20, 0.08), Vector3(-68.0, 0.0, 0.0))
	MeshBuilder.add_mesh_part(bear, "LegR", limb, mat_fur, Vector3(0.10, -0.20, 0.08), Vector3(-68.0, 0.0, 0.0))
	return bear


static func _mbox_box(sz: Vector3) -> BoxMesh:
	var b := BoxMesh.new()
	b.size = sz
	return b
