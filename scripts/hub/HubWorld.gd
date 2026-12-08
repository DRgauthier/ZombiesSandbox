class_name HubWorld
extends Node3D

## Milestone 2 Safe-Zone 3D Hub World (Extraction Depot & Junkyard).
## Enclosed peaceful yard with warm flickering barrel fire, string/work lights,
## misty night sky, garage/depot bay, Skull Mask Merchant stand, and parked Extraction Bus.

const YARD_HALF_X: float = 19.0
const YARD_HALF_Z: float = 17.0
const WALL_HEIGHT: float = 4.4

var _player_spawn: Marker3D
var _merchant: SkullMerchant
var _extraction_bus: ExtractionBus

# Animated barrel fire elements
var _fire_light: OmniLight3D
var _flame_nodes: Array[Node3D] = []
var _spark_nodes: Array[MeshInstance3D] = []
var _spark_phases: Array[float] = []
var _fire_time: float = 0.0

# Shared low-poly Hub materials
var _mat_ground: StandardMaterial3D
var _mat_asphalt: StandardMaterial3D
var _mat_wall: StandardMaterial3D
var _mat_corrugated: StandardMaterial3D
var _mat_wood: StandardMaterial3D
var _mat_wood_dark: StandardMaterial3D
var _mat_steel: StandardMaterial3D
var _mat_dark_metal: StandardMaterial3D
var _mat_concrete: StandardMaterial3D
var _mat_hazard: StandardMaterial3D
var _mat_lamp_warm: StandardMaterial3D
var _mat_ember: StandardMaterial3D
var _mat_flame_inner: StandardMaterial3D
var _mat_flame_outer: StandardMaterial3D


func _ready() -> void:
	_init_materials()
	_build_environment_and_sky()
	_build_ground_and_perimeter()
	_build_depot_garage()
	_build_barrel_fire()
	_build_string_lights()
	_build_merchant_stand()
	_build_extraction_bus()
	_build_yard_props()
	_build_player_spawn()


func _process(delta: float) -> void:
	_fire_time += delta
	_animate_barrel_fire()


func get_player_spawn_transform() -> Transform3D:
	if _player_spawn != null:
		return _player_spawn.global_transform
	return Transform3D(Basis.IDENTITY, Vector3(0.0, 0.15, 11.5))


func get_merchant() -> SkullMerchant:
	return _merchant


func get_extraction_bus() -> ExtractionBus:
	return _extraction_bus


func update_player_proximity(player_pos: Vector3) -> Dictionary:
	if _merchant != null:
		_merchant.update_player_tracking(player_pos)

	# Prioritize whichever interactable is active (closest if somehow overlapping)
	var merchant_in_range: bool = _merchant != null and _merchant.is_player_in_range(player_pos)
	var bus_in_range: bool = _extraction_bus != null and _extraction_bus.is_player_in_entry_zone(player_pos)

	if merchant_in_range:
		return {
			"type": "merchant",
			"prompt": _merchant.get_prompt_text(),
			"target": _merchant,
		}
	if bus_in_range:
		return {
			"type": "bus",
			"prompt": _extraction_bus.get_prompt_text(),
			"target": _extraction_bus,
		}
	return {}


