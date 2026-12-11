class_name FragGrenade
extends RigidBody3D

## Low-poly thrown Frag Grenade unlocked via Pocket Ordinance meta-upgrade.
## Bounces off world geometry, blinks faster as fuse expires, and detonates
## dealing radial blast damage + knockback to nearby zombies.

signal detonated(world_pos: Vector3, enemies_hit: int, enemies_killed: int)

const FUSE_DURATION: float = 2.35
const BLAST_RADIUS: float = 6.8
const MAX_DAMAGE: float = 240.0
const MIN_DAMAGE: float = 65.0

var _fuse_remaining: float = FUSE_DURATION
var _detonated: bool = false
var _blink_led: MeshInstance3D
var _blink_mat_on: StandardMaterial3D
var _blink_mat_off: StandardMaterial3D


func _ready() -> void:
	collision_layer = 0
	collision_mask = 1 # World geometry only so it bounces cleanly off floor/walls/crates
	mass = 0.55
	gravity_scale = 1.35
	linear_damp = 0.25
	angular_damp = 0.5

	var phys := PhysicsMaterial.new()
	phys.bounce = 0.36
	phys.friction = 0.65
	physics_material_override = phys

	var col := CollisionShape3D.new()
	var sphere := SphereShape3D.new()
	sphere.radius = 0.11
	col.shape = sphere
	add_child(col)

	_build_visual()


func launch(start_pos: Vector3, launch_velocity: Vector3) -> void:
	global_position = start_pos
	linear_velocity = launch_velocity
	angular_velocity = Vector3(randf_range(-9.0, 9.0), randf_range(-7.0, 7.0), randf_range(-9.0, 9.0))


func _process(delta: float) -> void:
	if _detonated:
		return

	_fuse_remaining -= delta
	_update_fuse_blink()

	if _fuse_remaining <= 0.0:
		_detonate()


func _build_visual() -> void:
	var mat_olive := GrimeMaterials.painted_metal(Color(0.20, 0.26, 0.16), 0.25, 0.45, GrimeMaterials.Space.OBJECT, 10.0)
	var mat_metal := GrimeMaterials.gunmetal(Color(0.18, 0.20, 0.22), 0.34, 0.4, 0.88)
	var mat_band := GrimeMaterials.painted_metal(Color(0.72, 0.52, 0.10), 0.2, 0.35, GrimeMaterials.Space.OBJECT, 10.0)
	_blink_mat_on = GrimeMaterials.glow(Color(1.0, 0.20, 0.12), 3.6, false)
	_blink_mat_off = MeshBuilder.create_flat_material(Color(0.24, 0.06, 0.05), 0.6, 0.0)

	var rig := Node3D.new()
	rig.name = "GrenadeMesh"
	add_child(rig)

	MeshBuilder.add_mesh_part(rig, "Body", MeshBuilder.create_faceted_sphere(0.095, 7, 5), mat_olive, Vector3.ZERO)
	MeshBuilder.add_mesh_part(rig, "HazardBand", MeshBuilder.create_faceted_cylinder(0.098, 0.098, 0.026, 7), mat_band, Vector3.ZERO)
	MeshBuilder.add_mesh_part(rig, "FuseCap", MeshBuilder.create_faceted_cylinder(0.036, 0.044, 0.055, 6), mat_metal, Vector3(0.0, 0.095, 0.0))
	MeshBuilder.add_mesh_part(rig, "Spoon", MeshBuilder.create_faceted_box(Vector3(0.022, 0.11, 0.018)), mat_metal, Vector3(0.058, 0.045, 0.0), Vector3(0.0, 0.0, -14.0))
	_blink_led = MeshBuilder.add_mesh_part(rig, "FuseLED", MeshBuilder.create_faceted_sphere(0.024, 6, 4), _blink_mat_on, Vector3(0.0, 0.128, 0.0), Vector3.ZERO, false)


func _update_fuse_blink() -> void:
	if _blink_led == null:
		return
	var urgency: float = clampf(1.0 - (_fuse_remaining / FUSE_DURATION), 0.0, 1.0)
	var freq: float = lerpf(5.0, 22.0, urgency * urgency)
	var on: bool = sin(_fuse_remaining * TAU * freq) >= 0.0
	_blink_led.material_override = _blink_mat_on if on else _blink_mat_off


