class_name PlayerController
extends CharacterBody3D

## First-person player controller with captured mouse look, WASD + Shift sprint (with FOV boost),
## Space jump, 2-slot classic Zombies weapon inventory (1/2/Q/Wheel), FPS combat knife melee ([V]/RMB),
## weapon viewmodel bob/sway/recoil, and CoD-style delayed health regeneration.

signal health_changed(current_hp: float, max_hp: float)
signal player_damaged(amount: float, source_pos: Vector3)
signal player_died()
signal weapon_equipped(weapon: WeaponBase)
signal inventory_changed(slots_summary: Array, active_slot: int)
signal grenades_changed(current_count: int, max_count: int)
signal grenade_hit_confirmed(is_headshot: bool, is_kill: bool, hits_count: int, kills_count: int)
signal melee_hit_confirmed(is_kill: bool, damage: float)

const WALK_SPEED: float = 6.4
const SPRINT_SPEED: float = 9.3
const JUMP_VELOCITY: float = 7.4
const GRAVITY: float = 21.0
const GROUND_ACCEL: float = 16.0
const GROUND_DECEL: float = 14.0
const AIR_ACCEL: float = 4.5

const BASE_MAX_HEALTH: float = 100.0
const REGEN_DELAY: float = 4.5
const REGEN_RATE: float = 14.0
const GRENADE_COOLDOWN: float = 0.65

const MAX_WEAPON_SLOTS: int = 2
const MELEE_COOLDOWN: float = 0.62
const MELEE_ANIM_DURATION: float = 0.30
const MELEE_REACH: float = 2.55
const MELEE_DAMAGE: float = 90.0

var max_health: float = BASE_MAX_HEALTH
var current_health: float = BASE_MAX_HEALTH
var is_dead: bool = false
var combat_enabled: bool = true
var is_extraction_secured: bool = false

var max_grenades: int = 0
var current_grenades: int = 0
var _grenade_cooldown: float = 0.0
var _melee_cooldown: float = 0.0
var _melee_anim_timer: float = 0.0
var _projectile_container: Node3D

var _head: Node3D
var _camera: Camera3D
var _weapon_pivot: Node3D
var _knife_pivot: Node3D

# 2-slot weapon inventory
var _weapons: Array[WeaponBase] = []
var _active_slot: int = 0
var _current_weapon: WeaponBase
var _meta_reserve_mult: float = 1.0
var _meta_reload_bonus: float = 0.0

var _pitch_rad: float = 0.0
var _recoil_pitch_offset: float = 0.0
var _recoil_yaw_offset: float = 0.0
var _damage_punch_roll: float = 0.0

var _is_sprinting: bool = false
var _was_on_floor: bool = true
var _bob_phase: float = 0.0
var _land_dip: float = 0.0
var _sway_offset: Vector2 = Vector2.ZERO
var _crosshair_kick: float = 0.0
var _time_since_damage: float = 99.0

const WEAPON_BASE_POS := Vector3(0.20, -0.185, -0.39)


func _ready() -> void:
	collision_layer = 2 # Layer 2: Player
	collision_mask = 1 # World geometry (zombies avoid player & melee without pinning player)

	_build_player_nodes()
	_clear_inventory()
	give_weapon(StarterPistol.new(), false)
	health_changed.emit(current_health, max_health)
	grenades_changed.emit(current_grenades, max_grenades)


func _unhandled_input(event: InputEvent) -> void:
	if is_dead:
		return
	if event is InputEventMouseMotion and InputHelper.is_mouse_captured():
		var motion := event as InputEventMouseMotion
		var sens: float = GameSettings.mouse_sensitivity * 0.012
		rotate_y(-motion.relative.x * sens)
		_pitch_rad = clampf(_pitch_rad - motion.relative.y * sens, deg_to_rad(-86.0), deg_to_rad(86.0))
		_sway_offset.x = clampf(_sway_offset.x - motion.relative.x * 0.00038, -0.032, 0.032)
		_sway_offset.y = clampf(_sway_offset.y + motion.relative.y * 0.00038, -0.024, 0.024)
	elif combat_enabled and InputHelper.is_mouse_captured() and event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.pressed and (mb.button_index == MOUSE_BUTTON_WHEEL_UP or mb.button_index == MOUSE_BUTTON_WHEEL_DOWN):
			cycle_weapon(1 if mb.button_index == MOUSE_BUTTON_WHEEL_UP else -1)


