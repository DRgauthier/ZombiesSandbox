class_name WeaponBase
extends Node3D

## Extensible base weapon class for Milestone 1 and future milestones
## (wall buys, mystery box weapons, Pack-a-Punch stat multipliers, weapon swapping).

signal ammo_changed(mag_ammo: int, reserve_ammo: int)
signal reload_state_changed(is_reloading: bool, progress: float)
signal fired(recoil_pitch: float, recoil_yaw: float, spread_kick: float)
signal hit_confirmed(is_headshot: bool, is_kill: bool, damage: float)

# Weapon configuration (overridden by subclasses)
var weapon_id: StringName = &"base_weapon"
var display_name: String = "WEAPON"
var damage: float = 30.0
var fire_rate: float = 5.0 # Shots per second
var automatic: bool = false
var magazine_size: int = 12
var max_reserve_ammo: int = 96
var reload_time: float = 1.4
var range_meters: float = 95.0
var recoil_kick_z: float = 0.065
var recoil_kick_pitch_deg: float = 7.5
var camera_recoil_pitch_deg: float = 1.65
var camera_recoil_yaw_deg: float = 0.45
var hip_spread_rad: float = 0.008
var move_spread_rad: float = 0.018
var tracer_color: Color = Color(1.0, 0.88, 0.55)
var pack_a_punch_tier: int = 0

# Runtime state
var current_mag: int = 12
var current_reserve: int = 96
var is_reloading: bool = false

var _fire_cooldown: float = 0.0
var _reload_timer: float = 0.0
var _dry_fire_cooldown: float = 0.0
var _muzzle_flash_timer: float = 0.0
var _rng := RandomNumberGenerator.new()

var _base_max_reserve: int = -1
var _base_reload_time: float = -1.0

# Viewmodel recoil spring state
var recoil_offset_z: float = 0.0
var recoil_rot_x: float = 0.0

# Optional viewmodel child references populated by subclasses
var _muzzle_point: Marker3D
var _muzzle_flash_mesh: Node3D
var _muzzle_light: OmniLight3D


func _ready() -> void:
	_rng.randomize()
	_capture_base_stats()
	current_mag = magazine_size
	current_reserve = max_reserve_ammo
	_build_viewmodel()
	_set_muzzle_flash_visible(false)
	ammo_changed.emit(current_mag, current_reserve)


func _capture_base_stats() -> void:
	if _base_max_reserve < 0:
		_base_max_reserve = max_reserve_ammo
	if _base_reload_time < 0.0:
		_base_reload_time = reload_time


func apply_meta_upgrades(reserve_multiplier: float, reload_speed_bonus: float) -> void:
	_capture_base_stats()
	max_reserve_ammo = maxi(magazine_size, int(round(float(_base_max_reserve) * maxf(reserve_multiplier, 1.0))))
	reload_time = maxf(0.35, _base_reload_time / (1.0 + maxf(reload_speed_bonus, 0.0)))
	reset_ammo()


func _process(delta: float) -> void:
	if _fire_cooldown > 0.0:
		_fire_cooldown = maxf(0.0, _fire_cooldown - delta)
	if _dry_fire_cooldown > 0.0:
		_dry_fire_cooldown = maxf(0.0, _dry_fire_cooldown - delta)

	if _muzzle_flash_timer > 0.0:
		_muzzle_flash_timer -= delta
		if _muzzle_flash_timer <= 0.0:
			_set_muzzle_flash_visible(false)

	# Smooth viewmodel recoil recovery
	recoil_offset_z = lerpf(recoil_offset_z, 0.0, minf(delta * 16.0, 1.0))
	recoil_rot_x = lerpf(recoil_rot_x, 0.0, minf(delta * 14.0, 1.0))

	if is_reloading:
		_reload_timer += delta
		var progress: float = clampf(_reload_timer / maxf(reload_time, 0.01), 0.0, 1.0)
		reload_state_changed.emit(true, progress)
		_update_reload_visual(progress)
		if _reload_timer >= reload_time:
			_finish_reload()
	else:
		_update_idle_visual(delta)


