class_name WeaponBase
extends Node3D

## Extensible base weapon class for Milestones 1-4:
## Hitscan ballistic, multi-pellet shotgun, Wonder Weapon splash/chain,
## Meta-Upgrade scaling, Pack-a-Punch stat/camo/muzzle-flash transformations,
## and Re-Pack Elemental Ammo Modifications (Fire/Burn, Shock/Stun, Cryo/Slow).

signal ammo_changed(mag_ammo: int, reserve_ammo: int)
signal reload_state_changed(is_reloading: bool, progress: float)
signal fired(recoil_pitch: float, recoil_yaw: float, spread_kick: float)
signal hit_confirmed(is_headshot: bool, is_kill: bool, damage: float)
signal upgraded_changed(pap_tier: int, elemental_mod: StringName)
signal network_shot_fired(payload: Dictionary)

const ELEMENTAL_MODS: Array[StringName] = [&"fire", &"shock", &"cryo"]

# Weapon configuration (overridden by subclasses)
var weapon_id: StringName = &"base_weapon"
var display_name: String = "WEAPON"
var pap_display_name: String = "UPGRADED WEAPON"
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
var pellets_per_shot: int = 1
var pellet_spread_rad: float = 0.0
var splash_radius: float = 0.0
var chain_targets: int = 0
var is_wonder_weapon: bool = false
var is_two_handed_rifle: bool = false
var ejects_shells: bool = true
var tracer_color: Color = Color(1.0, 0.88, 0.55)
var pack_a_punch_tier: int = 0
var elemental_mod: StringName = &""

# Runtime state
var current_mag: int = 12
var current_reserve: int = 96
var is_reloading: bool = false

var _fire_cooldown: float = 0.0
var _reload_timer: float = 0.0
var _dry_fire_cooldown: float = 0.0
var _muzzle_flash_timer: float = 0.0
var _rng := RandomNumberGenerator.new()

var _base_damage: float = -1.0
var _base_magazine_size: int = -1
var _base_max_reserve: int = -1
var _base_reload_time: float = -1.0
var _base_display_name: String = ""
var _viewmodel_built: bool = false
var _ammo_initialized: bool = false

# Viewmodel recoil spring state
var recoil_offset_z: float = 0.0
var recoil_rot_x: float = 0.0

# Last hit metadata for HUD damage numbers & armored hitmarker feedback
var last_hit_world_pos: Vector3 = Vector3.ZERO
var last_hit_armor: bool = false

# Optional viewmodel child references populated by subclasses
var _muzzle_point: Marker3D
var _muzzle_flash_mesh: Node3D
var _muzzle_light: OmniLight3D
var _ejection_point: Marker3D


func _ready() -> void:
	_rng.randomize()
	_capture_base_stats()
	if not _ammo_initialized:
		current_mag = magazine_size
		current_reserve = max_reserve_ammo
		_ammo_initialized = true
	if not _viewmodel_built:
		_build_viewmodel()
		_viewmodel_built = true
	if pack_a_punch_tier > 0:
		_apply_pap_visual_makeover()
	_set_muzzle_flash_visible(false)
	ammo_changed.emit(current_mag, current_reserve)


func _capture_base_stats() -> void:
	if _base_damage < 0.0:
		_base_damage = damage
	if _base_magazine_size < 0:
		_base_magazine_size = magazine_size
	if _base_max_reserve < 0:
		_base_max_reserve = max_reserve_ammo
	if _base_reload_time < 0.0:
		_base_reload_time = reload_time
	if _base_display_name.is_empty():
		_base_display_name = display_name


func apply_meta_upgrades(reserve_multiplier: float, reload_speed_bonus: float) -> void:
	_capture_base_stats()
	var pap_reserve_mult: float = 1.75 if pack_a_punch_tier > 0 else 1.0
	var pap_reload_mult: float = 0.85 if pack_a_punch_tier > 0 else 1.0
	max_reserve_ammo = maxi(magazine_size, int(round(float(_base_max_reserve) * maxf(reserve_multiplier, 1.0) * pap_reserve_mult)))
	reload_time = maxf(0.35, (_base_reload_time / (1.0 + maxf(reload_speed_bonus, 0.0))) * pap_reload_mult)
	reset_ammo()