func _physics_process(delta: float) -> void:
	if is_dead:
		return
	if _grenade_cooldown > 0.0:
		_grenade_cooldown = maxf(0.0, _grenade_cooldown - delta)
	if _melee_cooldown > 0.0:
		_melee_cooldown = maxf(0.0, _melee_cooldown - delta)
	if _melee_anim_timer > 0.0:
		_melee_anim_timer = maxf(0.0, _melee_anim_timer - delta)

	if not is_extraction_secured:
		_update_movement(delta)
		_update_weapon_input()
	else:
		velocity = Vector3.ZERO
	_update_camera_and_viewmodel(delta)
	_update_health_regen(delta)


func set_projectile_container(container: Node3D) -> void:
	_projectile_container = container


func set_combat_enabled(enabled: bool) -> void:
	combat_enabled = enabled
	if _weapon_pivot != null:
		_weapon_pivot.visible = enabled
	if _knife_pivot != null and not enabled:
		_knife_pivot.visible = false


func set_extraction_secured(secured: bool) -> void:
	is_extraction_secured = secured
	if secured:
		velocity = Vector3.ZERO
		_is_sprinting = false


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
			if old_weapon.fired.is_connected(_on_weapon_fired):
				old_weapon.fired.disconnect(_on_weapon_fired)
			old_weapon.queue_free()
		_weapons[_active_slot] = weapon

	if weapon.get_parent() != _weapon_pivot:
		_weapon_pivot.add_child(weapon)
	if not weapon.fired.is_connected(_on_weapon_fired):
		weapon.fired.connect(_on_weapon_fired)

	if apply_meta:
		weapon.apply_meta_upgrades(_meta_reserve_mult, _meta_reload_bonus)

	_activate_slot(_active_slot)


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


## Detaches the active weapon cleanly for Pack-a-Punch processing without freeing it.
## Automatically swaps to the player's remaining weapon, or enters safe unarmed state.
func take_equipped_weapon_for_upgrade() -> WeaponBase:
	if _current_weapon == null or not is_instance_valid(_current_weapon):
		return null

	var taken: WeaponBase = _current_weapon
	taken.cancel_reload()
	if taken.fired.is_connected(_on_weapon_fired):
		taken.fired.disconnect(_on_weapon_fired)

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


## Returns an upgraded weapon from Pack-a-Punch back into an empty slot (or replaces active slot).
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
	if is_dead or amount <= 0.0:
		return
	current_health = minf(max_health, current_health + amount)
	health_changed.emit(current_health, max_health)


func add_grenades(amount: int) -> void:
	if max_grenades <= 0 or amount <= 0:
		return
	current_grenades = mini(max_grenades, current_grenades + amount)
	grenades_changed.emit(current_grenades, max_grenades)


func apply_meta_loadout(loadout: Dictionary) -> void:
	max_health = maxf(BASE_MAX_HEALTH, float(loadout.get("max_health", BASE_MAX_HEALTH)))
	current_health = max_health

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
	is_extraction_secured = false
	max_health = MetaProgression.get_starting_max_health()
	current_health = max_health
	_time_since_damage = 99.0
	_melee_cooldown = 0.0
	_melee_anim_timer = 0.0
	velocity = Vector3.ZERO
	global_transform = spawn_transform
	_pitch_rad = 0.0
	_recoil_pitch_offset = 0.0
	_recoil_yaw_offset = 0.0
	_damage_punch_roll = 0.0
	_crosshair_kick = 0.0
	_land_dip = 0.0
	_head.rotation = Vector3.ZERO
	_camera.fov = GameSettings.base_fov
	set_combat_enabled(false)
	health_changed.emit(current_health, max_health)


