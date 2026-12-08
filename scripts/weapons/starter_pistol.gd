class_name StarterPistol
extends WeaponBase

## Milestone 1 starter tactical pistol ("Kestrel 9mm").
## Procedural low-poly viewmodel with reciprocating slide, tritium iron sights,
## animated magazine reload, muzzle flash star, and 12-round mag / 96 reserve ammo.

var _slide_node: Node3D
var _magazine_node: Node3D
var _slide_kick: float = 0.0
var _slide_rest_pos := Vector3(0.0, 0.045, -0.02)
var _mag_rest_pos := Vector3(0.0, -0.068, 0.048)


func _init() -> void:
	weapon_id = &"starter_pistol"
	display_name = "KESTREL 9MM"
	pap_display_name = "MUSTANG & SALLY"
	damage = 34.0
	fire_rate = 5.5
	automatic = false
	magazine_size = 12
	max_reserve_ammo = 96
	reload_time = 1.35
	range_meters = 95.0
	recoil_kick_z = 0.062
	recoil_kick_pitch_deg = 9.0
	camera_recoil_pitch_deg = 1.55
	camera_recoil_yaw_deg = 0.42
	hip_spread_rad = 0.006
	move_spread_rad = 0.017
	tracer_color = Color(1.0, 0.90, 0.56)


