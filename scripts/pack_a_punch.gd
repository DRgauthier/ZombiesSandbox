class_name PackAPunch
extends Node3D

## Milestone 4 Pack-a-Punch Machine.
## Interactive upgrade kiosk placed in a high-risk area of the procedural district.
## Tier 1 (5,000 pts): Takes the player's equipped weapon, runs a 3-second mechanical forge
## with spinning rollers, gears, particle sparks & SFX, and returns it with ~2x base damage,
## increased mag & reserve capacity, Pack-a-Punch camo shader, muzzle flash tint, & enhanced name.
## Re-Pack Tier (2,500 pts): Applies random elemental ammo mod (Fire/Burn, Shock/Stun, or Cryo/Slow).

signal upgrade_started(weapon_name: String, is_repack: bool, cost: int)
signal upgrade_completed(weapon_name: String, is_repack: bool, elemental_mod: StringName)
signal weapon_claimed(weapon: WeaponBase, user: Node)
signal upgrade_expired(weapon_name: String)

enum MachineState {
	IDLE,
	PROCESSING,
	READY_FOR_PICKUP,
}

const BASE_UPGRADE_COST: int = 5000
const REPACK_COST: int = 2500
const PROCESS_DURATION: float = 3.0
const CLAIM_TIMEOUT: float = 18.0
const INTERACT_RADIUS: float = 3.3

var state: MachineState = MachineState.IDLE
var _active_user: Node = null
var _active_user_peer_id: int = -1
var _stored_weapon: WeaponBase = null
var _stored_weapon_id: StringName = &""
var _stored_pap_tier: int = 0
var _stored_elemental_mod: StringName = &""
var _is_repack: bool = false
var _state_timer: float = 0.0
var _spark_timer: float = 0.0
var _anim_time: float = 0.0
var _rng := RandomNumberGenerator.new()

# Visual references
var _weapon_slot_pivot: Node3D
var _slot_display_mesh: Node3D
var _roller_top: Node3D
var _roller_bottom: Node3D
var _gear_left: Node3D
var _gear_right: Node3D
var _slot_light: OmniLight3D
var _marquee_label: Label3D
var _status_label: Label3D
var _spark_container: Node3D


func _ready() -> void:
	add_to_group(&"pack_a_punch")
	_rng.randomize()
	_build_kiosk_mesh()
	_update_status_label()


func _exit_tree() -> void:
	if _stored_weapon != null and is_instance_valid(_stored_weapon) and not _stored_weapon.is_inside_tree():
		_stored_weapon.free()
		_stored_weapon = null


func is_player_in_range(player_pos: Vector3) -> bool:
	var flat_dist: float = Vector2(player_pos.x - global_position.x, player_pos.z - global_position.z).length()
	return flat_dist <= INTERACT_RADIUS and absf(player_pos.y - global_position.y) < 2.8


func get_stored_weapon() -> WeaponBase:
	return _stored_weapon


func get_interaction_prompt(player: PlayerController) -> String:
	match state:
		MachineState.IDLE:
			if player == null:
				return "Pack-a-Punch [Cost: %d]" % BASE_UPGRADE_COST
			var w: WeaponBase = player.get_current_weapon()
			if w == null or not is_instance_valid(w):
				return "Equip a weapon to use Pack-a-Punch"
			if w.pack_a_punch_tier <= 0:
				return "Press [F] to Pack-a-Punch %s [Cost: %d]" % [w.display_name, BASE_UPGRADE_COST]
			return "Press [F] to Re-Pack %s (Elemental Ammo) [Cost: %d]" % [w.display_name, REPACK_COST]
		MachineState.PROCESSING:
			return "Pack-a-Punch forging... (%.1fs)" % maxf(_state_timer, 0.0)
		MachineState.READY_FOR_PICKUP:
			var p_id: int = player.peer_id if player != null else 1
			if (_active_user != null and player != _active_user) or (_active_user_peer_id > 0 and p_id != _active_user_peer_id):
				return "Pack-a-Punch reserved..."
			var wname: String = _get_stored_display_name()
			var secs: int = maxi(1, int(ceil(_state_timer)))
			return "Press [F] to take %s (%ds)" % [wname, secs]
	return ""


