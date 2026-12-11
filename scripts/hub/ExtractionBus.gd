class_name ExtractionBus
extends Node3D

## Low-poly parked city/transit Extraction Bus run launcher in the Hub World.
## Features glowing warm interior windows, headlights with forward SpotLight3D beams,
## subtle diesel engine rumble, solid hull collision, and an entry zone that prompts
## "[E] Board Bus to Start Run".

signal board_requested()

const ENTRY_RADIUS: float = 3.1
const PROMPT_TEXT: String = "[E] Board Transit Bus — Deploy to Quarantine Zone"

var _chassis_root: Node3D
var _entry_marker: Marker3D
var _entry_area: Area3D
var _beacon_mesh: MeshInstance3D
var _mat_beacon_on: Material
var _mat_beacon_off: Material

var _player_in_entry: bool = false
var _idle_time: float = 0.0


func _ready() -> void:
	_build_bus_geometry()
	_build_collision()
	_build_entry_zone()


func _process(delta: float) -> void:
	_idle_time += delta
	# Subtle diesel engine idle chassis tremor
	if _chassis_root != null:
		_chassis_root.position.y = sin(_idle_time * 34.0) * 0.008
		_chassis_root.rotation.z = sin(_idle_time * 19.0) * 0.0025

	# Slow amber hazard roof marker blink
	if _beacon_mesh != null:
		var blink_on: bool = fmod(_idle_time, 1.2) < 0.65
		_beacon_mesh.material_override = _mat_beacon_on if blink_on else _mat_beacon_off


func is_player_in_entry_zone(player_pos: Vector3) -> bool:
	if _player_in_entry:
		return true
	if _entry_marker == null:
		return false
	var anchor: Vector3 = _entry_marker.global_position
	var flat_dist: float = Vector2(player_pos.x - anchor.x, player_pos.z - anchor.z).length()
	return flat_dist <= ENTRY_RADIUS and absf(player_pos.y - global_position.y) < 2.6


func get_prompt_text() -> String:
	return PROMPT_TEXT


func interact() -> void:
	AudioManager.play_bus_depart()
	board_requested.emit()