func _init_materials() -> void:
	_mat_ground = MeshBuilder.create_flat_material(Color(0.18, 0.17, 0.16), 0.96, 0.02)
	_mat_asphalt = MeshBuilder.create_flat_material(Color(0.13, 0.14, 0.16), 0.94, 0.04)
	_mat_wall = MeshBuilder.create_flat_material(Color(0.26, 0.27, 0.29), 0.92, 0.06)
	_mat_corrugated = MeshBuilder.create_flat_material(Color(0.24, 0.28, 0.30), 0.78, 0.32)
	_mat_wood = MeshBuilder.create_flat_material(Color(0.42, 0.30, 0.19), 0.92, 0.02)
	_mat_wood_dark = MeshBuilder.create_flat_material(Color(0.26, 0.19, 0.13), 0.94, 0.02)
	_mat_steel = MeshBuilder.create_flat_material(Color(0.30, 0.34, 0.38), 0.65, 0.42)
	_mat_dark_metal = MeshBuilder.create_flat_material(Color(0.14, 0.15, 0.17), 0.68, 0.48)
	_mat_concrete = MeshBuilder.create_flat_material(Color(0.36, 0.36, 0.35), 0.94, 0.03)
	_mat_hazard = MeshBuilder.create_flat_material(Color(0.80, 0.56, 0.14), 0.80, 0.06)
	_mat_lamp_warm = MeshBuilder.create_flat_material(
		Color(1.0, 0.86, 0.56), 0.25, 0.0, Color(1.0, 0.78, 0.40), 3.0
	)
	_mat_ember = MeshBuilder.create_flat_material(
		Color(0.95, 0.30, 0.08), 0.4, 0.0, Color(1.0, 0.34, 0.06), 3.2
	)
	_mat_flame_outer = MeshBuilder.create_unshaded_material(Color(1.0, 0.48, 0.10), 0.92)
	_mat_flame_inner = MeshBuilder.create_unshaded_material(Color(1.0, 0.88, 0.36), 0.96)


func _build_environment_and_sky() -> void:
	var env := Environment.new()

	var sky_mat := ProceduralSkyMaterial.new()
	sky_mat.sky_top_color = Color(0.03, 0.05, 0.10)
	sky_mat.sky_horizon_color = Color(0.12, 0.13, 0.19)
	sky_mat.ground_bottom_color = Color(0.05, 0.05, 0.07)
	sky_mat.ground_horizon_color = Color(0.10, 0.11, 0.15)
	sky_mat.sky_curve = 0.24

	var sky := Sky.new()
	sky.sky_material = sky_mat
	env.background_mode = Environment.BG_SKY
	env.sky = sky

	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.24, 0.25, 0.32)
	env.ambient_light_energy = 0.72

	env.tonemap_mode = Environment.TONE_MAPPER_ACES
	env.tonemap_exposure = 1.08

	# Cozy misty night fog
	env.fog_enabled = true
	env.fog_mode = Environment.FOG_MODE_EXPONENTIAL
	env.fog_light_color = Color(0.14, 0.15, 0.20)
	env.fog_light_energy = 0.90
	env.fog_density = 0.015

	env.glow_enabled = true
	env.glow_intensity = 0.55
	env.glow_bloom = 0.18
	env.glow_hdr_threshold = 1.05

	var world_env := WorldEnvironment.new()
	world_env.name = "HubWorldEnvironment"
	world_env.environment = env
	add_child(world_env)

	# Soft cool night moonlight casting crisp low-poly shadows
	var moon := DirectionalLight3D.new()
	moon.name = "HubMoonLight"
	moon.light_color = Color(0.68, 0.78, 1.0)
	moon.light_energy = 0.85
	moon.shadow_enabled = true
	moon.shadow_bias = 0.04
	moon.rotation_degrees = Vector3(-48.0, 28.0, 0.0)
	add_child(moon)