func _get_stored_display_name() -> String:
	if _stored_weapon != null and is_instance_valid(_stored_weapon):
		return _stored_weapon.get_hud_display_name()
	if _stored_weapon_id != &"":
		var base_n: String = WeaponCatalog.get_weapon_name(_stored_weapon_id)
		if _stored_elemental_mod != &"":
			return "%s [%s]" % [base_n, WeaponBase.get_elemental_label(_stored_elemental_mod)]
		return "%s (PaP)" % base_n
	return "UPGRADED WEAPON"


func interact(player: PlayerController) -> Dictionary:
	if player == null or not is_instance_valid(player):
		return {"success": false, "reason": "NO_PLAYER"}

	if NetworkManager != null and NetworkManager.is_multiplayer_active():
		var eq: WeaponBase = player.get_current_weapon()
		var wid: StringName = eq.weapon_id if (eq != null and is_instance_valid(eq)) else &""
		var tier: int = eq.pack_a_punch_tier if (eq != null and is_instance_valid(eq)) else 0
		var elem: StringName = eq.elemental_mod if (eq != null and is_instance_valid(eq)) else &""
		rpc_request_pap_interact.rpc_id(1, wid, tier, elem)
		return {"success": true, "mode": "pending_rpc"}

	# Single-player direct path
	if state == MachineState.PROCESSING:
		AudioManager.play_ui_error()
		return {"success": false, "reason": "MACHINE_BUSY"}

	if state == MachineState.READY_FOR_PICKUP:
		if _active_user != null and player != _active_user:
			AudioManager.play_ui_error()
			return {"success": false, "reason": "LOCKED_TO_OTHER_PLAYER"}
		return _claim_upgraded_weapon(player)

	var equipped: WeaponBase = player.get_current_weapon()
	if equipped == null or not is_instance_valid(equipped):
		AudioManager.play_ui_error()
		return {"success": false, "reason": "NO_WEAPON"}

	var is_repack: bool = equipped.pack_a_punch_tier >= 1
	var cost: int = REPACK_COST if is_repack else BASE_UPGRADE_COST
	var eco: Node = get_node_or_null("/root/EconomyManager")
	if eco == null:
		return {"success": false, "reason": "NO_ECONOMY"}

	var item_label: String = "Re-Pack %s" % equipped.display_name if is_repack else "Pack-a-Punch %s" % equipped.display_name
	if not bool(eco.call("spend_points", cost, item_label)):
		AudioManager.play_ui_error()
		return {"success": false, "reason": "INSUFFICIENT_POINTS", "cost": cost}

	var taken_weapon: WeaponBase = player.take_equipped_weapon_for_upgrade()
	if taken_weapon == null:
		eco.call("add_points", cost, "REFUND")
		return {"success": false, "reason": "DETACH_FAILED"}

	_active_user = player
	_active_user_peer_id = player.peer_id
	_stored_weapon = taken_weapon
	_stored_weapon_id = taken_weapon.weapon_id
	_stored_pap_tier = taken_weapon.pack_a_punch_tier
	_stored_elemental_mod = taken_weapon.elemental_mod
	_is_repack = is_repack
	state = MachineState.PROCESSING
	_state_timer = PROCESS_DURATION
	_spark_timer = 0.0

	_show_slot_display(taken_weapon.weapon_id, taken_weapon.pack_a_punch_tier, taken_weapon.elemental_mod)
	if _weapon_slot_pivot != null:
		_weapon_slot_pivot.position = Vector3(0.0, 1.32, 0.72)

	AudioManager.play_pap_process(global_position, true)
	_update_status_label()
	upgrade_started.emit(taken_weapon.display_name, _is_repack, cost)
	return {
		"success": true,
		"mode": "repack_started" if _is_repack else "upgrade_started",
		"cost": cost,
		"weapon_name": taken_weapon.display_name,
	}