func _build_bus_geometry() -> void:
	# Bus faces +Z locally (front windshield/headlights at +Z, open passenger door on -X right side)
	_chassis_root = Node3D.new()
	_chassis_root.name = "BusChassis"
	add_child(_chassis_root)

	var mat_body_lower := GrimeMaterials.shared(
		"bus_body_lower",
		func() -> Material:
			return GrimeMaterials.painted_metal(Color(0.18, 0.25, 0.30), 0.44, 0.58, GrimeMaterials.Space.OBJECT, 1.2)
	)
	var mat_body_upper := GrimeMaterials.shared(
		"bus_body_upper",
		func() -> Material:
			return GrimeMaterials.painted_metal(Color(0.52, 0.51, 0.46), 0.38, 0.55, GrimeMaterials.Space.OBJECT, 1.2)
	)
	var mat_stripe := GrimeMaterials.shared(
		"bus_stripe",
		func() -> Material:
			return GrimeMaterials.painted_metal(Color(0.72, 0.44, 0.10), 0.40, 0.62, GrimeMaterials.Space.OBJECT, 1.5)
	)
	var mat_dark_metal := GrimeMaterials.shared(
		"bus_dark_metal",
		func() -> Material:
			return GrimeMaterials.rusted_metal(Color(0.14, 0.15, 0.16), 0.52, 0.80, GrimeMaterials.Space.OBJECT, 2.0)
	)
	var mat_steel := GrimeMaterials.shared(
		"bus_steel",
		func() -> Material:
			return GrimeMaterials.rusted_metal(Color(0.25, 0.27, 0.29), 0.58, 0.82, GrimeMaterials.Space.OBJECT, 1.8)
	)
	var mat_tire := GrimeMaterials.shared(
		"bus_tire",
		func() -> Material:
			return GrimeMaterials.leather(Color(0.07, 0.07, 0.075), 0.78)
	)
	var mat_hub := GrimeMaterials.shared(
		"bus_hub",
		func() -> Material:
			return GrimeMaterials.rusted_metal(Color(0.36, 0.38, 0.40), 0.42, 0.85, GrimeMaterials.Space.OBJECT, 2.6)
	)
	var mat_window_glow := GrimeMaterials.shared(
		"bus_window_glow",
		func() -> Material:
			return GrimeMaterials.grimy_glass(Color(0.10, 0.12, 0.10), 0.54, Color(1.0, 0.74, 0.34), 1.6)
	)
	var mat_headlight := GrimeMaterials.shared(
		"bus_headlight",
		func() -> Material:
			return GrimeMaterials.emissive_sign(Color(1.0, 0.90, 0.68), 3.8, 0.12, 4.1, Color(0.22, 0.20, 0.14))
	)
	var mat_taillight := GrimeMaterials.shared(
		"bus_taillight",
		func() -> Material:
			return GrimeMaterials.emissive_sign(Color(1.0, 0.14, 0.10), 2.8, 0.10, 8.3, Color(0.18, 0.03, 0.02))
	)
	var mat_sign := GrimeMaterials.shared(
		"bus_dest_sign",
		func() -> Material:
			return GrimeMaterials.emissive_sign(Color(0.24, 0.94, 0.48), 2.6, 0.18, 12.7, Color(0.04, 0.14, 0.07))
	)
	_mat_beacon_on = GrimeMaterials.shared(
		"bus_beacon_on",
		func() -> Material:
			return GrimeMaterials.emissive_sign(Color(1.0, 0.58, 0.08), 3.4, 0.15, 2.1, Color(0.20, 0.10, 0.02))
	)
	_mat_beacon_off = GrimeMaterials.shared(
		"bus_beacon_off",
		func() -> Material:
			return GrimeMaterials.painted_metal(Color(0.28, 0.16, 0.05), 0.35, 0.4, GrimeMaterials.Space.OBJECT, 3.0)
	)

	# Main hull sections (Length 10.6m along Z, Width 2.75m along X, Height ~3.15m)
	MeshBuilder.add_mesh_part(_chassis_root, "LowerHull", MeshBuilder.create_faceted_box(Vector3(2.74, 1.15, 10.4)), mat_body_lower, Vector3(0.0, 1.05, 0.0))
	MeshBuilder.add_mesh_part(_chassis_root, "StripeBand", MeshBuilder.create_faceted_box(Vector3(2.80, 0.20, 10.44)), mat_stripe, Vector3(0.0, 1.66, 0.0))
	MeshBuilder.add_mesh_part(_chassis_root, "UpperHull", MeshBuilder.create_faceted_box(Vector3(2.68, 1.25, 10.2)), mat_body_upper, Vector3(0.0, 2.38, -0.04))
	MeshBuilder.add_mesh_part(_chassis_root, "RoofCap", MeshBuilder.create_faceted_box(Vector3(2.50, 0.22, 9.8)), mat_body_upper, Vector3(0.0, 3.08, -0.05))

	# Front & Rear Heavy Bumpers + Grille + Fortified Front Cowcatcher Plow
	MeshBuilder.add_mesh_part(_chassis_root, "FrontBumper", MeshBuilder.create_faceted_box(Vector3(2.86, 0.34, 0.38)), mat_dark_metal, Vector3(0.0, 0.64, 5.28))
	MeshBuilder.add_mesh_part(_chassis_root, "RearBumper", MeshBuilder.create_faceted_box(Vector3(2.86, 0.34, 0.36)), mat_dark_metal, Vector3(0.0, 0.64, -5.26))
	MeshBuilder.add_mesh_part(_chassis_root, "FrontGrille", MeshBuilder.create_faceted_box(Vector3(1.55, 0.58, 0.10)), mat_dark_metal, Vector3(0.0, 1.16, 5.20))
	MeshBuilder.add_mesh_part(_chassis_root, "CowcatcherL", MeshBuilder.create_faceted_box(Vector3(1.58, 0.84, 0.14)), mat_steel, Vector3(-0.68, 0.64, 5.72), Vector3(-16.0, 25.0, 0.0))
	MeshBuilder.add_mesh_part(_chassis_root, "CowcatcherR", MeshBuilder.create_faceted_box(Vector3(1.58, 0.84, 0.14)), mat_steel, Vector3(0.68, 0.64, 5.72), Vector3(-16.0, -25.0, 0.0))
	MeshBuilder.add_mesh_part(_chassis_root, "CowcatcherProw", MeshBuilder.create_faceted_prism(Vector3(0.46, 0.90, 0.82)), mat_dark_metal, Vector3(0.0, 0.64, 6.02), Vector3(-12.0, 0.0, 0.0))

	# Front destination sign box (glowing green-amber deploy strip)
	MeshBuilder.add_mesh_part(_chassis_root, "DestHousing", MeshBuilder.create_faceted_box(Vector3(1.90, 0.34, 0.24)), mat_dark_metal, Vector3(0.0, 2.94, 5.05))
	MeshBuilder.add_mesh_part(_chassis_root, "DestGlow", MeshBuilder.create_faceted_box(Vector3(1.66, 0.20, 0.06)), mat_sign, Vector3(0.0, 2.94, 5.18), Vector3.ZERO, false)

	# Roof AC pods + Exhaust pipe + Blinking amber beacon
	MeshBuilder.add_mesh_part(_chassis_root, "RoofAC_Front", MeshBuilder.create_faceted_box(Vector3(1.65, 0.30, 1.95)), mat_dark_metal, Vector3(0.0, 3.30, 1.5))
	MeshBuilder.add_mesh_part(_chassis_root, "RoofAC_Rear", MeshBuilder.create_faceted_box(Vector3(1.65, 0.30, 2.10)), mat_dark_metal, Vector3(0.0, 3.30, -2.1))
	MeshBuilder.add_mesh_part(_chassis_root, "ExhaustStack", MeshBuilder.create_faceted_cylinder(0.09, 0.11, 2.5, 6), mat_dark_metal, Vector3(-1.38, 1.85, -4.65))
	_beacon_mesh = MeshBuilder.add_mesh_part(_chassis_root, "RoofBeacon", MeshBuilder.create_faceted_cylinder(0.16, 0.18, 0.22, 8), _mat_beacon_on, Vector3(0.0, 3.32, 4.35), Vector3.ZERO, false)

	# Glowing Windshield & Rear Window + Armored Window Grates
	MeshBuilder.add_mesh_part(_chassis_root, "Windshield", MeshBuilder.create_faceted_box(Vector3(2.38, 0.94, 0.08)), mat_window_glow, Vector3(0.0, 2.34, 5.08), Vector3.ZERO, false)
	MeshBuilder.add_mesh_part(_chassis_root, "RearWindow", MeshBuilder.create_faceted_box(Vector3(2.15, 0.80, 0.08)), mat_window_glow, Vector3(0.0, 2.38, -5.15), Vector3.ZERO, false)
	for wy in [2.10, 2.36, 2.62]:
		MeshBuilder.add_mesh_part(_chassis_root, "WindBar_%d" % int(wy * 10), MeshBuilder.create_faceted_box(Vector3(2.48, 0.06, 0.06)), mat_dark_metal, Vector3(0.0, wy, 5.16))

	# Glowing Side Passenger Windows + Reinforced Grates (5 on left +X, 4 on right -X leaving space for open boarding door)
	var side_win_mesh := MeshBuilder.create_faceted_box(Vector3(0.08, 0.88, 1.55))
	var grate_bar := MeshBuilder.create_faceted_box(Vector3(0.05, 0.05, 1.58))
	var z_slots: Array[float] = [-3.6, -1.75, 0.10, 1.95, 3.80]
	for idx in range(z_slots.size()):
		var wz: float = z_slots[idx]
		MeshBuilder.add_mesh_part(_chassis_root, "WinL_%d" % idx, side_win_mesh, mat_window_glow, Vector3(1.36, 2.36, wz), Vector3.ZERO, false)
		MeshBuilder.add_mesh_part(_chassis_root, "GrateL1_%d" % idx, grate_bar, mat_dark_metal, Vector3(1.42, 2.18, wz))
		MeshBuilder.add_mesh_part(_chassis_root, "GrateL2_%d" % idx, grate_bar, mat_dark_metal, Vector3(1.42, 2.52, wz))
		if idx < 4: # Slot 4 on -X (right side of bus) is the open boarding door
			MeshBuilder.add_mesh_part(_chassis_root, "WinR_%d" % idx, side_win_mesh, mat_window_glow, Vector3(-1.36, 2.36, wz), Vector3.ZERO, false)
			MeshBuilder.add_mesh_part(_chassis_root, "GrateR1_%d" % idx, grate_bar, mat_dark_metal, Vector3(-1.42, 2.18, wz))
			MeshBuilder.add_mesh_part(_chassis_root, "GrateR2_%d" % idx, grate_bar, mat_dark_metal, Vector3(-1.42, 2.52, wz))

	# Open Passenger Boarding Door Bay on -X front-right (Z = +3.65)
	MeshBuilder.add_mesh_part(_chassis_root, "DoorFrameTop", MeshBuilder.create_faceted_box(Vector3(0.22, 0.18, 1.48)), mat_dark_metal, Vector3(-1.34, 2.86, 3.65))
	MeshBuilder.add_mesh_part(_chassis_root, "DoorInteriorGlow", MeshBuilder.create_faceted_box(Vector3(0.14, 2.15, 1.26)), mat_window_glow, Vector3(-1.32, 1.72, 3.65), Vector3.ZERO, false)
	MeshBuilder.add_mesh_part(_chassis_root, "DoorLeafOpen", MeshBuilder.create_faceted_box(Vector3(0.12, 2.12, 0.62)), mat_body_lower, Vector3(-1.56, 1.72, 4.46), Vector3(0.0, -22.0, 0.0))
	# Boarding step + glowing entry strip on ground outside door
	MeshBuilder.add_mesh_part(_chassis_root, "BoardingStep", MeshBuilder.create_faceted_box(Vector3(0.60, 0.18, 1.46)), mat_dark_metal, Vector3(-1.62, 0.42, 3.65))
	MeshBuilder.add_mesh_part(self, "BoardingPadStrip", MeshBuilder.create_faceted_box(Vector3(1.55, 0.03, 1.80)), mat_sign, Vector3(-2.35, 0.02, 3.65), Vector3.ZERO, false)

	# Side Mirrors
	MeshBuilder.add_mesh_part(_chassis_root, "MirrorArmL", MeshBuilder.create_faceted_box(Vector3(0.45, 0.06, 0.06)), mat_dark_metal, Vector3(-1.55, 2.25, 4.95))
	MeshBuilder.add_mesh_part(_chassis_root, "MirrorL", MeshBuilder.create_faceted_box(Vector3(0.10, 0.36, 0.22)), mat_dark_metal, Vector3(-1.76, 2.12, 4.95))
	MeshBuilder.add_mesh_part(_chassis_root, "MirrorArmR", MeshBuilder.create_faceted_box(Vector3(0.45, 0.06, 0.06)), mat_dark_metal, Vector3(1.55, 2.25, 4.95))
	MeshBuilder.add_mesh_part(_chassis_root, "MirrorR", MeshBuilder.create_faceted_box(Vector3(0.10, 0.36, 0.22)), mat_dark_metal, Vector3(1.76, 2.12, 4.95))

	# Headlights & Taillights
	var headlight_mesh := MeshBuilder.create_faceted_box(Vector3(0.42, 0.24, 0.08))
	MeshBuilder.add_mesh_part(_chassis_root, "HeadlightL", headlight_mesh, mat_headlight, Vector3(-0.98, 1.08, 5.21), Vector3.ZERO, false)
	MeshBuilder.add_mesh_part(_chassis_root, "HeadlightR", headlight_mesh, mat_headlight, Vector3(0.98, 1.08, 5.21), Vector3.ZERO, false)
	MeshBuilder.add_mesh_part(_chassis_root, "TaillightL", headlight_mesh, mat_taillight, Vector3(-1.02, 1.10, -5.21), Vector3.ZERO, false)
	MeshBuilder.add_mesh_part(_chassis_root, "TaillightR", headlight_mesh, mat_taillight, Vector3(1.02, 1.10, -5.21), Vector3.ZERO, false)

	# Forward Headlight SpotLight3D beams illuminating the yard ahead of the bus
	for side_x in [-0.98, 0.98]:
		var spot := SpotLight3D.new()
		spot.name = "HeadlightBeam_%s" % ("L" if side_x < 0.0 else "R")
		spot.position = Vector3(side_x, 1.10, 5.32)
		# SpotLight3D shines along local -Z, so rotate 180 deg around Y and tilt slightly down
		spot.rotation_degrees = Vector3(-10.0, 180.0, 0.0)
		spot.light_color = Color(1.0, 0.92, 0.72)
		spot.light_energy = 5.5
		spot.spot_range = 20.0
		spot.spot_angle = 34.0
		spot.spot_attenuation = 1.1
		spot.shadow_enabled = false
		_chassis_root.add_child(spot)

	# Warm Interior Spill Light right outside the open boarding door
	var door_light := OmniLight3D.new()
	door_light.name = "BusInteriorSpillLight"
	door_light.position = Vector3(-2.15, 2.15, 3.65)
	door_light.light_color = Color(1.0, 0.84, 0.48)
	door_light.light_energy = 2.6
	door_light.omni_range = 9.0
	door_light.omni_attenuation = 1.25
	door_light.light_volumetric_fog_energy = 1.4
	door_light.shadow_enabled = false
	add_child(door_light)

	# 6 Smooth Wheels (2 front, 4 rear)
	var tire_mesh := CylinderMesh.new()
	tire_mesh.top_radius = 0.54
	tire_mesh.bottom_radius = 0.54
	tire_mesh.height = 0.36
	tire_mesh.radial_segments = 16
	var hub_mesh := CylinderMesh.new()
	hub_mesh.top_radius = 0.28
	hub_mesh.bottom_radius = 0.28
	hub_mesh.height = 0.39
	hub_mesh.radial_segments = 12
	var wheel_coords: Array[Vector3] = [
		Vector3(-1.32, 0.54, 3.35),
		Vector3(1.32, 0.54, 3.35),
		Vector3(-1.32, 0.54, -2.55),
		Vector3(1.32, 0.54, -2.55),
		Vector3(-1.32, 0.54, -3.75),
		Vector3(1.32, 0.54, -3.75),
	]
	for w_idx in range(wheel_coords.size()):
		var wp: Vector3 = wheel_coords[w_idx]
		MeshBuilder.add_mesh_part(self, "Tire_%d" % w_idx, tire_mesh, mat_tire, wp, Vector3(0.0, 0.0, 90.0))
		MeshBuilder.add_mesh_part(self, "Hub_%d" % w_idx, hub_mesh, mat_hub, wp, Vector3(0.0, 0.0, 90.0))


