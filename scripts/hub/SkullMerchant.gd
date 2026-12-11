class_name SkullMerchant
extends Node3D

## Articulated low-poly Skull Mask Merchant NPC for the Hub World.
## Features a dark hooded cloak/trench coat, articulated shoulders/head/arms,
## prominent white low-poly skull mask with glowing eye sockets, idle bob/sway,
## and a 3-meter interaction trigger area.

signal interacted()

const INTERACT_RADIUS: float = 3.0
const PROMPT_TEXT: String = "[E] Talk to Skull Merchant"

var _rig_root: Node3D
var _torso_pivot: Node3D
var _head_pivot: Node3D
var _left_arm_pivot: Node3D
var _right_arm_pivot: Node3D
var _charm_light: OmniLight3D
var _interact_area: Area3D
var _interact_center: Marker3D

var _player_inside: bool = false
var _idle_phase: float = 0.0
var _look_target_pos: Vector3 = Vector3.ZERO
var _has_look_target: bool = false


func _ready() -> void:
	_build_merchant_rig()
	_build_interaction_area()


func _process(delta: float) -> void:
	_idle_phase += delta

	# Subtle breathing bob & hooded cloak sway
	var bob: float = sin(_idle_phase * 1.85) * 0.028
	var sway_z: float = sin(_idle_phase * 1.1) * 0.032
	if _torso_pivot != null:
		_torso_pivot.position.y = 0.96 + bob
		_torso_pivot.rotation.z = sway_z

	if _left_arm_pivot != null:
		_left_arm_pivot.rotation.x = -0.35 + sin(_idle_phase * 1.4) * 0.04
	if _right_arm_pivot != null:
		_right_arm_pivot.rotation.x = -0.52 + cos(_idle_phase * 1.6) * 0.05

	# Subtle head tilt + gentle tracking toward player when nearby
	if _head_pivot != null:
		var target_yaw: float = sin(_idle_phase * 0.75) * 0.14
		var target_pitch: float = -0.04 + sin(_idle_phase * 1.85) * 0.03
		if _has_look_target:
			var local_target: Vector3 = to_local(_look_target_pos)
			var flat_dist: float = Vector2(local_target.x, local_target.z).length()
			if flat_dist > 0.25 and flat_dist < 9.5 and local_target.z > -1.0:
				target_yaw = clampf(atan2(local_target.x, local_target.z), -0.68, 0.68)
				target_pitch = clampf(-atan2(local_target.y - 1.65, flat_dist) * 0.45, -0.22, 0.22)
		_head_pivot.rotation.y = lerp_angle(_head_pivot.rotation.y, target_yaw, minf(delta * 4.5, 1.0))
		_head_pivot.rotation.x = lerpf(_head_pivot.rotation.x, target_pitch, minf(delta * 4.5, 1.0))

	if _charm_light != null:
		_charm_light.light_energy = 1.05 + sin(_idle_phase * 3.8) * 0.18


func update_player_tracking(player_pos: Vector3) -> void:
	_look_target_pos = player_pos
	_has_look_target = true


func is_player_in_range(player_pos: Vector3) -> bool:
	if _player_inside:
		return true
	var anchor: Vector3 = _interact_center.global_position if _interact_center != null else global_position
	var flat_dist: float = Vector2(player_pos.x - anchor.x, player_pos.z - anchor.z).length()
	return flat_dist <= INTERACT_RADIUS and absf(player_pos.y - global_position.y) < 2.5


func get_prompt_text() -> String:
	return PROMPT_TEXT


func interact() -> void:
	AudioManager.play_merchant_chime()
	interacted.emit()


func _make_tapered_tube(r_top: float, r_bot: float, height: float, segs: int = 10) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var half_h: float = height * 0.5
	for s in range(segs):
		var a0: float = float(s) * TAU / float(segs)
		var a1: float = float(s + 1) * TAU / float(segs)
		var v00 := Vector3(cos(a0) * r_top, half_h, sin(a0) * r_top)
		var v10 := Vector3(cos(a1) * r_top, half_h, sin(a1) * r_top)
		var v01 := Vector3(cos(a0) * r_bot, -half_h, sin(a0) * r_bot)
		var v11 := Vector3(cos(a1) * r_bot, -half_h, sin(a1) * r_bot)
		st.add_vertex(v00)
		st.add_vertex(v10)
		st.add_vertex(v11)
		st.add_vertex(v00)
		st.add_vertex(v11)
		st.add_vertex(v01)
	var top_c := Vector3(0.0, half_h, 0.0)
	var bot_c := Vector3(0.0, -half_h, 0.0)
	for s in range(segs):
		var a0: float = float(s) * TAU / float(segs)
		var a1: float = float(s + 1) * TAU / float(segs)
		st.add_vertex(top_c)
		st.add_vertex(Vector3(cos(a1) * r_top, half_h, sin(a1) * r_top))
		st.add_vertex(Vector3(cos(a0) * r_top, half_h, sin(a0) * r_top))
		st.add_vertex(bot_c)
		st.add_vertex(Vector3(cos(a0) * r_bot, -half_h, sin(a0) * r_bot))
		st.add_vertex(Vector3(cos(a1) * r_bot, -half_h, sin(a1) * r_bot))
	st.generate_normals()
	return st.commit()