func reset_for_new_run(spawn_transform: Transform3D, meta_loadout: Dictionary = {}) -> void:
	is_dead = false
	is_extraction_secured = false
	_time_since_damage = 99.0
	_melee_cooldown = 0.0
	_melee_anim_timer = 0.0
	velocity = Vector3.ZERO
	global_transform = spawn_transform
	_pitch_rad = 0.0
	_recoil_pitch_offset = 0.0
	_recoil_yaw_offset = 0.0
	_damage_punch_roll = 0.0
	_crosshair_kick = 0.0
	_land_dip = 0.0
	_head.rotation = Vector3.ZERO
	_camera.fov = GameSettings.base_fov
	set_combat_enabled(true)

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


func take_damage(amount: float, source_pos: Vector3) -> void:
	if is_dead or is_extraction_secured or not combat_enabled or amount <= 0.0:
		return
	current_health = maxf(0.0, current_health - amount)
	_time_since_damage = 0.0
	_damage_punch_roll = deg_to_rad(5.5 if randf() > 0.5 else -5.5)
	AudioManager.play_player_hit()
	health_changed.emit(current_health, max_health)
	player_damaged.emit(amount, source_pos)

	if current_health <= 0.0:
		is_dead = true
		player_died.emit()


func perform_melee_attack() -> bool:
	if is_dead or not combat_enabled or _melee_cooldown > 0.0:
		return false

	_melee_cooldown = MELEE_COOLDOWN
	_melee_anim_timer = MELEE_ANIM_DURATION
	if _current_weapon != null and is_instance_valid(_current_weapon):
		_current_weapon.cancel_reload()

	AudioManager.play_melee_swing()
	_crosshair_kick = minf(_crosshair_kick + 0.8, 1.8)

	# Forward melee cone + ray check against zombies within MELEE_REACH
	var best_zombie: ZombieEnemy = null
	var best_dist: float = MELEE_REACH + 0.1
	var cam_pos: Vector3 = _camera.global_position
	var cam_fwd: Vector3 = -_camera.global_transform.basis.z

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
			melee_hit_confirmed.emit(bool(res.get("is_kill", false)), float(res.get("damage", MELEE_DAMAGE)))

	return true


func throw_frag_grenade() -> bool:
	if is_dead or not combat_enabled:
		return false
	if current_grenades <= 0 or _grenade_cooldown > 0.0:
		return false

	current_grenades -= 1
	_grenade_cooldown = GRENADE_COOLDOWN
	grenades_changed.emit(current_grenades, max_grenades)

	var grenade := FragGrenade.new()
	grenade.detonated.connect(_on_grenade_detonated)
	var parent_node: Node = _projectile_container if (_projectile_container != null and is_instance_valid(_projectile_container)) else get_parent()
	parent_node.add_child(grenade)

	var forward: Vector3 = -_camera.global_transform.basis.z
	var right: Vector3 = _camera.global_transform.basis.x
	var spawn_pos: Vector3 = _camera.global_position + forward * 0.72 + right * 0.16 - Vector3(0.0, 0.08, 0.0)
	var throw_vel: Vector3 = forward * 15.5 + Vector3.UP * 4.4 + velocity * 0.35
	grenade.launch(spawn_pos, throw_vel)

	AudioManager.play_grenade_throw()
	_crosshair_kick = minf(_crosshair_kick + 0.65, 1.8)
	return true


func get_crosshair_spread() -> float:
	var horiz_speed: float = Vector2(velocity.x, velocity.z).length()
	var move_spread: float = clampf(horiz_speed / SPRINT_SPEED, 0.0, 1.0) * 10.0
	var air_spread: float = 0.0 if is_on_floor() else 8.0
	var sprint_spread: float = 6.0 if _is_sprinting else 0.0
	return move_spread + air_spread + sprint_spread + _crosshair_kick * 12.0