func _build_viewmodel() -> void:
	var mat_frame := MeshBuilder.create_flat_material(Color(0.15, 0.16, 0.18), 0.72, 0.25)
	var mat_slide := MeshBuilder.create_flat_material(Color(0.27, 0.29, 0.33), 0.52, 0.55)
	var mat_grip := MeshBuilder.create_flat_material(Color(0.11, 0.11, 0.12), 0.92, 0.05)
	var mat_metal := MeshBuilder.create_flat_material(Color(0.36, 0.38, 0.42), 0.42, 0.72)
	var mat_sight := MeshBuilder.create_flat_material(
		Color(0.30, 1.0, 0.45), 0.2, 0.0, Color(0.25, 1.0, 0.42), 2.5
	)

	var body := Node3D.new()
	body.name = "PistolBody"
	add_child(body)

	# Lower receiver / dust cover
	MeshBuilder.add_mesh_part(body, "Frame", MeshBuilder.create_faceted_box(Vector3(0.044, 0.036, 0.21)), mat_frame, Vector3(0.0, 0.008, -0.025), Vector3.ZERO, false)
	# Underbarrel tactical rail accent
	MeshBuilder.add_mesh_part(body, "Rail", MeshBuilder.create_faceted_box(Vector3(0.034, 0.014, 0.085)), mat_metal, Vector3(0.0, -0.012, -0.085), Vector3.ZERO, false)
	# Inner fixed barrel (visible when slide cycles back)
	MeshBuilder.add_mesh_part(body, "Barrel", MeshBuilder.create_faceted_cylinder(0.011, 0.011, 0.20, 6), mat_metal, Vector3(0.0, 0.044, -0.05), Vector3(90.0, 0.0, 0.0), false)

	# Ergonomic angled grip
	MeshBuilder.add_mesh_part(body, "GripCore", MeshBuilder.create_faceted_box(Vector3(0.042, 0.118, 0.062)), mat_frame, Vector3(0.0, -0.058, 0.046), Vector3(-15.0, 0.0, 0.0), false)
	MeshBuilder.add_mesh_part(body, "GripPanels", MeshBuilder.create_faceted_box(Vector3(0.047, 0.095, 0.048)), mat_grip, Vector3(0.0, -0.060, 0.046), Vector3(-15.0, 0.0, 0.0), false)

	# Trigger guard & trigger
	MeshBuilder.add_mesh_part(body, "TriggerGuardBottom", MeshBuilder.create_faceted_box(Vector3(0.018, 0.010, 0.064)), mat_frame, Vector3(0.0, -0.040, -0.012), Vector3.ZERO, false)
	MeshBuilder.add_mesh_part(body, "TriggerGuardFront", MeshBuilder.create_faceted_box(Vector3(0.018, 0.038, 0.010)), mat_frame, Vector3(0.0, -0.024, -0.040), Vector3(-12.0, 0.0, 0.0), false)
	MeshBuilder.add_mesh_part(body, "Trigger", MeshBuilder.create_faceted_box(Vector3(0.010, 0.026, 0.010)), mat_metal, Vector3(0.0, -0.022, 0.002), Vector3(20.0, 0.0, 0.0), false)

	# Detachable magazine (drops and reinserts during reload)
	_magazine_node = Node3D.new()
	_magazine_node.name = "Magazine"
	_magazine_node.position = _mag_rest_pos
	_magazine_node.rotation_degrees = Vector3(-15.0, 0.0, 0.0)
	body.add_child(_magazine_node)
	MeshBuilder.add_mesh_part(_magazine_node, "MagShaft", MeshBuilder.create_faceted_box(Vector3(0.032, 0.10, 0.044)), mat_metal, Vector3(0.0, 0.0, 0.0), Vector3.ZERO, false)
	MeshBuilder.add_mesh_part(_magazine_node, "MagBaseplate", MeshBuilder.create_faceted_box(Vector3(0.044, 0.018, 0.062)), mat_grip, Vector3(0.0, -0.056, 0.0), Vector3.ZERO, false)

	# Reciprocating top slide
	_slide_node = Node3D.new()
	_slide_node.name = "Slide"
	_slide_node.position = _slide_rest_pos
	body.add_child(_slide_node)

	MeshBuilder.add_mesh_part(_slide_node, "SlideMain", MeshBuilder.create_faceted_box(Vector3(0.046, 0.044, 0.228)), mat_slide, Vector3.ZERO, Vector3.ZERO, false)
	MeshBuilder.add_mesh_part(_slide_node, "SlideTopBevel", MeshBuilder.create_faceted_box(Vector3(0.034, 0.012, 0.224)), mat_slide, Vector3(0.0, 0.025, 0.0), Vector3.ZERO, false)
	# Ejection port accent
	MeshBuilder.add_mesh_part(_slide_node, "EjectionPort", MeshBuilder.create_faceted_box(Vector3(0.048, 0.018, 0.042)), mat_grip, Vector3(0.002, 0.010, -0.012), Vector3.ZERO, false)

	# Iron sights with glowing green tritium dots
	MeshBuilder.add_mesh_part(_slide_node, "RearSightL", MeshBuilder.create_faceted_box(Vector3(0.010, 0.014, 0.014)), mat_frame, Vector3(-0.013, 0.035, 0.096), Vector3.ZERO, false)
	MeshBuilder.add_mesh_part(_slide_node, "RearSightR", MeshBuilder.create_faceted_box(Vector3(0.010, 0.014, 0.014)), mat_frame, Vector3(0.013, 0.035, 0.096), Vector3.ZERO, false)
	MeshBuilder.add_mesh_part(_slide_node, "FrontSight", MeshBuilder.create_faceted_box(Vector3(0.008, 0.016, 0.016)), mat_frame, Vector3(0.0, 0.036, -0.100), Vector3.ZERO, false)
	var dot_mesh := MeshBuilder.create_faceted_box(Vector3(0.0045, 0.0045, 0.004))
	MeshBuilder.add_mesh_part(_slide_node, "DotRearL", dot_mesh, mat_sight, Vector3(-0.013, 0.037, 0.104), Vector3.ZERO, false)
	MeshBuilder.add_mesh_part(_slide_node, "DotRearR", dot_mesh, mat_sight, Vector3(0.013, 0.037, 0.104), Vector3.ZERO, false)
	MeshBuilder.add_mesh_part(_slide_node, "DotFront", dot_mesh, mat_sight, Vector3(0.0, 0.039, -0.091), Vector3.ZERO, false)

	# Muzzle anchor + low-poly star muzzle flash + transient flash light
	_muzzle_point = Marker3D.new()
	_muzzle_point.name = "MuzzlePoint"
	_muzzle_point.position = Vector3(0.0, 0.044, -0.165)
	body.add_child(_muzzle_point)

	_muzzle_flash_mesh = Node3D.new()
	_muzzle_flash_mesh.name = "MuzzleFlash"
	_muzzle_flash_mesh.position = _muzzle_point.position + Vector3(0.0, 0.0, -0.035)
	body.add_child(_muzzle_flash_mesh)

	var mat_flash := MeshBuilder.create_unshaded_material(Color(1.0, 0.88, 0.42), 0.94)
	var mat_flash_core := MeshBuilder.create_unshaded_material(Color(1.0, 0.98, 0.86), 0.98)
	var fin_mesh := MeshBuilder.create_faceted_box(Vector3(0.11, 0.022, 0.045))
	MeshBuilder.add_mesh_part(_muzzle_flash_mesh, "Fin0", fin_mesh, mat_flash, Vector3.ZERO, Vector3(0.0, 0.0, 0.0), false)
	MeshBuilder.add_mesh_part(_muzzle_flash_mesh, "Fin1", fin_mesh, mat_flash, Vector3.ZERO, Vector3(0.0, 0.0, 60.0), false)
	MeshBuilder.add_mesh_part(_muzzle_flash_mesh, "Fin2", fin_mesh, mat_flash, Vector3.ZERO, Vector3(0.0, 0.0, 120.0), false)
	MeshBuilder.add_mesh_part(_muzzle_flash_mesh, "Core", MeshBuilder.create_faceted_sphere(0.032, 6, 4), mat_flash_core, Vector3.ZERO, Vector3.ZERO, false)

	_muzzle_light = OmniLight3D.new()
	_muzzle_light.name = "MuzzleLight"
	_muzzle_light.position = _muzzle_point.position + Vector3(0.0, 0.02, -0.06)
	_muzzle_light.light_color = Color(1.0, 0.78, 0.35)
	_muzzle_light.light_energy = 3.2
	_muzzle_light.omni_range = 7.5
	_muzzle_light.shadow_enabled = false
	body.add_child(_muzzle_light)


