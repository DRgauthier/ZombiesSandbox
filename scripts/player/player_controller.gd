class_name PlayerController
extends CharacterBody3D

## First-person & replicated multiplayer player controller (attached to scenes/player.tscn).
## Supports captured mouse look, WASD + Shift sprint (with FOV boost), Ctrl/C crouch,
## Space jump, 2-slot classic Zombies weapon inventory (1/2/Q/Wheel), FPS combat knife melee,
## downed crawl state (45s bleedout + teammate revive), 3rd-person low-poly survivor avatar,
## and ~25 Hz MultiplayerSynchronizer replication with smooth linear interpolation.

signal health_changed(current_hp: float, max_hp: float)
signal player_damaged(amount: float, source_pos: Vector3)
signal player_downed(peer_id: int)
signal player_revived(peer_id: int)
signal player_died()
signal weapon_equipped(weapon: WeaponBase)
signal inventory_changed(slots_summary: Array, active_slot: int)
signal grenades_changed(current_count: int, max_count: int)
signal grenade_hit_confirmed(is_headshot: bool, is_kill: bool, hits_count: int, kills_count: int)
signal melee_hit_confirmed(is_kill: bool, damage: float)
signal shot_validation_requested(payload: Dictionary)
signal melee_validation_requested(cam_pos: Vector3, cam_fwd: Vector3)
signal grenade_throw_requested(spawn_pos: Vector3, launch_vel: Vector3)

enum AnimState {
	IDLE,
	WALK,
	SPRINT,
	CROUCH,
	FIRE,
	RELOAD,
	DOWNED,
	DEAD,
}

const WALK_SPEED: float = 6.4
const SPRINT_SPEED: float = 9.3
const CROUCH_SPEED: float = 3.7
const DOWNED_CRAWL_SPEED: float = 1.65
const JUMP_VELOCITY: float = 7.4
const GRAVITY: float = 21.0
const GROUND_ACCEL: float = 16.0
const GROUND_DECEL: float = 14.0
const AIR_ACCEL: float = 4.5

const HEAD_HEIGHT_STAND: float = 1.62
const HEAD_HEIGHT_CROUCH: float = 1.12
const HEAD_HEIGHT_DOWNED: float = 0.62

const BASE_MAX_HEALTH: float = 100.0
const REGEN_DELAY: float = 4.5
const REGEN_RATE: float = 14.0
const GRENADE_COOLDOWN: float = 0.65

const MAX_WEAPON_SLOTS: int = 2
const MELEE_COOLDOWN: float = 0.62
const MELEE_ANIM_DURATION: float = 0.30
const MELEE_REACH: float = 2.55
const MELEE_DAMAGE: float = 90.0

const WEAPON_BASE_POS := Vector3(0.165, -0.158, -0.34)
const WEAPON_ADS_POS := Vector3(0.0, -0.142, -0.32)

# Multiplayer identity & synchronized state (~25 Hz via MultiplayerSynchronizer)
var peer_id: int = 1
var display_name: String = "Survivor"

var sync_position: Vector3 = Vector3.ZERO
var sync_yaw: float = 0.0
var sync_pitch: float = 0.0
var sync_anim_state: int = AnimState.IDLE
var sync_weapon_id: StringName = &"starter_pistol"
var sync_health: float = BASE_MAX_HEALTH
var sync_max_health: float = BASE_MAX_HEALTH
var sync_downed: bool = false
var sync_bleedout_remaining: float = 45.0
var sync_revive_progress: float = 0.0
var sync_dead: bool = false

var max_health: float = BASE_MAX_HEALTH
var current_health: float = BASE_MAX_HEALTH
var is_downed: bool = false
var is_dead: bool = false
var combat_enabled: bool = true
var is_extraction_secured: bool = false
var force_solo_downed: bool = false

var max_grenades: int = 0
var current_grenades: int = 0
var _grenade_cooldown: float = 0.0
var _melee_cooldown: float = 0.0
var _melee_anim_timer: float = 0.0
var _fire_anim_timer: float = 0.0
var _projectile_container: Node3D
var last_melee_hit_pos: Vector3 = Vector3.ZERO
var last_melee_hit_armor: bool = false

var _head: Node3D
var _camera: Camera3D
var _audio_listener: AudioListener3D
var _weapon_pivot: Node3D
var _viewmodel_hands: Node3D
var _left_arm_pistol: Node3D
var _left_arm_rifle: Node3D
var _knife_pivot: Node3D
var _synchronizer: MultiplayerSynchronizer

# 3rd-person survivor avatar rig (visible to remote peers, hidden on local FPS camera)
var _tp_rig: Node3D
var _tp_torso: Node3D
var _tp_head: Node3D
var _tp_arm_l: Node3D
var _tp_arm_r: Node3D
var _tp_leg_l: Node3D
var _tp_leg_r: Node3D
var _tp_muzzle_flash: Node3D
var _tp_nametag: Label3D
var _tp_status_tag: Label3D
var _tp_anim_phase: float = 0.0
var _tp_muzzle_timer: float = 0.0
var _remote_initialized: bool = false

# 2-slot weapon inventory
var _weapons: Array[WeaponBase] = []
var _active_slot: int = 0
var _current_weapon: WeaponBase
var _meta_reserve_mult: float = 1.0
var _meta_reload_bonus: float = 0.0

var _pitch_rad: float = 0.0
var _recoil_pitch_offset: float = 0.0
var _recoil_pitch_vel: float = 0.0
var _recoil_yaw_offset: float = 0.0
var _recoil_roll_offset: float = 0.0
var _damage_punch_roll: float = 0.0
var _shot_fov_punch: float = 0.0

# Localized camera shake (Brute slam, Volatile blast, grenades, nuke — skipped headless)
var _shake_trauma: float = 0.0
var _shake_decay_rate: float = 2.4
var _shake_time: float = 0.0

# Acid Spitter hazard slow status
var _acid_slow_timer: float = 0.0
var _acid_slow_factor: float = 0.0

var _is_sprinting: bool = false
var _is_crouching: bool = false
var _is_ads: bool = false
var _ads_blend: float = 0.0
var _was_on_floor: bool = true
var _bob_phase: float = 0.0
var _breath_time: float = 0.0
var _land_dip: float = 0.0
var _sway_offset: Vector2 = Vector2.ZERO
var _crosshair_kick: float = 0.0
var _time_since_damage: float = 99.0


func _enter_tree() -> void:
	if name.is_valid_int():
		peer_id = name.to_int()
	elif name.begins_with("Player_"):
		var suffix: String = name.substr(7)
		if suffix.is_valid_int():
			peer_id = suffix.to_int()
	set_multiplayer_authority(peer_id)
	add_to_group(&"players")


func _ready() -> void:
	collision_layer = 2 # Layer 2: Player
	collision_mask = 1 # World geometry

	_build_player_nodes()
	_build_third_person_rig()
	_ensure_synchronizer()

	if NetworkManager != null:
		display_name = NetworkManager.get_player_name(peer_id)
		_refresh_nametag()

	apply_authority_presentation()

	if is_local_player():
		_clear_inventory()
		give_weapon(StarterPistol.new(), false)
		health_changed.emit(current_health, max_health)
		grenades_changed.emit(current_grenades, max_grenades)
		sync_position = global_position
		sync_yaw = rotation.y
		sync_pitch = _pitch_rad
	else:
		sync_position = global_position
		sync_yaw = rotation.y


func is_local_player() -> bool:
	if NetworkManager != null and NetworkManager.is_multiplayer_active():
		return is_multiplayer_authority()
	return peer_id == 1 or is_multiplayer_authority()


func apply_authority_presentation() -> void:
	var local: bool = is_local_player()
	if _camera != null:
		_camera.current = local
	if _audio_listener != null:
		if local:
			_audio_listener.make_current()
		else:
			_audio_listener.clear_current()
	if _weapon_pivot != null:
		_weapon_pivot.visible = local and combat_enabled and (not is_downed) and (not is_dead)
	if _knife_pivot != null:
		_knife_pivot.visible = false
	if _tp_rig != null:
		_tp_rig.visible = not local
	if _tp_nametag != null:
		_tp_nametag.visible = not local
	if _tp_status_tag != null:
		_tp_status_tag.visible = (not local) and (sync_downed or sync_dead)


func set_display_name(new_name: String) -> void:
	display_name = new_name
	_refresh_nametag()


func _refresh_nametag() -> void:
	if _tp_nametag != null:
		var badge: String = " [HOST]" if peer_id == 1 else ""
		_tp_nametag.text = "%s%s" % [display_name, badge]


func _unhandled_input(event: InputEvent) -> void:
	if not is_local_player() or is_dead:
		return
	if event is InputEventMouseMotion and InputHelper.is_mouse_captured():
		var motion := event as InputEventMouseMotion
		var ads_sens_scale: float = lerpf(1.0, 0.72, _ads_blend)
		var sens: float = GameSettings.mouse_sensitivity * 0.012 * ads_sens_scale
		rotate_y(-motion.relative.x * sens)
		var delta_pitch: float = -motion.relative.y * sens
		# If pulling mouse down to compensate active firing recoil, bleed off recoil offset first so recoil never fights look
		if delta_pitch < 0.0 and _recoil_pitch_offset > 0.0:
			var absorb: float = minf(_recoil_pitch_offset, -delta_pitch)
			_recoil_pitch_offset -= absorb
			_recoil_pitch_vel = minf(_recoil_pitch_vel, 0.0)
			delta_pitch += absorb
		_pitch_rad = clampf(_pitch_rad + delta_pitch, deg_to_rad(-86.0), deg_to_rad(86.0))
		var sway_mult: float = lerpf(1.0, 0.35, _ads_blend)
		_sway_offset.x = clampf(_sway_offset.x - motion.relative.x * 0.00038 * sway_mult, -0.032, 0.032)
		_sway_offset.y = clampf(_sway_offset.y + motion.relative.y * 0.00038 * sway_mult, -0.024, 0.024)
	elif combat_enabled and (not is_downed) and InputHelper.is_mouse_captured() and event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.pressed and (mb.button_index == MOUSE_BUTTON_WHEEL_UP or mb.button_index == MOUSE_BUTTON_WHEEL_DOWN):
			cycle_weapon(1 if mb.button_index == MOUSE_BUTTON_WHEEL_UP else -1)