@rpc("any_peer", "call_local", "reliable")
func rpc_request_pap_interact(weapon_id: StringName, pap_tier: int, elem_mod: StringName) -> void:
	if NetworkManager == null or not NetworkManager.is_host():
		return
	var sender_id: int = multiplayer.get_remote_sender_id()
	if sender_id <= 0:
		sender_id = 1

	if state == MachineState.PROCESSING:
		rpc_pap_error.rpc_id(sender_id)
		return

	if state == MachineState.READY_FOR_PICKUP:
		if _active_user_peer_id > 0 and sender_id != _active_user_peer_id:
			rpc_pap_error.rpc_id(sender_id)
			return
		rpc_sync_pap_claimed.rpc(sender_id, _stored_weapon_id, _stored_pap_tier, _stored_elemental_mod)
		return

	if weapon_id == &"":
		rpc_pap_error.rpc_id(sender_id)
		return

	var is_repack: bool = pap_tier >= 1
	var cost: int = REPACK_COST if is_repack else BASE_UPGRADE_COST
	var wname: String = WeaponCatalog.get_weapon_name(weapon_id)
	var item_label: String = ("Re-Pack %s" % wname) if is_repack else ("Pack-a-Punch %s" % wname)
	if not EconomyManager.spend_points_for_peer(sender_id, cost, item_label):
		rpc_pap_error.rpc_id(sender_id)
		return

	rpc_sync_pap_started.rpc(sender_id, weapon_id, pap_tier, elem_mod, is_repack, cost)


@rpc("authority", "call_local", "reliable")
func rpc_pap_error() -> void:
	AudioManager.play_ui_error()


@rpc("authority", "call_local", "reliable")
func rpc_sync_pap_started(
	user_peer_id: int,
	weapon_id: StringName,
	pap_tier: int,
	elem_mod: StringName,
	is_repack: bool,
	cost: int
) -> void:
	_active_user_peer_id = user_peer_id
	_active_user = _find_player_by_peer_id(user_peer_id)
	_stored_weapon_id = weapon_id
	_stored_pap_tier = pap_tier
	_stored_elemental_mod = elem_mod
	_is_repack = is_repack
	state = MachineState.PROCESSING
	_state_timer = PROCESS_DURATION
	_spark_timer = 0.0

	if NetworkManager != null and user_peer_id == NetworkManager.get_local_peer_id() and _active_user is PlayerController:
		_stored_weapon = (_active_user as PlayerController).take_equipped_weapon_for_upgrade()

	_show_slot_display(weapon_id, pap_tier, elem_mod)
	if _weapon_slot_pivot != null:
		_weapon_slot_pivot.position = Vector3(0.0, 1.32, 0.72)

	AudioManager.play_pap_process(global_position, true)
	_update_status_label()
	upgrade_started.emit(WeaponCatalog.get_weapon_name(weapon_id), is_repack, cost)


@rpc("authority", "call_local", "reliable")
func rpc_sync_pap_completed(
	weapon_id: StringName,
	new_pap_tier: int,
	new_elem: StringName,
	is_repack: bool
) -> void:
	_stored_weapon_id = weapon_id
	_stored_pap_tier = new_pap_tier
	_stored_elemental_mod = new_elem
	if _stored_weapon != null and is_instance_valid(_stored_weapon):
		if is_repack:
			_stored_weapon.apply_elemental_repack(new_elem)
		else:
			_stored_weapon.apply_pack_a_punch()
	state = MachineState.READY_FOR_PICKUP
	_state_timer = CLAIM_TIMEOUT
	_show_slot_display(_stored_weapon_id, _stored_pap_tier, _stored_elemental_mod)
	if _weapon_slot_pivot != null:
		_weapon_slot_pivot.position = Vector3(0.0, 1.34, 0.72)
	for _i in range(6):
		_spawn_forge_spark()
	AudioManager.play_pap_ready(global_position, true)
	_update_status_label()
	upgrade_completed.emit(_get_stored_display_name(), is_repack, _stored_elemental_mod)


