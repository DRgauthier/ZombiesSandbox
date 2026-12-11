class_name TestArena
extends Node3D

## Milestone 1 procedural low-poly enclosed industrial test arena (~52x52 units).
## Builds walls, cover props, lighting/fog, perimeter spawn markers, and a baked NavigationRegion3D
## completely in GDScript with zero external assets.

const ARENA_HALF_SIZE: float = 26.0
const WALL_HEIGHT: float = 5.4
const WALL_THICKNESS: float = 1.6

var _nav_region: NavigationRegion3D
var _geometry_root: Node3D
var _spawn_points: Array[Marker3D] = []
var _player_spawn: Marker3D

# Shared low-poly materials
var _mat_floor: Material
var _mat_floor_marking: Material
var _mat_wall: Material
var _mat_wall_trim: Material
var _mat_pillar: Material
var _mat_crate_wood: Material
var _mat_crate_steel: Material
var _mat_barrier: Material
var _mat_hazard: Material
var _mat_dark_metal: Material
var _mat_lamp_warm: Material
var _mat_beacon_red: Material


func _ready() -> void:
	_init_materials()
	_build_environment_and_lights()
	_build_navigation_arena()
	_build_spawn_points()
	_bake_navigation()


func get_spawn_points() -> Array[Marker3D]:
	return _spawn_points


func get_player_spawn_transform() -> Transform3D:
	if _player_spawn != null:
		return _player_spawn.global_transform
	return Transform3D(Basis.IDENTITY, Vector3(0.0, 0.1, 12.0))


func _init_materials() -> void:
	_mat_floor = GrimeMaterials.shared("arena_wet_floor", func() -> Material:
		return GrimeMaterials.wet_floor(Color(0.16, 0.175, 0.17), 0.65, 0.45)
	)
	_mat_floor_marking = GrimeMaterials.shared("arena_floor_marking", func() -> Material:
		return GrimeMaterials.painted_metal(Color(0.46, 0.36, 0.14), 0.55, 0.75, GrimeMaterials.Space.WORLD, 1.2)
	)
	_mat_wall = GrimeMaterials.shared("arena_wall_concrete", func() -> Material:
		return GrimeMaterials.concrete(GrimeMaterials.CONCRETE_GREY, 0.78, 1.35, 0.55)
	)
	_mat_wall_trim = GrimeMaterials.shared("arena_wall_trim", func() -> Material:
		return GrimeMaterials.concrete(Color(0.15, 0.165, 0.16), 0.80, 0.0, 0.7)
	)
	_mat_pillar = GrimeMaterials.shared("arena_pillar", func() -> Material:
		return GrimeMaterials.concrete(Color(0.25, 0.27, 0.26), 0.75, 0.9, 0.65)
	)
	_mat_crate_wood = MeshBuilder.create_flat_material(Color(0.36, 0.26, 0.16), 0.92, 0.02)
	_mat_crate_steel = GrimeMaterials.shared("arena_crate_steel", func() -> Material:
		return GrimeMaterials.painted_metal(Color(0.18, 0.26, 0.30), 0.42, 0.55, GrimeMaterials.Space.WORLD, 1.4)
	)
	_mat_barrier = GrimeMaterials.shared("arena_barrier", func() -> Material:
		return GrimeMaterials.concrete(Color(0.28, 0.295, 0.285), 0.72, 0.0, 0.8)
	)
	_mat_hazard = GrimeMaterials.shared("arena_hazard", func() -> Material:
		return GrimeMaterials.painted_metal(Color(0.66, 0.46, 0.10), 0.38, 0.65, GrimeMaterials.Space.WORLD, 1.8)
	)
	_mat_dark_metal = GrimeMaterials.shared("arena_dark_metal", func() -> Material:
		return GrimeMaterials.rusted_metal(Color(0.18, 0.19, 0.20), 0.50, 0.82, GrimeMaterials.Space.WORLD, 1.2)
	)
	_mat_lamp_warm = GrimeMaterials.shared("arena_lamp_warm", func() -> Material:
		return GrimeMaterials.emissive_sign(Color(1.0, 0.76, 0.38), 3.2, 0.18, 1.0)
	)
	_mat_beacon_red = GrimeMaterials.shared("arena_beacon_red", func() -> Material:
		return GrimeMaterials.emissive_sign(Color(1.0, 0.14, 0.08), 3.4, 0.55, 2.5)
	)