func _physics_process(delta: float) -> void:
	if not is_local_player():
		_update_remote_interpolation(delta)
		return

	if is_dead:
		sync_position = global_position
		sync_yaw = rotation.y
		sync_pitch = _pitch_rad
		sync_anim_state = AnimState.DEAD
		sync_dead = true
		sync_downed = false
		return

	if _grenade_cooldown > 0.0:
		_grenade_cooldown = maxf(0.0, _grenade_cooldown - delta)
	if _melee_cooldown > 0.0:
		_melee_cooldown = maxf(0.0, _melee_cooldown - delta)
	if _melee_anim_timer > 0.0:
		_melee_anim_timer = maxf(0.0, _melee_anim_timer - delta)
	if _fire_anim_timer > 0.0:
		_fire_anim_timer = maxf(0.0, _fire_anim_timer - delta)
	if _acid_slow_timer > 0.0:
		_acid_slow_timer = maxf(0.0, _acid_slow_timer - delta)
		if _acid_slow_timer <= 0.0:
			_acid_slow_factor = 0.0

	if not is_extraction_secured:
		_update_movement(delta)
		if not is_downed:
			_update_weapon_input()
	else:
		velocity = Vector3.ZERO
	_update_camera_and_viewmodel(delta)
	if not is_downed:
		_update_health_regen(delta)
	_push_sync_state()


func _push_sync_state() -> void:
	sync_position = global_position
	sync_yaw = rotation.y
	sync_pitch = _pitch_rad
	sync_health = current_health
	sync_max_health = max_health
	sync_downed = is_downed
	sync_dead = is_dead
	sync_weapon_id = _current_weapon.weapon_id if (_current_weapon != null and is_instance_valid(_current_weapon)) else &""

	if is_dead:
		sync_anim_state = AnimState.DEAD
	elif is_downed:
		sync_anim_state = AnimState.DOWNED
	elif _fire_anim_timer > 0.0:
		sync_anim_state = AnimState.FIRE
	elif _current_weapon != null and _current_weapon.is_reloading:
		sync_anim_state = AnimState.RELOAD
	elif _is_crouching:
		sync_anim_state = AnimState.CROUCH
	elif _is_sprinting:
		sync_anim_state = AnimState.SPRINT
	elif Vector2(velocity.x, velocity.z).length() > 0.45:
		sync_anim_state = AnimState.WALK
	else:
		sync_anim_state = AnimState.IDLE


func _update_remote_interpolation(delta: float) -> void:
	if not _remote_initialized:
		if sync_position != Vector3.ZERO:
			global_position = sync_position
			rotation.y = sync_yaw
			_remote_initialized = true
	else:
		var pos_dist: float = global_position.distance_to(sync_position)
		if pos_dist > 10.0:
			global_position = sync_position
		else:
			global_position = global_position.lerp(sync_position, minf(delta * 18.0, 1.0))
		rotation.y = lerp_angle(rotation.y, sync_yaw, minf(delta * 18.0, 1.0))

	# Mirror key state flags locally on remote proxy so zombies, bus, & revive system see accurate state
	current_health = sync_health
	max_health = maxf(sync_max_health, 1.0)
	is_downed = sync_downed
	is_dead = sync_dead

	if _head != null:
		_head.rotation.x = lerpf(_head.rotation.x, sync_pitch, minf(delta * 16.0, 1.0))

	if _tp_muzzle_timer > 0.0:
		_tp_muzzle_timer -= delta
		if _tp_muzzle_timer <= 0.0 and _tp_muzzle_flash != null:
			_tp_muzzle_flash.visible = false

	_animate_third_person_rig(delta)


func _animate_third_person_rig(delta: float) -> void:
	if _tp_rig == null:
		return

	if _tp_head != null:
		_tp_head.rotation.x = lerpf(_tp_head.rotation.x, -sync_pitch * 0.75, minf(delta * 15.0, 1.0))

	if _tp_status_tag != null:
		if sync_dead:
			_tp_status_tag.visible = true
			_tp_status_tag.text = "DEAD"
			_tp_status_tag.modulate = Color(0.85, 0.25, 0.25)
		elif sync_downed:
			_tp_status_tag.visible = true
			if sync_revive_progress > 0.01:
				_tp_status_tag.text = "REVIVING... %d%%" % int(round(sync_revive_progress * 100.0))
				_tp_status_tag.modulate = Color(0.32, 1.0, 0.58)
			else:
				_tp_status_tag.text = "DOWNED — REVIVE [F] (%ds)" % maxi(0, int(ceil(sync_bleedout_remaining)))
				_tp_status_tag.modulate = Color(1.0, 0.34, 0.22)
		else:
			_tp_status_tag.visible = false

	var target_rig_y: float = 0.0
	var target_rig_pitch: float = 0.0
	var move_amp: float = 0.0
	var stride_speed: float = 6.0

	match sync_anim_state:
		AnimState.DEAD:
			target_rig_y = -0.75
			target_rig_pitch = deg_to_rad(-86.0)
		AnimState.DOWNED:
			target_rig_y = -0.62
			target_rig_pitch = deg_to_rad(-42.0)
			move_amp = 0.25
			stride_speed = 4.0
		AnimState.CROUCH:
			target_rig_y = -0.34
			move_amp = 0.35
			stride_speed = 5.5
		AnimState.SPRINT:
			move_amp = 1.0
			stride_speed = 11.5
		AnimState.WALK:
			move_amp = 0.65
			stride_speed = 8.0
		AnimState.FIRE:
			move_amp = 0.15
			stride_speed = 6.0
		AnimState.RELOAD:
			move_amp = 0.15
			stride_speed = 5.0
		_:
			move_amp = 0.0

	_tp_rig.position.y = lerpf(_tp_rig.position.y, target_rig_y, minf(delta * 12.0, 1.0))
	_tp_rig.rotation.x = lerpf(_tp_rig.rotation.x, target_rig_pitch, minf(delta * 12.0, 1.0))

	if move_amp > 0.05:
		_tp_anim_phase += delta * stride_speed
	else:
		_tp_anim_phase = lerpf(_tp_anim_phase, 0.0, minf(delta * 8.0, 1.0))

	var leg_swing: float = sin(_tp_anim_phase) * 0.58 * move_amp
	if _tp_leg_l != null:
		_tp_leg_l.rotation.x = leg_swing
	if _tp_leg_r != null:
		_tp_leg_r.rotation.x = -leg_swing

	if _tp_arm_r != null and _tp_arm_l != null:
		if sync_anim_state == AnimState.FIRE:
			_tp_arm_r.rotation.x = deg_to_rad(-82.0) + sin(Time.get_ticks_msec() * 0.04) * 0.12
			_tp_arm_l.rotation.x = deg_to_rad(-72.0)
		elif sync_anim_state == AnimState.RELOAD:
			_tp_arm_r.rotation.x = deg_to_rad(-54.0)
			_tp_arm_l.rotation.x = deg_to_rad(-50.0) + sin(Time.get_ticks_msec() * 0.015) * 0.25
		elif sync_anim_state == AnimState.DOWNED:
			_tp_arm_r.rotation.x = deg_to_rad(-35.0)
			_tp_arm_l.rotation.x = deg_to_rad(-35.0)
		else:
			_tp_arm_r.rotation.x = deg_to_rad(-65.0) - leg_swing * 0.25
			_tp_arm_l.rotation.x = deg_to_rad(-48.0) + leg_swing * 0.35


func set_projectile_container(container: Node3D) -> void:
	_projectile_container = container


func set_combat_enabled(enabled: bool) -> void:
	combat_enabled = enabled
	apply_authority_presentation()


func set_extraction_secured(secured: bool) -> void:
	is_extraction_secured = secured
	if secured:
		velocity = Vector3.ZERO
		_is_sprinting = false


func is_standing() -> bool:
	return (not is_dead) and (not is_downed)


## Backward-compatible single-slot reset + equip (used by Hub/Loadout initialization)
func equip_weapon(weapon: WeaponBase) -> void:
	_clear_inventory()
	give_weapon(weapon, false)


## Adds weapon to an empty inventory slot (up to MAX_WEAPON_SLOTS = 2),
## or replaces the active weapon if both slots are full.
func give_weapon(weapon: WeaponBase, apply_meta: bool = true) -> void:
	if weapon == null:
		return

	if _current_weapon != null and is_instance_valid(_current_weapon):
		_current_weapon.cancel_reload()

	if _weapons.size() < MAX_WEAPON_SLOTS:
		_weapons.append(weapon)
		_active_slot = _weapons.size() - 1
	else:
		var old_weapon: WeaponBase = _weapons[_active_slot]
		if old_weapon != null and is_instance_valid(old_weapon):
			_disconnect_weapon_signals(old_weapon)
			old_weapon.queue_free()
		_weapons[_active_slot] = weapon

	if weapon.get_parent() != _weapon_pivot:
		_weapon_pivot.add_child(weapon)
	_connect_weapon_signals(weapon)

	if apply_meta:
		weapon.apply_meta_upgrades(_meta_reserve_mult, _meta_reload_bonus)

	_activate_slot(_active_slot)


func _connect_weapon_signals(weapon: WeaponBase) -> void:
	if not weapon.fired.is_connected(_on_weapon_fired):
		weapon.fired.connect(_on_weapon_fired)
	if weapon.has_signal("network_shot_fired") and not weapon.network_shot_fired.is_connected(_on_weapon_network_shot_fired):
		weapon.network_shot_fired.connect(_on_weapon_network_shot_fired)


func _disconnect_weapon_signals(weapon: WeaponBase) -> void:
	if weapon.fired.is_connected(_on_weapon_fired):
		weapon.fired.disconnect(_on_weapon_fired)
	if weapon.has_signal("network_shot_fired") and weapon.network_shot_fired.is_connected(_on_weapon_network_shot_fired):
		weapon.network_shot_fired.disconnect(_on_weapon_network_shot_fired)


func switch_to_slot(slot_idx: int) -> bool:
	if slot_idx < 0 or slot_idx >= _weapons.size():
		return false
	if slot_idx == _active_slot and _current_weapon == _weapons[slot_idx]:
		return false
	if _current_weapon != null and is_instance_valid(_current_weapon):
		_current_weapon.cancel_reload()
	_activate_slot(slot_idx)
	return true


