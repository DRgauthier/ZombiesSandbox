class_name ProceduralWeapon
extends WeaponBase

## Data-driven procedural low-poly weapon for Wall Buys, Mystery Box rolls,
## and experimental Wonder Weapons. Builds distinct low-poly 3D viewmodels
## with bolt/pump/coil animations and custom SFX profiles.

var visual_style: String = "assault_rifle"
var sfx_profile: String = "rifle"
var primary_color: Color = Color(0.24, 0.26, 0.30)
var accent_color: Color = Color(0.42, 0.28, 0.16)
var glow_color: Color = Color(0.30, 1.0, 0.55)

var _bolt_node: Node3D
var _mag_node: Node3D
var _bolt_rest_pos: Vector3 = Vector3.ZERO
var _mag_rest_pos: Vector3 = Vector3.ZERO
var _bolt_kick: float = 0.0
var _fx_pulse_time: float = 0.0


func configure_from_def(def: Dictionary) -> void:
	weapon_id = StringName(def.get("id", "m1_garand"))
	display_name = String(def.get("name", "M1 GARAND"))
	pap_display_name = String(def.get("pap_name", "UPGRADED RIFLE"))
	damage = float(def.get("damage", 50.0))
	fire_rate = float(def.get("fire_rate", 5.0))
	automatic = bool(def.get("automatic", false))
	magazine_size = int(def.get("mag_size", 12))
	max_reserve_ammo = int(def.get("reserve_ammo", 96))
	reload_time = float(def.get("reload_time", 1.8))
	range_meters = float(def.get("range", 110.0))
	recoil_kick_z = float(def.get("recoil_z", 0.07))
	recoil_kick_pitch_deg = float(def.get("recoil_pitch", 8.0))
	camera_recoil_pitch_deg = float(def.get("cam_pitch", 1.7))
	camera_recoil_yaw_deg = float(def.get("cam_yaw", 0.45))
	hip_spread_rad = float(def.get("hip_spread", 0.008))
	move_spread_rad = float(def.get("move_spread", 0.020))
	pellets_per_shot = int(def.get("pellets", 1))
	pellet_spread_rad = float(def.get("pellet_spread", 0.0))
	splash_radius = float(def.get("splash_radius", 0.0))
	chain_targets = int(def.get("chain_targets", 0))
	is_wonder_weapon = bool(def.get("wonder", false))
	tracer_color = def.get("tracer_color", Color(1.0, 0.88, 0.55))
	visual_style = String(def.get("style", "assault_rifle"))
	sfx_profile = String(def.get("sfx", "rifle"))
	primary_color = def.get("primary_color", Color(0.24, 0.26, 0.30))
	accent_color = def.get("accent_color", Color(0.42, 0.28, 0.16))
	glow_color = def.get("glow_color", Color(0.30, 1.0, 0.55))
	is_two_handed_rifle = (visual_style != "ray_gun")
	ejects_shells = not is_wonder_weapon
	current_mag = magazine_size
	current_reserve = max_reserve_ammo
	_capture_base_stats()


func _play_fire_sfx() -> void:
	match sfx_profile:
		"smg":
			AudioManager.play_smg_shot()
		"shotgun":
			AudioManager.play_shotgun_shot()
		"rifle":
			AudioManager.play_rifle_shot()
		"wonder_ray":
			AudioManager.play_wonder_ray()
		"wonder_tesla":
			AudioManager.play_wonder_tesla()
		"revolver":
			AudioManager.play_revolver_shot()
		_:
			AudioManager.play_gunshot()