func _build_ground_and_perimeter() -> void:
	var geo := Node3D.new()
	geo.name = "HubGroundAndWalls"
	add_child(geo)

	var span_x: float = YARD_HALF_X * 2.0 + 2.0
	var span_z: float = YARD_HALF_Z * 2.0 + 2.0

	# Yard dirt/gravel ground slab
	MeshBuilder.add_static_box(
		geo, "YardGround", Vector3(span_x, 1.0, span_z), _mat_ground, Vector3(0.0, -0.5, 0.0), Vector3.ZERO, 1
	)

	# Asphalt driveway strip for the parked Extraction Bus (North-West to North-East lane)
	MeshBuilder.add_mesh_part(
		geo, "BusDriveway", MeshBuilder.create_faceted_box(Vector3(36.0, 0.03, 9.5)), _mat_asphalt, Vector3(0.0, 0.015, -10.5), Vector3.ZERO, false
	)
	# Subtle weathered concrete pad around central firepit
	MeshBuilder.add_mesh_part(
		geo, "CenterPad", MeshBuilder.create_faceted_cylinder(4.6, 4.8, 0.04, 10), _mat_concrete, Vector3(0.0, 0.02, 2.0), Vector3.ZERO, false
	)

	# Enclosing Perimeter Walls & Junkyard Barricades
	var t: float = 1.2
	var wy: float = WALL_HEIGHT * 0.5
	MeshBuilder.add_static_box(geo, "WallNorth", Vector3(span_x, WALL_HEIGHT, t), _mat_wall, Vector3(0.0, wy, -YARD_HALF_Z - t * 0.5), Vector3.ZERO, 1)
	MeshBuilder.add_static_box(geo, "WallSouth", Vector3(span_x, WALL_HEIGHT, t), _mat_wall, Vector3(0.0, wy, YARD_HALF_Z + t * 0.5), Vector3.ZERO, 1)
	MeshBuilder.add_static_box(geo, "WallWest", Vector3(t, WALL_HEIGHT, span_z), _mat_wall, Vector3(-YARD_HALF_X - t * 0.5, wy, 0.0), Vector3.ZERO, 1)
	MeshBuilder.add_static_box(geo, "WallEast", Vector3(t, WALL_HEIGHT, span_z), _mat_wall, Vector3(YARD_HALF_X + t * 0.5, wy, 0.0), Vector3.ZERO, 1)

	# Corrugated metal reinforcement panels & wooden fence posts along walls
	var post_mesh := MeshBuilder.create_faceted_box(Vector3(0.45, WALL_HEIGHT + 0.65, 0.45))
	var panel_mesh := MeshBuilder.create_faceted_box(Vector3(4.2, 2.8, 0.18))
	for px in [-14.0, -7.0, 0.0, 7.0, 14.0]:
		MeshBuilder.add_mesh_part(geo, "PostN_%d" % int(px), post_mesh, _mat_dark_metal, Vector3(px, wy + 0.2, -YARD_HALF_Z + 0.15))
		MeshBuilder.add_mesh_part(geo, "PostS_%d" % int(px), post_mesh, _mat_dark_metal, Vector3(px, wy + 0.2, YARD_HALF_Z - 0.15))
		MeshBuilder.add_mesh_part(geo, "CorrugatedS_%d" % int(px), panel_mesh, _mat_corrugated, Vector3(px, 1.8, YARD_HALF_Z - 0.12))

	# Closed exit gate on East end of bus lane (gives sense that bus drives out into combat zones)
	var gate_root := Node3D.new()
	gate_root.name = "ExitGate"
	gate_root.position = Vector3(YARD_HALF_X - 0.25, 0.0, -10.5)
	add_child(gate_root)
	MeshBuilder.add_mesh_part(gate_root, "GateFrame", MeshBuilder.create_faceted_box(Vector3(0.45, 4.6, 6.8)), _mat_dark_metal, Vector3(0.0, 2.3, 0.0))
	MeshBuilder.add_mesh_part(gate_root, "GateDoor", MeshBuilder.create_faceted_box(Vector3(0.24, 4.0, 6.0)), _mat_corrugated, Vector3(-0.14, 2.0, 0.0))
	MeshBuilder.add_mesh_part(gate_root, "GateHazard", MeshBuilder.create_faceted_box(Vector3(0.32, 0.36, 6.1)), _mat_hazard, Vector3(-0.18, 1.0, 0.0))


