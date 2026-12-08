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


func _play_fire_sfx() -> void:
	AudioManager.play_revolver_shot()


func _build_viewmodel() -> void:
	var mat_steel := MeshBuilder.create_flat_material(Color(0.36, 0.39, 0.44), 0.42, 0.72)
	var mat_dark_steel := MeshBuilder.create_flat_material(Color(0.18, 0.19, 0.22), 0.58, 0.55)
	var mat_wood := MeshBuilder.create_flat_material(Color(0.38, 0.21, 0.11), 0.86, 0.05)
	var mat_brass := MeshBuilder.create_flat_material(Color(0.76, 0.60, 0.24), 0.38, 0.78)
	var mat_sight := MeshBuilder.create_flat_material(
		Color(1.0, 0.42, 0.16), 0.2, 0.0, Color(1.0, 0.36, 0.12), 2.5
	)

	var body := Node3D.new()
	body.name = "RevolverBody"
	add_child(body)

	# Heavy steel receiver frame
	MeshBuilder.add_mesh_part(body, "FrameLower", MeshBuilder.create_faceted_box(Vector3(0.044, 0.044, 0.145)), mat_steel, Vector3(0.0, 0.004, 0.012), Vector3.ZERO, false)
	MeshBuilder.add_mesh_part(body, "FrameTopStrap", MeshBuilder.create_faceted_box(Vector3(0.036, 0.016, 0.120)), mat_steel, Vector3(0.0, 0.072, 0.006), Vector3.ZERO, false)
	MeshBuilder.add_mesh_part(body, "RecoilShield", MeshBuilder.create_faceted_box(Vector3(0.048, 0.068, 0.024)), mat_steel, Vector3(0.0, 0.036, 0.058), Vector3.ZERO, false)

	# Long heavy octagonal barrel + underlug + ventilated top rib
	MeshBuilder.add_mesh_part(body, "BarrelMain", MeshBuilder.create_faceted_cylinder(0.018, 0.018, 0.22, 8), mat_steel, Vector3(0.0, 0.048, -0.155), Vector3(90.0, 0.0, 0.0), false)
	MeshBuilder.add_mesh_part(body, "BarrelUnderlug", MeshBuilder.create_faceted_box(Vector3(0.028, 0.030, 0.20)), mat_dark_steel, Vector3(0.0, 0.022, -0.145), Vector3.ZERO, false)
	MeshBuilder.add_mesh_part(body, "BarrelTopRib", MeshBuilder.create_faceted_box(Vector3(0.022, 0.014, 0.215)), mat_dark_steel, Vector3(0.0, 0.068, -0.152), Vector3.ZERO, false)

	# Front & rear sights with warm orange fiber bead
	MeshBuilder.add_mesh_part(body, "FrontSightPost", MeshBuilder.create_faceted_box(Vector3(0.010, 0.022, 0.022)), mat_dark_steel, Vector3(0.0, 0.082, -0.244), Vector3.ZERO, false)
	MeshBuilder.add_mesh_part(body, "FrontSightDot", MeshBuilder.create_faceted_box(Vector3(0.006, 0.007, 0.006)), mat_sight, Vector3(0.0, 0.086, -0.232), Vector3.ZERO, false)
	MeshBuilder.add_mesh_part(body, "RearSightL", MeshBuilder.create_faceted_box(Vector3(0.010, 0.014, 0.014)), mat_dark_steel, Vector3(-0.014, 0.083, 0.056), Vector3.ZERO, false)
	MeshBuilder.add_mesh_part(body, "RearSightR", MeshBuilder.create_faceted_box(Vector3(0.010, 0.014, 0.014)), mat_dark_steel, Vector3(0.014, 0.083, 0.056), Vector3.ZERO, false)

	# Carved walnut revolver grip
	MeshBuilder.add_mesh_part(body, "GripBack", MeshBuilder.create_faceted_box(Vector3(0.038, 0.118, 0.052)), mat_wood, Vector3(0.0, -0.052, 0.082), Vector3(-24.0, 0.0, 0.0), false)
	MeshBuilder.add_mesh_part(body, "GripButt", MeshBuilder.create_faceted_box(Vector3(0.044, 0.042, 0.062)), mat_wood, Vector3(0.0, -0.102, 0.104), Vector3(-18.0, 0.0, 0.0), false)

	# Trigger guard & trigger
	MeshBuilder.add_mesh_part(body, "TriggerGuardBottom", MeshBuilder.create_faceted_box(Vector3(0.016, 0.009, 0.064)), mat_dark_steel, Vector3(0.0, -0.036, 0.012), Vector3.ZERO, false)
	MeshBuilder.add_mesh_part(body, "TriggerGuardFront", MeshBuilder.create_faceted_box(Vector3(0.016, 0.036, 0.010)), mat_dark_steel, Vector3(0.0, -0.019, -0.018), Vector3(-16.0, 0.0, 0.0), false)
	MeshBuilder.add_mesh_part(body, "Trigger", MeshBuilder.create_faceted_box(Vector3(0.009, 0.025, 0.009)), mat_brass, Vector3(0.0, -0.018, 0.024), Vector3(18.0, 0.0, 0.0), false)

	# Exposed hammer
	_hammer_pivot = Node3D.new()
	_hammer_pivot.name = "HammerPivot"
	_hammer_pivot.position = Vector3(0.0, 0.044, 0.072)
	body.add_child(_hammer_pivot)
	MeshBuilder.add_mesh_part(_hammer_pivot, "HammerSpur", MeshBuilder.create_faceted_box(Vector3(0.014, 0.032, 0.026)), mat_dark_steel, Vector3(0.0, 0.016, 0.008), Vector3(-25.0, 0.0, 0.0), false)

	# Swing-out 6-chamber rotating cylinder
	_cylinder_pivot = Node3D.new()
	_cylinder_pivot.name = "CylinderSwingPivot"
	_cylinder_pivot.position = _cylinder_rest_pos
	body.add_child(_cylinder_pivot)

	_cylinder_spin_node = Node3D.new()
	_cylinder_spin_node.name = "CylinderSpin"
	_cylinder_pivot.add_child(_cylinder_spin_node)

	MeshBuilder.add_mesh_part(_cylinder_spin_node, "CylinderDrum", MeshBuilder.create_faceted_cylinder(0.032, 0.032, 0.068, 12), mat_dark_steel, Vector3.ZERO, Vector3(90.0, 0.0, 0.0), false)
	# 6 brass cartridge rims visible from the rear of the cylinder
	var shell_mesh := MeshBuilder.create_faceted_cylinder(0.007, 0.007, 0.008, 6)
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
	_muzzle_light.light_energy = 4.4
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