func _build_viewmodel() -> void:
	var body := Node3D.new()
	body.name = "WeaponBody"
	add_child(body)

	var mat_primary: Material = (
		GrimeMaterials.painted_metal(primary_color, 0.12, 0.42, GrimeMaterials.Space.OBJECT, 6.0)
		if visual_style == "ray_gun"
		else mat_gunmetal(primary_color.darkened(0.45), 0.28, 0.35, 0.9)
	)
	var mat_dark := mat_gunmetal(Color(0.055, 0.060, 0.068), 0.38, 0.28, 0.86)
	var mat_accent := mat_leather_grip(accent_color.darkened(0.18), 0.42)
	var mat_steel := mat_gunmetal(Color(0.22, 0.24, 0.27), 0.24, 0.25, 0.92)
	var mat_dark_recess := MeshBuilder.create_flat_material(Color(0.02, 0.02, 0.022), 0.95, 0.05)
	var mat_tritium_sight := mat_tritium(Color(0.25, 1.0, 0.35), 3.5)
	var mat_glow := mat_tritium(glow_color, 3.2)

	var dot_mesh := SphereMesh.new()
	dot_mesh.radius = 0.0024
	dot_mesh.height = 0.0048
	dot_mesh.radial_segments = 8
	dot_mesh.rings = 4

	var muzzle_z: float = -0.44
	var muzzle_y: float = 0.045
	var barrel_rad: float = 0.013

	match visual_style:
		"garand":
			# Classic wood-stock battle rifle
			MeshBuilder.add_mesh_part(body, "WoodStock", create_beveled_box(Vector3(0.048, 0.066, 0.44), 0.006), mat_accent, Vector3(0.0, -0.008, 0.02), Vector3.ZERO, false)
			MeshBuilder.add_mesh_part(body, "WoodForend", create_beveled_box(Vector3(0.042, 0.050, 0.24), 0.005), mat_accent, Vector3(0.0, 0.005, -0.26), Vector3.ZERO, false)
			MeshBuilder.add_mesh_part(body, "Receiver", create_beveled_box(Vector3(0.050, 0.040, 0.19), 0.004), mat_primary, Vector3(0.0, 0.036, -0.04), Vector3.ZERO, false)
			MeshBuilder.add_mesh_part(body, "EjectionPortRecess", MeshBuilder.create_faceted_box(Vector3(0.024, 0.014, 0.054)), mat_dark_recess, Vector3(0.012, 0.048, -0.04), Vector3.ZERO, false)
			MeshBuilder.add_mesh_part(body, "Barrel", MeshBuilder.create_faceted_cylinder(0.013, 0.015, 0.34, 10), mat_steel, Vector3(0.0, 0.040, -0.34), Vector3(90.0, 0.0, 0.0), false)
			MeshBuilder.add_mesh_part(body, "GasTube", MeshBuilder.create_faceted_cylinder(0.009, 0.009, 0.24, 8), mat_dark, Vector3(0.0, 0.020, -0.32), Vector3(90.0, 0.0, 0.0), false)
			_add_trigger_assembly(body, mat_dark, mat_steel, Vector3(0.0, -0.036, 0.02))
			_add_iron_sights(body, mat_dark, mat_tritium_sight, dot_mesh, Vector3(0.0, 0.058, 0.04), Vector3(0.0, 0.058, -0.47))
			_bolt_rest_pos = Vector3(0.022, 0.045, -0.04)
			_mag_rest_pos = Vector3(0.0, 0.058, -0.05)
			_bolt_node = _make_moving_part(body, "Bolt", Vector3(0.024, 0.018, 0.068), mat_steel, _bolt_rest_pos)
			_mag_node = _make_moving_part(body, "Clip", Vector3(0.028, 0.040, 0.052), mat_dark, _mag_rest_pos)
			muzzle_z = -0.52
			muzzle_y = 0.040
			barrel_rad = 0.013

		"smg":
			# Compact MP-40 submachine gun with vertical stick mag
			var tube := CylinderMesh.new()
			tube.top_radius = 0.023
			tube.bottom_radius = 0.023
			tube.height = 0.30
			tube.radial_segments = 14
			MeshBuilder.add_mesh_part(body, "ReceiverTube", tube, mat_primary, Vector3(0.0, 0.036, -0.05), Vector3(90.0, 0.0, 0.0), false)
			MeshBuilder.add_mesh_part(body, "EjectionPortRecess", MeshBuilder.create_faceted_box(Vector3(0.020, 0.014, 0.042)), mat_dark_recess, Vector3(0.014, 0.038, -0.07), Vector3.ZERO, false)
			MeshBuilder.add_mesh_part(body, "LowerBody", create_beveled_box(Vector3(0.040, 0.038, 0.22), 0.004), mat_accent, Vector3(0.0, 0.005, 0.01), Vector3.ZERO, false)
			MeshBuilder.add_mesh_part(body, "GripCore", create_beveled_box(Vector3(0.036, 0.11, 0.050), 0.004), mat_accent, Vector3(0.0, -0.060, 0.08), Vector3(-16.0, 0.0, 0.0), false)
			MeshBuilder.add_mesh_part(body, "Barrel", MeshBuilder.create_faceted_cylinder(0.011, 0.012, 0.22, 10), mat_steel, Vector3(0.0, 0.036, -0.30), Vector3(90.0, 0.0, 0.0), false)
			_add_trigger_assembly(body, mat_dark, mat_steel, Vector3(0.0, -0.032, 0.03))
			_add_iron_sights(body, mat_dark, mat_tritium_sight, dot_mesh, Vector3(0.0, 0.056, 0.07), Vector3(0.0, 0.056, -0.38))
			_bolt_rest_pos = Vector3(-0.028, 0.040, -0.02)
			_mag_rest_pos = Vector3(0.0, -0.095, -0.14)
			_bolt_node = _make_moving_part(body, "ChargingHandle", Vector3(0.026, 0.014, 0.024), mat_steel, _bolt_rest_pos)
			_mag_node = _make_moving_part(body, "StickMag", Vector3(0.026, 0.175, 0.036), mat_dark, _mag_rest_pos)
			muzzle_z = -0.42
			muzzle_y = 0.036
			barrel_rad = 0.011

		"shotgun":
			# Heavy Trench / Combat Shotgun with underbarrel tube & pump forend
			MeshBuilder.add_mesh_part(body, "Receiver", create_beveled_box(Vector3(0.056, 0.064, 0.24), 0.005), mat_primary, Vector3(0.0, 0.024, -0.01), Vector3.ZERO, false)
			MeshBuilder.add_mesh_part(body, "EjectionPortRecess", MeshBuilder.create_faceted_box(Vector3(0.016, 0.020, 0.064)), mat_dark_recess, Vector3(0.024, 0.032, -0.03), Vector3.ZERO, false)
			MeshBuilder.add_mesh_part(body, "Stock", create_beveled_box(Vector3(0.046, 0.062, 0.22), 0.005), mat_accent, Vector3(0.0, -0.010, 0.17), Vector3(-12.0, 0.0, 0.0), false)
			MeshBuilder.add_mesh_part(body, "BarrelTop", MeshBuilder.create_faceted_cylinder(0.018, 0.019, 0.42, 12), mat_steel, Vector3(0.0, 0.048, -0.30), Vector3(90.0, 0.0, 0.0), false)
			MeshBuilder.add_mesh_part(body, "MagTube", MeshBuilder.create_faceted_cylinder(0.015, 0.015, 0.36, 10), mat_dark, Vector3(0.0, 0.014, -0.27), Vector3(90.0, 0.0, 0.0), false)
			MeshBuilder.add_mesh_part(body, "HeatShield", create_beveled_box(Vector3(0.042, 0.018, 0.24), 0.003), mat_dark, Vector3(0.0, 0.064, -0.25), Vector3.ZERO, false)
			_add_trigger_assembly(body, mat_dark, mat_steel, Vector3(0.0, -0.028, 0.04))
			_add_iron_sights(body, mat_dark, mat_tritium_sight, dot_mesh, Vector3(0.0, 0.062, 0.08), Vector3(0.0, 0.072, -0.49))
			_bolt_rest_pos = Vector3(0.0, 0.012, -0.28)
			_mag_rest_pos = Vector3(0.0, -0.025, -0.06)
			_bolt_node = _make_moving_part(body, "PumpForend", Vector3(0.054, 0.048, 0.155), mat_accent, _bolt_rest_pos)
			_mag_node = _make_moving_part(body, "ShellCarrier", Vector3(0.024, 0.024, 0.055), mat_steel, _mag_rest_pos)
			muzzle_z = -0.52
			muzzle_y = 0.048
			barrel_rad = 0.018

		"lmg":
			# Heavy Squad Machine Gun with ammo box drum & ventilated shroud
			MeshBuilder.add_mesh_part(body, "HeavyReceiver", create_beveled_box(Vector3(0.076, 0.082, 0.32), 0.006), mat_primary, Vector3(0.0, 0.026, -0.02), Vector3.ZERO, false)
			MeshBuilder.add_mesh_part(body, "EjectionPortRecess", MeshBuilder.create_faceted_box(Vector3(0.016, 0.022, 0.068)), mat_dark_recess, Vector3(0.034, 0.036, -0.04), Vector3.ZERO, false)
			MeshBuilder.add_mesh_part(body, "Shroud", create_beveled_box(Vector3(0.064, 0.066, 0.26), 0.005), mat_dark, Vector3(0.0, 0.036, -0.29), Vector3.ZERO, false)
			MeshBuilder.add_mesh_part(body, "HeavyBarrel", MeshBuilder.create_faceted_cylinder(0.017, 0.019, 0.26, 12), mat_steel, Vector3(0.0, 0.042, -0.46), Vector3(90.0, 0.0, 0.0), false)
			MeshBuilder.add_mesh_part(body, "GripCore", create_beveled_box(Vector3(0.040, 0.11, 0.054), 0.004), mat_accent, Vector3(0.0, -0.055, 0.09), Vector3(-16.0, 0.0, 0.0), false)
			MeshBuilder.add_mesh_part(body, "CarryHandle", create_beveled_box(Vector3(0.024, 0.018, 0.14), 0.003), mat_steel, Vector3(0.0, 0.092, -0.06), Vector3.ZERO, false)
			_add_trigger_assembly(body, mat_dark, mat_steel, Vector3(0.0, -0.036, 0.04))
			_add_iron_sights(body, mat_dark, mat_tritium_sight, dot_mesh, Vector3(0.0, 0.074, 0.10), Vector3(0.0, 0.082, -0.40))
			_bolt_rest_pos = Vector3(0.044, 0.042, -0.06)
			_mag_rest_pos = Vector3(-0.042, -0.058, -0.10)
			_bolt_node = _make_moving_part(body, "BoltCarrier", Vector3(0.018, 0.022, 0.065), mat_steel, _bolt_rest_pos)
			_mag_node = _make_moving_part(body, "AmmoDrum", Vector3(0.115, 0.110, 0.105), mat_accent, _mag_rest_pos)
			muzzle_z = -0.59
			muzzle_y = 0.042
			barrel_rad = 0.017

		"sniper":
			# Heavy Anti-Tank Sniper Rifle with optic scope & wide muzzle brake
			MeshBuilder.add_mesh_part(body, "Receiver", create_beveled_box(Vector3(0.060, 0.070, 0.30), 0.005), mat_primary, Vector3(0.0, 0.020, 0.0), Vector3.ZERO, false)
			MeshBuilder.add_mesh_part(body, "EjectionPortRecess", MeshBuilder.create_faceted_box(Vector3(0.016, 0.020, 0.072)), mat_dark_recess, Vector3(0.026, 0.032, -0.02), Vector3.ZERO, false)
			MeshBuilder.add_mesh_part(body, "LongBarrel", MeshBuilder.create_faceted_cylinder(0.016, 0.020, 0.50, 12), mat_steel, Vector3(0.0, 0.036, -0.38), Vector3(90.0, 0.0, 0.0), false)
			MeshBuilder.add_mesh_part(body, "MuzzleBrake", create_beveled_box(Vector3(0.052, 0.034, 0.072), 0.004), mat_dark, Vector3(0.0, 0.036, -0.63), Vector3.ZERO, false)
			MeshBuilder.add_mesh_part(body, "ScopeTube", MeshBuilder.create_faceted_cylinder(0.022, 0.018, 0.24, 12), mat_dark, Vector3(0.0, 0.094, -0.04), Vector3(90.0, 0.0, 0.0), false)
			MeshBuilder.add_mesh_part(body, "ScopeLensDot", MeshBuilder.create_faceted_cylinder(0.015, 0.015, 0.010, 10), mat_glow, Vector3(0.0, 0.094, 0.082), Vector3(90.0, 0.0, 0.0), false)
			MeshBuilder.add_mesh_part(body, "WoodStock", create_beveled_box(Vector3(0.048, 0.072, 0.20), 0.005), mat_accent, Vector3(0.0, -0.008, 0.21), Vector3.ZERO, false)
			_add_trigger_assembly(body, mat_dark, mat_steel, Vector3(0.0, -0.032, 0.05))
			_bolt_rest_pos = Vector3(0.036, 0.038, 0.02)
			_mag_rest_pos = Vector3(0.0, -0.056, -0.08)
			_bolt_node = _make_moving_part(body, "BoltKnob", Vector3(0.030, 0.018, 0.022), mat_steel, _bolt_rest_pos)
			_mag_node = _make_moving_part(body, "BoxMag", Vector3(0.044, 0.095, 0.085), mat_dark, _mag_rest_pos)
			muzzle_z = -0.68
			muzzle_y = 0.036
			barrel_rad = 0.016

		"ray_gun":
			# Iconic retro-futuristic crimson & chrome plasma Wonder Weapon pistol
			MeshBuilder.add_mesh_part(body, "RayChassis", MeshBuilder.create_faceted_cylinder(0.036, 0.044, 0.20, 14), mat_primary, Vector3(0.0, 0.034, -0.01), Vector3(90.0, 0.0, 0.0), false)
			MeshBuilder.add_mesh_part(body, "RayBarrel", MeshBuilder.create_faceted_cylinder(0.014, 0.026, 0.24, 12), mat_steel, Vector3(0.0, 0.034, -0.21), Vector3(90.0, 0.0, 0.0), false)
			for ring_idx in range(3):
				var r_rad: float = 0.042 - float(ring_idx) * 0.008
				var r_z: float = -0.14 - float(ring_idx) * 0.062
				MeshBuilder.add_mesh_part(body, "EmitterFin_%d" % ring_idx, MeshBuilder.create_faceted_cylinder(r_rad, r_rad, 0.016, 12), mat_primary, Vector3(0.0, 0.034, r_z), Vector3(90.0, 0.0, 0.0), false)
				MeshBuilder.add_mesh_part(body, "GlowRing_%d" % ring_idx, MeshBuilder.create_faceted_cylinder(r_rad * 0.82, r_rad * 0.82, 0.012, 12), mat_glow, Vector3(0.0, 0.034, r_z - 0.022), Vector3(90.0, 0.0, 0.0), false)
			MeshBuilder.add_mesh_part(body, "GripCore", create_beveled_box(Vector3(0.038, 0.115, 0.054), 0.004), mat_accent, Vector3(0.0, -0.052, 0.052), Vector3(-18.0, 0.0, 0.0), false)
			MeshBuilder.add_mesh_part(body, "TopFin", create_beveled_box(Vector3(0.010, 0.036, 0.15), 0.002), mat_primary, Vector3(0.0, 0.082, -0.02), Vector3.ZERO, false)
			MeshBuilder.add_mesh_part(body, "DotSight", MeshBuilder.create_faceted_sphere(0.010, 8, 5), mat_glow, Vector3(0.0, 0.088, 0.068), Vector3.ZERO, false)
			_bolt_rest_pos = Vector3(0.0, 0.072, -0.09)
			_mag_rest_pos = Vector3(0.0, 0.046, -0.02)
			_bolt_node = _make_moving_part(body, "PlasmaCore", Vector3(0.028, 0.024, 0.060), mat_glow, _bolt_rest_pos)
			_mag_node = _make_moving_part(body, "EnergyCells", Vector3(0.058, 0.028, 0.055), mat_glow, _mag_rest_pos)
			muzzle_z = -0.35
			muzzle_y = 0.034
			barrel_rad = 0.014

		"wunderwaffe":
			# Experimental Tesla Arc Wonder Weapon with glowing cyan vacuum tubes
			MeshBuilder.add_mesh_part(body, "TeslaChassis", create_beveled_box(Vector3(0.072, 0.080, 0.34), 0.005), mat_primary, Vector3(0.0, 0.022, -0.04), Vector3.ZERO, false)
			MeshBuilder.add_mesh_part(body, "WoodStock", create_beveled_box(Vector3(0.048, 0.066, 0.22), 0.005), mat_accent, Vector3(0.0, -0.010, 0.20), Vector3(-10.0, 0.0, 0.0), false)
			MeshBuilder.add_mesh_part(body, "EmitterBarrel", MeshBuilder.create_faceted_cylinder(0.020, 0.024, 0.32, 12), mat_steel, Vector3(0.0, 0.032, -0.35), Vector3(90.0, 0.0, 0.0), false)
			for b_idx in range(3):
				var bz: float = -0.02 - float(b_idx) * 0.085
				MeshBuilder.add_mesh_part(body, "VacuumBulb_%d" % b_idx, MeshBuilder.create_faceted_cylinder(0.016, 0.016, 0.072, 10), mat_glow, Vector3(-0.048, 0.058, bz), Vector3(0.0, 0.0, 18.0), false)
			for p_idx in range(3):
				var ang: float = float(p_idx) * (TAU / 3.0)
				MeshBuilder.add_mesh_part(body, "ArcProng_%d" % p_idx, create_beveled_box(Vector3(0.012, 0.012, 0.11), 0.002), mat_glow, Vector3(cos(ang) * 0.034, 0.032 + sin(ang) * 0.034, -0.52), Vector3.ZERO, false)
			_bolt_rest_pos = Vector3(0.0, 0.075, -0.22)
			_mag_rest_pos = Vector3(-0.052, 0.046, -0.10)
			_bolt_node = _make_moving_part(body, "InductionCoil", Vector3(0.046, 0.026, 0.11), mat_glow, _bolt_rest_pos)
			_mag_node = _make_moving_part(body, "BatteryPack", Vector3(0.038, 0.062, 0.18), mat_glow, _mag_rest_pos)
			muzzle_z = -0.58
			muzzle_y = 0.032
			barrel_rad = 0.020

		_:
			# "assault_rifle" — STG-44 / Galil / Commando Carbine
			MeshBuilder.add_mesh_part(body, "Receiver", create_beveled_box(Vector3(0.052, 0.060, 0.28), 0.005), mat_primary, Vector3(0.0, 0.026, -0.02), Vector3.ZERO, false)
			MeshBuilder.add_mesh_part(body, "EjectionPortRecess", MeshBuilder.create_faceted_box(Vector3(0.016, 0.018, 0.058)), mat_dark_recess, Vector3(0.022, 0.038, -0.04), Vector3.ZERO, false)
			MeshBuilder.add_mesh_part(body, "Handguard", create_beveled_box(Vector3(0.044, 0.050, 0.20), 0.004), mat_accent, Vector3(0.0, 0.024, -0.24), Vector3.ZERO, false)
			MeshBuilder.add_mesh_part(body, "Stock", create_beveled_box(Vector3(0.044, 0.060, 0.18), 0.004), mat_accent, Vector3(0.0, -0.004, 0.18), Vector3(-8.0, 0.0, 0.0), false)
			MeshBuilder.add_mesh_part(body, "GripCore", create_beveled_box(Vector3(0.036, 0.105, 0.050), 0.004), mat_accent, Vector3(0.0, -0.055, 0.06), Vector3(-18.0, 0.0, 0.0), false)
			MeshBuilder.add_mesh_part(body, "Barrel", MeshBuilder.create_faceted_cylinder(0.013, 0.014, 0.24, 10), mat_steel, Vector3(0.0, 0.036, -0.40), Vector3(90.0, 0.0, 0.0), false)
			_add_trigger_assembly(body, mat_dark, mat_steel, Vector3(0.0, -0.028, 0.02))
			_add_iron_sights(body, mat_dark, mat_tritium_sight, dot_mesh, Vector3(0.0, 0.064, 0.09), Vector3(0.0, 0.064, -0.45))
			_bolt_rest_pos = Vector3(0.030, 0.040, -0.04)
			_mag_rest_pos = Vector3(0.0, -0.088, -0.10)
			_bolt_node = _make_moving_part(body, "Bolt", Vector3(0.018, 0.016, 0.055), mat_steel, _bolt_rest_pos)
			_mag_node = _make_moving_part(body, "CurvedMag", Vector3(0.032, 0.155, 0.056), mat_dark, _mag_rest_pos)
			_mag_node.rotation_degrees.x = 14.0
			muzzle_z = -0.53
			muzzle_y = 0.036
			barrel_rad = 0.013

	# Muzzle crown + recessed bore on ballistic weapons
	if not is_wonder_weapon:
		var bore := CylinderMesh.new()
		bore.top_radius = barrel_rad * 0.56
		bore.bottom_radius = barrel_rad * 0.56
		bore.height = 0.014
		bore.radial_segments = 10
		MeshBuilder.add_mesh_part(body, "MuzzleBore", bore, mat_dark_recess, Vector3(0.0, muzzle_y, muzzle_z + 0.005), Vector3(90.0, 0.0, 0.0), false)

	_ejection_point = Marker3D.new()
	_ejection_point.name = "EjectionPoint"
	_ejection_point.position = Vector3(0.032, muzzle_y + 0.012, -0.04)
	body.add_child(_ejection_point)

	# Muzzle anchor + low-poly star muzzle flash + light
	_muzzle_point = Marker3D.new()
	_muzzle_point.name = "MuzzlePoint"
	_muzzle_point.position = Vector3(0.0, muzzle_y, muzzle_z)
	body.add_child(_muzzle_point)

	_muzzle_flash_mesh = Node3D.new()
	_muzzle_flash_mesh.name = "MuzzleFlash"
	_muzzle_flash_mesh.position = _muzzle_point.position + Vector3(0.0, 0.0, -0.045)
	body.add_child(_muzzle_flash_mesh)

	var flash_col: Color = tracer_color if is_wonder_weapon else Color(1.0, 0.84, 0.36)
	var mat_flash := MeshBuilder.create_unshaded_material(flash_col, 0.94)
	var mat_flash_core := MeshBuilder.create_unshaded_material(flash_col.lightened(0.65), 0.98)
	var fin_scale: float = 1.35 if (visual_style == "shotgun" or visual_style == "sniper" or is_wonder_weapon) else 1.0
	var fin_mesh := MeshBuilder.create_faceted_box(Vector3(0.13 * fin_scale, 0.025 * fin_scale, 0.05))
	MeshBuilder.add_mesh_part(_muzzle_flash_mesh, "Fin0", fin_mesh, mat_flash, Vector3.ZERO, Vector3(0.0, 0.0, 0.0), false)
	MeshBuilder.add_mesh_part(_muzzle_flash_mesh, "Fin1", fin_mesh, mat_flash, Vector3.ZERO, Vector3(0.0, 0.0, 60.0), false)
	MeshBuilder.add_mesh_part(_muzzle_flash_mesh, "Fin2", fin_mesh, mat_flash, Vector3.ZERO, Vector3(0.0, 0.0, 120.0), false)
	MeshBuilder.add_mesh_part(_muzzle_flash_mesh, "Core", MeshBuilder.create_faceted_sphere(0.038 * fin_scale, 6, 4), mat_flash_core, Vector3.ZERO, Vector3.ZERO, false)

	_muzzle_light = OmniLight3D.new()
	_muzzle_light.name = "MuzzleLight"
	_muzzle_light.position = _muzzle_point.position + Vector3(0.0, 0.02, -0.07)
	_muzzle_light.light_color = flash_col
	_muzzle_light.light_energy = 4.4 if is_wonder_weapon else 4.0
	_muzzle_light.omni_range = 9.0
	_muzzle_light.shadow_enabled = false
	body.add_child(_muzzle_light)