func _build_environment_and_lights() -> void:
	if DisplayServer.get_name() == "headless":
		return

	add_child(Atmosphere.create_world_environment(Atmosphere.Profile.BUNKER, "WorldEnvironment"))
	add_child(Atmosphere.create_moon_light(0.55, Color(0.50, 0.64, 0.68), -52.0, -34.0))

	# Localized overhead fluorescent fixture suspended above the central generator
	Atmosphere.add_fluorescent_fixture(
		self, Vector3(0.0, 4.95, -5.0), 1.8, 0.0,
		Color(0.82, 0.94, 0.84), 2.4, 12.0, FlickerLight.Mode.FLUORESCENT, true, 0.35
	)


func _build_navigation_arena() -> void:
	_nav_region = NavigationRegion3D.new()
	_nav_region.name = "ArenaNavigation"
	add_child(_nav_region)

	_geometry_root = Node3D.new()
	_geometry_root.name = "ArenaGeometry"
	_nav_region.add_child(_geometry_root)

	_build_floor()
	_build_perimeter_walls()
	_build_floodlight_towers()
	_build_center_generator()
	_build_pillars()
	_build_crate_clusters()
	_build_jersey_barriers()
	_build_storytelling_details()
	_build_perk_prop()


func _build_floor() -> void:
	var full_span: float = ARENA_HALF_SIZE * 2.0 + 2.0
	MeshBuilder.add_static_box(
		_geometry_root,
		"GroundSlab",
		Vector3(full_span, 1.0, full_span),
		_mat_floor,
		Vector3(0.0, -0.5, 0.0),
		Vector3.ZERO,
		1
	)

	# Subtle visual-only industrial yard markings (outside collision so navmesh stays clean)
	var markings := Node3D.new()
	markings.name = "FloorMarkings"
	add_child(markings)

	var strip_long := MeshBuilder.create_faceted_box(Vector3(34.0, 0.02, 0.35))
	var strip_short := MeshBuilder.create_faceted_box(Vector3(0.35, 0.02, 34.0))
	MeshBuilder.add_mesh_part(markings, "LaneNorth", strip_long, _mat_floor_marking, Vector3(0.0, 0.01, -17.0), Vector3.ZERO, false)
	MeshBuilder.add_mesh_part(markings, "LaneSouth", strip_long, _mat_floor_marking, Vector3(0.0, 0.01, 17.0), Vector3.ZERO, false)
	MeshBuilder.add_mesh_part(markings, "LaneWest", strip_short, _mat_floor_marking, Vector3(-17.0, 0.01, 0.0), Vector3.ZERO, false)
	MeshBuilder.add_mesh_part(markings, "LaneEast", strip_short, _mat_floor_marking, Vector3(17.0, 0.01, 0.0), Vector3.ZERO, false)

	# Concrete apron pad around the center structure
	var pad_mesh := MeshBuilder.create_faceted_box(Vector3(9.0, 0.02, 9.0))
	MeshBuilder.add_mesh_part(markings, "CenterPad", pad_mesh, _mat_wall_trim, Vector3(0.0, 0.008, -5.0), Vector3.ZERO, false)