func reset_ammo() -> void:
	is_reloading = false
	_reload_timer = 0.0
	_fire_cooldown = 0.0
	current_mag = magazine_size
	current_reserve = max_reserve_ammo
	reload_state_changed.emit(false, 0.0)
	ammo_changed.emit(current_mag, current_reserve)


func add_reserve_ammo(amount: int) -> void:
	if amount <= 0:
		return
	var next_reserve: int = mini(current_reserve + amount, max_reserve_ammo)
	if next_reserve != current_reserve:
		current_reserve = next_reserve
		ammo_changed.emit(current_mag, current_reserve)


func can_reload() -> bool:
	return (not is_reloading) and current_mag < magazine_size and current_reserve > 0


func start_reload() -> bool:
	if not can_reload():
		return false
	is_reloading = true
	_reload_timer = 0.0
	AudioManager.play_reload()
	reload_state_changed.emit(true, 0.0)
	return true


func try_fire(camera: Camera3D, move_factor: float) -> bool:
	if is_reloading or _fire_cooldown > 0.0:
		return false

	if current_mag <= 0:
		if current_reserve > 0:
			start_reload()
		elif _dry_fire_cooldown <= 0.0:
			_dry_fire_cooldown = 0.28
			AudioManager.play_dry_fire()
		return false

	current_mag -= 1
	_fire_cooldown = 1.0 / maxf(fire_rate, 0.1)
	ammo_changed.emit(current_mag, current_reserve)

	# Recoil kickback
	recoil_offset_z = minf(recoil_offset_z + recoil_kick_z, recoil_kick_z * 1.65)
	recoil_rot_x = minf(recoil_rot_x + deg_to_rad(recoil_kick_pitch_deg), deg_to_rad(recoil_kick_pitch_deg * 2.0))

	# Muzzle flash & SFX
	_trigger_muzzle_flash()
	_play_fire_sfx()
	_on_weapon_fired()

	# Raycast hit detection + tracer
	_perform_hitscan(camera, move_factor)

	var pitch_kick: float = deg_to_rad(camera_recoil_pitch_deg * _rng.randf_range(0.88, 1.15))
	var yaw_kick: float = deg_to_rad(_rng.randf_range(-camera_recoil_yaw_deg, camera_recoil_yaw_deg))
	fired.emit(pitch_kick, yaw_kick, 1.0)

	return true


func get_reload_progress() -> float:
	if not is_reloading:
		return 0.0
	return clampf(_reload_timer / maxf(reload_time, 0.01), 0.0, 1.0)


func _finish_reload() -> void:
	is_reloading = false
	_reload_timer = 0.0
	var needed: int = magazine_size - current_mag
	var taken: int = mini(needed, current_reserve)
	current_mag += taken
	current_reserve -= taken
	_update_reload_visual(0.0)
	reload_state_changed.emit(false, 0.0)
	ammo_changed.emit(current_mag, current_reserve)