func _build_depot_garage() -> void:
	# Weathered low-poly depot/garage shelter along the West side of the yard
	var garage := Node3D.new()
	garage.name = "DepotGarage"
	garage.position = Vector3(-13.8, 0.0, 2.5)
	add_child(garage)

	# Concrete floor slab
	MeshBuilder.add_mesh_part(garage, "GarageSlab", MeshBuilder.create_faceted_box(Vector3(8.5, 0.16, 13.5)), _mat_concrete, Vector3(0.0, 0.08, 0.0))
	# Back wall (West) + side walls (North/South)
	MeshBuilder.add_static_box(garage, "GarageBackWall", Vector3(0.55, 4.6, 13.4), _mat_corrugated, Vector3(-4.0, 2.3, 0.0), Vector3.ZERO, 1)
	MeshBuilder.add_static_box(garage, "GarageNorthWall", Vector3(8.4, 4.6, 0.55), _mat_corrugated, Vector3(0.0, 2.3, -6.5), Vector3.ZERO, 1)
	MeshBuilder.add_static_box(garage, "GarageSouthWall", Vector3(8.4, 4.6, 0.55), _mat_corrugated, Vector3(0.0, 2.3, 6.5), Vector3.ZERO, 1)
	# Sloped corrugated roof + support steel I-columns on open East side
	MeshBuilder.add_mesh_part(garage, "GarageRoof", MeshBuilder.create_faceted_box(Vector3(9.4, 0.34, 14.2)), _mat_steel, Vector3(0.2, 4.75, 0.0), Vector3(0.0, 0.0, -5.0))
	var col_mesh := MeshBuilder.create_faceted_box(Vector3(0.35, 4.5, 0.35))
	MeshBuilder.add_mesh_part(garage, "ColNE", col_mesh, _mat_dark_metal, Vector3(4.0, 2.25, -6.2))
	MeshBuilder.add_mesh_part(garage, "ColMid", col_mesh, _mat_dark_metal, Vector3(4.0, 2.25, 0.0))
	MeshBuilder.add_mesh_part(garage, "ColSE", col_mesh, _mat_dark_metal, Vector3(4.0, 2.25, 6.2))

	# Workbench & tool crates inside garage
	MeshBuilder.add_static_box(garage, "Workbench", Vector3(1.5, 1.0, 4.4), _mat_wood, Vector3(-2.8, 0.5, -2.0), Vector3.ZERO, 1)
	MeshBuilder.add_static_box(garage, "ToolLocker", Vector3(1.2, 2.3, 2.2), _mat_steel, Vector3(-3.0, 1.15, 3.2), Vector3.ZERO, 1)
	MeshBuilder.add_static_box(garage, "GarageCrate", Vector3(1.6, 1.3, 1.6), _mat_wood_dark, Vector3(-1.4, 0.65, 4.8), Vector3(0.0, 14.0, 0.0), 1)

	# Warm overhead garage work light
	MeshBuilder.add_mesh_part(garage, "WorkLampFixture", MeshBuilder.create_faceted_box(Vector3(0.55, 0.16, 1.8)), _mat_dark_metal, Vector3(0.2, 4.35, 0.0))
	MeshBuilder.add_mesh_part(garage, "WorkLampBulb", MeshBuilder.create_faceted_box(Vector3(0.38, 0.08, 1.5)), _mat_lamp_warm, Vector3(0.2, 4.24, 0.0), Vector3.ZERO, false)

	var garage_light := OmniLight3D.new()
	garage_light.name = "GarageWorkLight"
	garage_light.position = Vector3(0.6, 3.8, 0.0)
	garage_light.light_color = Color(1.0, 0.85, 0.58)
	garage_light.light_energy = 2.4
	garage_light.omni_range = 15.0
	garage_light.omni_attenuation = 1.3
	garage_light.shadow_enabled = false
	garage.add_child(garage_light)