func _build_perimeter_walls() -> void:
	var span: float = ARENA_HALF_SIZE * 2.0 + WALL_THICKNESS
	var wall_y: float = WALL_HEIGHT * 0.5
	var offset: float = ARENA_HALF_SIZE + WALL_THICKNESS * 0.5

	# Main 4 enclosing walls
	MeshBuilder.add_static_box(_geometry_root, "WallNorth", Vector3(span, WALL_HEIGHT, WALL_THICKNESS), _mat_wall, Vector3(0.0, wall_y, -offset), Vector3.ZERO, 1)
	MeshBuilder.add_static_box(_geometry_root, "WallSouth", Vector3(span, WALL_HEIGHT, WALL_THICKNESS), _mat_wall, Vector3(0.0, wall_y, offset), Vector3.ZERO, 1)
	MeshBuilder.add_static_box(_geometry_root, "WallWest", Vector3(WALL_THICKNESS, WALL_HEIGHT, span), _mat_wall, Vector3(-offset, wall_y, 0.0), Vector3.ZERO, 1)
	MeshBuilder.add_static_box(_geometry_root, "WallEast", Vector3(WALL_THICKNESS, WALL_HEIGHT, span), _mat_wall, Vector3(offset, wall_y, 0.0), Vector3.ZERO, 1)

	# Visual top parapets and exterior/interior pilasters for industrial silhouette
	var trim_root := Node3D.new()
	trim_root.name = "WallDetails"
	add_child(trim_root)

	var parapet_ns := MeshBuilder.create_faceted_box(Vector3(span + 0.4, 0.45, WALL_THICKNESS + 0.35))
	var parapet_ew := MeshBuilder.create_faceted_box(Vector3(WALL_THICKNESS + 0.35, 0.45, span + 0.4))
	MeshBuilder.add_mesh_part(trim_root, "ParapetN", parapet_ns, _mat_wall_trim, Vector3(0.0, WALL_HEIGHT + 0.2, -offset))
	MeshBuilder.add_mesh_part(trim_root, "ParapetS", parapet_ns, _mat_wall_trim, Vector3(0.0, WALL_HEIGHT + 0.2, offset))
	MeshBuilder.add_mesh_part(trim_root, "ParapetW", parapet_ew, _mat_wall_trim, Vector3(-offset, WALL_HEIGHT + 0.2, 0.0))
	MeshBuilder.add_mesh_part(trim_root, "ParapetE", parapet_ew, _mat_wall_trim, Vector3(offset, WALL_HEIGHT + 0.2, 0.0))

	# Wall buttress pilasters along each edge + chamfered base plinths
	var pilaster_mesh := MeshBuilder.create_faceted_box(Vector3(0.9, WALL_HEIGHT, 0.7))
	var pilaster_base := MeshBuilder.create_faceted_box(Vector3(1.12, 0.45, 0.88))
	for side_coord in [-18.0, -6.0, 6.0, 18.0]:
		MeshBuilder.add_mesh_part(trim_root, "PilN_%d" % int(side_coord), pilaster_mesh, _mat_wall_trim, Vector3(side_coord, wall_y, -ARENA_HALF_SIZE + 0.2))
		MeshBuilder.add_mesh_part(trim_root, "PilBaseN_%d" % int(side_coord), pilaster_base, _mat_wall_trim, Vector3(side_coord, 0.225, -ARENA_HALF_SIZE + 0.2))
		MeshBuilder.add_mesh_part(trim_root, "PilS_%d" % int(side_coord), pilaster_mesh, _mat_wall_trim, Vector3(side_coord, wall_y, ARENA_HALF_SIZE - 0.2))
		MeshBuilder.add_mesh_part(trim_root, "PilBaseS_%d" % int(side_coord), pilaster_base, _mat_wall_trim, Vector3(side_coord, 0.225, ARENA_HALF_SIZE - 0.2))
		MeshBuilder.add_mesh_part(trim_root, "PilW_%d" % int(side_coord), pilaster_mesh, _mat_wall_trim, Vector3(-ARENA_HALF_SIZE + 0.2, wall_y, side_coord), Vector3(0.0, 90.0, 0.0))
		MeshBuilder.add_mesh_part(trim_root, "PilBaseW_%d" % int(side_coord), pilaster_base, _mat_wall_trim, Vector3(-ARENA_HALF_SIZE + 0.2, 0.225, side_coord), Vector3(0.0, 90.0, 0.0))
		MeshBuilder.add_mesh_part(trim_root, "PilE_%d" % int(side_coord), pilaster_mesh, _mat_wall_trim, Vector3(ARENA_HALF_SIZE - 0.2, wall_y, side_coord), Vector3(0.0, 90.0, 0.0))
		MeshBuilder.add_mesh_part(trim_root, "PilBaseE_%d" % int(side_coord), pilaster_base, _mat_wall_trim, Vector3(ARENA_HALF_SIZE - 0.2, 0.225, side_coord), Vector3(0.0, 90.0, 0.0))