func cycle_weapon(direction: int = 1) -> bool:
	if _weapons.size() <= 1:
		return false
	var next_idx: int = (_active_slot + direction) % _weapons.size()
	if next_idx < 0:
		next_idx += _weapons.size()
	return switch_to_slot(next_idx)


func has_weapon(target_weapon_id: StringName) -> bool:
	return get_weapon_by_id(target_weapon_id) != null


func get_weapon_by_id(target_weapon_id: StringName) -> WeaponBase:
	for w in _weapons:
		if w != null and is_instance_valid(w) and w.weapon_id == target_weapon_id:
			return w
	return null


func get_owned_weapon_ids() -> Array[StringName]:
	var ids: Array[StringName] = []
	for w in _weapons:
		if w != null and is_instance_valid(w):
			ids.append(w.weapon_id)
	return ids


func get_weapon_count() -> int:
	return _weapons.size()


func get_active_slot() -> int:
	return _active_slot


func refill_weapon_by_id(target_weapon_id: StringName) -> bool:
	var w: WeaponBase = get_weapon_by_id(target_weapon_id)
	if w == null:
		return false
	return w.refill_full_ammo()


func refill_all_weapons(include_grenades: bool = true) -> void:
	for w in _weapons:
		if w != null and is_instance_valid(w):
			w.refill_full_ammo()
	if include_grenades and max_grenades > 0:
		current_grenades = max_grenades
		grenades_changed.emit(current_grenades, max_grenades)


func take_equipped_weapon_for_upgrade() -> WeaponBase:
	if _current_weapon == null or not is_instance_valid(_current_weapon):
		return null

	var taken: WeaponBase = _current_weapon
	taken.cancel_reload()
	_disconnect_weapon_signals(taken)

	var idx: int = _weapons.find(taken)
	if idx >= 0:
		_weapons.remove_at(idx)

	if taken.get_parent() == _weapon_pivot:
		_weapon_pivot.remove_child(taken)

	_current_weapon = null
	if _weapons.is_empty():
		_active_slot = 0
		weapon_equipped.emit(null)
		_emit_inventory_changed()
	else:
		_active_slot = clampi(_active_slot, 0, _weapons.size() - 1)
		_activate_slot(_active_slot)

	return taken


func receive_upgraded_weapon(weapon: WeaponBase) -> void:
	if weapon == null or not is_instance_valid(weapon):
		return
	give_weapon(weapon, false)


func get_current_weapon() -> WeaponBase:
	return _current_weapon


func get_camera() -> Camera3D:
	return _camera


func refill_weapon_reserve(amount: int) -> void:
	if _current_weapon != null and is_instance_valid(_current_weapon):
		_current_weapon.add_reserve_ammo(amount)


func heal_health(amount: float) -> void:
	if is_dead or is_downed or amount <= 0.0:
		return
	current_health = minf(max_health, current_health + amount)
	sync_health = current_health
	health_changed.emit(current_health, max_health)


func add_grenades(amount: int) -> void:
	if max_grenades <= 0 or amount <= 0:
		return
	current_grenades = mini(max_grenades, current_grenades + amount)
	grenades_changed.emit(current_grenades, max_grenades)


func apply_meta_loadout(loadout: Dictionary) -> void:
	max_health = maxf(BASE_MAX_HEALTH, float(loadout.get("max_health", BASE_MAX_HEALTH)))
	current_health = max_health
	sync_max_health = max_health
	sync_health = current_health

	_meta_reserve_mult = float(loadout.get("ammo_reserve_multiplier", 1.0))
	_meta_reload_bonus = float(loadout.get("reload_speed_bonus", 0.0))

	var weapon_id: String = String(loadout.get("weapon_id", MetaProgression.WEAPON_STARTER_PISTOL))
	var weapon: WeaponBase = HeavyRevolver.new() if weapon_id == MetaProgression.WEAPON_HEAVY_REVOLVER else StarterPistol.new()
	_clear_inventory()
	give_weapon(weapon, true)

	max_grenades = maxi(0, int(loadout.get("starting_grenades", 0)))
	current_grenades = max_grenades
	_grenade_cooldown = 0.0

	health_changed.emit(current_health, max_health)
	grenades_changed.emit(current_grenades, max_grenades)


func reset_for_hub(spawn_transform: Transform3D) -> void:
	is_dead = false
	is_downed = false
	is_extraction_secured = false
	_is_crouching = false
	_is_sprinting = false
	max_health = MetaProgression.get_starting_max_health()
	current_health = max_health
	sync_health = current_health
	sync_max_health = max_health
	sync_downed = false
	sync_dead = false
	sync_bleedout_remaining = 45.0
	sync_revive_progress = 0.0
	_time_since_damage = 99.0
	_melee_cooldown = 0.0
	_melee_anim_timer = 0.0
	velocity = Vector3.ZERO
	global_transform = spawn_transform
	sync_position = global_position
	sync_yaw = rotation.y
	_pitch_rad = 0.0
	_recoil_pitch_offset = 0.0
	_recoil_pitch_vel = 0.0
	_recoil_yaw_offset = 0.0
	_recoil_roll_offset = 0.0
	_damage_punch_roll = 0.0
	_shot_fov_punch = 0.0
	_shake_trauma = 0.0
	_acid_slow_timer = 0.0
	_acid_slow_factor = 0.0
	_is_ads = false
	_ads_blend = 0.0
	_crosshair_kick = 0.0
	_land_dip = 0.0
	if _head != null:
		_head.position.y = HEAD_HEIGHT_STAND
		_head.rotation = Vector3.ZERO
	if _camera != null:
		_camera.fov = GameSettings.base_fov
	set_combat_enabled(false)
	health_changed.emit(current_health, max_health)


func reset_for_new_run(spawn_transform: Transform3D, meta_loadout: Dictionary = {}) -> void:
	is_dead = false
	is_downed = false
	is_extraction_secured = false
	_is_crouching = false
	_is_sprinting = false
	sync_downed = false
	sync_dead = false
	sync_bleedout_remaining = 45.0
	sync_revive_progress = 0.0
	_time_since_damage = 99.0
	_melee_cooldown = 0.0
	_melee_anim_timer = 0.0
	velocity = Vector3.ZERO
	global_transform = spawn_transform
	sync_position = global_position
	sync_yaw = rotation.y
	_pitch_rad = 0.0
	_recoil_pitch_offset = 0.0
	_recoil_pitch_vel = 0.0
	_recoil_yaw_offset = 0.0
	_recoil_roll_offset = 0.0
	_damage_punch_roll = 0.0
	_shot_fov_punch = 0.0
	_shake_trauma = 0.0
	_acid_slow_timer = 0.0
	_acid_slow_factor = 0.0
	_is_ads = false
	_ads_blend = 0.0
	_crosshair_kick = 0.0
	_land_dip = 0.0
	if _head != null:
		_head.position.y = HEAD_HEIGHT_STAND
		_head.rotation = Vector3.ZERO
	if _camera != null:
		_camera.fov = GameSettings.base_fov
	set_combat_enabled(true)

	if is_local_player():
		if not meta_loadout.is_empty():
			apply_meta_loadout(meta_loadout)
		else:
			_meta_reserve_mult = 1.0
			_meta_reload_bonus = 0.0
			max_health = BASE_MAX_HEALTH
			current_health = max_health
			max_grenades = 0
			current_grenades = 0
			_clear_inventory()
			give_weapon(StarterPistol.new(), false)
			health_changed.emit(current_health, max_health)
			grenades_changed.emit(current_grenades, max_grenades)


## Localized camera shake impulse (Brute slam, Volatile blast, grenades, nuke). Skipped on headless server.
func add_camera_shake(intensity: float, duration: float = 0.28) -> void:
	if DisplayServer.get_name() == "headless" or not is_local_player():
		return
	var clamped: float = clampf(intensity, 0.0, 1.0)
	if clamped <= 0.001:
		return
	_shake_trauma = minf(1.0, maxf(_shake_trauma, clamped))
	_shake_decay_rate = 1.0 / maxf(duration, 0.12)


func is_acid_slowed() -> bool:
	return _acid_slow_timer > 0.0


func is_aiming_down_sights() -> bool:
	return _is_ads


## Called on the authoritative host (e.g., by AcidHazardPatch) to slow ANY peer's player.
func apply_server_acid_slow(duration: float, slow_factor: float) -> void:
	if duration <= 0.0 or is_dead or is_downed or is_extraction_secured:
		return
	if NetworkManager != null and NetworkManager.is_multiplayer_active():
		if peer_id == NetworkManager.get_local_peer_id():
			_apply_acid_slow_local(duration, slow_factor)
		else:
			rpc_apply_acid_slow.rpc_id(peer_id, duration, slow_factor)
	else:
		_apply_acid_slow_local(duration, slow_factor)


func _apply_acid_slow_local(duration: float, slow_factor: float) -> void:
	_acid_slow_timer = maxf(_acid_slow_timer, duration)
	_acid_slow_factor = clampf(maxf(_acid_slow_factor, slow_factor), 0.0, 0.55)


@rpc("any_peer", "call_local", "unreliable")
func rpc_apply_acid_slow(duration: float, slow_factor: float) -> void:
	var sender: int = multiplayer.get_remote_sender_id()
	if sender != 0 and sender != 1:
		return
	_apply_acid_slow_local(duration, slow_factor)


## Called on the authoritative host (e.g., by ZombieEnemy) to deal damage to ANY peer's player.
func apply_server_damage(amount: float, source_pos: Vector3) -> void:
	if amount <= 0.0 or is_dead or is_downed or is_extraction_secured:
		return
	if NetworkManager != null and NetworkManager.is_multiplayer_active():
		if peer_id == NetworkManager.get_local_peer_id():
			take_damage(amount, source_pos)
		else:
			rpc_receive_damage.rpc_id(peer_id, amount, source_pos)
	else:
		take_damage(amount, source_pos)


@rpc("any_peer", "call_local", "reliable")
func rpc_receive_damage(amount: float, source_pos: Vector3) -> void:
	var sender: int = multiplayer.get_remote_sender_id()
	if sender != 0 and sender != 1:
		return # Only host (peer 1) may deal authoritative damage
	take_damage(amount, source_pos)