func _build_barrel_fire() -> void:
	var fire_root := Node3D.new()
	fire_root.name = "BarrelFire"
	fire_root.position = Vector3(0.0, 0.0, 2.0)
	add_child(fire_root)

	# Steel burn barrel (static collider so player doesn't walk into fire)
	var barrel_body := StaticBody3D.new()
	barrel_body.collision_layer = 1
	barrel_body.collision_mask = 0
	var bcol := CollisionShape3D.new()
	var bcyl := CylinderShape3D.new()
	bcyl.radius = 0.58
	bcyl.height = 1.15
	bcol.shape = bcyl
	bcol.position = Vector3(0.0, 0.58, 0.0)
	barrel_body.add_child(bcol)
	fire_root.add_child(barrel_body)

	MeshBuilder.add_mesh_part(fire_root, "BurnBarrel", MeshBuilder.create_faceted_cylinder(0.48, 0.48, 1.12, 9), _mat_dark_metal, Vector3(0.0, 0.56, 0.0))
	MeshBuilder.add_mesh_part(fire_root, "BarrelRib1", MeshBuilder.create_faceted_cylinder(0.51, 0.51, 0.08, 9), _mat_steel, Vector3(0.0, 0.35, 0.0))
	MeshBuilder.add_mesh_part(fire_root, "BarrelRib2", MeshBuilder.create_faceted_cylinder(0.51, 0.51, 0.08, 9), _mat_steel, Vector3(0.0, 0.78, 0.0))
	MeshBuilder.add_mesh_part(fire_root, "EmberBed", MeshBuilder.create_faceted_cylinder(0.42, 0.38, 0.14, 8), _mat_ember, Vector3(0.0, 1.08, 0.0), Vector3.ZERO, false)

	# Low-poly animated flame tongues
	_flame_nodes.clear()
	var flame_specs: Array[Dictionary] = [
		{"pos": Vector3(0.0, 1.16, 0.0), "size": Vector3(0.46, 0.82, 0.46), "mat": _mat_flame_outer, "rot": 0.0},
		{"pos": Vector3(-0.14, 1.15, 0.10), "size": Vector3(0.32, 0.62, 0.32), "mat": _mat_flame_outer, "rot": 35.0},
		{"pos": Vector3(0.15, 1.14, -0.09), "size": Vector3(0.30, 0.58, 0.30), "mat": _mat_flame_outer, "rot": -28.0},
		{"pos": Vector3(0.0, 1.18, 0.0), "size": Vector3(0.24, 0.52, 0.24), "mat": _mat_flame_inner, "rot": 45.0},
	]
	for idx in range(flame_specs.size()):
		var spec: Dictionary = flame_specs[idx]
		var pivot := Node3D.new()
		pivot.name = "Flame_%d" % idx
		pivot.position = spec["pos"]
		pivot.rotation_degrees = Vector3(0.0, float(spec["rot"]), 0.0)
		fire_root.add_child(pivot)
		var sz: Vector3 = spec["size"]
		MeshBuilder.add_mesh_part(pivot, "Prism", MeshBuilder.create_faceted_prism(sz), spec["mat"], Vector3(0.0, sz.y * 0.5, 0.0), Vector3.ZERO, false)
		_flame_nodes.append(pivot)

	# Rising glowing ember sparks
	_spark_nodes.clear()
	_spark_phases.clear()
	var spark_mesh := MeshBuilder.create_faceted_box(Vector3(0.055, 0.055, 0.055))
	for i in range(6):
		var sp := MeshBuilder.add_mesh_part(fire_root, "Spark_%d" % i, spark_mesh, _mat_flame_inner, Vector3(0.0, 1.3, 0.0), Vector3.ZERO, false)
		_spark_nodes.append(sp)
		_spark_phases.append(float(i) / 6.0)

	# Warm flickering barrel fire OmniLight3D
	_fire_light = OmniLight3D.new()
	_fire_light.name = "BarrelFireLight"
	_fire_light.position = Vector3(0.0, 1.85, 0.0)
	_fire_light.light_color = Color(1.0, 0.56, 0.22)
	_fire_light.light_energy = 4.2
	_fire_light.omni_range = 17.5
	_fire_light.omni_attenuation = 1.25
	_fire_light.shadow_enabled = true
	fire_root.add_child(_fire_light)

	# Low-poly wooden crates / benches around the warm fire
	MeshBuilder.add_static_box(self, "FireSeat_SW", Vector3(1.5, 0.55, 0.65), _mat_wood, Vector3(-2.1, 0.275, 4.1), Vector3(0.0, 32.0, 0.0), 1)
	MeshBuilder.add_static_box(self, "FireSeat_SE", Vector3(1.1, 0.62, 1.1), _mat_wood_dark, Vector3(2.4, 0.31, 3.8), Vector3(0.0, -20.0, 0.0), 1)


