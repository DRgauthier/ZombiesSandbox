class_name AcidHazardPatch
extends Node3D

## Temporary corrosive ground hazard spawned by an Acid Spitter projectile.
## Lasts ~5.5 seconds, deals periodic damage-over-time and applies minor movement slow
## to standing players inside its radius (host-authoritative in multiplayer).
## Visual meshes and lights are skipped cleanly when running headless.

const DEFAULT_LIFETIME: float = 5.5
const DEFAULT_RADIUS: float = 2.35
const DEFAULT_TICK_INTERVAL: float = 0.50
const DEFAULT_DAMAGE_PER_TICK: float = 4.5
const DEFAULT_SLOW_FACTOR: float = 0.28
const FADE_OUT_DURATION: float = 0.85

var lifetime: float = DEFAULT_LIFETIME
var radius: float = DEFAULT_RADIUS
var tick_interval: float = DEFAULT_TICK_INTERVAL
var damage_per_tick: float = DEFAULT_DAMAGE_PER_TICK
var slow_factor: float = DEFAULT_SLOW_FACTOR
var is_authoritative: bool = true

var _age: float = 0.0
var _tick_timer: float = 0.20
var _slow_refresh_timer: float = 0.0
var _visual_root: Node3D
var _pool_mat: StandardMaterial3D
var _ring_mat: StandardMaterial3D
var _light: OmniLight3D
var _bubbles: Array[Dictionary] = []
var _rng := RandomNumberGenerator.new()


func configure(
	world_pos: Vector3,
	authoritative: bool = true,
	patch_radius: float = DEFAULT_RADIUS,
	patch_lifetime: float = DEFAULT_LIFETIME
) -> void:
	is_authoritative = authoritative
	radius = maxf(patch_radius, 1.0)
	lifetime = maxf(patch_lifetime, 1.5)
	position = Vector3(world_pos.x, maxf(world_pos.y, 0.02), world_pos.z)


func _ready() -> void:
	add_to_group(&"acid_hazards")
	_rng.randomize()
	if DisplayServer.get_name() != "headless":
		_build_visuals()


func _physics_process(delta: float) -> void:
	_age += delta
	if _age >= lifetime:
		queue_free()
		return

	if _visual_root != null:
		_update_visuals(delta)

	if not is_authoritative:
		return

	var tree: SceneTree = get_tree()
	if tree == null:
		return

	_slow_refresh_timer -= delta
	_tick_timer -= delta
	var do_slow: bool = _slow_refresh_timer <= 0.0
	var do_damage: bool = _tick_timer <= 0.0
	if do_slow:
		_slow_refresh_timer = 0.20
	if do_damage:
		_tick_timer = tick_interval

	if not do_slow and not do_damage:
		return

	var players: Array[Node] = tree.get_nodes_in_group(&"players")
	for node in players:
		if not is_instance_valid(node) or not (node is PlayerController):
			continue
		var p := node as PlayerController
		if not p.is_standing():
			continue
		var dx: float = p.global_position.x - global_position.x
		var dz: float = p.global_position.z - global_position.z
		var flat_dist: float = sqrt(dx * dx + dz * dz)
		var dy: float = absf(p.global_position.y - global_position.y)
		if flat_dist <= radius and dy < 1.35:
			if do_slow and p.has_method("apply_server_acid_slow"):
				p.call("apply_server_acid_slow", 0.45, slow_factor)
			if do_damage:
				p.apply_server_damage(damage_per_tick, global_position)


func _build_visuals() -> void:
	_visual_root = Node3D.new()
	_visual_root.name = "AcidVisuals"
	add_child(_visual_root)

	_pool_mat = MeshBuilder.create_flat_material(
		Color(0.36, 0.94, 0.18, 0.78), 0.22, 0.05, Color(0.28, 0.92, 0.14), 1.45
	)
	_pool_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA

	_ring_mat = MeshBuilder.create_flat_material(
		Color(0.62, 1.0, 0.22, 0.68), 0.18, 0.0, Color(0.55, 1.0, 0.18), 2.1
	)
	_ring_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA

	# Low-poly irregular acid puddle discs
	MeshBuilder.add_mesh_part(
		_visual_root, "PoolCore",
		MeshBuilder.create_faceted_cylinder(radius * 0.92, radius, 0.05, 9),
		_pool_mat, Vector3(0.0, 0.025, 0.0), Vector3.ZERO, false
	)
	MeshBuilder.add_mesh_part(
		_visual_root, "PoolInner",
		MeshBuilder.create_faceted_cylinder(radius * 0.56, radius * 0.64, 0.07, 7),
		_ring_mat, Vector3(0.18, 0.035, -0.14), Vector3(0.0, 22.0, 0.0), false
	)

	# Rising/popping low-poly acid bubbles
	var bubble_mesh := MeshBuilder.create_faceted_sphere(0.11, 6, 4)
	for i in range(5):
		var ang: float = _rng.randf_range(0.0, TAU)
		var r: float = _rng.randf_range(0.2, radius * 0.72)
		var b_node := MeshBuilder.add_mesh_part(
			_visual_root, "Bubble_%d" % i, bubble_mesh, _ring_mat,
			Vector3(cos(ang) * r, 0.08, sin(ang) * r), Vector3.ZERO, false
		)
		_bubbles.append({
			"node": b_node,
			"phase": _rng.randf_range(0.0, TAU),
			"speed": _rng.randf_range(2.2, 3.8),
		})

	_light = OmniLight3D.new()
	_light.name = "AcidGlowLight"
	_light.position = Vector3(0.0, 0.55, 0.0)
	_light.light_color = Color(0.42, 1.0, 0.20)
	_light.light_energy = 1.65
	_light.omni_range = radius * 2.5
	_light.omni_attenuation = 1.4
	_light.shadow_enabled = false
	_visual_root.add_child(_light)

	_visual_root.scale = Vector3(0.15, 1.0, 0.15)


func _update_visuals(_delta: float) -> void:
	var pop_t: float = clampf(_age / 0.20, 0.0, 1.0)
	var rem: float = lifetime - _age
	var fade_t: float = clampf(rem / FADE_OUT_DURATION, 0.0, 1.0)
	var pulse: float = 1.0 + 0.035 * sin(_age * 6.5)
	var xz_scale: float = lerpf(0.15, 1.0, pop_t) * pulse * lerpf(0.55, 1.0, fade_t)
	_visual_root.scale = Vector3(xz_scale, 1.0, xz_scale)

	if _pool_mat != null:
		_pool_mat.albedo_color.a = 0.78 * fade_t
		_pool_mat.emission_energy_multiplier = 1.45 * fade_t
	if _ring_mat != null:
		_ring_mat.albedo_color.a = 0.68 * fade_t
		_ring_mat.emission_energy_multiplier = 2.1 * fade_t
	if _light != null:
		_light.light_energy = (1.45 + 0.35 * sin(_age * 9.0)) * fade_t

	for b in _bubbles:
		var node: MeshInstance3D = b["node"]
		if node == null or not is_instance_valid(node):
			continue
		var cycle: float = fmod(_age * float(b["speed"]) + float(b["phase"]), 1.0)
		node.position.y = 0.05 + cycle * 0.38
		var bs: float = sin(cycle * PI) * 1.15 * fade_t
		node.scale = Vector3(bs, bs, bs)