@rpc("any_peer", "call_local", "reliable")
func rpc_teleport_to_spawn(spawn_transform: Transform3D, is_hub: bool) -> void:
	var sender: int = multiplayer.get_remote_sender_id()
	if sender != 0 and sender != 1:
		return # Only host/server (peer 1) may teleport players to spawn
	if not is_local_player():
		global_transform = spawn_transform
		sync_position = spawn_transform.origin
		sync_yaw = rotation.y
		return
	if is_hub:
		reset_for_hub(spawn_transform)
	else:
		reset_for_new_run(spawn_transform, MetaProgression.get_effective_loadout())


@rpc("authority", "call_remote", "unreliable")
func rpc_play_remote_fire_fx(
	muzzle_pos: Vector3,
	tracer_end: Vector3,
	wid: StringName,
	pap_tier: int,
	tracer_col: Color
) -> void:
	if is_local_player():
		return
	_tp_muzzle_timer = 0.06
	if _tp_muzzle_flash != null:
		_tp_muzzle_flash.visible = true
	AudioManager.play_remote_gunshot(muzzle_pos, wid, pap_tier)
	_spawn_remote_tracer(muzzle_pos, tracer_end, tracer_col, pap_tier > 0)


func take_damage(amount: float, source_pos: Vector3) -> void:
	if is_dead or is_downed or is_extraction_secured or not combat_enabled or amount <= 0.0:
		return
	current_health = maxf(0.0, current_health - amount)
	sync_health = current_health
	_time_since_damage = 0.0
	_damage_punch_roll = deg_to_rad(5.5 if randf() > 0.5 else -5.5)
	if is_local_player():
		AudioManager.play_player_hit()
	health_changed.emit(current_health, max_health)
	player_damaged.emit(amount, source_pos)

	if current_health <= 0.0:
		var use_downed: bool = force_solo_downed or (NetworkManager != null and NetworkManager.is_multiplayer_active())
		if use_downed:
			enter_downed_state()
		else:
			enter_dead_state()


func enter_downed_state(bleedout_sec: float = 45.0) -> void:
	if is_downed or is_dead:
		return
	is_downed = true
	current_health = 0.0
	sync_health = 0.0
	sync_downed = true
	sync_bleedout_remaining = bleedout_sec
	sync_revive_progress = 0.0
	sync_anim_state = AnimState.DOWNED
	_is_sprinting = false
	_is_crouching = false
	_is_ads = false
	_acid_slow_timer = 0.0
	_acid_slow_factor = 0.0
	if _current_weapon != null and is_instance_valid(_current_weapon):
		_current_weapon.cancel_reload()
	if is_local_player():
		AudioManager.play_player_downed()
	apply_authority_presentation()
	health_changed.emit(0.0, max_health)
	player_downed.emit(peer_id)


func revive_from_downed(restored_hp: float = -1.0) -> void:
	if not is_downed:
		return
	is_downed = false
	is_dead = false
	_acid_slow_timer = 0.0
	_acid_slow_factor = 0.0
	var target_hp: float = restored_hp if restored_hp > 0.0 else (max_health * 0.5)
	current_health = clampf(target_hp, 1.0, max_health)
	sync_health = current_health
	sync_downed = false
	sync_dead = false
	sync_bleedout_remaining = 45.0
	sync_revive_progress = 0.0
	_time_since_damage = 0.0
	if is_local_player():
		AudioManager.play_revive_complete()
	apply_authority_presentation()
	health_changed.emit(current_health, max_health)
	player_revived.emit(peer_id)


func enter_dead_state() -> void:
	if is_dead:
		return
	is_dead = true
	is_downed = false
	_is_ads = false
	_acid_slow_timer = 0.0
	_acid_slow_factor = 0.0
	current_health = 0.0
	sync_health = 0.0
	sync_downed = false
	sync_dead = true
	sync_anim_state = AnimState.DEAD
	velocity = Vector3.ZERO
	apply_authority_presentation()
	health_changed.emit(0.0, max_health)
	player_died.emit()


func set_downed_timers(bleedout_rem: float, rev_prog: float) -> void:
	sync_bleedout_remaining = bleedout_rem
	sync_revive_progress = rev_prog


func perform_melee_attack() -> bool:
	if not is_local_player() or is_dead or is_downed or not combat_enabled or _melee_cooldown > 0.0:
		return false

	_melee_cooldown = MELEE_COOLDOWN
	_melee_anim_timer = MELEE_ANIM_DURATION
	if _current_weapon != null and is_instance_valid(_current_weapon):
		_current_weapon.cancel_reload()

	AudioManager.play_melee_swing()
	_crosshair_kick = minf(_crosshair_kick + 0.8, 1.8)

	var cam_pos: Vector3 = _camera.global_position
	var cam_fwd: Vector3 = -_camera.global_transform.basis.z

	if NetworkManager != null and NetworkManager.is_multiplayer_active():
		melee_validation_requested.emit(cam_pos, cam_fwd)
		return true

	# Single-player direct melee check
	var best_zombie: ZombieEnemy = null
	var best_dist: float = MELEE_REACH + 0.1
	var tree: SceneTree = get_tree()
	if tree != null:
		for node in tree.get_nodes_in_group(&"zombies"):
			if not is_instance_valid(node) or not (node is ZombieEnemy):
				continue
			var z := node as ZombieEnemy
			if not z.is_alive():
				continue
			var z_chest: Vector3 = z.global_position + Vector3(0.0, 1.15, 0.0)
			var to_z: Vector3 = z_chest - cam_pos
			var dist: float = to_z.length()
			if dist <= MELEE_REACH and dist < best_dist:
				var dir: Vector3 = to_z / maxf(dist, 0.001)
				if cam_fwd.dot(dir) >= 0.45 or dist < 1.25:
					best_dist = dist
					best_zombie = z

	if best_zombie != null:
		var hit_point: Vector3 = best_zombie.global_position + Vector3(0.0, 1.15, 0.0)
		var res: Dictionary = best_zombie.receive_damage(MELEE_DAMAGE, 1.0, false, hit_point, -cam_fwd)
		if bool(res.get("hit", false)):
			AudioManager.play_melee_hit()
			last_melee_hit_pos = hit_point
			last_melee_hit_armor = bool(res.get("armor_hit", false))
			melee_hit_confirmed.emit(bool(res.get("is_kill", false)), float(res.get("damage", MELEE_DAMAGE)))

	return true


func throw_frag_grenade() -> bool:
	if not is_local_player() or is_dead or is_downed or not combat_enabled:
		return false
	if current_grenades <= 0 or _grenade_cooldown > 0.0:
		return false

	current_grenades -= 1
	_grenade_cooldown = GRENADE_COOLDOWN
	grenades_changed.emit(current_grenades, max_grenades)

	var forward: Vector3 = -_camera.global_transform.basis.z
	var right: Vector3 = _camera.global_transform.basis.x
	var spawn_pos: Vector3 = _camera.global_position + forward * 0.72 + right * 0.16 - Vector3(0.0, 0.08, 0.0)
	var throw_vel: Vector3 = forward * 15.5 + Vector3.UP * 4.4 + velocity * 0.35

	AudioManager.play_grenade_throw()
	_crosshair_kick = minf(_crosshair_kick + 0.65, 1.8)

	if NetworkManager != null and NetworkManager.is_multiplayer_active():
		grenade_throw_requested.emit(spawn_pos, throw_vel)
		return true

	var grenade := FragGrenade.new()
	grenade.detonated.connect(_on_grenade_detonated)
	var parent_node: Node = _projectile_container if (_projectile_container != null and is_instance_valid(_projectile_container)) else get_parent()
	parent_node.add_child(grenade)
	grenade.launch(spawn_pos, throw_vel)
	return true


func get_crosshair_spread() -> float:
	var horiz_speed: float = Vector2(velocity.x, velocity.z).length()
	var move_spread: float = clampf(horiz_speed / SPRINT_SPEED, 0.0, 1.0) * 10.0
	var air_spread: float = 0.0 if is_on_floor() else 8.0
	var sprint_spread: float = 6.0 if _is_sprinting else 0.0
	var crouch_bonus: float = -3.0 if _is_crouching else 0.0
	var raw: float = maxf(0.0, move_spread + air_spread + sprint_spread + crouch_bonus + _crosshair_kick * 12.0)
	return lerpf(raw, raw * 0.35, _ads_blend)


func _clear_inventory() -> void:
	for w in _weapons:
		if w != null and is_instance_valid(w):
			_disconnect_weapon_signals(w)
			w.queue_free()
	_weapons.clear()
	_current_weapon = null
	_active_slot = 0


func _activate_slot(slot_idx: int) -> void:
	if _weapons.is_empty():
		_current_weapon = null
		_active_slot = 0
		weapon_equipped.emit(null)
		_emit_inventory_changed()
		return

	_active_slot = clampi(slot_idx, 0, _weapons.size() - 1)
	for i in range(_weapons.size()):
		var w: WeaponBase = _weapons[i]
		if w == null or not is_instance_valid(w):
			continue
		var is_active: bool = (i == _active_slot)
		w.visible = is_active
		w.set_process(is_active)

	_current_weapon = _weapons[_active_slot]
	if _current_weapon != null:
		var use_rifle_pose: bool = _current_weapon.is_two_handed_rifle
		if _left_arm_pistol != null:
			_left_arm_pistol.visible = not use_rifle_pose
		if _left_arm_rifle != null:
			_left_arm_rifle.visible = use_rifle_pose
	sync_weapon_id = _current_weapon.weapon_id if _current_weapon != null else &""
	weapon_equipped.emit(_current_weapon)
	_emit_inventory_changed()


func _emit_inventory_changed() -> void:
	var summary: Array = []
	for w in _weapons:
		if w != null and is_instance_valid(w):
			summary.append({
				"id": w.weapon_id,
				"name": w.get_hud_display_name(),
				"pap_tier": w.pack_a_punch_tier,
				"elemental_mod": w.elemental_mod,
			})
	inventory_changed.emit(summary, _active_slot)