func _on_weapon_fired() -> void:
	_slide_kick = 0.052


func _update_idle_visual(delta: float) -> void:
	if _slide_node == null:
		return
	var target_kick: float = 0.042 if current_mag == 0 else 0.0
	_slide_kick = lerpf(_slide_kick, target_kick, minf(delta * 20.0, 1.0))
	_slide_node.position = _slide_rest_pos + Vector3(0.0, 0.0, _slide_kick)
	if _magazine_node != null:
		_magazine_node.position = _magazine_node.position.lerp(_mag_rest_pos, minf(delta * 16.0, 1.0))


func _update_reload_visual(progress: float) -> void:
	if _magazine_node == null or _slide_node == null:
		return
	# Phase 1 (0.0 - 0.35): Mag drops out
	# Phase 2 (0.35 - 0.72): New mag rises back in
	# Phase 3 (0.72 - 1.0): Slide racks backward and releases forward
	if progress <= 0.001:
		_magazine_node.position = _mag_rest_pos
		_slide_node.position = _slide_rest_pos
		return

	var mag_drop: float = 0.0
	if progress < 0.35:
		mag_drop = clampf(progress / 0.35, 0.0, 1.0)
	elif progress < 0.72:
		mag_drop = 1.0 - clampf((progress - 0.35) / 0.37, 0.0, 1.0)
	else:
		mag_drop = 0.0
	_magazine_node.position = _mag_rest_pos + Vector3(0.0, -0.14 * mag_drop, 0.036 * mag_drop)

	var slide_pull: float = 0.0
	if progress >= 0.72:
		var u: float = (progress - 0.72) / 0.28
		slide_pull = sin(clampf(u, 0.0, 1.0) * PI) * 0.050
	_slide_node.position = _slide_rest_pos + Vector3(0.0, 0.0, slide_pull)
