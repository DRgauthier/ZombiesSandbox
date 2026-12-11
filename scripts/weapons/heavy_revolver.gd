class_name HeavyRevolver
extends WeaponBase

## Milestone 2 unlockable alternative starter sidearm ("Vulture .44").
## 6-shot rotating cylinder, high single-shot damage, slower deliberate fire rate,
## heavier recoil kick, and low-poly swing-out cylinder reload animation.

var _cylinder_pivot: Node3D
var _cylinder_spin_node: Node3D
var _hammer_pivot: Node3D
var _target_cylinder_angle: float = 0.0
var _current_cylinder_angle: float = 0.0
var _hammer_kick: float = 0.0

var _cylinder_rest_pos := Vector3(0.0, 0.036, 0.008)


func _init() -> void:
	weapon_id = &"heavy_revolver"
	display_name = "VULTURE .44"
	pap_display_name = "OLD FAITHFUL"
	damage = 82.0
	fire_rate = 2.1
	automatic = false
	magazine_size = 6
	max_reserve_ammo = 48
	reload_time = 1.95
	range_meters = 110.0
	recoil_kick_z = 0.095
	recoil_kick_pitch_deg = 14.5
	camera_recoil_pitch_deg = 3.1
	camera_recoil_yaw_deg = 0.65
	hip_spread_rad = 0.004
	move_spread_rad = 0.014
	tracer_color = Color(1.0, 0.72, 0.30)
	is_two_handed_rifle = false
	ejects_shells = false


func _play_fire_sfx() -> void:
	AudioManager.play_revolver_shot()