func _clear_inventory() -> void:
	for w in _weapons:
		if w != null and is_instance_valid(w):
			if w.fired.is_connected(_on_weapon_fired):
				w.fired.disconnect(_on_weapon_fired)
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
	var col := CollisionShape3D.new()
	col.name = "PlayerCollider"
	var capsule := CapsuleShape3D.new()
	capsule.radius = 0.42
	capsule.height = 1.80
	col.shape = capsule
	col.position = Vector3(0.0, 0.90, 0.0)
	add_child(col)

	_head = Node3D.new()
	_head.name = "Head"
	_head.position = Vector3(0.0, 1.62, 0.0)
	add_child(_head)

	_camera = Camera3D.new()
	_camera.name = "Camera3D"
	_camera.fov = GameSettings.base_fov
	_camera.near = 0.04
	_camera.far = 220.0
	_camera.current = true
	_head.add_child(_camera)

	_weapon_pivot = Node3D.new()
	_weapon_pivot.name = "WeaponPivot"
	_weapon_pivot.position = WEAPON_BASE_POS
	_camera.add_child(_weapon_pivot)

	# Low-poly tactical combat knife shown during melee slashes
	_knife_pivot = Node3D.new()
	_knife_pivot.name = "CombatKnifePivot"
	_knife_pivot.position = Vector3(0.24, -0.20, -0.35)
	_knife_pivot.visible = false
	_camera.add_child(_knife_pivot)

	var mat_blade := MeshBuilder.create_flat_material(Color(0.72, 0.76, 0.82), 0.25, 0.85)
	var mat_hilt := MeshBuilder.create_flat_material(Color(0.14, 0.14, 0.16), 0.88, 0.12)
	MeshBuilder.add_mesh_part(_knife_pivot, "KnifeHandle", MeshBuilder.create_faceted_box(Vector3(0.028, 0.11, 0.036)), mat_hilt, Vector3(0.0, -0.05, 0.0), Vector3.ZERO, false)
	MeshBuilder.add_mesh_part(_knife_pivot, "KnifeGuard", MeshBuilder.create_faceted_box(Vector3(0.055, 0.014, 0.052)), mat_hilt, Vector3(0.0, 0.01, 0.0), Vector3.ZERO, false)
	MeshBuilder.add_mesh_part(_knife_pivot, "KnifeBlade", MeshBuilder.create_faceted_box(Vector3(0.010, 0.175, 0.036)), mat_blade, Vector3(0.0, 0.105, -0.006), Vector3.ZERO, false)


func _update_movement(delta: float) -> void:
	var input_vec: Vector2 = Input.get_vector(&"move_left", &"move_right", &"move_forward", &"move_backward")
	var wish_dir: Vector3 = (transform.basis * Vector3(input_vec.x, 0.0, input_vec.y))
	wish_dir.y = 0.0
	if wish_dir.length_squared() > 0.001:
		wish_dir = wish_dir.normalized()

	var moving_forward: bool = input_vec.y < -0.1
	var reloading: bool = _current_weapon != null and _current_weapon.is_reloading
	_is_sprinting = Input.is_action_pressed(&"sprint") and moving_forward and is_on_floor() and not reloading

	var target_speed: float = SPRINT_SPEED if _is_sprinting else WALK_SPEED
	var target_vel: Vector3 = wish_dir * target_speed

	var accel: float = AIR_ACCEL
	if is_on_floor():
		accel = GROUND_ACCEL if wish_dir.length_squared() > 0.01 else GROUND_DECEL

	velocity.x = lerpf(velocity.x, target_vel.x, minf(delta * accel, 1.0))
	velocity.z = lerpf(velocity.z, target_vel.z, minf(delta * accel, 1.0))

	if is_on_floor():
		if not _was_on_floor:
			_land_dip = -0.048
		if Input.is_action_just_pressed(&"jump"):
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
		_current_weapon.try_fire(_camera, move_factor)