func apply_pack_a_punch() -> bool:
	_capture_base_stats()
	if pack_a_punch_tier >= 1:
		return false

	pack_a_punch_tier = 1
	damage = round(_base_damage * 2.0)
	magazine_size = maxi(_base_magazine_size + 4, int(ceil(float(_base_magazine_size) * 1.65)))
	max_reserve_ammo = maxi(magazine_size * 4, int(ceil(float(max_reserve_ammo) * 1.75)))
	reload_time = maxf(0.38, reload_time * 0.85)
	if splash_radius > 0.0:
		splash_radius += 0.85
	if chain_targets > 0:
		chain_targets += 2

	display_name = pap_display_name if not pap_display_name.is_empty() else ("%s MK.II" % _base_display_name)
	tracer_color = _get_upgraded_accent_color()

	is_reloading = false
	_reload_timer = 0.0
	current_mag = magazine_size
	current_reserve = max_reserve_ammo
	_ammo_initialized = true

	if _viewmodel_built:
		_apply_pap_visual_makeover()

	reload_state_changed.emit(false, 0.0)
	ammo_changed.emit(current_mag, current_reserve)
	upgraded_changed.emit(pack_a_punch_tier, elemental_mod)
	return true


func apply_elemental_repack(forced_element: StringName = &"") -> StringName:
	_capture_base_stats()
	if pack_a_punch_tier < 1:
		apply_pack_a_punch()

	var chosen: StringName = forced_element
	if chosen == &"" or not ELEMENTAL_MODS.has(chosen):
		var candidates: Array[StringName] = []
		for elem in ELEMENTAL_MODS:
			if elem != elemental_mod:
				candidates.append(elem)
		if candidates.is_empty():
			candidates = ELEMENTAL_MODS.duplicate()
		chosen = candidates[_rng.randi() % candidates.size()]

	elemental_mod = chosen
	pack_a_punch_tier = maxi(pack_a_punch_tier + 1, 2)
	tracer_color = _get_upgraded_accent_color()

	is_reloading = false
	_reload_timer = 0.0
	current_mag = magazine_size
	current_reserve = max_reserve_ammo
	_ammo_initialized = true

	if _viewmodel_built:
		_apply_pap_visual_makeover()

	reload_state_changed.emit(false, 0.0)
	ammo_changed.emit(current_mag, current_reserve)
	upgraded_changed.emit(pack_a_punch_tier, elemental_mod)
	return elemental_mod


func get_hud_display_name() -> String:
	if elemental_mod == &"":
		return display_name
	return "%s [%s]" % [display_name, get_elemental_label(elemental_mod)]


static func get_elemental_label(elem: StringName) -> String:
	match elem:
		&"fire":
			return "FIRE"
		&"shock":
			return "SHOCK"
		&"cryo":
			return "CRYO"
		_:
			return ""


static func get_elemental_color(elem: StringName) -> Color:
	match elem:
		&"fire":
			return Color(1.0, 0.44, 0.12)
		&"shock":
			return Color(0.26, 0.90, 1.0)
		&"cryo":
			return Color(0.56, 0.88, 1.0)
		_:
			return Color(0.96, 0.34, 0.94)


func _get_upgraded_accent_color() -> Color:
	if elemental_mod != &"":
		return get_elemental_color(elemental_mod)
	return Color(1.0, 0.28, 0.92)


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


func cancel_reload() -> void:
	if not is_reloading:
		return
	is_reloading = false
	_reload_timer = 0.0
	_update_reload_visual(0.0)
	reload_state_changed.emit(false, 0.0)


func reset_ammo() -> void:
	is_reloading = false
	_reload_timer = 0.0
	_fire_cooldown = 0.0
	current_mag = magazine_size
	current_reserve = max_reserve_ammo
	_ammo_initialized = true
	reload_state_changed.emit(false, 0.0)
	ammo_changed.emit(current_mag, current_reserve)


func is_ammo_full() -> bool:
	return current_mag >= magazine_size and current_reserve >= max_reserve_ammo