func _add_trigger_assembly(parent: Node3D, mat_guard: Material, mat_trigger: Material, pos: Vector3) -> void:
	MeshBuilder.add_mesh_part(parent, "TriggerGuardBottom", create_beveled_box(Vector3(0.014, 0.008, 0.056), 0.002), mat_guard, pos, Vector3.ZERO, false)
	MeshBuilder.add_mesh_part(parent, "TriggerGuardFront", create_beveled_box(Vector3(0.014, 0.032, 0.008), 0.002), mat_guard, pos + Vector3(0.0, 0.014, -0.025), Vector3(-14.0, 0.0, 0.0), false)
	MeshBuilder.add_mesh_part(parent, "Trigger", create_beveled_box(Vector3(0.007, 0.022, 0.008), 0.0015), mat_trigger, pos + Vector3(0.0, 0.014, 0.008), Vector3(20.0, 0.0, 0.0), false)


func _add_iron_sights(parent: Node3D, mat_post: Material, mat_dot: Material, dot_mesh: Mesh, rear_pos: Vector3, front_pos: Vector3) -> void:
	MeshBuilder.add_mesh_part(parent, "RearSightL", create_beveled_box(Vector3(0.009, 0.014, 0.014), 0.0015), mat_post, rear_pos + Vector3(-0.012, 0.0, 0.0), Vector3.ZERO, false)
	MeshBuilder.add_mesh_part(parent, "RearSightR", create_beveled_box(Vector3(0.009, 0.014, 0.014), 0.0015), mat_post, rear_pos + Vector3(0.012, 0.0, 0.0), Vector3.ZERO, false)
	MeshBuilder.add_mesh_part(parent, "DotRearL", dot_mesh, mat_dot, rear_pos + Vector3(-0.012, 0.002, 0.007), Vector3.ZERO, false)
	MeshBuilder.add_mesh_part(parent, "DotRearR", dot_mesh, mat_dot, rear_pos + Vector3(0.012, 0.002, 0.007), Vector3.ZERO, false)
	MeshBuilder.add_mesh_part(parent, "FrontSightPost", create_beveled_box(Vector3(0.009, 0.024, 0.014), 0.0015), mat_post, front_pos, Vector3.ZERO, false)
	MeshBuilder.add_mesh_part(parent, "DotFront", dot_mesh, mat_dot, front_pos + Vector3(0.0, 0.007, 0.007), Vector3.ZERO, false)


