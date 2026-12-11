class_name StarterPistol
extends WeaponBase

## Milestone 1 starter tactical pistol ("Kestrel 9mm").
## Procedural low-poly viewmodel with reciprocating slide, tritium iron sights,
## animated magazine reload, muzzle flash star, and 12-round mag / 96 reserve ammo.

var _slide_node: Node3D
var _magazine_node: Node3D
var _hammer_pivot: Node3D
var _slide_kick: float = 0.0
var _hammer_kick: float = 0.0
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
	is_two_handed_rifle = false
	ejects_shells = true


func _build_viewmodel() -> void:
	var mat_slide := mat_gunmetal(Color(0.14, 0.15, 0.17), 0.28, 0.22, 0.9)
	var mat_frame := mat_gunmetal(Color(0.06, 0.064, 0.072), 0.42, 0.18, 0.85)
	var mat_steel := mat_gunmetal(Color(0.28, 0.30, 0.33), 0.22, 0.15, 0.92)
	var mat_grip := mat_leather_grip(Color(0.11, 0.09, 0.075), 0.45)
	var mat_dark_recess := MeshBuilder.create_flat_material(Color(0.02, 0.02, 0.022), 0.95, 0.05)
	var mat_sight := mat_tritium(Color(0.25, 1.0, 0.35), 3.5)

	var body := Node3D.new()
	body.name = "PistolBody"
	add_child(body)

	# Lower receiver / dust cover with beveled edges
	MeshBuilder.add_mesh_part(body, "Frame", create_beveled_box(Vector3(0.042, 0.032, 0.205), 0.0035), mat_frame, Vector3(0.0, 0.009, -0.024), Vector3.ZERO, false)
	# Beavertail grip safety tang
	MeshBuilder.add_mesh_part(body, "FrameBeavertail", create_beveled_box(Vector3(0.032, 0.018, 0.042), 0.003), mat_frame, Vector3(0.0, 0.020, 0.088), Vector3(14.0, 0.0, 0.0), false)
	# Underbarrel tactical Picatinny rail + cross slots
	MeshBuilder.add_mesh_part(body, "Rail", create_beveled_box(Vector3(0.032, 0.013, 0.082), 0.0025), mat_frame, Vector3(0.0, -0.011, -0.084), Vector3.ZERO, false)
	for slot_i in range(3):
		MeshBuilder.add_mesh_part(body, "RailSlot_%d" % slot_i, MeshBuilder.create_faceted_box(Vector3(0.033, 0.004, 0.006)), mat_dark_recess, Vector3(0.0, -0.016, -0.058 - float(slot_i) * 0.024), Vector3.ZERO, false)

	# Inner fixed barrel + muzzle crown + recessed dark bore
	var barrel_mesh := CylinderMesh.new()
	barrel_mesh.top_radius = 0.0105
	barrel_mesh.bottom_radius = 0.0105
	barrel_mesh.height = 0.205
	barrel_mesh.radial_segments = 12
	MeshBuilder.add_mesh_part(body, "Barrel", barrel_mesh, mat_steel, Vector3(0.0, 0.044, -0.052), Vector3(90.0, 0.0, 0.0), false)

	var crown_mesh := CylinderMesh.new()
	crown_mesh.top_radius = 0.0112
	crown_mesh.bottom_radius = 0.0095
	crown_mesh.height = 0.008
	crown_mesh.radial_segments = 12
	MeshBuilder.add_mesh_part(body, "BarrelCrown", crown_mesh, mat_steel, Vector3(0.0, 0.044, -0.153), Vector3(90.0, 0.0, 0.0), false)

	var bore_mesh := CylinderMesh.new()
	bore_mesh.top_radius = 0.0062
	bore_mesh.bottom_radius = 0.0062
	bore_mesh.height = 0.012
	bore_mesh.radial_segments = 10
	MeshBuilder.add_mesh_part(body, "MuzzleBore", bore_mesh, mat_dark_recess, Vector3(0.0, 0.044, -0.153), Vector3(90.0, 0.0, 0.0), false)

	# Exposed barrel hood (visible inside recessed ejection port when slide is forward or back)
	MeshBuilder.add_mesh_part(body, "BarrelHood", create_beveled_box(Vector3(0.026, 0.016, 0.040), 0.002), mat_steel, Vector3(0.0, 0.052, -0.032), Vector3.ZERO, false)

	# Ergonomic angled grip + textured leather grip panels
	MeshBuilder.add_mesh_part(body, "GripCore", create_beveled_box(Vector3(0.038, 0.118, 0.058), 0.004), mat_frame, Vector3(0.0, -0.058, 0.046), Vector3(-15.0, 0.0, 0.0), false)
	MeshBuilder.add_mesh_part(body, "GripPanelL", create_beveled_box(Vector3(0.006, 0.092, 0.044), 0.002), mat_grip, Vector3(-0.020, -0.060, 0.046), Vector3(-15.0, 0.0, 0.0), false)
	MeshBuilder.add_mesh_part(body, "GripPanelR", create_beveled_box(Vector3(0.006, 0.092, 0.044), 0.002), mat_grip, Vector3(0.020, -0.060, 0.046), Vector3(-15.0, 0.0, 0.0), false)

	# Slide stop & thumb safety accents
	MeshBuilder.add_mesh_part(body, "SlideStop", create_beveled_box(Vector3(0.006, 0.009, 0.028), 0.0015), mat_steel, Vector3(-0.023, 0.020, 0.006), Vector3.ZERO, false)
	MeshBuilder.add_mesh_part(body, "ThumbSafety", create_beveled_box(Vector3(0.006, 0.010, 0.024), 0.0015), mat_steel, Vector3(-0.023, 0.024, 0.064), Vector3(-12.0, 0.0, 0.0), false)

	# Trigger guard & curved trigger
	MeshBuilder.add_mesh_part(body, "TriggerGuardBottom", create_beveled_box(Vector3(0.016, 0.009, 0.064), 0.002), mat_frame, Vector3(0.0, -0.040, -0.012), Vector3.ZERO, false)
	MeshBuilder.add_mesh_part(body, "TriggerGuardFront", create_beveled_box(Vector3(0.016, 0.038, 0.009), 0.002), mat_frame, Vector3(0.0, -0.024, -0.040), Vector3(-12.0, 0.0, 0.0), false)
	MeshBuilder.add_mesh_part(body, "Trigger", create_beveled_box(Vector3(0.008, 0.025, 0.009), 0.002), mat_steel, Vector3(0.0, -0.022, 0.002), Vector3(22.0, 0.0, 0.0), false)

	# Exposed hammer
	_hammer_pivot = Node3D.new()
	_hammer_pivot.name = "HammerPivot"
	_hammer_pivot.position = Vector3(0.0, 0.026, 0.088)
	body.add_child(_hammer_pivot)
	MeshBuilder.add_mesh_part(_hammer_pivot, "HammerSpur", create_beveled_box(Vector3(0.010, 0.022, 0.016), 0.002), mat_steel, Vector3(0.0, 0.010, 0.006), Vector3(-28.0, 0.0, 0.0), false)

	# Detachable magazine (drops and reinserts during reload)
	_magazine_node = Node3D.new()
	_magazine_node.name = "Magazine"
	_magazine_node.position = _mag_rest_pos
	_magazine_node.rotation_degrees = Vector3(-15.0, 0.0, 0.0)
	body.add_child(_magazine_node)
	MeshBuilder.add_mesh_part(_magazine_node, "MagShaft", create_beveled_box(Vector3(0.028, 0.10, 0.040), 0.002), mat_steel, Vector3(0.0, 0.0, 0.0), Vector3.ZERO, false)
	MeshBuilder.add_mesh_part(_magazine_node, "MagBaseplate", create_beveled_box(Vector3(0.042, 0.016, 0.060), 0.003), mat_grip, Vector3(0.0, -0.056, 0.0), Vector3.ZERO, false)

	# Reciprocating top slide (layered beveled gunmetal)
	_slide_node = Node3D.new()
	_slide_node.name = "Slide"
	_slide_node.position = _slide_rest_pos
	body.add_child(_slide_node)

	MeshBuilder.add_mesh_part(_slide_node, "SlideMain", create_beveled_box(Vector3(0.044, 0.036, 0.228), 0.0045), mat_slide, Vector3.ZERO, Vector3.ZERO, false)
	MeshBuilder.add_mesh_part(_slide_node, "SlideTopChamfer", create_beveled_box(Vector3(0.034, 0.014, 0.224), 0.0045), mat_slide, Vector3(0.0, 0.021, 0.0), Vector3.ZERO, false)
	# Recessed ejection port on right/top
	MeshBuilder.add_mesh_part(_slide_node, "EjectionPortRecess", MeshBuilder.create_faceted_box(Vector3(0.024, 0.016, 0.042)), mat_dark_recess, Vector3(0.011, 0.013, -0.012), Vector3.ZERO, false)
	# Rear cocking serrations
	for s_idx in range(5):
		var sz: float = 0.058 + float(s_idx) * 0.009
		MeshBuilder.add_mesh_part(_slide_node, "SerrationL_%d" % s_idx, MeshBuilder.create_faceted_box(Vector3(0.002, 0.022, 0.0035)), mat_dark_recess, Vector3(-0.022, -0.001, sz), Vector3(0.0, 0.0, 0.0), false)
		MeshBuilder.add_mesh_part(_slide_node, "SerrationR_%d" % s_idx, MeshBuilder.create_faceted_box(Vector3(0.002, 0.022, 0.0035)), mat_dark_recess, Vector3(0.022, -0.001, sz), Vector3(0.0, 0.0, 0.0), false)

	# Iron sights with glowing green tritium dots
	MeshBuilder.add_mesh_part(_slide_node, "RearSightL", create_beveled_box(Vector3(0.009, 0.014, 0.014), 0.0015), mat_frame, Vector3(-0.012, 0.032, 0.096), Vector3.ZERO, false)
	MeshBuilder.add_mesh_part(_slide_node, "RearSightR", create_beveled_box(Vector3(0.009, 0.014, 0.014), 0.0015), mat_frame, Vector3(0.012, 0.032, 0.096), Vector3.ZERO, false)
	MeshBuilder.add_mesh_part(_slide_node, "FrontSight", create_beveled_box(Vector3(0.007, 0.016, 0.016), 0.0015), mat_frame, Vector3(0.0, 0.033, -0.098), Vector3.ZERO, false)
	var dot_mesh := SphereMesh.new()
	dot_mesh.radius = 0.0024
	dot_mesh.height = 0.0048
	dot_mesh.radial_segments = 8
	dot_mesh.rings = 4
	MeshBuilder.add_mesh_part(_slide_node, "DotRearL", dot_mesh, mat_sight, Vector3(-0.012, 0.034, 0.103), Vector3.ZERO, false)
	MeshBuilder.add_mesh_part(_slide_node, "DotRearR", dot_mesh, mat_sight, Vector3(0.012, 0.034, 0.103), Vector3.ZERO, false)
	MeshBuilder.add_mesh_part(_slide_node, "DotFront", dot_mesh, mat_sight, Vector3(0.0, 0.036, -0.090), Vector3.ZERO, false)

	# Ejection port marker for brass shell casing spawning
	_ejection_point = Marker3D.new()
	_ejection_point.name = "EjectionPoint"
	_ejection_point.position = Vector3(0.024, 0.058, -0.032)
	body.add_child(_ejection_point)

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
	_muzzle_light.light_energy = 4.2
	_muzzle_light.omni_range = 8.5
	_muzzle_light.shadow_enabled = false
	body.add_child(_muzzle_light)


func _on_weapon_fired() -> void:
	_slide_kick = 0.055
	_hammer_kick = deg_to_rad(-34.0)


func _update_idle_visual(delta: float) -> void:
	if _slide_node == null:
		return
	var target_kick: float = 0.042 if current_mag == 0 else 0.0
	_slide_kick = lerpf(_slide_kick, target_kick, minf(delta * 22.0, 1.0))
	_slide_node.position = _slide_rest_pos + Vector3(0.0, 0.0, _slide_kick)
	_hammer_kick = lerpf(_hammer_kick, 0.0, minf(delta * 18.0, 1.0))
	if _hammer_pivot != null:
		_hammer_pivot.rotation.x = _hammer_kick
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