func _build_collision() -> void:
	var body := StaticBody3D.new()
	body.name = "BusHullCollider"
	body.collision_layer = 1 # World geometry
	body.collision_mask = 0

	var col := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(2.90, 3.25, 10.65)
	col.shape = box
	col.position = Vector3(0.0, 1.65, 0.0)
	body.add_child(col)
	add_child(body)


func _build_entry_zone() -> void:
	_entry_marker = Marker3D.new()
	_entry_marker.name = "EntryMarker"
	_entry_marker.position = Vector3(-2.45, 0.85, 3.65)
	add_child(_entry_marker)

	_entry_area = Area3D.new()
	_entry_area.name = "BusEntryZone"
	_entry_area.position = _entry_marker.position
	_entry_area.collision_layer = 16 # Layer 5: Interactable
	_entry_area.collision_mask = 2   # Layer 2: Player
	_entry_area.monitoring = true
	_entry_area.monitorable = true

	var col := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(2.8, 2.6, 3.2)
	col.shape = box
	_entry_area.add_child(col)

	_entry_area.body_entered.connect(_on_entry_body_entered)
	_entry_area.body_exited.connect(_on_entry_body_exited)
	add_child(_entry_area)


func _on_entry_body_entered(body: Node3D) -> void:
	if body is PlayerController:
		_player_in_entry = true


func _on_entry_body_exited(body: Node3D) -> void:
	if body is PlayerController:
		_player_in_entry = false