func _build_floodlight_towers() -> void:
	var towers := Node3D.new()
	towers.name = "FloodlightTowers"
	add_child(towers)

	var corners: Array[Vector3] = [
		Vector3(-23.5, 0.0, -23.5),
		Vector3(23.5, 0.0, -23.5),
		Vector3(-23.5, 0.0, 23.5),
		Vector3(23.5, 0.0, 23.5),
	]

	var pole_mesh := MeshBuilder.create_faceted_cylinder(0.20, 0.30, 10.5, 6)
	var head_mesh := MeshBuilder.create_faceted_box(Vector3(1.8, 0.55, 0.75))
	var bulb_mesh := MeshBuilder.create_faceted_box(Vector3(1.5, 0.28, 0.16))

	var headless: bool = DisplayServer.get_name() == "headless"
	for i in range(corners.size()):
		var pos: Vector3 = corners[i]
		var tower := Node3D.new()
		tower.name = "Tower_%d" % i
		tower.position = pos
		towers.add_child(tower)

		# Static base plinth inside navmesh geometry so zombies steer cleanly around tower bases
		MeshBuilder.add_static_box(
			_geometry_root,
			"TowerBase_%d" % i,
			Vector3(1.4, 1.2, 1.4),
			_mat_wall_trim,
			pos + Vector3(0.0, 0.6, 0.0),
			Vector3.ZERO,
			1
		)

		MeshBuilder.add_mesh_part(tower, "Pole", pole_mesh, _mat_dark_metal, Vector3(0.0, 5.25, 0.0))

		var look_dir: Vector3 = (Vector3.ZERO - pos).normalized()
		var yaw: float = atan2(look_dir.x, look_dir.z)

		var fixture := Node3D.new()
		fixture.position = Vector3(0.0, 10.2, 0.0)
		fixture.rotation = Vector3(-0.38, yaw, 0.0)
		tower.add_child(fixture)

		MeshBuilder.add_mesh_part(fixture, "LampHousing", head_mesh, _mat_dark_metal, Vector3.ZERO)
		MeshBuilder.add_mesh_part(fixture, "LampGlow", bulb_mesh, _mat_lamp_warm, Vector3(0.0, -0.08, 0.36), Vector3.ZERO, false)

		if not headless:
			var light := OmniLight3D.new()
			light.position = Vector3(0.0, 8.8, 0.0) + look_dir * 2.2
			light.light_color = Color(1.0, 0.72, 0.38)
			light.light_energy = 1.65
			light.omni_range = 17.0
			light.omni_attenuation = 1.5
			light.light_volumetric_fog_energy = 1.5
			light.shadow_enabled = false
			tower.add_child(light)
			if i % 2 == 1:
				FlickerLight.attach(light, FlickerLight.Mode.FLUORESCENT, 0.55)


func _build_center_generator() -> void:
	# Central kiting anchor block at (0, 0, -5)
	var center := Vector3(0.0, 0.0, -5.0)
	MeshBuilder.add_static_box(
		_geometry_root,
		"CenterGeneratorCore",
		Vector3(4.6, 2.5, 4.2),
		_mat_crate_steel,
		center + Vector3(0.0, 1.25, 0.0),
		Vector3.ZERO,
		1
	)
	# Visual rooftop machinery & hazard trim
	var detail := Node3D.new()
	detail.name = "CenterGeneratorDetail"
	detail.position = center
	add_child(detail)

	MeshBuilder.add_mesh_part(detail, "TopHousing", MeshBuilder.create_faceted_box(Vector3(3.6, 0.65, 3.0)), _mat_dark_metal, Vector3(0.0, 2.82, 0.0))
	MeshBuilder.add_mesh_part(detail, "HazardBand", MeshBuilder.create_faceted_box(Vector3(4.72, 0.24, 4.32)), _mat_hazard, Vector3(0.0, 0.32, 0.0))
	var stack_mesh := MeshBuilder.create_faceted_cylinder(0.24, 0.30, 1.8, 6)
	MeshBuilder.add_mesh_part(detail, "ExhaustL", stack_mesh, _mat_dark_metal, Vector3(-1.1, 3.55, -0.7))
	MeshBuilder.add_mesh_part(detail, "ExhaustR", stack_mesh, _mat_dark_metal, Vector3(1.1, 3.55, -0.7))