func _build_viewmodel() -> void:
	var mat_steel := mat_gunmetal(Color(0.22, 0.24, 0.28), 0.26, 0.40, 0.92)
	var mat_dark_steel := mat_gunmetal(Color(0.065, 0.070, 0.078), 0.36, 0.28, 0.88)
	var mat_wood := mat_leather_grip(Color(0.24, 0.12, 0.06), 0.35)
	var mat_brass := mat_brass()
	var mat_dark_recess := MeshBuilder.create_flat_material(Color(0.02, 0.02, 0.022), 0.95, 0.05)
	var mat_sight := mat_tritium(Color(0.25, 1.0, 0.35), 3.5)

	var body := Node3D.new()
	body.name = "RevolverBody"
	add_child(body)

	# Heavy steel receiver frame with beveled edges
	MeshBuilder.add_mesh_part(body, "FrameLower", create_beveled_box(Vector3(0.042, 0.042, 0.145), 0.004), mat_steel, Vector3(0.0, 0.004, 0.012), Vector3.ZERO, false)
	MeshBuilder.add_mesh_part(body, "FrameTopStrap", create_beveled_box(Vector3(0.034, 0.016, 0.120), 0.003), mat_steel, Vector3(0.0, 0.072, 0.006), Vector3.ZERO, false)
	MeshBuilder.add_mesh_part(body, "RecoilShield", create_beveled_box(Vector3(0.046, 0.066, 0.024), 0.004), mat_steel, Vector3(0.0, 0.036, 0.058), Vector3.ZERO, false)

	# Long heavy octagonal barrel + underlug + ventilated top rib + muzzle crown & bore
	MeshBuilder.add_mesh_part(body, "BarrelMain", MeshBuilder.create_faceted_cylinder(0.018, 0.018, 0.22, 8), mat_steel, Vector3(0.0, 0.048, -0.155), Vector3(90.0, 0.0, 0.0), false)
	var crown_mesh := CylinderMesh.new()
	crown_mesh.top_radius = 0.0185
	crown_mesh.bottom_radius = 0.0155
	crown_mesh.height = 0.010
	crown_mesh.radial_segments = 12
	MeshBuilder.add_mesh_part(body, "BarrelCrown", crown_mesh, mat_steel, Vector3(0.0, 0.048, -0.264), Vector3(90.0, 0.0, 0.0), false)
	var bore_mesh := CylinderMesh.new()
	bore_mesh.top_radius = 0.0095
	bore_mesh.bottom_radius = 0.0095
	bore_mesh.height = 0.014
	bore_mesh.radial_segments = 10
	MeshBuilder.add_mesh_part(body, "MuzzleBore", bore_mesh, mat_dark_recess, Vector3(0.0, 0.048, -0.264), Vector3(90.0, 0.0, 0.0), false)

	MeshBuilder.add_mesh_part(body, "BarrelUnderlug", create_beveled_box(Vector3(0.026, 0.030, 0.20), 0.003), mat_dark_steel, Vector3(0.0, 0.022, -0.145), Vector3.ZERO, false)
	MeshBuilder.add_mesh_part(body, "BarrelTopRib", create_beveled_box(Vector3(0.022, 0.014, 0.215), 0.0025), mat_dark_steel, Vector3(0.0, 0.068, -0.152), Vector3.ZERO, false)
	for vent_i in range(4):
		MeshBuilder.add_mesh_part(body, "RibVent_%d" % vent_i, MeshBuilder.create_faceted_box(Vector3(0.023, 0.007, 0.018)), mat_dark_recess, Vector3(0.0, 0.067, -0.09 - float(vent_i) * 0.038), Vector3.ZERO, false)

	# Front & rear sights with glowing green tritium dots
	MeshBuilder.add_mesh_part(body, "FrontSightPost", create_beveled_box(Vector3(0.009, 0.020, 0.022), 0.0015), mat_dark_steel, Vector3(0.0, 0.082, -0.244), Vector3.ZERO, false)
	var dot_mesh := SphereMesh.new()
	dot_mesh.radius = 0.0028
	dot_mesh.height = 0.0056
	dot_mesh.radial_segments = 8
	dot_mesh.rings = 4
	MeshBuilder.add_mesh_part(body, "DotFront", dot_mesh, mat_sight, Vector3(0.0, 0.086, -0.233), Vector3.ZERO, false)
	MeshBuilder.add_mesh_part(body, "RearSightL", create_beveled_box(Vector3(0.009, 0.014, 0.014), 0.0015), mat_dark_steel, Vector3(-0.013, 0.083, 0.056), Vector3.ZERO, false)
	MeshBuilder.add_mesh_part(body, "RearSightR", create_beveled_box(Vector3(0.009, 0.014, 0.014), 0.0015), mat_dark_steel, Vector3(0.013, 0.083, 0.056), Vector3.ZERO, false)
	MeshBuilder.add_mesh_part(body, "DotRearL", dot_mesh, mat_sight, Vector3(-0.013, 0.085, 0.063), Vector3.ZERO, false)
	MeshBuilder.add_mesh_part(body, "DotRearR", dot_mesh, mat_sight, Vector3(0.013, 0.085, 0.063), Vector3.ZERO, false)

	# Carved walnut / leather revolver grip
	MeshBuilder.add_mesh_part(body, "GripBack", create_beveled_box(Vector3(0.034, 0.118, 0.050), 0.004), mat_dark_steel, Vector3(0.0, -0.052, 0.082), Vector3(-24.0, 0.0, 0.0), false)
	MeshBuilder.add_mesh_part(body, "GripPanelWoodL", create_beveled_box(Vector3(0.008, 0.106, 0.044), 0.003), mat_wood, Vector3(-0.018, -0.054, 0.082), Vector3(-24.0, 0.0, 0.0), false)
	MeshBuilder.add_mesh_part(body, "GripPanelWoodR", create_beveled_box(Vector3(0.008, 0.106, 0.044), 0.003), mat_wood, Vector3(0.018, -0.054, 0.082), Vector3(-24.0, 0.0, 0.0), false)
	MeshBuilder.add_mesh_part(body, "GripButt", create_beveled_box(Vector3(0.042, 0.038, 0.058), 0.004), mat_wood, Vector3(0.0, -0.102, 0.104), Vector3(-18.0, 0.0, 0.0), false)

	# Trigger guard & trigger
	MeshBuilder.add_mesh_part(body, "TriggerGuardBottom", create_beveled_box(Vector3(0.016, 0.009, 0.064), 0.002), mat_dark_steel, Vector3(0.0, -0.036, 0.012), Vector3.ZERO, false)
	MeshBuilder.add_mesh_part(body, "TriggerGuardFront", create_beveled_box(Vector3(0.016, 0.036, 0.010), 0.002), mat_dark_steel, Vector3(0.0, -0.019, -0.018), Vector3(-16.0, 0.0, 0.0), false)
	MeshBuilder.add_mesh_part(body, "Trigger", create_beveled_box(Vector3(0.009, 0.025, 0.009), 0.002), mat_brass, Vector3(0.0, -0.018, 0.024), Vector3(18.0, 0.0, 0.0), false)

	# Exposed hammer
	_hammer_pivot = Node3D.new()
	_hammer_pivot.name = "HammerPivot"
	_hammer_pivot.position = Vector3(0.0, 0.044, 0.072)
	body.add_child(_hammer_pivot)
	MeshBuilder.add_mesh_part(_hammer_pivot, "HammerSpur", create_beveled_box(Vector3(0.012, 0.032, 0.024), 0.0025), mat_dark_steel, Vector3(0.0, 0.016, 0.008), Vector3(-25.0, 0.0, 0.0), false)

	# Swing-out 6-chamber rotating cylinder
	_cylinder_pivot = Node3D.new()
	_cylinder_pivot.name = "CylinderSwingPivot"
	_cylinder_pivot.position = _cylinder_rest_pos
	body.add_child(_cylinder_pivot)

	_cylinder_spin_node = Node3D.new()
	_cylinder_spin_node.name = "CylinderSpin"
	_cylinder_pivot.add_child(_cylinder_spin_node)

	var cyl_mesh := CylinderMesh.new()
	cyl_mesh.top_radius = 0.032
	cyl_mesh.bottom_radius = 0.032
	cyl_mesh.height = 0.068
	cyl_mesh.radial_segments = 16
	MeshBuilder.add_mesh_part(_cylinder_spin_node, "CylinderDrum", cyl_mesh, mat_dark_steel, Vector3.ZERO, Vector3(90.0, 0.0, 0.0), false)
	# 6 brass cartridge rims visible from the rear of the cylinder
	var shell_mesh := CylinderMesh.new()
	shell_mesh.top_radius = 0.007
	shell_mesh.bottom_radius = 0.007
	shell_mesh.height = 0.008
	shell_mesh.radial_segments = 8
	for i in range(6):
		var angle: float = float(i) * (TAU / 6.0)
		var sx: float = cos(angle) * 0.019
		var sy: float = sin(angle) * 0.019
		MeshBuilder.add_mesh_part(_cylinder_spin_node, "Shell_%d" % i, shell_mesh, mat_brass, Vector3(sx, sy, 0.035), Vector3(90.0, 0.0, 0.0), false)

	# Muzzle anchor + larger .44 muzzle flash star
	_muzzle_point = Marker3D.new()
	_muzzle_point.name = "MuzzlePoint"
	_muzzle_point.position = Vector3(0.0, 0.048, -0.275)
	body.add_child(_muzzle_point)

	_muzzle_flash_mesh = Node3D.new()
	_muzzle_flash_mesh.name = "MuzzleFlash"
	_muzzle_flash_mesh.position = _muzzle_point.position + Vector3(0.0, 0.0, -0.045)
	body.add_child(_muzzle_flash_mesh)

	var mat_flash := MeshBuilder.create_unshaded_material(Color(1.0, 0.76, 0.28), 0.95)
	var mat_flash_core := MeshBuilder.create_unshaded_material(Color(1.0, 0.96, 0.80), 0.98)
	var fin_mesh := MeshBuilder.create_faceted_box(Vector3(0.15, 0.028, 0.055))
	MeshBuilder.add_mesh_part(_muzzle_flash_mesh, "Fin0", fin_mesh, mat_flash, Vector3.ZERO, Vector3(0.0, 0.0, 0.0), false)
	MeshBuilder.add_mesh_part(_muzzle_flash_mesh, "Fin1", fin_mesh, mat_flash, Vector3.ZERO, Vector3(0.0, 0.0, 60.0), false)
	MeshBuilder.add_mesh_part(_muzzle_flash_mesh, "Fin2", fin_mesh, mat_flash, Vector3.ZERO, Vector3(0.0, 0.0, 120.0), false)
	MeshBuilder.add_mesh_part(_muzzle_flash_mesh, "Core", MeshBuilder.create_faceted_sphere(0.044, 6, 4), mat_flash_core, Vector3.ZERO, Vector3.ZERO, false)

	_muzzle_light = OmniLight3D.new()
	_muzzle_light.name = "MuzzleLight"
	_muzzle_light.position = _muzzle_point.position + Vector3(0.0, 0.02, -0.08)
	_muzzle_light.light_color = Color(1.0, 0.72, 0.26)
	_muzzle_light.light_energy = 4.6
	_muzzle_light.omni_range = 9.5
	_muzzle_light.shadow_enabled = false
	body.add_child(_muzzle_light)