func _update_camera_and_viewmodel(delta: float) -> void:
	# Smooth recoil and damage punch recovery
	_recoil_pitch_offset = lerpf(_recoil_pitch_offset, 0.0, minf(delta * 11.0, 1.0))
	_recoil_yaw_offset = lerpf(_recoil_yaw_offset, 0.0, minf(delta * 11.0, 1.0))
	_damage_punch_roll = lerpf(_damage_punch_roll, 0.0, minf(delta * 9.0, 1.0))
	_crosshair_kick = lerpf(_crosshair_kick, 0.0, minf(delta * 10.0, 1.0))

	_head.rotation.x = clampf(_pitch_rad + _recoil_pitch_offset, deg_to_rad(-88.0), deg_to_rad(88.0))
	_head.rotation.y = _recoil_yaw_offset
	_head.rotation.z = _damage_punch_roll

	# Smooth sprint FOV shift
	var target_fov: float = GameSettings.base_fov + (GameSettings.sprint_fov_bonus if _is_sprinting else 0.0)
	_camera.fov = lerpf(_camera.fov, target_fov, minf(delta * 10.0, 1.0))

	if not combat_enabled:
		return

	# Animate combat knife slash when meleeing
	if _knife_pivot != null:
		if _melee_anim_timer > 0.0:
			var u: float = 1.0 - (_melee_anim_timer / MELEE_ANIM_DURATION)
			var slash: float = sin(u * PI)
			_knife_pivot.visible = true
			_knife_pivot.position = Vector3(lerpf(0.28, -0.22, u), lerpf(-0.18, -0.05, slash), lerpf(-0.28, -0.56, slash))
			_knife_pivot.rotation_degrees = Vector3(lerpf(-10.0, -72.0, slash), lerpf(-20.0, 48.0, u), lerpf(15.0, -68.0, u))
		else:
			_knife_pivot.visible = false

	# Movement bobbing + mouse sway + landing dip + sprint cant + reload tilt
	var horiz_speed: float = Vector2(velocity.x, velocity.z).length()
	var move_ratio: float = clampf(horiz_speed / WALK_SPEED, 0.0, 1.5) if is_on_floor() else 0.0
	if move_ratio > 0.08:
		var bob_freq: float = 12.5 if _is_sprinting else 9.0
		_bob_phase += delta * bob_freq * minf(move_ratio, 1.25)
	else:
		_bob_phase = lerpf(_bob_phase, 0.0, minf(delta * 6.0, 1.0))

	var bob_x: float = cos(_bob_phase) * 0.011 * move_ratio
	var bob_y: float = absf(sin(_bob_phase)) * -0.013 * move_ratio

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
	var target_pos: Vector3 = WEAPON_BASE_POS + Vector3(bob_x + _sway_offset.x, bob_y + _sway_offset.y + _land_dip, recoil_z) + sprint_offset + reload_pos + melee_dip
	_weapon_pivot.position = _weapon_pivot.position.lerp(target_pos, minf(delta * 20.0, 1.0))

	var target_rot := Vector3(recoil_pitch, 0.0, -_sway_offset.x * 2.4) + sprint_rot + reload_rot
	_weapon_pivot.rotation = _weapon_pivot.rotation.lerp(target_rot, minf(delta * 18.0, 1.0))


func _update_health_regen(delta: float) -> void:
	if not combat_enabled:
		return
	_time_since_damage += delta
	if _time_since_damage >= REGEN_DELAY and current_health < max_health:
		var prev_hp: float = current_health
		current_health = minf(max_health, current_health + REGEN_RATE * delta)
		if not is_equal_approx(prev_hp, current_health):
			health_changed.emit(current_health, max_health)


func _on_weapon_fired(pitch_kick: float, yaw_kick: float, spread_kick: float) -> void:
	_recoil_pitch_offset = minf(_recoil_pitch_offset + pitch_kick, deg_to_rad(10.0))
	_recoil_yaw_offset = clampf(_recoil_yaw_offset + yaw_kick, deg_to_rad(-4.0), deg_to_rad(4.0))
	_crosshair_kick = minf(_crosshair_kick + spread_kick, 1.8)


func _on_grenade_detonated(_world_pos: Vector3, enemies_hit: int, enemies_killed: int) -> void:
	if enemies_hit > 0:
		AudioManager.play_hitmarker()
		grenade_hit_confirmed.emit(false, enemies_killed > 0, enemies_hit, enemies_killed)