func _build_merchant_rig() -> void:
	_rig_root = Node3D.new()
	_rig_root.name = "MerchantRig"
	add_child(_rig_root)

	var mat_cloak := GrimeMaterials.ragged_cloth(Color(0.11, 0.11, 0.13), 0.68, 0.14, -0.46, 0.48, 2.1, 0.08)
	var mat_cape := GrimeMaterials.ragged_cloth(Color(0.09, 0.09, 0.11), 0.74, 0.24, -0.40, 0.45, 5.7, 0.06)
	var mat_cloak_trim := GrimeMaterials.ragged_cloth(Color(0.18, 0.13, 0.13), 0.62, 0.10, -0.35, 0.35, 3.3, 0.10)
	var mat_leather := GrimeMaterials.leather(Color(0.16, 0.11, 0.08), 0.55)
	var mat_skull := GrimeMaterials.corpse_skin(Color(0.76, 0.72, 0.63), 0.08, 4.2)
	var mat_socket := MeshBuilder.create_unshaded_material(Color(0.02, 0.02, 0.025))
	var mat_eye_glow := GrimeMaterials.glow(Color(1.0, 0.60, 0.22), 3.8, true)
	var mat_lantern_glass := GrimeMaterials.grimy_glass(Color(0.12, 0.08, 0.04), 0.35, Color(1.0, 0.56, 0.20), 1.8)
	var mat_rusted := GrimeMaterials.rusted_metal(Color(0.32, 0.27, 0.22), 0.55, 0.80, GrimeMaterials.Space.OBJECT, 2.6)

	# Lower flared trench coat skirt + leather belt + rusted buckle
	MeshBuilder.add_mesh_part(_rig_root, "CoatLower", _make_tapered_tube(0.28, 0.48, 0.96, 10), mat_cloak, Vector3(0.0, 0.48, 0.0))
	MeshBuilder.add_mesh_part(_rig_root, "Belt", MeshBuilder.create_faceted_box(Vector3(0.55, 0.10, 0.35)), mat_leather, Vector3(0.0, 0.94, 0.0))
	MeshBuilder.add_mesh_part(_rig_root, "BeltBuckle", MeshBuilder.create_faceted_box(Vector3(0.13, 0.11, 0.05)), mat_rusted, Vector3(0.0, 0.94, 0.19))

	# Articulated Torso + Heavy Tattered Cloak Shoulders
	_torso_pivot = Node3D.new()
	_torso_pivot.name = "TorsoPivot"
	_torso_pivot.position = Vector3(0.0, 0.96, 0.0)
	_rig_root.add_child(_torso_pivot)

	MeshBuilder.add_mesh_part(_torso_pivot, "Chest", _make_tapered_tube(0.31, 0.25, 0.62, 10), mat_cloak, Vector3(0.0, 0.31, 0.0))
	MeshBuilder.add_mesh_part(_torso_pivot, "LapelL", MeshBuilder.create_faceted_box(Vector3(0.13, 0.48, 0.07)), mat_cloak_trim, Vector3(-0.14, 0.34, 0.19), Vector3(0.0, 0.0, -10.0))
	MeshBuilder.add_mesh_part(_torso_pivot, "LapelR", MeshBuilder.create_faceted_box(Vector3(0.13, 0.48, 0.07)), mat_cloak_trim, Vector3(0.14, 0.34, 0.19), Vector3(0.0, 0.0, 10.0))
	MeshBuilder.add_mesh_part(_torso_pivot, "Mantle", MeshBuilder.create_faceted_box(Vector3(0.84, 0.18, 0.44)), mat_cloak_trim, Vector3(0.0, 0.56, -0.02))
	MeshBuilder.add_mesh_part(_torso_pivot, "ClaspL", MeshBuilder.create_faceted_box(Vector3(0.07, 0.07, 0.04)), mat_rusted, Vector3(-0.20, 0.54, 0.21))
	MeshBuilder.add_mesh_part(_torso_pivot, "ClaspR", MeshBuilder.create_faceted_box(Vector3(0.07, 0.07, 0.04)), mat_rusted, Vector3(0.20, 0.54, 0.21))
	MeshBuilder.add_mesh_part(_torso_pivot, "BackCape", MeshBuilder.create_faceted_box(Vector3(0.68, 0.88, 0.08)), mat_cape, Vector3(0.0, 0.14, -0.22), Vector3(9.0, 0.0, 0.0))

	# Articulated Head Pivot with Draped Hood + Aged Bone Skull Mask
	_head_pivot = Node3D.new()
	_head_pivot.name = "HeadPivot"
	_head_pivot.position = Vector3(0.0, 0.68, 0.02)
	_torso_pivot.add_child(_head_pivot)

	MeshBuilder.add_mesh_part(_head_pivot, "HoodBack", MeshBuilder.create_faceted_box(Vector3(0.48, 0.48, 0.36)), mat_cloak, Vector3(0.0, 0.22, -0.08))
	MeshBuilder.add_mesh_part(_head_pivot, "HoodPeak", MeshBuilder.create_faceted_prism(Vector3(0.52, 0.24, 0.50)), mat_cloak, Vector3(0.0, 0.52, -0.04))
	MeshBuilder.add_mesh_part(_head_pivot, "HoodSideL", MeshBuilder.create_faceted_box(Vector3(0.09, 0.44, 0.28)), mat_cloak_trim, Vector3(-0.23, 0.20, 0.09))
	MeshBuilder.add_mesh_part(_head_pivot, "HoodSideR", MeshBuilder.create_faceted_box(Vector3(0.09, 0.44, 0.28)), mat_cloak_trim, Vector3(0.23, 0.20, 0.09))

	# Aged bone-grime low-poly skull mask facing +Z
	MeshBuilder.add_mesh_part(_head_pivot, "SkullCranium", MeshBuilder.create_faceted_box(Vector3(0.34, 0.25, 0.25)), mat_skull, Vector3(0.0, 0.28, 0.10))
	MeshBuilder.add_mesh_part(_head_pivot, "SkullBrow", MeshBuilder.create_faceted_box(Vector3(0.36, 0.075, 0.12)), mat_skull, Vector3(0.0, 0.28, 0.21))
	MeshBuilder.add_mesh_part(_head_pivot, "SkullCheekL", MeshBuilder.create_faceted_box(Vector3(0.105, 0.125, 0.14)), mat_skull, Vector3(-0.115, 0.14, 0.18))
	MeshBuilder.add_mesh_part(_head_pivot, "SkullCheekR", MeshBuilder.create_faceted_box(Vector3(0.105, 0.125, 0.14)), mat_skull, Vector3(0.115, 0.14, 0.18))
	MeshBuilder.add_mesh_part(_head_pivot, "SkullJaw", MeshBuilder.create_faceted_box(Vector3(0.22, 0.105, 0.17)), mat_skull, Vector3(0.0, 0.04, 0.16))
	for t_idx in range(-2, 3):
		MeshBuilder.add_mesh_part(_head_pivot, "ToothGap_%d" % t_idx, MeshBuilder.create_faceted_box(Vector3(0.016, 0.055, 0.03)), mat_socket, Vector3(float(t_idx) * 0.040, 0.06, 0.245))

	# Deep dark eye sockets + nose cavity + warm amber eye pinpricks
	MeshBuilder.add_mesh_part(_head_pivot, "SocketL", MeshBuilder.create_faceted_box(Vector3(0.10, 0.085, 0.06)), mat_socket, Vector3(-0.085, 0.21, 0.215))
	MeshBuilder.add_mesh_part(_head_pivot, "SocketR", MeshBuilder.create_faceted_box(Vector3(0.10, 0.085, 0.06)), mat_socket, Vector3(0.085, 0.21, 0.215))
	MeshBuilder.add_mesh_part(_head_pivot, "NoseCavity", MeshBuilder.create_faceted_prism(Vector3(0.065, 0.075, 0.05)), mat_socket, Vector3(0.0, 0.135, 0.23))

	var glow_eye := SphereMesh.new()
	glow_eye.radius = 0.022
	glow_eye.height = 0.044
	glow_eye.radial_segments = 6
	glow_eye.rings = 4
	MeshBuilder.add_mesh_part(_head_pivot, "GlowEyeL", glow_eye, mat_eye_glow, Vector3(-0.085, 0.21, 0.238), Vector3.ZERO, false)
	MeshBuilder.add_mesh_part(_head_pivot, "GlowEyeR", glow_eye, mat_eye_glow, Vector3(0.085, 0.21, 0.238), Vector3.ZERO, false)

	# Articulated Left Arm (tattered sleeve + leather wrap + bone fingers)
	_left_arm_pivot = Node3D.new()
	_left_arm_pivot.name = "LeftArmPivot"
	_left_arm_pivot.position = Vector3(-0.41, 0.50, 0.0)
	_torso_pivot.add_child(_left_arm_pivot)
	MeshBuilder.add_mesh_part(_left_arm_pivot, "SleeveL", _make_tapered_tube(0.095, 0.115, 0.56, 8), mat_cloak, Vector3(0.0, -0.27, 0.04))
	MeshBuilder.add_mesh_part(_left_arm_pivot, "GloveL", MeshBuilder.create_faceted_box(Vector3(0.10, 0.12, 0.11)), mat_leather, Vector3(0.0, -0.58, 0.06))
	MeshBuilder.add_mesh_part(_left_arm_pivot, "BoneFingersL", MeshBuilder.create_faceted_box(Vector3(0.085, 0.07, 0.05)), mat_skull, Vector3(0.0, -0.66, 0.07))

	# Articulated Right Arm (holding a rusted caged warm lantern)
	_right_arm_pivot = Node3D.new()
	_right_arm_pivot.name = "RightArmPivot"
	_right_arm_pivot.position = Vector3(0.41, 0.50, 0.0)
	_torso_pivot.add_child(_right_arm_pivot)
	MeshBuilder.add_mesh_part(_right_arm_pivot, "SleeveR", _make_tapered_tube(0.095, 0.115, 0.56, 8), mat_cloak, Vector3(0.0, -0.27, 0.04))
	MeshBuilder.add_mesh_part(_right_arm_pivot, "GloveR", MeshBuilder.create_faceted_box(Vector3(0.10, 0.12, 0.11)), mat_leather, Vector3(0.0, -0.58, 0.06))
	MeshBuilder.add_mesh_part(_right_arm_pivot, "BoneFingersR", MeshBuilder.create_faceted_box(Vector3(0.085, 0.07, 0.05)), mat_skull, Vector3(0.0, -0.66, 0.07))

	# Caged Rusted Lantern
	var lantern_pos := Vector3(0.0, -0.74, 0.16)
	MeshBuilder.add_mesh_part(_right_arm_pivot, "LanternTop", MeshBuilder.create_faceted_cylinder(0.035, 0.095, 0.06, 6), mat_rusted, lantern_pos + Vector3(0.0, 0.09, 0.0))
	MeshBuilder.add_mesh_part(_right_arm_pivot, "LanternBase", MeshBuilder.create_faceted_cylinder(0.085, 0.075, 0.04, 6), mat_rusted, lantern_pos + Vector3(0.0, -0.09, 0.0))
	MeshBuilder.add_mesh_part(_right_arm_pivot, "LanternGlass", MeshBuilder.create_faceted_cylinder(0.065, 0.065, 0.14, 6), mat_lantern_glass, lantern_pos, Vector3.ZERO, false)
	MeshBuilder.add_mesh_part(_right_arm_pivot, "LanternCore", MeshBuilder.create_faceted_sphere(0.036, 6, 4), mat_eye_glow, lantern_pos, Vector3.ZERO, false)

	_charm_light = OmniLight3D.new()
	_charm_light.name = "MerchantGlow"
	_charm_light.position = Vector3(0.32, 1.55, 0.48)
	_charm_light.light_color = Color(1.0, 0.62, 0.26)
	_charm_light.light_energy = 1.35
	_charm_light.omni_range = 5.2
	_charm_light.shadow_enabled = false
	add_child(_charm_light)


func _build_interaction_area() -> void:
	# Center the 3m interaction trigger slightly in front of the counter so players walking up to the stall trigger it comfortably
	_interact_center = Marker3D.new()
	_interact_center.name = "InteractCenter"
	_interact_center.position = Vector3(0.0, 1.0, 1.15)
	add_child(_interact_center)

	_interact_area = Area3D.new()
	_interact_area.name = "MerchantInteractArea"
	_interact_area.position = _interact_center.position
	_interact_area.collision_layer = 16 # Layer 5: Interactable
	_interact_area.collision_mask = 2   # Layer 2: Player
	_interact_area.monitoring = true
	_interact_area.monitorable = true

	var col := CollisionShape3D.new()
	var sphere := SphereShape3D.new()
	sphere.radius = INTERACT_RADIUS
	col.shape = sphere
	_interact_area.add_child(col)

	_interact_area.body_entered.connect(_on_body_entered)
	_interact_area.body_exited.connect(_on_body_exited)
	add_child(_interact_area)


func _on_body_entered(body: Node3D) -> void:
	if body is PlayerController:
		_player_inside = true


func _on_body_exited(body: Node3D) -> void:
	if body is PlayerController:
		_player_inside = false