func _on_weapon_fired() -> void:
	_target_cylinder_angle += TAU / 6.0
	_hammer_kick = deg_to_rad(-36.0)


func _update_idle_visual(delta: float) -> void:
	_current_cylinder_angle = lerpf(_current_cylinder_angle, _target_cylinder_angle, minf(delta * 18.0, 1.0))
	_hammer_kick = lerpf(_hammer_kick, 0.0, minf(delta * 14.0, 1.0))

	if _cylinder_spin_node != null:
		_cylinder_spin_node.rotation.z = _current_cylinder_angle
	if _cylinder_pivot != null:
		_cylinder_pivot.position = _cylinder_pivot.position.lerp(_cylinder_rest_pos, minf(delta * 16.0, 1.0))
	if _hammer_pivot != null:
		_hammer_pivot.rotation.x = _hammer_kick


func _update_reload_visual(progress: float) -> void:
	if _cylinder_pivot == null or _cylinder_spin_node == null:
		return
	if progress <= 0.001:
		_cylinder_pivot.position = _cylinder_rest_pos
		return

	# Swing cylinder out to the left, spin it while loading, then snap back in
	var swing: float = 0.0
	if progress < 0.22:
		swing = clampf(progress / 0.22, 0.0, 1.0)
	elif progress < 0.78:
		swing = 1.0
	else:
		swing = 1.0 - clampf((progress - 0.78) / 0.22, 0.0, 1.0)

	_cylinder_pivot.position = _cylinder_rest_pos + Vector3(-0.052 * swing, -0.012 * swing, 0.0)
	_cylinder_spin_node.rotation.z = _current_cylinder_angle + progress * TAU * 1.5