func refill_full_ammo() -> bool:
	if is_ammo_full():
		return false
	is_reloading = false
	_reload_timer = 0.0
	current_mag = magazine_size
	current_reserve = max_reserve_ammo
	_ammo_initialized = true
	reload_state_changed.emit(false, 0.0)
	ammo_changed.emit(current_mag, current_reserve)
	return true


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


func get_shot_fov_punch() -> float:
	var punch: float = 0.55
	if pellets_per_shot > 1 or is_wonder_weapon or damage >= 80.0:
		punch = 2.4
	elif camera_recoil_pitch_deg >= 2.2:
		punch = 1.5
	elif camera_recoil_pitch_deg >= 1.5:
		punch = 0.95
	if pack_a_punch_tier > 0:
		punch += 0.65
	return clampf(punch, 0.45, 3.4)


func try_fire(camera: Camera3D, move_factor: float, spread_multiplier: float = 1.0) -> bool:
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
	if pack_a_punch_tier > 0:
		AudioManager.play_pap_layer()
	if ejects_shells and not GrimeMaterials.is_headless():
		_spawn_ejected_shell()
	_on_weapon_fired()

	# Raycast hit detection + tracer (+ shotgun pellets / Wonder Weapon splash & chain / Elemental AAT)
	_perform_hitscan(camera, move_factor, spread_multiplier)

	var recoil_scale: float = lerpf(0.74, 1.0, clampf(spread_multiplier, 0.0, 1.0))
	var pitch_kick: float = deg_to_rad(camera_recoil_pitch_deg * recoil_scale * _rng.randf_range(0.88, 1.15))
	var yaw_kick: float = deg_to_rad(_rng.randf_range(-camera_recoil_yaw_deg, camera_recoil_yaw_deg) * recoil_scale)
	fired.emit(pitch_kick, yaw_kick, recoil_scale)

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