func _build_pillars() -> void:
	var pillar_positions: Array[Vector3] = [
		Vector3(-10.5, 0.0, -11.5),
		Vector3(10.5, 0.0, -11.5),
		Vector3(-10.5, 0.0, 7.5),
		Vector3(10.5, 0.0, 7.5),
	]
	var cap_mesh := MeshBuilder.create_faceted_box(Vector3(2.2, 0.4, 2.2))
	var stripe_mesh := MeshBuilder.create_faceted_box(Vector3(1.92, 0.25, 1.92))

	for i in range(pillar_positions.size()):
		var pos: Vector3 = pillar_positions[i]
		MeshBuilder.add_static_box(
			_geometry_root,
			"Pillar_%d" % i,
			Vector3(1.85, 4.6, 1.85),
			_mat_pillar,
			pos + Vector3(0.0, 2.3, 0.0),
			Vector3.ZERO,
			1
		)
		var trim := Node3D.new()
		trim.position = pos
		add_child(trim)
		MeshBuilder.add_mesh_part(trim, "Base", cap_mesh, _mat_wall_trim, Vector3(0.0, 0.2, 0.0))
		MeshBuilder.add_mesh_part(trim, "Cap", cap_mesh, _mat_wall_trim, Vector3(0.0, 4.6, 0.0))
		MeshBuilder.add_mesh_part(trim, "Stripe", stripe_mesh, _mat_hazard, Vector3(0.0, 1.25, 0.0))
		if DisplayServer.get_name() != "headless" and i % 2 == 0:
			var bracket_dir: float = 1.0 if pos.x < 0.0 else -1.0
			MeshBuilder.add_mesh_part(trim, "LampBracket", MeshBuilder.create_faceted_box(Vector3(0.65, 0.08, 0.08)), _mat_dark_metal, Vector3(bracket_dir * 1.05, 3.85, 0.0))
			var bulb: Node3D = Atmosphere.add_caged_bulb(trim, Vector3(bracket_dir * 1.32, 3.55, 0.0), 1.9, 8.5, 0.28)
			var bl := bulb.get_node_or_null("BulbLight") as OmniLight3D
			if bl != null:
				bl.shadow_enabled = false


func _build_crate_clusters() -> void:
	# Cluster 1: West cargo stack
	_add_crate("Crate_W1", Vector3(-16.5, 0.0, -2.5), Vector3(2.2, 1.8, 2.2), 12.0, _mat_crate_wood)
	_add_crate("Crate_W2", Vector3(-14.3, 0.0, -4.1), Vector3(1.8, 1.5, 1.8), -8.0, _mat_crate_steel)
	_add_crate("Crate_W3", Vector3(-16.4, 1.8, -2.6), Vector3(1.4, 1.2, 1.4), 24.0, _mat_crate_wood)

	# Cluster 2: East cargo stack
	_add_crate("Crate_E1", Vector3(16.2, 0.0, -3.5), Vector3(2.4, 1.9, 2.0), -14.0, _mat_crate_steel)
	_add_crate("Crate_E2", Vector3(14.0, 0.0, -1.6), Vector3(1.7, 1.4, 1.7), 6.0, _mat_crate_wood)
	_add_crate("Crate_E3", Vector3(16.0, 1.9, -3.4), Vector3(1.5, 1.2, 1.5), 10.0, _mat_crate_wood)

	# Cluster 3: South-West supply crates
	_add_crate("Crate_SW1", Vector3(-15.0, 0.0, 16.0), Vector3(2.1, 1.6, 2.1), 18.0, _mat_crate_wood)
	_add_crate("Crate_SW2", Vector3(-12.8, 0.0, 17.5), Vector3(1.5, 1.2, 1.5), -5.0, _mat_crate_wood)

	# Cluster 4: South-East steel container crates
	_add_crate("Crate_SE1", Vector3(15.2, 0.0, 15.8), Vector3(2.5, 1.7, 2.0), -16.0, _mat_crate_steel)
	_add_crate("Crate_SE2", Vector3(12.8, 0.0, 17.2), Vector3(1.6, 1.3, 1.6), 9.0, _mat_crate_wood)

	# Cluster 5: North yard flank crates
	_add_crate("Crate_N1", Vector3(-4.5, 0.0, -17.5), Vector3(2.0, 1.6, 2.0), 5.0, _mat_crate_wood)
	_add_crate("Crate_N2", Vector3(5.2, 0.0, -17.2), Vector3(2.2, 1.5, 1.8), -11.0, _mat_crate_steel)