@rpc("authority", "call_local", "reliable")
func rpc_sync_pap_claimed(claimer_peer_id: int, weapon_id: StringName, pap_tier: int, elem: StringName) -> void:
	var claimer: PlayerController = _find_player_by_peer_id(claimer_peer_id)
	var claimed_weapon: WeaponBase = null
	if NetworkManager != null and claimer_peer_id == NetworkManager.get_local_peer_id() and claimer != null:
		if _stored_weapon != null and is_instance_valid(_stored_weapon):
			claimed_weapon = _stored_weapon
			_stored_weapon = null
		else:
			claimed_weapon = WeaponCatalog.create_weapon(weapon_id)
			if pap_tier >= 1:
				claimed_weapon.apply_pack_a_punch()
			if elem != &"":
				claimed_weapon.apply_elemental_repack(elem)
		claimer.receive_upgraded_weapon(claimed_weapon)
		AudioManager.play_purchase_confirm()
	_reset_to_idle()
	weapon_claimed.emit(claimed_weapon, claimer)


@rpc("authority", "call_local", "reliable")
func rpc_sync_pap_expired(expired_name: String) -> void:
	if _stored_weapon != null and is_instance_valid(_stored_weapon) and not _stored_weapon.is_inside_tree():
		_stored_weapon.queue_free()
	_stored_weapon = null
	_reset_to_idle()
	upgrade_expired.emit(expired_name)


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
	_animate_mechanical_parts(delta)

	match state:
		MachineState.PROCESSING:
			_process_forging(delta)
		MachineState.READY_FOR_PICKUP:
			_process_ready(delta)


func _process_forging(delta: float) -> void:
	_state_timer -= delta
	var progress: float = clampf(1.0 - (_state_timer / PROCESS_DURATION), 0.0, 1.0)

	# Pull weapon into the glowing rollers, shake mechanically, then push forward at the end
	if _weapon_slot_pivot != null:
		var slot_z: float = 0.14
		if progress < 0.22:
			slot_z = lerpf(0.72, 0.14, progress / 0.22)
		elif progress > 0.85:
			slot_z = lerpf(0.14, 0.68, (progress - 0.85) / 0.15)
		var jitter_x: float = sin(_anim_time * 54.0) * 0.018
		_weapon_slot_pivot.position = Vector3(jitter_x, 1.32, slot_z)

	# Emit glowing forge particle sparks continuously during processing
	_spark_timer -= delta
	if _spark_timer <= 0.0:
		_spark_timer = 0.065
		_spawn_forge_spark()

	if _state_timer <= 0.0:
		if NetworkManager != null and NetworkManager.is_multiplayer_active():
			if NetworkManager.is_host():
				var next_tier: int = maxi(_stored_pap_tier + 1, 2) if _is_repack else 1
				var next_elem: StringName = _stored_elemental_mod
				if _is_repack:
					var candidates: Array[StringName] = []
					for elem in WeaponBase.ELEMENTAL_MODS:
						if elem != _stored_elemental_mod:
							candidates.append(elem)
					if candidates.is_empty():
						candidates = WeaponBase.ELEMENTAL_MODS.duplicate()
					next_elem = candidates[_rng.randi() % candidates.size()]
				rpc_sync_pap_completed.rpc(_stored_weapon_id, next_tier, next_elem, _is_repack)
		else:
			_complete_upgrade()


func _complete_upgrade() -> void:
	if _stored_weapon == null or not is_instance_valid(_stored_weapon):
		_reset_to_idle()
		return

	if _is_repack:
		_stored_weapon.apply_elemental_repack()
	else:
		_stored_weapon.apply_pack_a_punch()

	_stored_pap_tier = _stored_weapon.pack_a_punch_tier
	_stored_elemental_mod = _stored_weapon.elemental_mod
	state = MachineState.READY_FOR_PICKUP
	_state_timer = CLAIM_TIMEOUT

	# Refresh display mesh inside chute to show the new glowing Pack-a-Punch camo & elemental tint!
	_show_slot_display(_stored_weapon.weapon_id, _stored_weapon.pack_a_punch_tier, _stored_weapon.elemental_mod)
	if _weapon_slot_pivot != null:
		_weapon_slot_pivot.position = Vector3(0.0, 1.34, 0.72)

	# Celebration spark burst
	for _i in range(6):
		_spawn_forge_spark()

	AudioManager.play_pap_ready(global_position, true)
	_update_status_label()
	upgrade_completed.emit(_stored_weapon.get_hud_display_name(), _is_repack, _stored_weapon.elemental_mod)