func _build_player_nodes() -> void:
	if get_node_or_null("PlayerCollider") == null:
		var col := CollisionShape3D.new()
		col.name = "PlayerCollider"
		var capsule := CapsuleShape3D.new()
		capsule.radius = 0.42
		capsule.height = 1.80
		col.shape = capsule
		col.position = Vector3(0.0, 0.90, 0.0)
		add_child(col)

	_head = get_node_or_null("Head") as Node3D
	if _head == null:
		_head = Node3D.new()
		_head.name = "Head"
		_head.position = Vector3(0.0, HEAD_HEIGHT_STAND, 0.0)
		add_child(_head)

	_camera = _head.get_node_or_null("Camera3D") as Camera3D
	if _camera == null:
		_camera = Camera3D.new()
		_camera.name = "Camera3D"
		_camera.fov = GameSettings.base_fov
		_camera.near = 0.04
		_camera.far = 220.0
		_head.add_child(_camera)

	_audio_listener = _camera.get_node_or_null("AudioListener3D") as AudioListener3D
	if _audio_listener == null:
		_audio_listener = AudioListener3D.new()
		_audio_listener.name = "AudioListener3D"
		_camera.add_child(_audio_listener)

	_weapon_pivot = _camera.get_node_or_null("WeaponPivot") as Node3D
	if _weapon_pivot == null:
		_weapon_pivot = Node3D.new()
		_weapon_pivot.name = "WeaponPivot"
		_weapon_pivot.position = WEAPON_BASE_POS
		_camera.add_child(_weapon_pivot)

	if _viewmodel_hands == null and not GrimeMaterials.is_headless():
		_build_viewmodel_hands()

	_knife_pivot = _camera.get_node_or_null("CombatKnifePivot") as Node3D
	if _knife_pivot == null:
		_knife_pivot = Node3D.new()
		_knife_pivot.name = "CombatKnifePivot"
		_knife_pivot.position = Vector3(0.24, -0.20, -0.35)
		_knife_pivot.visible = false
		_camera.add_child(_knife_pivot)

		var mat_blade := GrimeMaterials.gunmetal(Color(0.32, 0.34, 0.38), 0.20, 0.25, 0.94)
		var mat_hilt := GrimeMaterials.gunmetal(Color(0.06, 0.065, 0.07), 0.42, 0.25, 0.85)
		var mat_wrap := GrimeMaterials.leather(Color(0.14, 0.11, 0.08), 0.45)
		MeshBuilder.add_mesh_part(_knife_pivot, "KnifeHandle", WeaponBase.create_beveled_box(Vector3(0.026, 0.11, 0.034), 0.004), mat_wrap, Vector3(0.0, -0.05, 0.0), Vector3.ZERO, false)
		MeshBuilder.add_mesh_part(_knife_pivot, "KnifePommel", WeaponBase.create_beveled_box(Vector3(0.030, 0.016, 0.038), 0.003), mat_hilt, Vector3(0.0, -0.108, 0.0), Vector3.ZERO, false)
		MeshBuilder.add_mesh_part(_knife_pivot, "KnifeGuard", WeaponBase.create_beveled_box(Vector3(0.058, 0.012, 0.050), 0.003), mat_hilt, Vector3(0.0, 0.01, 0.0), Vector3.ZERO, false)
		MeshBuilder.add_mesh_part(_knife_pivot, "KnifeBlade", WeaponBase.create_beveled_box(Vector3(0.008, 0.175, 0.034), 0.003), mat_blade, Vector3(0.0, 0.105, -0.006), Vector3.ZERO, false)
		if not GrimeMaterials.is_headless():
			var knife_hand := _create_gloved_right_hand("KnifeHand", Vector3(0.012, -0.052, 0.012), Vector3.ZERO)
			_knife_pivot.add_child(knife_hand)


func _build_third_person_rig() -> void:
	_tp_rig = Node3D.new()
	_tp_rig.name = "ThirdPersonRig"
	add_child(_tp_rig)

	# Distinct squad accent colors per peer_id so teammates stand out clearly
	var accent_palette: Array[Color] = [
		Color(0.24, 0.68, 0.96), # Host: Tactical Cyan-Blue
		Color(0.28, 0.86, 0.46), # Peer 2: Recon Green
		Color(0.96, 0.66, 0.20), # Peer 3: Amber Gold
		Color(0.86, 0.36, 0.92), # Peer 4: Violet
	]
	var accent_col: Color = accent_palette[abs(peer_id - 1) % accent_palette.size()]
	var mat_suit := MeshBuilder.create_flat_material(Color(0.22, 0.26, 0.32), 0.85, 0.12)
	var mat_vest := MeshBuilder.create_flat_material(accent_col.darkened(0.32), 0.78, 0.18)
	var mat_helmet := MeshBuilder.create_flat_material(Color(0.18, 0.21, 0.26), 0.70, 0.28)
	var mat_visor := MeshBuilder.create_flat_material(accent_col, 0.18, 0.2, accent_col, 2.2)
	var mat_gun := MeshBuilder.create_flat_material(Color(0.14, 0.16, 0.19), 0.48, 0.62)
	var mat_flash := MeshBuilder.create_unshaded_material(Color(1.0, 0.86, 0.34), 0.95)

	# Legs
	_tp_leg_l = Node3D.new()
	_tp_leg_l.name = "TPLegL"
	_tp_leg_l.position = Vector3(-0.15, 0.78, 0.0)
	_tp_rig.add_child(_tp_leg_l)
	MeshBuilder.add_mesh_part(_tp_leg_l, "LegMeshL", MeshBuilder.create_faceted_box(Vector3(0.18, 0.78, 0.20)), mat_suit, Vector3(0.0, -0.39, 0.0))

	_tp_leg_r = Node3D.new()
	_tp_leg_r.name = "TPLegR"
	_tp_leg_r.position = Vector3(0.15, 0.78, 0.0)
	_tp_rig.add_child(_tp_leg_r)
	MeshBuilder.add_mesh_part(_tp_leg_r, "LegMeshR", MeshBuilder.create_faceted_box(Vector3(0.18, 0.78, 0.20)), mat_suit, Vector3(0.0, -0.39, 0.0))

	# Torso & tactical vest (faces -Z matching player forward)
	_tp_torso = Node3D.new()
	_tp_torso.name = "TPTorso"
	_tp_torso.position = Vector3(0.0, 0.82, 0.0)
	_tp_rig.add_child(_tp_torso)
	MeshBuilder.add_mesh_part(_tp_torso, "TorsoCore", MeshBuilder.create_faceted_box(Vector3(0.50, 0.62, 0.28)), mat_suit, Vector3(0.0, 0.31, 0.0))
	MeshBuilder.add_mesh_part(_tp_torso, "TacticalVest", MeshBuilder.create_faceted_box(Vector3(0.54, 0.44, 0.33)), mat_vest, Vector3(0.0, 0.34, 0.0))
	MeshBuilder.add_mesh_part(_tp_torso, "Backpack", MeshBuilder.create_faceted_box(Vector3(0.36, 0.40, 0.18)), mat_helmet, Vector3(0.0, 0.34, 0.21))

	# Head & glowing tactical visor facing -Z
	_tp_head = Node3D.new()
	_tp_head.name = "TPHead"
	_tp_head.position = Vector3(0.0, 0.68, 0.0)
	_tp_torso.add_child(_tp_head)
	MeshBuilder.add_mesh_part(_tp_head, "Helmet", MeshBuilder.create_faceted_box(Vector3(0.34, 0.34, 0.34)), mat_helmet, Vector3(0.0, 0.17, 0.0))
	MeshBuilder.add_mesh_part(_tp_head, "Visor", MeshBuilder.create_faceted_box(Vector3(0.28, 0.10, 0.06)), mat_visor, Vector3(0.0, 0.19, -0.17), Vector3.ZERO, false)

	# Arms + 3rd-person rifle & muzzle flash
	_tp_arm_l = Node3D.new()
	_tp_arm_l.name = "TPArmL"
	_tp_arm_l.position = Vector3(-0.34, 0.54, 0.0)
	_tp_torso.add_child(_tp_arm_l)
	MeshBuilder.add_mesh_part(_tp_arm_l, "ArmMeshL", MeshBuilder.create_faceted_box(Vector3(0.14, 0.54, 0.14)), mat_suit, Vector3(0.0, -0.24, 0.0))

	_tp_arm_r = Node3D.new()
	_tp_arm_r.name = "TPArmR"
	_tp_arm_r.position = Vector3(0.34, 0.54, 0.0)
	_tp_torso.add_child(_tp_arm_r)
	MeshBuilder.add_mesh_part(_tp_arm_r, "ArmMeshR", MeshBuilder.create_faceted_box(Vector3(0.14, 0.54, 0.14)), mat_suit, Vector3(0.0, -0.24, 0.0))
	MeshBuilder.add_mesh_part(_tp_arm_r, "TPWeapon", MeshBuilder.create_faceted_box(Vector3(0.09, 0.14, 0.62)), mat_gun, Vector3(-0.04, -0.44, -0.26))

	_tp_muzzle_flash = Node3D.new()
	_tp_muzzle_flash.name = "TPMuzzleFlash"
	_tp_muzzle_flash.position = Vector3(-0.04, -0.44, -0.62)
	_tp_muzzle_flash.visible = false
	_tp_arm_r.add_child(_tp_muzzle_flash)
	MeshBuilder.add_mesh_part(_tp_muzzle_flash, "FlashBlob", MeshBuilder.create_faceted_sphere(0.12, 6, 4), mat_flash, Vector3.ZERO, Vector3.ZERO, false)

	# Floating billboard nametag & downed/revive indicator
	_tp_nametag = Label3D.new()
	_tp_nametag.name = "PlayerNametag"
	_tp_nametag.position = Vector3(0.0, 2.15, 0.0)
	_tp_nametag.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	_tp_nametag.pixel_size = 0.0052
	_tp_nametag.font_size = 34
	_tp_nametag.outline_size = 10
	_tp_nametag.modulate = accent_col.lightened(0.35)
	_tp_nametag.outline_modulate = Color(0.02, 0.03, 0.06)
	add_child(_tp_nametag)

	_tp_status_tag = Label3D.new()
	_tp_status_tag.name = "PlayerStatusTag"
	_tp_status_tag.position = Vector3(0.0, 2.48, 0.0)
	_tp_status_tag.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	_tp_status_tag.pixel_size = 0.0055
	_tp_status_tag.font_size = 36
	_tp_status_tag.outline_size = 10
	_tp_status_tag.modulate = Color(1.0, 0.34, 0.22)
	_tp_status_tag.outline_modulate = Color(0.05, 0.02, 0.02)
	_tp_status_tag.visible = false
	add_child(_tp_status_tag)