func _perform_hitscan(camera: Camera3D, move_factor: float, spread_multiplier: float = 1.0) -> void:
	var world_3d: World3D = get_world_3d()
	if world_3d == null or camera == null:
		return

	var space_state: PhysicsDirectSpaceState3D = world_3d.direct_space_state
	var origin: Vector3 = camera.global_position
	var forward: Vector3 = -camera.global_transform.basis.z
	var right: Vector3 = camera.global_transform.basis.x
	var up: Vector3 = camera.global_transform.basis.y
	var tracer_start: Vector3 = _muzzle_point.global_position if _muzzle_point != null else (origin + forward * 0.45 - up * 0.12 + right * 0.14)

	var pellets: int = maxi(pellets_per_shot, 1)
	var base_spread: float = (hip_spread_rad + move_spread_rad * clampf(move_factor, 0.0, 1.5)) * clampf(spread_multiplier, 0.25, 1.5)
	var per_pellet_dmg: float = damage / float(pellets) if pellets > 1 else damage

	var is_mp: bool = NetworkManager != null and NetworkManager.is_multiplayer_active()
	var directions := PackedVector3Array()
	var first_tracer_end: Vector3 = origin + forward * range_meters

	# Aggregate per-zombie outcomes across pellets so a shotgun blast awards accurate hit/kill points
	var hit_zombies: Dictionary = {} # ZombieEnemy -> { "is_head": bool, "is_kill": bool, "is_armor": bool, "damage": float, "pos": Vector3 }

	for p_idx in range(pellets):
		var total_spread: float = base_spread + pellet_spread_rad
		var spread_x: float = _rng.randf_range(-total_spread, total_spread)
		var spread_y: float = _rng.randf_range(-total_spread, total_spread)
		var shot_dir: Vector3 = (forward + right * spread_x + up * spread_y).normalized()
		directions.append(shot_dir)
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

			if is_mp:
				# In multiplayer, show immediate local impact VFX; authoritative damage is validated via server RPC!
				if collider is ZombieHitbox:
					var hb := collider as ZombieHitbox
					_spawn_impact_burst(hit_pos, Color(1.0, 0.72, 0.20) if hb.is_headshot() else Color(0.88, 0.22, 0.16), 0.14 if hb.is_headshot() else 0.10)
				else:
					_spawn_impact_burst(hit_pos + hit_normal * 0.02, tracer_color if is_wonder_weapon else Color(1.0, 0.85, 0.48), 0.18 if splash_radius > 0.0 else 0.09)
			elif collider is ZombieHitbox:
				var hitbox := collider as ZombieHitbox
				var z_node: Node3D = hitbox.owner_zombie
				var result: Dictionary = hitbox.apply_hit(per_pellet_dmg, hit_pos, hit_normal, pack_a_punch_tier)
				if result.get("hit", false):
					var is_head: bool = bool(result.get("is_headshot", false))
					var is_kill: bool = bool(result.get("is_kill", false))
					var is_armor: bool = bool(result.get("armor_hit", false))
					var dealt: float = float(result.get("damage", per_pellet_dmg))
					var burst_col: Color = Color(1.0, 0.72, 0.20) if is_head else (Color(0.62, 0.82, 1.0) if is_armor else Color(0.88, 0.22, 0.16))
					_spawn_impact_burst(hit_pos, burst_col, 0.14 if is_head else 0.10)

					if z_node != null:
						if not hit_zombies.has(z_node):
							hit_zombies[z_node] = {"is_head": is_head, "is_kill": is_kill, "is_armor": is_armor, "damage": dealt, "pos": hit_pos}
						else:
							var entry: Dictionary = hit_zombies[z_node]
							entry["is_head"] = bool(entry["is_head"]) or is_head
							entry["is_kill"] = bool(entry["is_kill"]) or is_kill
							entry["is_armor"] = bool(entry["is_armor"]) or is_armor
							entry["damage"] = float(entry["damage"]) + dealt
							entry["pos"] = hit_pos

					if splash_radius > 0.0:
						_apply_splash_damage(hit_pos, z_node)
					if chain_targets > 0 and z_node is ZombieEnemy:
						_apply_chain_lightning(z_node as ZombieEnemy, hit_pos, chain_targets, damage * 0.75)
			else:
				_spawn_impact_burst(hit_pos + hit_normal * 0.02, tracer_color if is_wonder_weapon else Color(1.0, 0.85, 0.48), 0.18 if splash_radius > 0.0 else 0.09)
				if splash_radius > 0.0:
					_apply_splash_damage(hit_pos, null)

		if p_idx == 0:
			first_tracer_end = tracer_end
		_spawn_tracer(tracer_start, tracer_end)

	if is_mp:
		network_shot_fired.emit({
			"origin": origin,
			"directions": directions,
			"muzzle_pos": tracer_start,
			"first_tracer_end": first_tracer_end,
			"weapon_id": weapon_id,
			"damage": damage,
			"range_meters": range_meters,
			"pap_tier": pack_a_punch_tier,
			"elemental_mod": elemental_mod,
			"splash_radius": splash_radius,
			"chain_targets": chain_targets,
			"tracer_color": tracer_color,
			"is_wonder_weapon": is_wonder_weapon,
		})
		return

	# Single-player: Emit consolidated hit feedback & apply Elemental Ammo modifications
	var played_head_ping: bool = false
	var played_hitmarker: bool = false
	for z_key in hit_zombies.keys():
		var entry: Dictionary = hit_zombies[z_key]
		var is_head: bool = bool(entry["is_head"])
		var is_kill: bool = bool(entry["is_kill"])
		var is_armor: bool = bool(entry["is_armor"]) and (not is_head)
		var dealt: float = float(entry["damage"])
		var hit_pos: Vector3 = entry["pos"]

		if is_head and not played_head_ping:
			AudioManager.play_headshot_ping(hit_pos)
			played_head_ping = true
		elif is_armor and not played_hitmarker:
			AudioManager.play_armor_hit(hit_pos)
			played_hitmarker = true
		elif not is_head and not played_hitmarker:
			AudioManager.play_hitmarker()
			played_hitmarker = true

		last_hit_world_pos = hit_pos
		last_hit_armor = is_armor
		hit_confirmed.emit(is_head, is_kill, dealt)

		if elemental_mod != &"" and z_key is ZombieEnemy and is_instance_valid(z_key):
			_trigger_elemental_effect(z_key as ZombieEnemy, hit_pos)