func _process_ready(delta: float) -> void:
	_state_timer -= delta
	if _weapon_slot_pivot != null:
		_weapon_slot_pivot.position.y = 1.34 + sin(_anim_time * 4.0) * 0.035
		_weapon_slot_pivot.position.z = 0.72
		_weapon_slot_pivot.rotation.y = sin(_anim_time * 1.8) * 0.25

	if _state_timer <= 0.0:
		var expired_name: String = _get_stored_display_name()
		if NetworkManager != null and NetworkManager.is_multiplayer_active():
			if NetworkManager.is_host():
				rpc_sync_pap_expired.rpc(expired_name)
		else:
			if _stored_weapon != null and is_instance_valid(_stored_weapon) and not _stored_weapon.is_inside_tree():
				_stored_weapon.queue_free()
			_stored_weapon = null
			_reset_to_idle()
			upgrade_expired.emit(expired_name)


func _claim_upgraded_weapon(player: PlayerController) -> Dictionary:
	if _stored_weapon == null or not is_instance_valid(_stored_weapon):
		_reset_to_idle()
		return {"success": false, "reason": "WEAPON_MISSING"}

	var claimed_weapon: WeaponBase = _stored_weapon
	var wname: String = claimed_weapon.get_hud_display_name()
	var elem: StringName = claimed_weapon.elemental_mod
	var pap_tier: int = claimed_weapon.pack_a_punch_tier

	_stored_weapon = null
	player.receive_upgraded_weapon(claimed_weapon)
	AudioManager.play_purchase_confirm()
	_reset_to_idle()
	weapon_claimed.emit(claimed_weapon, player)
	return {
		"success": true,
		"mode": "weapon_claimed",
		"weapon_name": wname,
		"pap_tier": pap_tier,
		"elemental_mod": elem,
	}


func _reset_to_idle() -> void:
	state = MachineState.IDLE
	_active_user = null
	_active_user_peer_id = -1
	_stored_weapon_id = &""
	_stored_pap_tier = 0
	_stored_elemental_mod = &""
	_is_repack = false
	_state_timer = 0.0
	_clear_slot_display()
	if _weapon_slot_pivot != null:
		_weapon_slot_pivot.rotation = Vector3.ZERO
	_update_status_label()


func _animate_mechanical_parts(delta: float) -> void:
	var spin_speed: float = 0.65
	if state == MachineState.PROCESSING:
		spin_speed = 11.5
	elif state == MachineState.READY_FOR_PICKUP:
		spin_speed = 2.4

	if _roller_top != null:
		_roller_top.rotation.x += delta * spin_speed
	if _roller_bottom != null:
		_roller_bottom.rotation.x -= delta * spin_speed
	if _gear_left != null:
		_gear_left.rotation.x += delta * spin_speed * 0.75
	if _gear_right != null:
		_gear_right.rotation.x -= delta * spin_speed * 0.75

	if _slot_light != null:
		if state == MachineState.PROCESSING:
			_slot_light.light_color = Color(1.0, 0.32, 0.90)
			_slot_light.light_energy = 4.6 + sin(_anim_time * 28.0) * 1.8
		elif state == MachineState.READY_FOR_PICKUP:
			var col: Color = WeaponBase.get_elemental_color(_stored_weapon.elemental_mod) if (_stored_weapon != null and _stored_weapon.elemental_mod != &"") else Color(0.98, 0.42, 1.0)
			_slot_light.light_color = col
			_slot_light.light_energy = 3.8 + sin(_anim_time * 6.5) * 0.8
		else:
			_slot_light.light_color = Color(0.86, 0.34, 0.96)
			_slot_light.light_energy = 2.2 + sin(_anim_time * 2.5) * 0.45