func _ensure_synchronizer() -> void:
	_synchronizer = get_node_or_null("MultiplayerSynchronizer") as MultiplayerSynchronizer
	if _synchronizer == null:
		_synchronizer = MultiplayerSynchronizer.new()
		_synchronizer.name = "MultiplayerSynchronizer"
		_synchronizer.root_path = NodePath("..")
		_synchronizer.replication_interval = 0.04 # ~25 Hz
		_synchronizer.delta_interval = 0.04

		var config := SceneReplicationConfig.new()
		for prop in [
			NodePath(":sync_position"),
			NodePath(":sync_yaw"),
			NodePath(":sync_pitch"),
			NodePath(":sync_anim_state"),
			NodePath(":sync_weapon_id"),
			NodePath(":sync_health"),
			NodePath(":sync_max_health"),
			NodePath(":sync_downed"),
			NodePath(":sync_bleedout_remaining"),
			NodePath(":sync_revive_progress"),
			NodePath(":sync_dead"),
		]:
			config.add_property(prop)
			config.property_set_replication_mode(prop, SceneReplicationConfig.REPLICATION_MODE_ALWAYS)
		_synchronizer.replication_config = config
		add_child(_synchronizer)
	_synchronizer.set_multiplayer_authority(peer_id)


func _update_movement(delta: float) -> void:
	var input_vec: Vector2 = Vector2.ZERO
	if InputHelper.is_mouse_captured() or DisplayServer.get_name() == "headless":
		input_vec = Input.get_vector(&"move_left", &"move_right", &"move_forward", &"move_backward")
	var wish_dir: Vector3 = (transform.basis * Vector3(input_vec.x, 0.0, input_vec.y))
	wish_dir.y = 0.0
	if wish_dir.length_squared() > 0.001:
		wish_dir = wish_dir.normalized()

	var moving_forward: bool = input_vec.y < -0.1
	var reloading: bool = _current_weapon != null and _current_weapon.is_reloading
	_is_ads = combat_enabled and (not is_downed) and (not reloading) and (_melee_anim_timer <= 0.0) and InputHelper.is_mouse_captured() and Input.is_action_pressed(&"ads")
	_is_crouching = (not is_downed) and Input.is_action_pressed(&"crouch") and is_on_floor()
	_is_sprinting = (not is_downed) and (not _is_crouching) and (not _is_ads) and Input.is_action_pressed(&"sprint") and moving_forward and is_on_floor() and not reloading

	var target_speed: float = WALK_SPEED
	if is_downed:
		target_speed = DOWNED_CRAWL_SPEED
	elif _is_crouching:
		target_speed = CROUCH_SPEED
	elif _is_sprinting:
		target_speed = SPRINT_SPEED
	elif _is_ads:
		target_speed = WALK_SPEED * 0.78

	if _acid_slow_timer > 0.0:
		target_speed *= (1.0 - clampf(_acid_slow_factor, 0.0, 0.55))

	var target_vel: Vector3 = wish_dir * target_speed

	var accel: float = AIR_ACCEL
	if is_on_floor():
		accel = GROUND_ACCEL if wish_dir.length_squared() > 0.01 else GROUND_DECEL

	velocity.x = lerpf(velocity.x, target_vel.x, minf(delta * accel, 1.0))
	velocity.z = lerpf(velocity.z, target_vel.z, minf(delta * accel, 1.0))

	if is_on_floor():
		if not _was_on_floor:
			_land_dip = -0.048
		if (not is_downed) and (not _is_crouching) and Input.is_action_just_pressed(&"jump") and InputHelper.is_mouse_captured():
			velocity.y = JUMP_VELOCITY
	else:
		velocity.y -= GRAVITY * delta

	_was_on_floor = is_on_floor()
	move_and_slide()


func _update_weapon_input() -> void:
	if not combat_enabled or not InputHelper.is_mouse_captured():
		return

	if Input.is_action_just_pressed(&"melee"):
		if perform_melee_attack():
			return

	if Input.is_action_just_pressed(&"weapon_slot_1"):
		switch_to_slot(0)
	elif Input.is_action_just_pressed(&"weapon_slot_2"):
		switch_to_slot(1)
	elif Input.is_action_just_pressed(&"weapon_swap"):
		cycle_weapon(1)

	if Input.is_action_just_pressed(&"throw_grenade"):
		if throw_frag_grenade():
			return

	if _current_weapon == null or _melee_anim_timer > 0.08:
		return

	if Input.is_action_just_pressed(&"reload"):
		_current_weapon.start_reload()
		return

	var want_fire: bool = Input.is_action_pressed(&"fire") if _current_weapon.automatic else Input.is_action_just_pressed(&"fire")
	if want_fire:
		var move_factor: float = clampf(Vector2(velocity.x, velocity.z).length() / WALK_SPEED, 0.0, 1.5)
		if not is_on_floor():
			move_factor += 0.6
		var spread_mult: float = lerpf(1.0, 0.42, _ads_blend)
		_current_weapon.try_fire(_camera, move_factor, spread_mult)


func _update_camera_and_viewmodel(delta: float) -> void:
	# Smooth ADS blend
	var target_ads: float = 1.0 if (_is_ads and combat_enabled and not is_downed) else 0.0
	_ads_blend = lerpf(_ads_blend, target_ads, minf(delta * 14.0, 1.0))

	# Two-stage spring recoil recovery (never mutates _pitch_rad so manual camera look stays pure)
	_recoil_pitch_offset += _recoil_pitch_vel * delta
	_recoil_pitch_vel = lerpf(_recoil_pitch_vel, 0.0, minf(delta * 20.0, 1.0))
	_recoil_pitch_offset = clampf(_recoil_pitch_offset, 0.0, deg_to_rad(11.0))
	_recoil_pitch_offset = lerpf(_recoil_pitch_offset, 0.0, minf(delta * 10.5, 1.0))
	_recoil_yaw_offset = lerpf(_recoil_yaw_offset, 0.0, minf(delta * 12.0, 1.0))
	_recoil_roll_offset = lerpf(_recoil_roll_offset, 0.0, minf(delta * 13.0, 1.0))
	_damage_punch_roll = lerpf(_damage_punch_roll, 0.0, minf(delta * 9.0, 1.0))
	_crosshair_kick = lerpf(_crosshair_kick, 0.0, minf(delta * 10.0, 1.0))
	_shot_fov_punch = lerpf(_shot_fov_punch, 0.0, minf(delta * 14.0, 1.0))

	# Localized procedural camera shake (decays smoothly, skipped headless)
	var shake_pitch: float = 0.0
	var shake_yaw: float = 0.0
	var shake_roll: float = 0.0
	if _shake_trauma > 0.001 and DisplayServer.get_name() != "headless":
		_shake_time += delta
		var mag: float = _shake_trauma * _shake_trauma
		shake_pitch = sin(_shake_time * 43.0) * deg_to_rad(3.2) * mag
		shake_yaw = cos(_shake_time * 37.0) * deg_to_rad(2.4) * mag
		shake_roll = sin(_shake_time * 51.0) * deg_to_rad(4.2) * mag
		_shake_trauma = maxf(0.0, _shake_trauma - delta * _shake_decay_rate)

	var target_head_y: float = HEAD_HEIGHT_STAND
	if is_downed:
		target_head_y = HEAD_HEIGHT_DOWNED
	elif _is_crouching:
		target_head_y = HEAD_HEIGHT_CROUCH
	_head.position.y = lerpf(_head.position.y, target_head_y, minf(delta * 10.0, 1.0))

	_head.rotation.x = clampf(_pitch_rad + _recoil_pitch_offset + shake_pitch, deg_to_rad(-88.0), deg_to_rad(88.0))
	_head.rotation.y = _recoil_yaw_offset + shake_yaw
	_head.rotation.z = _damage_punch_roll + _recoil_roll_offset + shake_roll + (deg_to_rad(-12.0) if is_downed else 0.0)

	# Smooth sprint / ADS / heavy-shot FOV shifts
	var sprint_fov: float = GameSettings.sprint_fov_bonus if _is_sprinting else 0.0
	var ads_fov: float = GameSettings.ads_fov_offset * _ads_blend
	var target_fov: float = clampf(GameSettings.base_fov + sprint_fov + ads_fov + _shot_fov_punch, 52.0, 108.0)
	_camera.fov = lerpf(_camera.fov, target_fov, minf(delta * 12.0, 1.0))

	if not combat_enabled or is_downed:
		return

	if _knife_pivot != null:
		if _melee_anim_timer > 0.0:
			var u: float = 1.0 - (_melee_anim_timer / MELEE_ANIM_DURATION)
			var slash: float = sin(u * PI)
			_knife_pivot.visible = true
			_knife_pivot.position = Vector3(lerpf(0.28, -0.22, u), lerpf(-0.18, -0.05, slash), lerpf(-0.28, -0.56, slash))
			_knife_pivot.rotation_degrees = Vector3(lerpf(-10.0, -72.0, slash), lerpf(-20.0, 48.0, u), lerpf(15.0, -68.0, u))
		else:
			_knife_pivot.visible = false

	var horiz_speed: float = Vector2(velocity.x, velocity.z).length()
	var move_ratio: float = clampf(horiz_speed / WALK_SPEED, 0.0, 1.5) if is_on_floor() else 0.0
	if move_ratio > 0.08:
		var bob_freq: float = 12.5 if _is_sprinting else 9.0
		_bob_phase += delta * bob_freq * minf(move_ratio, 1.25)
	else:
		_bob_phase = lerpf(_bob_phase, 0.0, minf(delta * 6.0, 1.0))

	_breath_time += delta
	var breath_scale: float = lerpf(1.0, 0.22, _ads_blend)
	var breath_x: float = sin(_breath_time * 1.35) * 0.0022 * breath_scale
	var breath_y: float = sin(_breath_time * 2.70) * 0.0014 * breath_scale

	var bob_scale: float = lerpf(1.0, 0.25, _ads_blend)
	var bob_x: float = cos(_bob_phase) * 0.011 * move_ratio * bob_scale
	var bob_y: float = absf(sin(_bob_phase)) * -0.013 * move_ratio * bob_scale
	var bob_roll: float = sin(_bob_phase) * 0.018 * move_ratio * bob_scale

	_sway_offset = _sway_offset.lerp(Vector2.ZERO, minf(delta * 11.0, 1.0))
	_land_dip = lerpf(_land_dip, 0.0, minf(delta * 12.0, 1.0))

	var recoil_z: float = _current_weapon.recoil_offset_z if _current_weapon != null else 0.0
	var recoil_pitch: float = _current_weapon.recoil_rot_x if _current_weapon != null else 0.0

	var sprint_offset := Vector3(-0.02, -0.035, 0.02) if _is_sprinting else Vector3.ZERO
	var sprint_rot := Vector3(deg_to_rad(-10.0), deg_to_rad(14.0), deg_to_rad(-8.0)) if _is_sprinting else Vector3.ZERO

	var reload_rot := Vector3.ZERO
	var reload_pos := Vector3.ZERO
	if _current_weapon != null and _current_weapon.is_reloading:
		var p: float = _current_weapon.get_reload_progress()
		var arc: float = sin(p * PI)
		reload_rot = Vector3(deg_to_rad(16.0 * arc), deg_to_rad(-14.0 * arc), deg_to_rad(28.0 * arc))
		reload_pos = Vector3(-0.03 * arc, -0.045 * arc, 0.02 * arc)

	var melee_dip: Vector3 = Vector3(0.0, -0.22, 0.08) if _melee_anim_timer > 0.0 else Vector3.ZERO
	var base_weapon_pos: Vector3 = WEAPON_BASE_POS.lerp(WEAPON_ADS_POS, _ads_blend)
	var target_pos: Vector3 = base_weapon_pos + Vector3(bob_x + breath_x + _sway_offset.x, bob_y + breath_y + _sway_offset.y + _land_dip, recoil_z) + sprint_offset + reload_pos + melee_dip
	_weapon_pivot.position = _weapon_pivot.position.lerp(target_pos, minf(delta * 20.0, 1.0))

	var target_rot := Vector3(recoil_pitch, 0.0, -_sway_offset.x * 2.4 + bob_roll) + sprint_rot + reload_rot
	_weapon_pivot.rotation = _weapon_pivot.rotation.lerp(target_rot, minf(delta * 18.0, 1.0))