func _make_moving_part(parent: Node3D, part_name: String, size: Vector3, mat: Material, pos: Vector3) -> Node3D:
	var holder := Node3D.new()
	holder.name = part_name
	holder.position = pos
	parent.add_child(holder)
	MeshBuilder.add_mesh_part(holder, part_name + "Mesh", MeshBuilder.create_faceted_box(size), mat, Vector3.ZERO, Vector3.ZERO, false)
	return holder


func _on_weapon_fired() -> void:
	_bolt_kick = 0.062 if visual_style == "shotgun" else 0.045


func _update_idle_visual(delta: float) -> void:
	_fx_pulse_time += delta
	_bolt_kick = lerpf(_bolt_kick, 0.0, minf(delta * 16.0, 1.0))
	if _bolt_node != null:
		_bolt_node.position = _bolt_rest_pos + Vector3(0.0, 0.0, _bolt_kick)
	if _mag_node != null:
		_mag_node.position = _mag_node.position.lerp(_mag_rest_pos, minf(delta * 14.0, 1.0))


func _update_reload_visual(progress: float) -> void:
	if _mag_node == null or _bolt_node == null:
		return
	if progress <= 0.001:
		_mag_node.position = _mag_rest_pos
		_bolt_node.position = _bolt_rest_pos
		return

	var drop: float = 0.0
	if progress < 0.35:
		drop = clampf(progress / 0.35, 0.0, 1.0)
	elif progress < 0.72:
		drop = 1.0 - clampf((progress - 0.35) / 0.37, 0.0, 1.0)
	var drop_dir: Vector3 = Vector3(0.0, 0.14, 0.0) if visual_style == "garand" else Vector3(0.0, -0.15, 0.025)
	_mag_node.position = _mag_rest_pos + drop_dir * drop

	var bolt_pull: float = 0.0
	if progress >= 0.72:
		var u: float = clampf((progress - 0.72) / 0.28, 0.0, 1.0)
		bolt_pull = sin(u * PI) * 0.065
	_bolt_node.position = _bolt_rest_pos + Vector3(0.0, 0.0, bolt_pull)
