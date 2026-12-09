class_name AcidSpitProjectile
extends Node3D

## Arced low-poly corrosive projectile fired by the Acid Spitter zombie archetype.
## Travels along a ballistic trajectory, collides with world geometry/ground,
## and spawns a temporary AcidHazardPatch on impact.

const GRAVITY: float = 15.0
const MAX_LIFETIME: float = 4.0
const DIRECT_HIT_DAMAGE: float = 10.0

var is_authoritative: bool = true
var _velocity: Vector3 = Vector3.ZERO
var _age: float = 0.0
var _impacted: bool = false
var _visual_mesh: MeshInstance3D
var _glow_light: OmniLight3D


func launch(start_pos: Vector3, target_pos: Vector3, authoritative: bool = true) -> void:
	is_authoritative = authoritative
	global_position = start_pos

	var to_target: Vector3 = target_pos - start_pos
	var flat_dist: float = Vector2(to_target.x, to_target.z).length()
	var flight_time: float = clampf(flat_dist / 13.5, 0.45, 1.15)
	_velocity = Vector3(
		to_target.x / flight_time,
		(to_target.y + 0.5 * GRAVITY * flight_time * flight_time) / flight_time,
		to_target.z / flight_time
	)


func _ready() -> void:
	if DisplayServer.get_name() != "headless":
		_build_visual()


func _physics_process(delta: float) -> void:
	if _impacted:
		return
	_age += delta
	if _age >= MAX_LIFETIME:
		queue_free()
		return

	var prev_pos: Vector3 = global_position
	_velocity.y -= GRAVITY * delta
	var next_pos: Vector3 = prev_pos + _velocity * delta

	if _visual_mesh != null:
		_visual_mesh.rotation.x += delta * 7.5
		_visual_mesh.rotation.z += delta * 5.2

	# Check world geometry collision along segment
	var world_3d: World3D = get_world_3d()
	if world_3d != null:
		var space_state: PhysicsDirectSpaceState3D = world_3d.direct_space_state
		var query := PhysicsRayQueryParameters3D.create(prev_pos, next_pos)
		query.collision_mask = 1 # World geometry
		query.collide_with_bodies = true
		query.collide_with_areas = false
		var hit: Dictionary = space_state.intersect_ray(query)
		if not hit.is_empty():
			var hit_pos: Vector3 = hit["position"]
			_on_impact(hit_pos)
			return

	# Check direct splash hit against standing players on host
	if is_authoritative and _age > 0.10:
		var tree: SceneTree = get_tree()
		if tree != null:
			for node in tree.get_nodes_in_group(&"players"):
				if not is_instance_valid(node) or not (node is PlayerController):
					continue
				var p := node as PlayerController
				if not p.is_standing():
					continue
				var p_center: Vector3 = p.global_position + Vector3(0.0, 1.0, 0.0)
				if next_pos.distance_to(p_center) <= 0.72:
					p.apply_server_damage(DIRECT_HIT_DAMAGE, prev_pos)
					_on_impact(Vector3(p.global_position.x, maxf(p.global_position.y, 0.03), p.global_position.z))
					return

	if next_pos.y <= 0.04:
		_on_impact(Vector3(next_pos.x, 0.03, next_pos.z))
		return

	global_position = next_pos


func _on_impact(impact_pos: Vector3) -> void:
	if _impacted:
		return
	_impacted = true

	# Snap hazard patch down to floor if projectile hit a low wall or player mid-air
	var floor_pos: Vector3 = impact_pos
	var world_3d: World3D = get_world_3d()
	if world_3d != null and impact_pos.y > 0.25:
		var down_q := PhysicsRayQueryParameters3D.create(
			impact_pos + Vector3(0.0, 0.15, 0.0),
			Vector3(impact_pos.x, -2.0, impact_pos.z)
		)
		down_q.collision_mask = 1
		down_q.collide_with_bodies = true
		down_q.collide_with_areas = false
		var floor_hit: Dictionary = world_3d.direct_space_state.intersect_ray(down_q)
		if not floor_hit.is_empty():
			floor_pos = floor_hit["position"]
		else:
			floor_pos.y = 0.03
	else:
		floor_pos.y = maxf(floor_pos.y, 0.03)

	AudioManager.play_acid_splat(floor_pos)

	var parent_node: Node = get_parent()
	if parent_node == null or not is_instance_valid(parent_node):
		parent_node = get_tree().current_scene
	if parent_node != null:
		var patch := AcidHazardPatch.new()
		patch.name = "AcidHazardPatch"
		patch.configure(floor_pos, is_authoritative)
		parent_node.add_child(patch)

		if DisplayServer.get_name() != "headless":
			_spawn_splat_burst(parent_node, floor_pos + Vector3(0.0, 0.15, 0.0))

	queue_free()


func _build_visual() -> void:
	var mat := MeshBuilder.create_flat_material(
		Color(0.48, 1.0, 0.16), 0.15, 0.0, Color(0.42, 1.0, 0.14), 2.8
	)
	_visual_mesh = MeshBuilder.add_mesh_part(
		self, "AcidGlob",
		MeshBuilder.create_faceted_sphere(0.18, 7, 5),
		mat, Vector3.ZERO, Vector3.ZERO, false
	)
	_glow_light = OmniLight3D.new()
	_glow_light.light_color = Color(0.48, 1.0, 0.18)
	_glow_light.light_energy = 1.6
	_glow_light.omni_range = 4.5
	_glow_light.shadow_enabled = false
	add_child(_glow_light)


func _spawn_splat_burst(parent_node: Node, pos: Vector3) -> void:
	var burst := MeshInstance3D.new()
	burst.mesh = MeshBuilder.create_faceted_sphere(0.32, 7, 4)
	burst.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var mat := MeshBuilder.create_unshaded_material(Color(0.52, 1.0, 0.20), 0.90)
	burst.material_override = mat
	parent_node.add_child(burst)
	burst.global_position = pos
	var tween: Tween = burst.create_tween()
	tween.set_parallel(true)
	tween.tween_property(burst, "scale", Vector3(3.2, 1.4, 3.2), 0.22).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	tween.tween_property(mat, "albedo_color:a", 0.0, 0.24)
	tween.chain().tween_callback(burst.queue_free)