func _add_crate(
	crate_name: String,
	base_pos: Vector3,
	size: Vector3,
	yaw_deg: float,
	mat: Material
) -> void:
	var center_pos: Vector3 = base_pos + Vector3(0.0, size.y * 0.5, 0.0)
	MeshBuilder.add_static_box(
		_geometry_root,
		crate_name,
		size,
		mat,
		center_pos,
		Vector3(0.0, yaw_deg, 0.0),
		1
	)
	# Subtle edge rib detail (visual-only)
	var rib_holder := Node3D.new()
	rib_holder.position = center_pos
	rib_holder.rotation_degrees = Vector3(0.0, yaw_deg, 0.0)
	add_child(rib_holder)
	MeshBuilder.add_mesh_part(
		rib_holder,
		"Rim",
		MeshBuilder.create_faceted_box(Vector3(size.x + 0.08, 0.16, size.z + 0.08)),
		_mat_dark_metal,
		Vector3(0.0, size.y * 0.5 - 0.14, 0.0),
		Vector3.ZERO,
		false
	)


func _build_jersey_barriers() -> void:
	# Waist-high concrete barriers: player can shoot over them while zombies navigate around them
	var barrier_specs: Array[Dictionary] = [
		{"pos": Vector3(-5.8, 0.0, 2.2), "rot": 18.0},
		{"pos": Vector3(5.8, 0.0, 2.2), "rot": -18.0},
		{"pos": Vector3(0.0, 0.0, -13.2), "rot": 0.0},
		{"pos": Vector3(-16.5, 0.0, 7.2), "rot": 82.0},
		{"pos": Vector3(16.5, 0.0, 7.2), "rot": -82.0},
		{"pos": Vector3(0.0, 0.0, 18.6), "rot": 0.0},
	]

	for i in range(barrier_specs.size()):
		var spec: Dictionary = barrier_specs[i]
		var pos: Vector3 = spec["pos"]
		var rot_y: float = spec["rot"]

		MeshBuilder.add_static_box(
			_geometry_root,
			"Barrier_%d" % i,
			Vector3(3.4, 1.10, 0.78),
			_mat_barrier,
			pos + Vector3(0.0, 0.55, 0.0),
			Vector3(0.0, rot_y, 0.0),
			1
		)
		var visual := Node3D.new()
		visual.position = pos
		visual.rotation_degrees = Vector3(0.0, rot_y, 0.0)
		add_child(visual)
		MeshBuilder.add_mesh_part(
			visual,
			"HazardTop",
			MeshBuilder.create_faceted_box(Vector3(3.44, 0.18, 0.52)),
			_mat_hazard,
			Vector3(0.0, 1.12, 0.0),
			Vector3.ZERO,
			false
		)