func _trigger_elemental_effect(zombie: ZombieEnemy, hit_pos: Vector3) -> void:
	if zombie == null or not is_instance_valid(zombie):
		return
	var elem_color: Color = get_elemental_color(elemental_mod)
	_spawn_impact_burst(hit_pos, elem_color, 0.24)
	AudioManager.play_elemental_proc(elemental_mod, hit_pos)

	match elemental_mod:
		&"fire":
			if zombie.is_alive():
				zombie.apply_burn(maxf(20.0, damage * 0.28), 4.0)
		&"shock":
			if zombie.is_alive():
				zombie.apply_shock(1.8, 0.0)
			_apply_chain_lightning(zombie, hit_pos, 2, damage * 0.35)
		&"cryo":
			if zombie.is_alive():
				zombie.apply_cryo(0.55, 4.5)


func _apply_splash_damage(blast_pos: Vector3, exclude_zombie: Node3D) -> void:
	_spawn_impact_burst(blast_pos, tracer_color, splash_radius * 0.38)
	var tree: SceneTree = get_tree()
	if tree == null:
		return
	for node in tree.get_nodes_in_group(&"zombies"):
		if not is_instance_valid(node) or not (node is ZombieEnemy) or node == exclude_zombie:
			continue
		var z := node as ZombieEnemy
		if not z.is_alive():
			continue
		var z_center: Vector3 = z.global_position + Vector3(0.0, 0.9, 0.0)
		var dist: float = blast_pos.distance_to(z_center)
		if dist <= splash_radius:
			var falloff: float = lerpf(0.85, 0.35, clampf(dist / maxf(splash_radius, 0.1), 0.0, 1.0))
			var res: Dictionary = z.receive_damage(damage * falloff, 1.0, false, blast_pos, (blast_pos - z_center).normalized(), 1, pack_a_punch_tier)
			if res.get("hit", false):
				last_hit_world_pos = z_center
				last_hit_armor = bool(res.get("armor_hit", false))
				hit_confirmed.emit(false, bool(res.get("is_kill", false)), float(res.get("damage", 0.0)))


func _apply_chain_lightning(source_zombie: ZombieEnemy, origin_pos: Vector3, max_hops: int, arc_dmg: float) -> void:
	var tree: SceneTree = get_tree()
	if tree == null:
		return
	var candidates: Array[ZombieEnemy] = []
	for node in tree.get_nodes_in_group(&"zombies"):
		if not is_instance_valid(node) or not (node is ZombieEnemy) or node == source_zombie:
			continue
		var z := node as ZombieEnemy
		if not z.is_alive():
			continue
		if z.global_position.distance_to(origin_pos) <= 5.2:
			candidates.append(z)

	candidates.sort_custom(func(a: ZombieEnemy, b: ZombieEnemy) -> bool:
		return a.global_position.distance_to(origin_pos) < b.global_position.distance_to(origin_pos)
	)

	var prev_pos: Vector3 = origin_pos
	var hops: int = mini(max_hops, candidates.size())
	for i in range(hops):
		var target_z: ZombieEnemy = candidates[i]
		var target_pos: Vector3 = target_z.global_position + Vector3(0.0, 1.15, 0.0)
		_spawn_arc_beam(prev_pos, target_pos, Color(0.28, 0.94, 1.0))
		target_z.apply_shock(1.5, 0.0)
		var res: Dictionary = target_z.receive_damage(arc_dmg, 1.0, false, target_pos, Vector3.UP, 1, pack_a_punch_tier)
		if res.get("hit", false):
			last_hit_world_pos = target_pos
			last_hit_armor = bool(res.get("armor_hit", false))
			hit_confirmed.emit(false, bool(res.get("is_kill", false)), float(res.get("damage", 0.0)))
		prev_pos = target_pos