func _animate_barrel_fire() -> void:
	for i in range(_flame_nodes.size()):
		var f: Node3D = _flame_nodes[i]
		var fi: float = float(i)
		var sy: float = 0.82 + 0.28 * sin(_fire_time * (8.5 + fi * 2.1) + fi * 1.7)
		var sxz: float = 0.90 + 0.14 * cos(_fire_time * (6.2 + fi * 1.6) + fi)
		f.scale = Vector3(sxz, sy, sxz)
		f.rotation.y += 0.015 * (1.0 if (i % 2 == 0) else -1.0)

	for i in range(_spark_nodes.size()):
		var sp: MeshInstance3D = _spark_nodes[i]
		var u: float = fmod(_fire_time * 0.55 + _spark_phases[i], 1.0)
		var angle: float = _spark_phases[i] * TAU + _fire_time * 1.8
		var r: float = 0.15 + u * 0.34
		sp.position = Vector3(cos(angle) * r, 1.22 + u * 2.25, sin(angle) * r)
		var sc: float = maxf(0.15, 1.0 - u)
		sp.scale = Vector3(sc, sc, sc)

	if _fire_light != null:
		var flicker: float = sin(_fire_time * 11.3) * 0.35 + sin(_fire_time * 23.7) * 0.22 + cos(_fire_time * 5.9) * 0.20
		_fire_light.light_energy = 4.15 + flicker
		_fire_light.position.x = sin(_fire_time * 9.1) * 0.06
		_fire_light.position.z = cos(_fire_time * 10.4) * 0.06


func _build_string_lights() -> void:
	# Ambient yard poles & hanging warm string light bulbs connecting the yard
	var poles: Array[Vector3] = [
		Vector3(-7.5, 0.0, 10.0),
		Vector3(7.5, 0.0, 10.0),
		Vector3(8.5, 0.0, -3.5),
		Vector3(-7.5, 0.0, -4.0),
	]
	var pole_mesh := MeshBuilder.create_faceted_cylinder(0.11, 0.15, 5.2, 6)
	var bulb_mesh := MeshBuilder.create_faceted_sphere(0.12, 6, 4)
	var wire_mesh := MeshBuilder.create_faceted_box(Vector3(0.03, 0.03, 1.0))

	var root := Node3D.new()
	root.name = "StringLights"
	add_child(root)

	for i in range(poles.size()):
		var p: Vector3 = poles[i]
		MeshBuilder.add_mesh_part(root, "Pole_%d" % i, pole_mesh, _mat_wood_dark, p + Vector3(0.0, 2.6, 0.0))

	# Spans between poles with glowing bulbs
	var spans: Array[Array] = [
		[poles[0] + Vector3(0.0, 4.9, 0.0), poles[1] + Vector3(0.0, 4.9, 0.0)],
		[poles[1] + Vector3(0.0, 4.9, 0.0), poles[2] + Vector3(0.0, 4.9, 0.0)],
		[poles[2] + Vector3(0.0, 4.9, 0.0), poles[3] + Vector3(0.0, 4.9, 0.0)],
		[poles[3] + Vector3(0.0, 4.9, 0.0), poles[0] + Vector3(0.0, 4.9, 0.0)],
	]

	for s_idx in range(spans.size()):
		var a: Vector3 = spans[s_idx][0]
		var b: Vector3 = spans[s_idx][1]
		var mid: Vector3 = (a + b) * 0.5
		var seg_len: float = a.distance_to(b)

		var wire := MeshInstance3D.new()
		wire.mesh = wire_mesh
		wire.material_override = _mat_dark_metal
		wire.scale = Vector3(1.0, 1.0, seg_len)
		root.add_child(wire)
		wire.global_position = mid
		wire.look_at(b, Vector3.UP)

		for k in range(1, 5):
			var t: float = float(k) / 5.0
			var bp: Vector3 = a.lerp(b, t)
			bp.y -= sin(t * PI) * 0.45 # Gentle catenary sag
			MeshBuilder.add_mesh_part(root, "Bulb_%d_%d" % [s_idx, k], bulb_mesh, _mat_lamp_warm, bp, Vector3.ZERO, false)

		# Soft warm overhead fill light per span midpoint
		var fill := OmniLight3D.new()
		fill.name = "StringLightFill_%d" % s_idx
		fill.position = mid + Vector3(0.0, -0.5, 0.0)
		fill.light_color = Color(1.0, 0.84, 0.58)
		fill.light_energy = 1.15
		fill.omni_range = 14.0
		fill.omni_attenuation = 1.4
		fill.shadow_enabled = false
		root.add_child(fill)