func _detonate() -> void:
	if _detonated:
		return
	_detonated = true

	var blast_pos: Vector3 = global_position
	AudioManager.play_explosion(blast_pos)

	var hits: int = 0
	var kills: int = 0
	var zombies: Array[Node] = get_tree().get_nodes_in_group(&"zombies")
	for node in zombies:
		if not is_instance_valid(node):
			continue
		if not (node is ZombieEnemy):
			continue
		var zombie := node as ZombieEnemy
		if not zombie.is_alive():
			continue

		var zombie_center: Vector3 = zombie.global_position + Vector3(0.0, 0.9, 0.0)
		var dist: float = blast_pos.distance_to(zombie_center)
		if dist <= BLAST_RADIUS:
			var t: float = clampf(dist / BLAST_RADIUS, 0.0, 1.0)
			var dmg: float = lerpf(MAX_DAMAGE, MIN_DAMAGE, t)
			var push_normal: Vector3 = (blast_pos - zombie_center)
			if push_normal.length_squared() > 0.001:
				push_normal = push_normal.normalized()
			else:
				push_normal = Vector3.FORWARD
			var result: Dictionary = zombie.receive_damage(dmg, 1.0, false, blast_pos, push_normal)
			if result.get("hit", false):
				hits += 1
				if result.get("is_kill", false):
					kills += 1

	_spawn_explosion_fx(blast_pos)
	_apply_local_blast_camera_shake(blast_pos)
	detonated.emit(blast_pos, hits, kills)
	queue_free()


func _apply_local_blast_camera_shake(world_pos: Vector3) -> void:
	if DisplayServer.get_name() == "headless":
		return
	for node in get_tree().get_nodes_in_group(&"players"):
		if not is_instance_valid(node) or not (node is PlayerController):
			continue
		var p := node as PlayerController
		if not p.is_local_controlled():
			continue
		var dist: float = world_pos.distance_to(p.global_position)
		if dist <= 16.0:
			var atten: float = clampf(1.0 - (dist / 16.0), 0.12, 1.0)
			p.add_camera_shake(0.55 * atten, 0.36)


func _spawn_explosion_fx(world_pos: Vector3) -> void:
	if DisplayServer.get_name() == "headless":
		return
	var parent_node: Node = get_parent()
	if parent_node == null:
		parent_node = get_tree().current_scene
	if parent_node == null:
		return

	var fx_root := Node3D.new()
	fx_root.name = "ExplosionFX"
	parent_node.add_child(fx_root)
	fx_root.global_position = world_pos

	# Core orange fireball
	var fireball := MeshInstance3D.new()
	fireball.mesh = MeshBuilder.create_faceted_sphere(0.65, 8, 5)
	fireball.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var mat_fire := MeshBuilder.create_unshaded_material(Color(1.0, 0.56, 0.14), 0.94)
	fireball.material_override = mat_fire
	fx_root.add_child(fireball)

	# Outer pale blast shockwave shell
	var shock := MeshInstance3D.new()
	shock.mesh = MeshBuilder.create_faceted_sphere(0.95, 8, 5)
	shock.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var mat_shock := MeshBuilder.create_unshaded_material(Color(1.0, 0.88, 0.52), 0.55)
	shock.material_override = mat_shock
	fx_root.add_child(shock)

	# Transient warm flash light
	var flash_light := OmniLight3D.new()
	flash_light.light_color = Color(1.0, 0.62, 0.22)
	flash_light.light_energy = 9.0
	flash_light.omni_range = 16.0
	flash_light.shadow_enabled = false
	fx_root.add_child(flash_light)

	var tween: Tween = fx_root.create_tween()
	tween.set_parallel(true)
	tween.tween_property(fireball, "scale", Vector3(5.6, 5.6, 5.6), 0.28).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	tween.tween_property(mat_fire, "albedo_color:a", 0.0, 0.34)
	tween.tween_property(shock, "scale", Vector3(7.2, 4.2, 7.2), 0.34).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	tween.tween_property(mat_shock, "albedo_color:a", 0.0, 0.32)
	tween.tween_property(flash_light, "light_energy", 0.0, 0.30)
	tween.chain().tween_callback(fx_root.queue_free)