func _spawn_arc_beam(start_pos: Vector3, end_pos: Vector3, color: Color) -> void:
	var scene_root: Node = get_tree().current_scene
	if scene_root == null:
		return
	var delta_vec: Vector3 = end_pos - start_pos
	var dist: float = delta_vec.length()
	if dist < 0.08:
		return
	var beam := MeshInstance3D.new()
	var box := BoxMesh.new()
	box.size = Vector3(0.045, 0.045, dist)
	beam.mesh = box
	beam.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var mat := MeshBuilder.create_unshaded_material(color, 0.95)
	beam.material_override = mat
	scene_root.add_child(beam)
	var dir: Vector3 = delta_vec.normalized()
	var up_ref: Vector3 = Vector3.UP if absf(dir.dot(Vector3.UP)) < 0.98 else Vector3.RIGHT
	beam.global_position = (start_pos + end_pos) * 0.5
	beam.look_at(end_pos, up_ref)

	var tween: Tween = beam.create_tween()
	tween.tween_property(mat, "albedo_color:a", 0.0, 0.18)
	tween.tween_callback(beam.queue_free)


func _apply_pap_visual_makeover() -> void:
	var accent: Color = _get_upgraded_accent_color()
	var camo_mat: ShaderMaterial = _create_pap_camo_material(accent)
	_apply_camo_recursive(self, camo_mat)

	# Shift muzzle flash color & muzzle light to upgraded neon hue
	if _muzzle_flash_mesh != null:
		var mat_outer := MeshBuilder.create_unshaded_material(accent, 0.95)
		var mat_core := MeshBuilder.create_unshaded_material(accent.lightened(0.65), 0.98)
		for child in _muzzle_flash_mesh.get_children():
			if child is MeshInstance3D:
				var mi := child as MeshInstance3D
				mi.material_override = mat_core if mi.name == "Core" else mat_outer
	if _muzzle_light != null:
		_muzzle_light.light_color = accent
		_muzzle_light.light_energy = maxf(_muzzle_light.light_energy, 4.8)


func _apply_camo_recursive(node: Node, camo_mat: ShaderMaterial) -> void:
	for child in node.get_children():
		if child == _muzzle_flash_mesh or child == _muzzle_light:
			continue
		if child is MeshInstance3D:
			var mi := child as MeshInstance3D
			var lname: String = mi.name.to_lower()
			# Preserve glowing sight dots and grip accents while coating receivers/slides/barrels/frames
			if not ("dot" in lname or "grip" in lname or "sight" in lname or "trigger" in lname or "wood" in lname):
				mi.material_override = camo_mat
		_apply_camo_recursive(child, camo_mat)


static func _create_pap_camo_material(accent: Color) -> ShaderMaterial:
	var shader := Shader.new()
	shader.code = """
shader_type spatial;
render_mode diffuse_lambert, specular_schlick_ggx;

uniform vec4 base_tint : source_color = vec4(0.14, 0.11, 0.22, 1.0);
uniform vec4 vein_color : source_color = vec4(1.0, 0.24, 0.92, 1.0);
uniform float pulse_speed = 2.6;

varying vec3 v_local_pos;

void vertex() {
	v_local_pos = VERTEX;
}

void fragment() {
	vec3 p = v_local_pos * 26.0;
	float wave_a = sin(p.x * 1.4 + p.z * 1.8 + TIME * pulse_speed);
	float wave_b = cos(p.y * 2.2 - p.z * 1.5 - TIME * (pulse_speed * 0.75));
	float circuit = abs(wave_a * wave_b);
	float vein = smoothstep(0.66, 0.92, circuit);
	float shimmer = 0.72 + 0.28 * sin(TIME * 3.8 + p.z * 0.9);
	ALBEDO = mix(base_tint.rgb, vein_color.rgb, vein * 0.65);
	METALLIC = 0.78;
	ROUGHNESS = 0.26;
	EMISSION = vein_color.rgb * (vein * 1.9 + 0.18) * shimmer;
}
"""
	var mat := ShaderMaterial.new()
	mat.shader = shader
	mat.set_shader_parameter("base_tint", Color(0.13, 0.10, 0.20, 1.0))
	mat.set_shader_parameter("vein_color", accent)
	return mat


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
	var thickness: float = 0.036 if (is_wonder_weapon or pack_a_punch_tier > 0) else 0.016
	box.size = Vector3(thickness, thickness, beam_length)
	tracer.mesh = box
	tracer.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF

	var mat := MeshBuilder.create_unshaded_material(tracer_color, 0.90)
	tracer.material_override = mat
	scene_root.add_child(tracer)

	var dir: Vector3 = delta_vec.normalized()
	var up_ref: Vector3 = Vector3.UP if absf(dir.dot(Vector3.UP)) < 0.98 else Vector3.RIGHT
	tracer.global_position = mid_pos
	tracer.look_at(end_pos, up_ref)

	var tween: Tween = tracer.create_tween()
	tween.tween_property(mat, "albedo_color:a", 0.0, 0.095 if (is_wonder_weapon or pack_a_punch_tier > 0) else 0.075)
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
	tween.tween_property(spark, "scale", Vector3(2.1, 2.1, 2.1), 0.11)
	tween.tween_property(mat, "albedo_color:a", 0.0, 0.11)
	tween.chain().tween_callback(spark.queue_free)