func _build_merchant_stand() -> void:
	# Makeshift Skull Merchant trade stall on East side facing the central firepit (-X / South-West)
	var stand := Node3D.new()
	stand.name = "MerchantStand"
	stand.position = Vector3(10.8, 0.0, 1.6)
	stand.rotation_degrees = Vector3(0.0, -78.0, 0.0) # +Z faces out into the yard toward the player
	add_child(stand)

	# Wooden floor deck
	MeshBuilder.add_mesh_part(stand, "Deck", MeshBuilder.create_faceted_box(Vector3(5.6, 0.14, 3.6)), _mat_wood_dark, Vector3(0.0, 0.07, 0.0))

	# Trade Counter (solid collider so player walks right up to counter edge)
	MeshBuilder.add_static_box(stand, "TradeCounter", Vector3(4.2, 1.08, 0.82), _mat_wood, Vector3(0.0, 0.54, 1.05), Vector3.ZERO, 1)
	MeshBuilder.add_mesh_part(stand, "CounterTop", MeshBuilder.create_faceted_box(Vector3(4.45, 0.12, 1.02)), _mat_wood_dark, Vector3(0.0, 1.12, 1.05))

	# Stall Posts & Corrugated Sloped Canopy Awning
	var post_m := MeshBuilder.create_faceted_box(Vector3(0.20, 3.15, 0.20))
	for px in [-2.35, 2.35]:
		for pz in [-1.35, 1.25]:
			MeshBuilder.add_mesh_part(stand, "Post_%d_%d" % [int(px * 10), int(pz * 10)], post_m, _mat_wood_dark, Vector3(px, 1.58, pz))

	MeshBuilder.add_mesh_part(stand, "AwningRoof", MeshBuilder.create_faceted_box(Vector3(5.8, 0.16, 3.9)), _mat_corrugated, Vector3(0.0, 3.22, 0.05), Vector3(9.0, 0.0, 0.0))
	MeshBuilder.add_static_box(stand, "BackWall", Vector3(4.9, 2.8, 0.24), _mat_wood_dark, Vector3(0.0, 1.4, -1.38), Vector3.ZERO, 1)

	# Decorative crates & counter wares (ammo box, skull trophy, hanging lanterns)
	MeshBuilder.add_static_box(stand, "SideCrateL", Vector3(1.1, 1.0, 1.1), _mat_wood, Vector3(-2.75, 0.5, 0.45), Vector3(0.0, 14.0, 0.0), 1)
	MeshBuilder.add_static_box(stand, "SideCrateR", Vector3(1.2, 1.15, 1.0), _mat_steel, Vector3(2.85, 0.575, 0.25), Vector3(0.0, -12.0, 0.0), 1)
	MeshBuilder.add_mesh_part(stand, "AmmoTin", MeshBuilder.create_faceted_box(Vector3(0.45, 0.24, 0.28)), _mat_steel, Vector3(-1.35, 1.30, 1.05), Vector3(0.0, 18.0, 0.0))
	MeshBuilder.add_mesh_part(stand, "CrateStackTop", MeshBuilder.create_faceted_box(Vector3(0.75, 0.65, 0.75)), _mat_wood_dark, Vector3(2.85, 1.48, 0.25), Vector3(0.0, 22.0, 0.0))

	# Hanging amber lanterns on front awning corners
	for lx in [-1.95, 1.95]:
		MeshBuilder.add_mesh_part(stand, "LanternChain_%d" % int(lx * 10), MeshBuilder.create_faceted_cylinder(0.02, 0.02, 0.45, 6), _mat_dark_metal, Vector3(lx, 2.78, 1.38))
		MeshBuilder.add_mesh_part(stand, "LanternGlass_%d" % int(lx * 10), MeshBuilder.create_faceted_box(Vector3(0.22, 0.30, 0.22)), _mat_lamp_warm, Vector3(lx, 2.45, 1.38), Vector3.ZERO, false)

	var stall_light := OmniLight3D.new()
	stall_light.name = "MerchantStandLight"
	stall_light.position = Vector3(0.0, 2.65, 1.45)
	stall_light.light_color = Color(1.0, 0.80, 0.46)
	stall_light.light_energy = 2.6
	stall_light.omni_range = 11.5
	stall_light.omni_attenuation = 1.25
	stall_light.shadow_enabled = false
	stand.add_child(stall_light)

	# Place the Skull Mask Merchant right behind the trade counter facing +Z (out into the yard)
	_merchant = SkullMerchant.new()
	_merchant.name = "SkullMerchant"
	_merchant.position = Vector3(0.0, 0.14, 0.05)
	stand.add_child(_merchant)