func _spawn_forge_spark() -> void:
	if _spark_container == null or not is_inside_tree():
		return

	var spark := MeshInstance3D.new()
	spark.mesh = MeshBuilder.create_faceted_box(Vector3(0.055, 0.055, 0.055))
	spark.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var col: Color = Color(1.0, 0.78, 0.22) if _rng.randf() > 0.4 else Color(1.0, 0.30, 0.92)
	var mat := MeshBuilder.create_unshaded_material(col, 0.98)
	spark.material_override = mat
	_spark_container.add_child(spark)

	var start_pos := Vector3(_rng.randf_range(-0.42, 0.42), _rng.randf_range(1.18, 1.48), 0.56)
	var end_pos: Vector3 = start_pos + Vector3(_rng.randf_range(-0.85, 0.85), _rng.randf_range(0.15, 0.85), _rng.randf_range(0.45, 1.25))
	spark.position = start_pos

	var tween: Tween = spark.create_tween()
	tween.set_parallel(true)
	tween.tween_property(spark, "position", end_pos, 0.36).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	tween.tween_property(spark, "scale", Vector3(0.15, 0.15, 0.15), 0.36)
	tween.tween_property(mat, "albedo_color:a", 0.0, 0.36)
	tween.chain().tween_callback(spark.queue_free)


func _show_slot_display(weapon_id: StringName, pap_tier: int, elem: StringName) -> void:
	_clear_slot_display()
	if _weapon_slot_pivot == null:
		return
	_slot_display_mesh = WeaponCatalog.build_display_mesh(weapon_id, pap_tier, elem)
	_weapon_slot_pivot.add_child(_slot_display_mesh)


func _clear_slot_display() -> void:
	if _slot_display_mesh != null and is_instance_valid(_slot_display_mesh):
		_slot_display_mesh.queue_free()
		_slot_display_mesh = null


func _update_status_label() -> void:
	if _status_label == null:
		return
	match state:
		MachineState.IDLE:
			_status_label.text = "UPGRADE: 5000 PTS\nRE-PACK (ELEM): 2500 PTS"
			_status_label.modulate = Color(1.0, 0.86, 0.38)
		MachineState.PROCESSING:
			_status_label.text = "FORGING WEAPON..."
			_status_label.modulate = Color(1.0, 0.40, 0.96)
		MachineState.READY_FOR_PICKUP:
			var wname: String = _stored_weapon.get_hud_display_name().to_upper() if (_stored_weapon != null and is_instance_valid(_stored_weapon)) else "READY!"
			_status_label.text = "READY: %s\n[PRESS F]" % wname
			_status_label.modulate = Color(0.36, 1.0, 0.62)