func _spawn_ejected_shell() -> void:
	var tree: SceneTree = get_tree()
	if tree == null or tree.current_scene == null:
		return
	var scene_root: Node = tree.current_scene

	var shell := _EjectedShell.new()
	var casing_mesh := CylinderMesh.new()
	casing_mesh.top_radius = 0.0045
	casing_mesh.bottom_radius = 0.0048
	casing_mesh.height = 0.020
	casing_mesh.radial_segments = 6
	casing_mesh.rings = 1
	shell.mesh = casing_mesh
	shell.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	shell.material_override = mat_brass()
	scene_root.add_child(shell)

	var spawn_basis: Basis = global_transform.basis
	var spawn_pos: Vector3 = _ejection_point.global_position if _ejection_point != null else (global_position + spawn_basis.x * 0.025 + spawn_basis.y * 0.045 - spawn_basis.z * 0.02)
	shell.global_position = spawn_pos
	shell.global_basis = spawn_basis

	var right_dir: Vector3 = spawn_basis.x.normalized()
	var up_dir: Vector3 = spawn_basis.y.normalized()
	var back_dir: Vector3 = spawn_basis.z.normalized()
	shell.vel = (
		right_dir * _rng.randf_range(1.65, 2.35)
		+ up_dir * _rng.randf_range(1.15, 1.75)
		+ back_dir * _rng.randf_range(0.15, 0.55)
	)
	shell.ang_vel = Vector3(
		_rng.randf_range(-18.0, 18.0),
		_rng.randf_range(-14.0, 14.0),
		_rng.randf_range(-22.0, 22.0)
	)


static func mat_gunmetal(
	base: Color = GrimeMaterials.GUNMETAL,
	roughness: float = 0.28,
	wear: float = 0.22,
	metallic: float = 0.9
) -> ShaderMaterial:
	var m := GrimeMaterials.gunmetal(base, roughness, minf(wear, 0.25), metallic)
	m.set_shader_parameter("bump_strength", 0.03)
	m.set_shader_parameter("noise_scale", 4.5)
	return m


static func mat_tritium(color: Color = Color(0.25, 1.0, 0.35), energy: float = 3.5) -> StandardMaterial3D:
	return GrimeMaterials.glow(color, energy, false)


static func mat_leather_grip(color: Color = Color(0.12, 0.10, 0.08), grime: float = 0.4) -> ShaderMaterial:
	return GrimeMaterials.leather(color, grime)


static func mat_brass() -> StandardMaterial3D:
	return GrimeMaterials.shared("weapon_brass", func() -> Material:
		var m := StandardMaterial3D.new()
		m.albedo_color = Color(0.76, 0.58, 0.22)
		m.metallic = 0.88
		m.roughness = 0.28
		return m
	) as StandardMaterial3D