func _update_health_regen(delta: float) -> void:
	if not combat_enabled:
		return
	_time_since_damage += delta
	if _time_since_damage >= REGEN_DELAY and current_health < max_health:
		var prev_hp: float = current_health
		current_health = minf(max_health, current_health + REGEN_RATE * delta)
		sync_health = current_health
		if not is_equal_approx(prev_hp, current_health):
			health_changed.emit(current_health, max_health)


func _on_weapon_fired(pitch_kick: float, yaw_kick: float, spread_kick: float) -> void:
	_fire_anim_timer = 0.16
	# Clean snappy recoil impulse with smooth spring follow-through
	_recoil_pitch_offset = minf(_recoil_pitch_offset + pitch_kick * 0.65, deg_to_rad(10.5))
	_recoil_pitch_vel = minf(_recoil_pitch_vel + pitch_kick * 7.5, deg_to_rad(36.0))
	_recoil_yaw_offset = clampf(_recoil_yaw_offset + yaw_kick, deg_to_rad(-4.0), deg_to_rad(4.0))
	_recoil_roll_offset = clampf(_recoil_roll_offset + yaw_kick * 1.35, deg_to_rad(-2.8), deg_to_rad(2.8))
	_crosshair_kick = minf(_crosshair_kick + spread_kick, 1.8)
	if _current_weapon != null and is_instance_valid(_current_weapon):
		var punch: float = _current_weapon.get_shot_fov_punch()
		_shot_fov_punch = minf(_shot_fov_punch + punch * 0.65, 3.8)


func _on_weapon_network_shot_fired(payload: Dictionary) -> void:
	if not is_local_player():
		return
	if NetworkManager != null and NetworkManager.is_multiplayer_active():
		var muzzle_pos: Vector3 = payload.get("muzzle_pos", global_position + Vector3(0.0, 1.4, 0.0))
		var tracer_end: Vector3 = payload.get("first_tracer_end", muzzle_pos + Vector3.FORWARD * 12.0)
		var wid: StringName = payload.get("weapon_id", &"starter_pistol")
		var pap_tier: int = int(payload.get("pap_tier", 0))
		var tracer_col: Color = payload.get("tracer_color", Color(1.0, 0.88, 0.55))
		rpc_play_remote_fire_fx.rpc(muzzle_pos, tracer_end, wid, pap_tier, tracer_col)
		shot_validation_requested.emit(payload)


func _on_grenade_detonated(_world_pos: Vector3, enemies_hit: int, enemies_killed: int) -> void:
	if enemies_hit > 0:
		AudioManager.play_hitmarker()
		grenade_hit_confirmed.emit(false, enemies_killed > 0, enemies_hit, enemies_killed)


func _spawn_remote_tracer(start_pos: Vector3, end_pos: Vector3, color: Color, thick: bool) -> void:
	var scene_root: Node = get_tree().current_scene
	if scene_root == null:
		return
	var delta_vec: Vector3 = end_pos - start_pos
	var dist: float = delta_vec.length()
	if dist < 0.25:
		return
	var beam_length: float = minf(dist, 55.0)
	var mid_pos: Vector3 = start_pos + delta_vec.normalized() * (beam_length * 0.5)
	var tracer := MeshInstance3D.new()
	var box := BoxMesh.new()
	var thickness: float = 0.036 if thick else 0.016
	box.size = Vector3(thickness, thickness, beam_length)
	tracer.mesh = box
	tracer.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var mat := MeshBuilder.create_unshaded_material(color, 0.85)
	tracer.material_override = mat
	scene_root.add_child(tracer)
	var dir: Vector3 = delta_vec.normalized()
	var up_ref: Vector3 = Vector3.UP if absf(dir.dot(Vector3.UP)) < 0.98 else Vector3.RIGHT
	tracer.global_position = mid_pos
	tracer.look_at(end_pos, up_ref)
	var tween: Tween = tracer.create_tween()
	tween.tween_property(mat, "albedo_color:a", 0.0, 0.08)
	tween.tween_callback(tracer.queue_free)


func _build_viewmodel_hands() -> void:
	_viewmodel_hands = Node3D.new()
	_viewmodel_hands.name = "ViewmodelHands"
	_weapon_pivot.add_child(_viewmodel_hands)

	# Right trigger/grip hand + forearm + rolled cuff
	var right_hand := _create_gloved_right_hand("RightArmHand", Vector3.ZERO, Vector3.ZERO)
	_viewmodel_hands.add_child(right_hand)

	# Left support hand/arm: two poses (pistol Weaver cup vs rifle forend grip)
	_left_arm_pistol = _create_left_support_arm("LeftArmPistol", false)
	_viewmodel_hands.add_child(_left_arm_pistol)

	_left_arm_rifle = _create_left_support_arm("LeftArmRifle", true)
	_left_arm_rifle.visible = false
	_viewmodel_hands.add_child(_left_arm_rifle)


func _vm_hand_materials() -> Dictionary:
	var mat_skin: Material = GrimeMaterials.shared("vm_skin_v2", func() -> Material:
		return GrimeMaterials.corpse_skin(Color(0.68, 0.56, 0.48), 0.06, 3.1)
	)
	var mat_glove: Material = GrimeMaterials.shared("vm_glove_v2", func() -> Material:
		return GrimeMaterials.leather(Color(0.20, 0.17, 0.14), 0.35)
	)
	var mat_knuckle: Material = GrimeMaterials.shared("vm_knuckle_v2", func() -> Material:
		return GrimeMaterials.leather(Color(0.28, 0.24, 0.20), 0.28)
	)
	var mat_sleeve: Material = GrimeMaterials.shared("vm_sleeve_v2", func() -> Material:
		return GrimeMaterials.ragged_cloth(Color(0.32, 0.34, 0.28), 0.45, 0.0, -10.0, 10.0, 2.5, 0.08)
	)
	return {
		"skin": mat_skin,
		"glove": mat_glove,
		"knuckle": mat_knuckle,
		"sleeve": mat_sleeve,
	}


func _add_smooth_part(parent: Node3D, part_name: String, mesh: Mesh, mat: Material, pos: Vector3, rot_deg: Vector3 = Vector3.ZERO) -> MeshInstance3D:
	return MeshBuilder.add_mesh_part(parent, part_name, mesh, mat, pos, rot_deg, false)


func _add_segment_between(parent: Node3D, part_name: String, p_from: Vector3, p_to: Vector3, r_from: float, r_to: float, mat: Material, segs: int = 12) -> void:
	var delta_v: Vector3 = p_to - p_from
	var length: float = delta_v.length()
	if length < 0.001:
		return
	var cyl := CylinderMesh.new()
	cyl.top_radius = r_to
	cyl.bottom_radius = r_from
	cyl.height = length
	cyl.radial_segments = segs
	cyl.rings = 1

	var holder := Node3D.new()
	holder.name = part_name
	holder.position = (p_from + p_to) * 0.5
	parent.add_child(holder)

	var dir: Vector3 = delta_v / length
	var up_ref: Vector3 = Vector3.FORWARD if absf(dir.dot(Vector3.UP)) > 0.96 else Vector3.UP
	holder.look_at_from_position(holder.position, p_to, up_ref)
	# CylinderMesh is Y-aligned; rotate -90 deg on X so +Y points along -Z (look_at direction)
	_add_smooth_part(holder, part_name + "Mesh", cyl, mat, Vector3.ZERO, Vector3(-90.0, 0.0, 0.0))