func _build_storytelling_details() -> void:
	if DisplayServer.get_name() == "headless":
		return
	var details := Node3D.new()
	details.name = "ArenaStoryDetails"
	add_child(details)

	# Exposed wall conduit pipes along perimeter walls (visual-only, high above floor)
	var pipe_ns := MeshBuilder.create_faceted_cylinder(0.075, 0.075, ARENA_HALF_SIZE * 2.0 - 2.0, 6)
	var pipe_drop := MeshBuilder.create_faceted_cylinder(0.065, 0.065, 3.8, 6)
	for y_off in [3.75, 4.15]:
		MeshBuilder.add_mesh_part(details, "ConduitN_%d" % int(y_off * 10), pipe_ns, _mat_dark_metal, Vector3(0.0, y_off, -ARENA_HALF_SIZE + 0.12), Vector3(0.0, 0.0, 90.0))
		MeshBuilder.add_mesh_part(details, "ConduitS_%d" % int(y_off * 10), pipe_ns, _mat_dark_metal, Vector3(0.0, y_off, ARENA_HALF_SIZE - 0.12), Vector3(0.0, 0.0, 90.0))
		MeshBuilder.add_mesh_part(details, "ConduitW_%d" % int(y_off * 10), pipe_ns, _mat_dark_metal, Vector3(-ARENA_HALF_SIZE + 0.12, y_off, 0.0), Vector3(90.0, 0.0, 0.0))
		MeshBuilder.add_mesh_part(details, "ConduitE_%d" % int(y_off * 10), pipe_ns, _mat_dark_metal, Vector3(ARENA_HALF_SIZE - 0.12, y_off, 0.0), Vector3(90.0, 0.0, 0.0))

	# Ribbed ventilation ducts along North & South walls
	var duct_mesh := MeshBuilder.create_faceted_box(Vector3(16.0, 0.55, 0.45))
	var rib_mesh := MeshBuilder.create_faceted_box(Vector3(0.14, 0.65, 0.54))
	for z_wall in [-ARENA_HALF_SIZE + 0.25, ARENA_HALF_SIZE - 0.25]:
		MeshBuilder.add_mesh_part(details, "Duct_%d" % int(z_wall), duct_mesh, _mat_crate_steel, Vector3(0.0, 4.65, z_wall))
		for rx in [-6.0, -2.0, 2.0, 6.0]:
			MeshBuilder.add_mesh_part(details, "DuctRib_%d_%d" % [int(z_wall), int(rx)], rib_mesh, _mat_dark_metal, Vector3(rx, 4.65, z_wall))

	# Vertical conduit drops at pilasters + small floor debris clusters tucked against walls
	var rubble_a := MeshBuilder.create_faceted_box(Vector3(0.42, 0.18, 0.34))
	var rubble_b := MeshBuilder.create_faceted_box(Vector3(0.28, 0.14, 0.25))
	for sx in [-18.0, -6.0, 6.0, 18.0]:
		MeshBuilder.add_mesh_part(details, "DropN_%d" % int(sx), pipe_drop, _mat_dark_metal, Vector3(sx + 0.55, 1.9, -ARENA_HALF_SIZE + 0.12))
		MeshBuilder.add_mesh_part(details, "DebrisN_%d" % int(sx), rubble_a, _mat_barrier, Vector3(sx + 1.2, 0.09, -ARENA_HALF_SIZE + 0.45), Vector3(6.0, sx * 7.0, -4.0), false)
		MeshBuilder.add_mesh_part(details, "DebrisS_%d" % int(sx), rubble_b, _mat_barrier, Vector3(sx - 1.4, 0.07, ARENA_HALF_SIZE - 0.45), Vector3(-5.0, sx * 11.0, 8.0), false)


func _build_perk_prop() -> void:
	if DisplayServer.get_name() == "headless":
		return
	var perk := PerkMachineProp.create(PerkMachineProp.Style.JUGGERNOG_RED)
	perk.position = Vector3(-ARENA_HALF_SIZE + 0.55, 0.0, 0.0)
	perk.rotation_degrees.y = 90.0
	add_child(perk)