static func create_beveled_box(size: Vector3, bevel: float = 0.004) -> ArrayMesh:
	var hx: float = maxf(size.x * 0.5, 0.002)
	var hy: float = maxf(size.y * 0.5, 0.002)
	var hz: float = maxf(size.z * 0.5, 0.002)
	var b: float = clampf(bevel, 0.0005, minf(hx, minf(hy, hz)) * 0.38)
	var ix: float = hx - b
	var iy: float = hy - b
	var iz: float = hz - b

	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	st.set_smooth_group(-1)

	# Helper to add outward-facing triangle/quad using centroid outward test
	var add_tri := func(a: Vector3, p_b: Vector3, c: Vector3) -> void:
		var center: Vector3 = (a + p_b + c) / 3.0
		var n: Vector3 = (p_b - a).cross(c - a)
		if n.dot(center) >= 0.0:
			st.add_vertex(a)
			st.add_vertex(p_b)
			st.add_vertex(c)
		else:
			st.add_vertex(a)
			st.add_vertex(c)
			st.add_vertex(p_b)

	var add_quad := func(a: Vector3, p_b: Vector3, c: Vector3, d: Vector3) -> void:
		add_tri.call(a, p_b, c)
		add_tri.call(a, c, d)

	# 6 main faces
	add_quad.call(Vector3( ix,  hy,  iz), Vector3( ix,  hy, -iz), Vector3(-ix,  hy, -iz), Vector3(-ix,  hy,  iz)) # +Y
	add_quad.call(Vector3(-ix, -hy,  iz), Vector3(-ix, -hy, -iz), Vector3( ix, -hy, -iz), Vector3( ix, -hy,  iz)) # -Y
	add_quad.call(Vector3( hx, -iy,  iz), Vector3( hx, -iy, -iz), Vector3( hx,  iy, -iz), Vector3( hx,  iy,  iz)) # +X
	add_quad.call(Vector3(-hx,  iy,  iz), Vector3(-hx,  iy, -iz), Vector3(-hx, -iy, -iz), Vector3(-hx, -iy,  iz)) # -X
	add_quad.call(Vector3(-ix,  iy,  hz), Vector3(-ix, -iy,  hz), Vector3( ix, -iy,  hz), Vector3( ix,  iy,  hz)) # +Z
	add_quad.call(Vector3( ix,  iy, -hz), Vector3( ix, -iy, -hz), Vector3(-ix, -iy, -hz), Vector3(-ix,  iy, -hz)) # -Z

	# 12 edge bevels (4 along X, 4 along Y, 4 along Z)
	for sy in [-1.0, 1.0]:
		for sz in [-1.0, 1.0]:
			add_quad.call(
				Vector3(-ix, sy * hy, sz * iz),
				Vector3( ix, sy * hy, sz * iz),
				Vector3( ix, sy * iy, sz * hz),
				Vector3(-ix, sy * iy, sz * hz)
			)
	for sx in [-1.0, 1.0]:
		for sz in [-1.0, 1.0]:
			add_quad.call(
				Vector3(sx * hx, -iy, sz * iz),
				Vector3(sx * hx,  iy, sz * iz),
				Vector3(sx * ix,  iy, sz * hz),
				Vector3(sx * ix, -iy, sz * hz)
			)
	for sx in [-1.0, 1.0]:
		for sy in [-1.0, 1.0]:
			add_quad.call(
				Vector3(sx * hx, sy * iy, -iz),
				Vector3(sx * hx, sy * iy,  iz),
				Vector3(sx * ix, sy * hy,  iz),
				Vector3(sx * ix, sy * hy, -iz)
			)

	# 8 corner bevel triangles
	for sx in [-1.0, 1.0]:
		for sy in [-1.0, 1.0]:
			for sz in [-1.0, 1.0]:
				add_tri.call(
					Vector3(sx * hx, sy * iy, sz * iz),
					Vector3(sx * ix, sy * hy, sz * iz),
					Vector3(sx * ix, sy * iy, sz * hz)
				)

	st.generate_normals()
	return st.commit()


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


class _EjectedShell extends MeshInstance3D:
	var vel: Vector3 = Vector3.ZERO
	var ang_vel: Vector3 = Vector3.ZERO
	var _life: float = 0.55

	func _process(delta: float) -> void:
		_life -= delta
		if _life <= 0.0:
			queue_free()
			return
		vel.y -= 9.8 * delta
		global_position += vel * delta
		rotation += ang_vel * delta
		if _life < 0.14:
			var s: float = maxf(_life / 0.14, 0.01)
			scale = Vector3(s, s, s)