func _build_extraction_bus() -> void:
	# Park the Extraction Bus along the North asphalt apron facing East (+X),
	# so its right-side (+X local) open boarding door faces directly South (+Z world) into the yard!
	_extraction_bus = ExtractionBus.new()
	_extraction_bus.name = "ExtractionBus"
	_extraction_bus.position = Vector3(-1.5, 0.02, -10.5)
	_extraction_bus.rotation_degrees = Vector3(0.0, 90.0, 0.0)
	add_child(_extraction_bus)


func _build_yard_props() -> void:
	# Decorative low-poly barriers, stacked supply crates, and oil drums framing the yard safely
	MeshBuilder.add_static_box(self, "SouthBarrierL", Vector3(3.6, 1.05, 0.75), _mat_concrete, Vector3(-6.2, 0.525, 13.8), Vector3(0.0, 12.0, 0.0), 1)
	MeshBuilder.add_static_box(self, "SouthBarrierR", Vector3(3.6, 1.05, 0.75), _mat_concrete, Vector3(6.8, 0.525, 13.4), Vector3(0.0, -14.0, 0.0), 1)
	MeshBuilder.add_static_box(self, "NorthCrateCluster1", Vector3(2.0, 1.5, 2.0), _mat_wood, Vector3(-14.5, 0.75, -13.2), Vector3(0.0, 18.0, 0.0), 1)
	MeshBuilder.add_static_box(self, "NorthCrateCluster2", Vector3(1.6, 1.2, 1.6), _mat_steel, Vector3(-12.2, 0.6, -13.8), Vector3(0.0, -10.0, 0.0), 1)
	MeshBuilder.add_static_box(self, "EastSupplyStack", Vector3(2.2, 1.6, 1.8), _mat_steel, Vector3(14.5, 0.8, 10.5), Vector3(0.0, -22.0, 0.0), 1)
	MeshBuilder.add_static_box(self, "EastSupplyStackTop", Vector3(1.3, 1.0, 1.3), _mat_wood, Vector3(14.4, 2.1, 10.5), Vector3(0.0, 8.0, 0.0), 1)


func _build_player_spawn() -> void:
	# Spawn on South side facing North toward the barrel fire, with Merchant visible on the right
	# and the glowing Extraction Bus parked clearly ahead on the North apron.
	_player_spawn = Marker3D.new()
	_player_spawn.name = "HubPlayerSpawn"
	_player_spawn.position = Vector3(0.0, 0.15, 10.8)
	_player_spawn.rotation_degrees = Vector3(0.0, 0.0, 0.0) # Camera looks along -Z (North)
	add_child(_player_spawn)