func _build_spawn_points() -> void:
	_spawn_points.clear()

	# Player spawns in open south-central yard facing north toward the center generator
	_player_spawn = Marker3D.new()
	_player_spawn.name = "PlayerSpawn"
	_player_spawn.position = Vector3(0.0, 0.15, 11.5)
	add_child(_player_spawn)

	# 8 perimeter breach spawn markers inside the walkable navmesh boundary
	var spawn_defs: Array[Dictionary] = [
		{"name": "Spawn_N_West", "pos": Vector3(-13.0, 0.1, -23.0), "wall": Vector3(-13.0, 0.0, -ARENA_HALF_SIZE + 0.1), "rot": 0.0},
		{"name": "Spawn_N_East", "pos": Vector3(13.0, 0.1, -23.0), "wall": Vector3(13.0, 0.0, -ARENA_HALF_SIZE + 0.1), "rot": 0.0},
		{"name": "Spawn_S_West", "pos": Vector3(-13.0, 0.1, 23.0), "wall": Vector3(-13.0, 0.0, ARENA_HALF_SIZE - 0.1), "rot": 180.0},
		{"name": "Spawn_S_East", "pos": Vector3(13.0, 0.1, 23.0), "wall": Vector3(13.0, 0.0, ARENA_HALF_SIZE - 0.1), "rot": 180.0},
		{"name": "Spawn_W_North", "pos": Vector3(-23.0, 0.1, -13.0), "wall": Vector3(-ARENA_HALF_SIZE + 0.1, 0.0, -13.0), "rot": 90.0},
		{"name": "Spawn_W_South", "pos": Vector3(-23.0, 0.1, 11.0), "wall": Vector3(-ARENA_HALF_SIZE + 0.1, 0.0, 11.0), "rot": 90.0},
		{"name": "Spawn_E_North", "pos": Vector3(23.0, 0.1, -13.0), "wall": Vector3(ARENA_HALF_SIZE - 0.1, 0.0, -13.0), "rot": -90.0},
		{"name": "Spawn_E_South", "pos": Vector3(23.0, 0.1, 11.0), "wall": Vector3(ARENA_HALF_SIZE - 0.1, 0.0, 11.0), "rot": -90.0},
	]

	var spawn_root := Node3D.new()
	spawn_root.name = "SpawnMarkers"
	add_child(spawn_root)

	var frame_mesh := MeshBuilder.create_faceted_box(Vector3(3.4, 3.1, 0.45))
	var door_mesh := MeshBuilder.create_faceted_box(Vector3(2.6, 2.7, 0.22))
	var beacon_mesh := MeshBuilder.create_faceted_box(Vector3(0.42, 0.24, 0.24))

	var headless: bool = DisplayServer.get_name() == "headless"
	for idx in range(spawn_defs.size()):
		var sdef: Dictionary = spawn_defs[idx]
		var marker := Marker3D.new()
		marker.name = sdef["name"]
		marker.position = sdef["pos"]
		spawn_root.add_child(marker)
		_spawn_points.append(marker)

		# Industrial breach bay doorframe + glowing red beacon on the perimeter wall
		var bay := Node3D.new()
		bay.name = "%s_Bay" % sdef["name"]
		bay.position = sdef["wall"]
		bay.rotation_degrees = Vector3(0.0, sdef["rot"], 0.0)
		add_child(bay)

		MeshBuilder.add_mesh_part(bay, "Frame", frame_mesh, _mat_dark_metal, Vector3(0.0, 1.55, 0.0))
		MeshBuilder.add_mesh_part(bay, "DarkBreach", door_mesh, _mat_wall_trim, Vector3(0.0, 1.35, 0.18))
		MeshBuilder.add_mesh_part(bay, "Beacon", beacon_mesh, _mat_beacon_red, Vector3(0.0, 3.25, 0.22), Vector3.ZERO, false)
		if not headless and (idx == 0 or idx == 3):
			Atmosphere.add_emergency_strobe(bay, Vector3(0.0, 3.45, 0.26), 2.2, 6.5)


func _bake_navigation() -> void:
	var nav_mesh := NavigationMesh.new()
	nav_mesh.geometry_parsed_geometry_type = NavigationMesh.PARSED_GEOMETRY_STATIC_COLLIDERS
	nav_mesh.geometry_source_geometry_mode = NavigationMesh.SOURCE_GEOMETRY_ROOT_NODE_CHILDREN
	nav_mesh.geometry_collision_mask = 1
	nav_mesh.agent_radius = 0.75
	nav_mesh.agent_height = 2.0
	nav_mesh.agent_max_climb = 0.25
	nav_mesh.agent_max_slope = 35.0
	nav_mesh.cell_size = 0.25
	nav_mesh.cell_height = 0.25

	_nav_region.navigation_mesh = nav_mesh
	# Synchronous bake at startup ensures paths are ready immediately before wave 1 spawns
	_nav_region.bake_navigation_mesh(false)