func _build_kiosk_mesh() -> void:
	var mat_chassis := MeshBuilder.create_flat_material(Color(0.24, 0.11, 0.18), 0.62, 0.42)
	var mat_steel := MeshBuilder.create_flat_material(Color(0.30, 0.33, 0.38), 0.42, 0.72)
	var mat_dark := MeshBuilder.create_flat_material(Color(0.12, 0.13, 0.16), 0.68, 0.48)
	var mat_brass := MeshBuilder.create_flat_material(Color(0.80, 0.62, 0.24), 0.35, 0.76)
	var mat_violet_glow := MeshBuilder.create_flat_material(
		Color(0.96, 0.32, 0.94), 0.15, 0.0, Color(0.96, 0.26, 0.94), 3.6
	)
	var mat_gold_glow := MeshBuilder.create_flat_material(
		Color(1.0, 0.84, 0.32), 0.20, 0.0, Color(1.0, 0.78, 0.24), 2.8
	)

	# Solid machine collision box (Layer 1: World)
	MeshBuilder.add_static_box(
		self, "KioskCollisionBody",
		Vector3(1.90, 2.55, 1.15), mat_chassis,
		Vector3(0.0, 1.275, -0.10), Vector3.ZERO, 1
	)

	var vis := Node3D.new()
	vis.name = "KioskVisuals"
	add_child(vis)

	# Heavy industrial pedestal & side armored columns framing the central forge chute
	MeshBuilder.add_mesh_part(vis, "PedestalBase", MeshBuilder.create_faceted_box(Vector3(2.10, 0.24, 1.40)), mat_dark, Vector3(0.0, 0.12, 0.0))
	MeshBuilder.add_mesh_part(vis, "LowerCounter", MeshBuilder.create_faceted_box(Vector3(1.96, 0.86, 1.32)), mat_chassis, Vector3(0.0, 0.65, 0.0))
	MeshBuilder.add_mesh_part(vis, "SidePillarL", MeshBuilder.create_faceted_box(Vector3(0.40, 1.35, 1.26)), mat_steel, Vector3(-0.78, 1.72, 0.0))
	MeshBuilder.add_mesh_part(vis, "SidePillarR", MeshBuilder.create_faceted_box(Vector3(0.40, 1.35, 1.26)), mat_steel, Vector3(0.78, 1.72, 0.0))
	MeshBuilder.add_mesh_part(vis, "ForgeBackWall", MeshBuilder.create_faceted_box(Vector3(1.22, 0.95, 0.30)), mat_dark, Vector3(0.0, 1.48, -0.35))
	MeshBuilder.add_mesh_part(vis, "ForgeGlowingCore", MeshBuilder.create_faceted_box(Vector3(1.04, 0.62, 0.08)), mat_violet_glow, Vector3(0.0, 1.40, -0.18), Vector3.ZERO, false)

	# Feed tray lip
	MeshBuilder.add_mesh_part(vis, "FeedTray", MeshBuilder.create_faceted_box(Vector3(1.28, 0.10, 0.56)), mat_brass, Vector3(0.0, 1.06, 0.54))

	# Upper marquee crown & glowing neon rails
	MeshBuilder.add_mesh_part(vis, "MarqueeBox", MeshBuilder.create_faceted_box(Vector3(2.14, 0.54, 1.32)), mat_chassis, Vector3(0.0, 2.54, 0.0))
	MeshBuilder.add_mesh_part(vis, "MarqueeGoldTrim", MeshBuilder.create_faceted_box(Vector3(2.22, 0.10, 1.38)), mat_gold_glow, Vector3(0.0, 2.26, 0.0), Vector3.ZERO, false)
	MeshBuilder.add_mesh_part(vis, "MarqueeTopCrown", MeshBuilder.create_faceted_box(Vector3(1.60, 0.24, 0.90)), mat_brass, Vector3(0.0, 2.92, 0.0))
	MeshBuilder.add_mesh_part(vis, "NeonTubeL", MeshBuilder.create_faceted_cylinder(0.04, 0.04, 1.95, 6), mat_violet_glow, Vector3(-0.98, 1.32, 0.62), Vector3.ZERO, false)
	MeshBuilder.add_mesh_part(vis, "NeonTubeR", MeshBuilder.create_faceted_cylinder(0.04, 0.04, 1.95, 6), mat_violet_glow, Vector3(0.98, 1.32, 0.62), Vector3.ZERO, false)

	# Twin mechanical rollers inside the weapon intake chute
	_roller_top = Node3D.new()
	_roller_top.name = "TopRoller"
	_roller_top.position = Vector3(0.0, 1.62, 0.36)
	vis.add_child(_roller_top)
	MeshBuilder.add_mesh_part(_roller_top, "RollerCyl", MeshBuilder.create_faceted_cylinder(0.11, 0.11, 1.12, 8), mat_steel, Vector3.ZERO, Vector3(0.0, 0.0, 90.0))
	MeshBuilder.add_mesh_part(_roller_top, "RollerRib", MeshBuilder.create_faceted_box(Vector3(1.08, 0.26, 0.04)), mat_brass, Vector3.ZERO)

	_roller_bottom = Node3D.new()
	_roller_bottom.name = "BottomRoller"
	_roller_bottom.position = Vector3(0.0, 1.18, 0.36)
	vis.add_child(_roller_bottom)
	MeshBuilder.add_mesh_part(_roller_bottom, "RollerCyl", MeshBuilder.create_faceted_cylinder(0.11, 0.11, 1.12, 8), mat_steel, Vector3.ZERO, Vector3(0.0, 0.0, 90.0))
	MeshBuilder.add_mesh_part(_roller_bottom, "RollerRib", MeshBuilder.create_faceted_box(Vector3(1.08, 0.26, 0.04)), mat_brass, Vector3.ZERO)

	# Side brass gears that accelerate during the 3-second forge phase
	_gear_left = Node3D.new()
	_gear_left.name = "GearLeft"
	_gear_left.position = Vector3(-1.04, 1.50, 0.0)
	vis.add_child(_gear_left)
	MeshBuilder.add_mesh_part(_gear_left, "GearHub", MeshBuilder.create_faceted_cylinder(0.28, 0.28, 0.10, 8), mat_brass, Vector3.ZERO, Vector3(0.0, 0.0, 90.0))
	MeshBuilder.add_mesh_part(_gear_left, "GearSpokeA", MeshBuilder.create_faceted_box(Vector3(0.12, 0.66, 0.09)), mat_dark, Vector3.ZERO)
	MeshBuilder.add_mesh_part(_gear_left, "GearSpokeB", MeshBuilder.create_faceted_box(Vector3(0.12, 0.09, 0.66)), mat_dark, Vector3.ZERO)

	_gear_right = Node3D.new()
	_gear_right.name = "GearRight"
	_gear_right.position = Vector3(1.04, 1.50, 0.0)
	vis.add_child(_gear_right)
	MeshBuilder.add_mesh_part(_gear_right, "GearHub", MeshBuilder.create_faceted_cylinder(0.28, 0.28, 0.10, 8), mat_brass, Vector3.ZERO, Vector3(0.0, 0.0, 90.0))
	MeshBuilder.add_mesh_part(_gear_right, "GearSpokeA", MeshBuilder.create_faceted_box(Vector3(0.12, 0.66, 0.09)), mat_dark, Vector3.ZERO)
	MeshBuilder.add_mesh_part(_gear_right, "GearSpokeB", MeshBuilder.create_faceted_box(Vector3(0.12, 0.09, 0.66)), mat_dark, Vector3.ZERO)

	# Weapon slot carrier & spark container
	_weapon_slot_pivot = Node3D.new()
	_weapon_slot_pivot.name = "WeaponSlotPivot"
	_weapon_slot_pivot.position = Vector3(0.0, 1.32, 0.70)
	add_child(_weapon_slot_pivot)

	_spark_container = Node3D.new()
	_spark_container.name = "ForgeSparks"
	add_child(_spark_container)

	# Glowing magenta forge light
	_slot_light = OmniLight3D.new()
	_slot_light.name = "PackAPunchLight"
	_slot_light.position = Vector3(0.0, 1.65, 1.05)
	_slot_light.light_color = Color(0.86, 0.34, 0.96)
	_slot_light.light_energy = 2.4
	_slot_light.omni_range = 14.0
	_slot_light.omni_attenuation = 1.3
	_slot_light.shadow_enabled = false
	add_child(_slot_light)

	# Marquee Title & Status Label3Ds
	_marquee_label = Label3D.new()
	_marquee_label.name = "MarqueeLabel"
	_marquee_label.position = Vector3(0.0, 2.56, 0.70)
	_marquee_label.text = "PACK-A-PUNCH"
	_marquee_label.pixel_size = 0.0064
	_marquee_label.font_size = 44
	_marquee_label.outline_size = 11
	_marquee_label.modulate = Color(1.0, 0.86, 0.34)
	_marquee_label.outline_modulate = Color(0.14, 0.03, 0.16)
	add_child(_marquee_label)

	_status_label = Label3D.new()
	_status_label.name = "StatusLabel"
	_status_label.position = Vector3(0.0, 3.35, 0.0)
	_status_label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	_status_label.pixel_size = 0.0056
	_status_label.font_size = 34
	_status_label.outline_size = 10
	_status_label.outline_modulate = Color(0.04, 0.04, 0.08)
	add_child(_status_label)