func _perform_hitscan(camera: Camera3D, move_factor: float) -> void:
	var world_3d: World3D = get_world_3d()
	if world_3d == null or camera == null:
		return

	var space_state: PhysicsDirectSpaceState3D = world_3d.direct_space_state
	var origin: Vector3 = camera.global_position
	var forward: Vector3 = -camera.global_transform.basis.z
	var right: Vector3 = camera.global_transform.basis.x
	var up: Vector3 = camera.global_transform.basis.y

	var spread: float = hip_spread_rad + move_spread_rad * clampf(move_factor, 0.0, 1.5)
	var spread_x: float = _rng.randf_range(-spread, spread)
	var spread_y: float = _rng.randf_range(-spread, spread)
	var shot_dir: Vector3 = (forward + right * spread_x + up * spread_y).normalized()
	var end_point: Vector3 = origin + shot_dir * range_meters

	var query := PhysicsRayQueryParameters3D.create(origin, end_point)
	query.collision_mask = 1 | 8 # World (1) + EnemyHitbox (4 -> bit 8)
	query.collide_with_bodies = true
	query.collide_with_areas = true

	var hit: Dictionary = space_state.intersect_ray(query)
	var tracer_end: Vector3 = end_point

	if not hit.is_empty():
		var hit_pos: Vector3 = hit["position"]
		var hit_normal: Vector3 = hit["normal"]
		var collider: Object = hit["collider"]
		tracer_end = hit_pos

		if collider is ZombieHitbox:
			var hitbox := collider as ZombieHitbox
			var result: Dictionary = hitbox.apply_hit(damage, hit_pos, hit_normal)
			if result.get("hit", false):
				var is_head: bool = result.get("is_headshot", false)
				var is_kill: bool = result.get("is_kill", false)
				var dealt: float = result.get("damage", damage)
				if is_head:
					AudioManager.play_headshot_ping()
				else:
					AudioManager.play_hitmarker()
				_spawn_impact_burst(hit_pos, Color(1.0, 0.72, 0.20) if is_head else Color(0.88, 0.22, 0.16), 0.14 if is_head else 0.10)
				hit_confirmed.emit(is_head, is_kill, dealt)
		else:
			# World / cover impact spark
			_spawn_impact_burst(hit_pos + hit_normal * 0.02, Color(1.0, 0.85, 0.48), 0.09)

	var tracer_start: Vector3 = _muzzle_point.global_position if _muzzle_point != null else (origin + forward * 0.45 - up * 0.12 + right * 0.14)
	_spawn_tracer(tracer_start, tracer_end)


func _trigger_muzzle_flash() -> void:
	_muzzle_flash_timer = 0.045
	_set_muzzle_flash_visible(true)
	if _muzzle_flash_mesh != null:
		_muzzle_flash_mesh.rotation.z = _rng.randf_range(0.0, TAU)
		var s: float = _rng.randf_range(0.85, 1.20)
		_muzzle_flash_mesh.scale = Vector3(s, s, s)


func _set_muzzle_flash_visible(flag: bool) -> void:
	if _muzzle_flash_mesh != null:
		_muzzle_flash_mesh.visible = flag
	if _muzzle_light != null:
		_muzzle_light.visible = flag


func _spawn_tracer(start_pos: Vector3, end_pos: Vector3) -> void:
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
	box.size = Vector3(0.016, 0.016, beam_length)
	tracer.mesh = box
	tracer.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF

	var mat := MeshBuilder.create_unshaded_material(tracer_color, 0.88)
	tracer.material_override = mat
	scene_root.add_child(tracer)

	var dir: Vector3 = delta_vec.normalized()
	var up_ref: Vector3 = Vector3.UP if absf(dir.dot(Vector3.UP)) < 0.98 else Vector3.RIGHT
	tracer.global_position = mid_pos
	tracer.look_at(end_pos, up_ref)

	var tween: Tween = tracer.create_tween()
	tween.tween_property(mat, "albedo_color:a", 0.0, 0.075)
	tween.tween_callback(tracer.queue_free)


func _spawn_impact_burst(world_pos: Vector3, color: Color, radius: float) -> void:
	var scene_root: Node = get_tree().current_scene
	if scene_root == null:
		return

	var spark := MeshInstance3D.new()
	spark.mesh = MeshBuilder.create_faceted_sphere(radius, 6, 4)
	spark.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var mat := MeshBuilder.create_unshaded_material(color, 0.95)
	spark.material_override = mat
	scene_root.add_child(spark)
	spark.global_position = world_pos

	var tween: Tween = spark.create_tween()
	tween.set_parallel(true)
	tween.tween_property(spark, "scale", Vector3(2.1, 2.1, 2.1), 0.09)
	tween.tween_property(mat, "albedo_color:a", 0.0, 0.09)
	tween.chain().tween_callback(spark.queue_free)


# Virtual hooks for subclasses
func _play_fire_sfx() -> void:
	AudioManager.play_gunshot()


func _build_viewmodel() -> void:
	pass


func _on_weapon_fired() -> void:
	pass


func _update_reload_visual(_progress: float) -> void:
	pass


func _update_idle_visual(_delta: float) -> void:
	pass