func _create_gloved_right_hand(node_name: String, offset: Vector3, rot_deg: Vector3) -> Node3D:
	var root := Node3D.new()
	root.name = node_name
	root.position = offset
	root.rotation_degrees = rot_deg

	var mats: Dictionary = _vm_hand_materials()
	var mat_skin: Material = mats["skin"]
	var mat_glove: Material = mats["glove"]
	var mat_knuckle: Material = mats["knuckle"]
	var mat_sleeve: Material = mats["sleeve"]

	# Palm & back-of-hand pad (wrapped around right side of pistol grip)
	_add_smooth_part(root, "RPalm", WeaponBase.create_beveled_box(Vector3(0.026, 0.072, 0.052), 0.006), mat_glove, Vector3(0.021, -0.052, 0.054), Vector3(-15.0, -8.0, -6.0))
	_add_smooth_part(root, "RBackPad", WeaponBase.create_beveled_box(Vector3(0.014, 0.056, 0.044), 0.004), mat_knuckle, Vector3(0.032, -0.048, 0.056), Vector3(-15.0, -8.0, -6.0))

	# Knuckle ridge across metacarpals
	var knuck_mesh := SphereMesh.new()
	knuck_mesh.radius = 0.0085
	knuck_mesh.height = 0.017
	knuck_mesh.radial_segments = 10
	knuck_mesh.rings = 5
	for k_i in range(4):
		var ky: float = -0.028 - float(k_i) * 0.017
		var kz: float = 0.026 + float(k_i) * 0.0035
		_add_smooth_part(root, "RKnuckle_%d" % k_i, knuck_mesh, mat_knuckle, Vector3(0.024, ky, kz))

	# Trigger finger (index) reaching forward along frame toward trigger
	var f_rad: float = 0.0072
	_add_segment_between(root, "RIndexProx", Vector3(0.024, -0.025, 0.028), Vector3(0.022, -0.022, 0.006), f_rad, f_rad * 0.92, mat_glove, 8)
	_add_segment_between(root, "RIndexMid", Vector3(0.022, -0.022, 0.006), Vector3(0.009, -0.022, 0.002), f_rad * 0.90, f_rad * 0.80, mat_skin, 8)

	# 3 curled grip fingers (middle, ring, pinky) wrapping around front of grip
	for f_i in range(3):
		var fy: float = -0.044 - float(f_i) * 0.017
		var fz: float = 0.028 + float(f_i) * 0.004
		var p0 := Vector3(0.023, fy, fz)
		var p1 := Vector3(0.002, fy - 0.002, fz - 0.014)
		var p2 := Vector3(-0.019, fy - 0.004, fz - 0.002)
		_add_segment_between(root, "RFingerProx_%d" % f_i, p0, p1, f_rad, f_rad * 0.92, mat_glove, 8)
		_add_segment_between(root, "RFingerTip_%d" % f_i, p1, p2, f_rad * 0.90, f_rad * 0.78, mat_skin, 8)

	# Thumb wrapped around left side of grip (kept below slide/sights!)
	_add_segment_between(root, "RThumbBase", Vector3(0.012, -0.028, 0.068), Vector3(-0.018, -0.018, 0.056), 0.010, 0.0085, mat_glove, 8)
	_add_segment_between(root, "RThumbTip", Vector3(-0.018, -0.018, 0.056), Vector3(-0.022, -0.010, 0.036), 0.0085, 0.0072, mat_skin, 8)

	# Wrist joint, tapered weathered forearm, and rolled-up tactical sleeve cuff
	var wrist_pos := Vector3(0.032, -0.068, 0.102)
	var cuff_pos := Vector3(0.072, -0.095, 0.195)
	var elbow_pos := Vector3(0.125, -0.130, 0.315)

	var wrist_sphere := SphereMesh.new()
	wrist_sphere.radius = 0.026
	wrist_sphere.height = 0.052
	wrist_sphere.radial_segments = 10
	wrist_sphere.rings = 5
	_add_smooth_part(root, "RWrist", wrist_sphere, mat_skin, wrist_pos)
	_add_segment_between(root, "RForearm", wrist_pos, cuff_pos, 0.028, 0.038, mat_skin, 12)
	_add_segment_between(root, "RCuffRoll", cuff_pos + Vector3(-0.004, 0.004, -0.012), cuff_pos + Vector3(0.004, -0.004, 0.014), 0.045, 0.045, mat_sleeve, 12)
	_add_segment_between(root, "RSleeve", cuff_pos, elbow_pos, 0.042, 0.050, mat_sleeve, 12)

	return root


func _create_left_support_arm(node_name: String, rifle_pose: bool) -> Node3D:
	var root := Node3D.new()
	root.name = node_name

	var mats: Dictionary = _vm_hand_materials()
	var mat_skin: Material = mats["skin"]
	var mat_glove: Material = mats["glove"]
	var mat_knuckle: Material = mats["knuckle"]
	var mat_sleeve: Material = mats["sleeve"]

	var knuck_mesh := SphereMesh.new()
	knuck_mesh.radius = 0.0082
	knuck_mesh.height = 0.0164
	knuck_mesh.radial_segments = 10
	knuck_mesh.rings = 5

	var wrist_sphere := SphereMesh.new()
	wrist_sphere.radius = 0.025
	wrist_sphere.height = 0.050
	wrist_sphere.radial_segments = 10
	wrist_sphere.rings = 5

	if not rifle_pose:
		# Two-handed pistol Weaver/support grip cupping right hand
		_add_smooth_part(root, "LPalm", WeaponBase.create_beveled_box(Vector3(0.024, 0.068, 0.052), 0.006), mat_glove, Vector3(-0.026, -0.060, 0.036), Vector3(-12.0, 12.0, 10.0))
		_add_smooth_part(root, "LBackPad", WeaponBase.create_beveled_box(Vector3(0.012, 0.052, 0.042), 0.004), mat_knuckle, Vector3(-0.036, -0.056, 0.038), Vector3(-12.0, 12.0, 10.0))

		for k_i in range(4):
			var ky: float = -0.040 - float(k_i) * 0.016
			var kz: float = 0.012 + float(k_i) * 0.003
			_add_smooth_part(root, "LKnuckle_%d" % k_i, knuck_mesh, mat_knuckle, Vector3(-0.022, ky, kz))
			var p0 := Vector3(-0.022, ky, kz)
			var p1 := Vector3(0.002, ky - 0.002, kz - 0.012)
			var p2 := Vector3(0.020, ky - 0.003, kz + 0.002)
			_add_segment_between(root, "LFingerProx_%d" % k_i, p0, p1, 0.0070, 0.0065, mat_glove, 8)
			_add_segment_between(root, "LFingerTip_%d" % k_i, p1, p2, 0.0065, 0.0056, mat_skin, 8)

		# Left thumb forward along dust cover (kept below slide top)
		_add_segment_between(root, "LThumbBase", Vector3(-0.026, -0.020, 0.034), Vector3(-0.025, -0.004, 0.008), 0.0095, 0.0082, mat_glove, 8)
		_add_segment_between(root, "LThumbTip", Vector3(-0.025, -0.004, 0.008), Vector3(-0.024, 0.004, -0.020), 0.0082, 0.0070, mat_skin, 8)

		var wrist_pos := Vector3(-0.058, -0.078, 0.095)
		var cuff_pos := Vector3(-0.135, -0.105, 0.195)
		var elbow_pos := Vector3(-0.235, -0.140, 0.315)
		_add_smooth_part(root, "LWrist", wrist_sphere, mat_skin, wrist_pos)
		_add_segment_between(root, "LForearm", wrist_pos, cuff_pos, 0.027, 0.037, mat_skin, 12)
		_add_segment_between(root, "LCuffRoll", cuff_pos + Vector3(0.005, 0.004, -0.010), cuff_pos + Vector3(-0.005, -0.004, 0.012), 0.044, 0.044, mat_sleeve, 12)
		_add_segment_between(root, "LSleeve", cuff_pos, elbow_pos, 0.041, 0.049, mat_sleeve, 12)
	else:
		# Rifle / Shotgun / SMG forend support hand
		var forend_pos := Vector3(-0.006, -0.014, -0.235)
		_add_smooth_part(root, "LPalm", WeaponBase.create_beveled_box(Vector3(0.048, 0.022, 0.062), 0.006), mat_glove, forend_pos + Vector3(0.0, -0.014, 0.0), Vector3(0.0, 10.0, 14.0))
		_add_smooth_part(root, "LBackPad", WeaponBase.create_beveled_box(Vector3(0.036, 0.014, 0.052), 0.004), mat_knuckle, forend_pos + Vector3(-0.014, -0.020, 0.0), Vector3(0.0, 10.0, 14.0))

		for k_i in range(4):
			var kz: float = forend_pos.z - 0.020 + float(k_i) * 0.014
			_add_smooth_part(root, "LKnuckle_%d" % k_i, knuck_mesh, mat_knuckle, Vector3(0.018, forend_pos.y - 0.008, kz))
			var p0 := Vector3(0.018, forend_pos.y - 0.008, kz)
			var p1 := Vector3(0.028, forend_pos.y + 0.012, kz)
			var p2 := Vector3(0.016, forend_pos.y + 0.026, kz)
			_add_segment_between(root, "LFingerProx_%d" % k_i, p0, p1, 0.0070, 0.0065, mat_glove, 8)
			_add_segment_between(root, "LFingerTip_%d" % k_i, p1, p2, 0.0065, 0.0056, mat_skin, 8)

		_add_segment_between(root, "LThumbBase", forend_pos + Vector3(-0.020, -0.008, 0.018), forend_pos + Vector3(-0.026, 0.012, -0.002), 0.0095, 0.0082, mat_glove, 8)
		_add_segment_between(root, "LThumbTip", forend_pos + Vector3(-0.026, 0.012, -0.002), forend_pos + Vector3(-0.024, 0.020, -0.026), 0.0082, 0.0070, mat_skin, 8)

		var wrist_pos := Vector3(-0.048, -0.048, -0.175)
		var cuff_pos := Vector3(-0.140, -0.118, -0.015)
		var elbow_pos := Vector3(-0.245, -0.185, 0.165)
		_add_smooth_part(root, "LWrist", wrist_sphere, mat_skin, wrist_pos)
		_add_segment_between(root, "LForearm", wrist_pos, cuff_pos, 0.027, 0.037, mat_skin, 12)
		_add_segment_between(root, "LCuffRoll", cuff_pos + Vector3(0.006, 0.004, -0.012), cuff_pos + Vector3(-0.006, -0.004, 0.014), 0.044, 0.044, mat_sleeve, 12)
		_add_segment_between(root, "LSleeve", cuff_pos, elbow_pos, 0.041, 0.049, mat_sleeve, 12)

	return root
