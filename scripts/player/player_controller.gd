class_name PlayerController
extends CharacterBody3D

## First-person player controller with captured mouse look, WASD + Shift sprint (with FOV boost),
## Space jump, weapon viewmodel bob/sway/recoil, and CoD-style delayed health regeneration.

signal health_changed(current_hp: float, max_hp: float)
signal player_damaged(amount: float, source_pos: Vector3)
signal player_died()
signal weapon_equipped(weapon: WeaponBase)

const WALK_SPEED: float = 6.4
const SPRINT_SPEED: float = 9.3
const JUMP_VELOCITY: float = 7.4
const GRAVITY: float = 21.0
const GROUND_ACCEL: float = 16.0
const GROUND_DECEL: float = 14.0
const AIR_ACCEL: float = 4.5

const MAX_HEALTH: float = 100.0
const REGEN_DELAY: float = 4.5
const REGEN_RATE: float = 14.0

var current_health: float = MAX_HEALTH
var is_dead: bool = false

var _head: Node3D
var _camera: Camera3D
var _weapon_pivot: Node3D
var _current_weapon: WeaponBase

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
	equip_weapon(StarterPistol.new())
	health_changed.emit(current_health, MAX_HEALTH)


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


func _physics_process(delta: float) -> void:
	if is_dead:
		return

	_update_movement(delta)
	_update_weapon_input()
	_update_camera_and_viewmodel(delta)
	_update_health_regen(delta)


func equip_weapon(weapon: WeaponBase) -> void:
	if _current_weapon != null and is_instance_valid(_current_weapon):
		if _current_weapon.fired.is_connected(_on_weapon_fired):
			_current_weapon.fired.disconnect(_on_weapon_fired)
		_current_weapon.queue_free()

	_current_weapon = weapon
	_weapon_pivot.add_child(_current_weapon)
	_current_weapon.fired.connect(_on_weapon_fired)
	weapon_equipped.emit(_current_weapon)


func get_current_weapon() -> WeaponBase:
	return _current_weapon


func refill_weapon_reserve(amount: int) -> void:
	if _current_weapon != null:
		_current_weapon.add_reserve_ammo(amount)


func reset_for_new_run(spawn_transform: Transform3D) -> void:
	is_dead = false
	current_health = MAX_HEALTH
	_time_since_damage = 99.0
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
	if _current_weapon != null:
		_current_weapon.reset_ammo()
	health_changed.emit(current_health, MAX_HEALTH)


func take_damage(amount: float, source_pos: Vector3) -> void:
	if is_dead or amount <= 0.0:
		return
	current_health = maxf(0.0, current_health - amount)
	_time_since_damage = 0.0
	_damage_punch_roll = deg_to_rad(5.5 if randf() > 0.5 else -5.5)
	AudioManager.play_player_hit()
	health_changed.emit(current_health, MAX_HEALTH)
	player_damaged.emit(amount, source_pos)

	if current_health <= 0.0:
		is_dead = true
		player_died.emit()


func get_crosshair_spread() -> float:
	var horiz_speed: float = Vector2(velocity.x, velocity.z).length()
	var move_spread: float = clampf(horiz_speed / SPRINT_SPEED, 0.0, 1.0) * 10.0
	var air_spread: float = 0.0 if is_on_floor() else 8.0
	var sprint_spread: float = 6.0 if _is_sprinting else 0.0
	return move_spread + air_spread + sprint_spread + _crosshair_kick * 12.0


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
	if _current_weapon == null or not InputHelper.is_mouse_captured():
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

	var target_pos: Vector3 = WEAPON_BASE_POS + Vector3(bob_x + _sway_offset.x, bob_y + _sway_offset.y + _land_dip, recoil_z) + sprint_offset + reload_pos
	_weapon_pivot.position = _weapon_pivot.position.lerp(target_pos, minf(delta * 20.0, 1.0))

	var target_rot := Vector3(recoil_pitch, 0.0, -_sway_offset.x * 2.4) + sprint_rot + reload_rot
	_weapon_pivot.rotation = _weapon_pivot.rotation.lerp(target_rot, minf(delta * 18.0, 1.0))


func _update_health_regen(delta: float) -> void:
	_time_since_damage += delta
	if _time_since_damage >= REGEN_DELAY and current_health < MAX_HEALTH:
		var prev_hp: float = current_health
		current_health = minf(MAX_HEALTH, current_health + REGEN_RATE * delta)
		if not is_equal_approx(prev_hp, current_health):
			health_changed.emit(current_health, MAX_HEALTH)


func _on_weapon_fired(pitch_kick: float, yaw_kick: float, spread_kick: float) -> void:
	_recoil_pitch_offset = minf(_recoil_pitch_offset + pitch_kick, deg_to_rad(10.0))
	_recoil_yaw_offset = clampf(_recoil_yaw_offset + yaw_kick, deg_to_rad(-4.0), deg_to_rad(4.0))
	_crosshair_kick = minf(_crosshair_kick + spread_kick, 1.8)
