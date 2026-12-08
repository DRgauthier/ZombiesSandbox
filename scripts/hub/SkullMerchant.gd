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


func _build_merchant_rig() -> void:
	_rig_root = Node3D.new()
	_rig_root.name = "MerchantRig"
	add_child(_rig_root)

	var mat_cloak := MeshBuilder.create_flat_material(Color(0.11, 0.11, 0.14), 0.92, 0.06)
	var mat_cloak_trim := MeshBuilder.create_flat_material(Color(0.19, 0.14, 0.15), 0.88, 0.08)
	var mat_leather := MeshBuilder.create_flat_material(Color(0.24, 0.17, 0.12), 0.84, 0.10)
	var mat_skull := MeshBuilder.create_flat_material(Color(0.92, 0.90, 0.84), 0.72, 0.04)
	var mat_socket := MeshBuilder.create_flat_material(Color(0.05, 0.05, 0.06), 0.95, 0.0)
	var mat_eye_glow := MeshBuilder.create_flat_material(
		Color(0.32, 0.96, 0.88), 0.15, 0.0, Color(0.22, 0.95, 0.86), 3.6
	)
	var mat_brass := MeshBuilder.create_flat_material(Color(0.76, 0.58, 0.24), 0.42, 0.72)

	# Lower flared trench coat skirt + boots
	MeshBuilder.add_mesh_part(_rig_root, "CoatLower", MeshBuilder.create_faceted_cylinder(0.29, 0.46, 0.96, 8), mat_cloak, Vector3(0.0, 0.48, 0.0))
	MeshBuilder.add_mesh_part(_rig_root, "CoatTrim", MeshBuilder.create_faceted_cylinder(0.465, 0.475, 0.10, 8), mat_cloak_trim, Vector3(0.0, 0.08, 0.0))
	MeshBuilder.add_mesh_part(_rig_root, "Belt", MeshBuilder.create_faceted_box(Vector3(0.56, 0.11, 0.36)), mat_leather, Vector3(0.0, 0.94, 0.0))
	MeshBuilder.add_mesh_part(_rig_root, "BeltBuckle", MeshBuilder.create_faceted_box(Vector3(0.12, 0.10, 0.05)), mat_brass, Vector3(0.0, 0.94, 0.19))

	# Articulated Torso + Heavy Cloak Shoulders
	_torso_pivot = Node3D.new()
	_torso_pivot.name = "TorsoPivot"
	_torso_pivot.position = Vector3(0.0, 0.96, 0.0)
	_rig_root.add_child(_torso_pivot)

	MeshBuilder.add_mesh_part(_torso_pivot, "Chest", MeshBuilder.create_faceted_box(Vector3(0.58, 0.62, 0.34)), mat_cloak, Vector3(0.0, 0.31, 0.0))
	MeshBuilder.add_mesh_part(_torso_pivot, "LapelL", MeshBuilder.create_faceted_box(Vector3(0.14, 0.48, 0.08)), mat_cloak_trim, Vector3(-0.15, 0.34, 0.17), Vector3(0.0, 0.0, -10.0))
	MeshBuilder.add_mesh_part(_torso_pivot, "LapelR", MeshBuilder.create_faceted_box(Vector3(0.14, 0.48, 0.08)), mat_cloak_trim, Vector3(0.15, 0.34, 0.17), Vector3(0.0, 0.0, 10.0))
	MeshBuilder.add_mesh_part(_torso_pivot, "Mantle", MeshBuilder.create_faceted_box(Vector3(0.84, 0.20, 0.44)), mat_cloak, Vector3(0.0, 0.56, -0.02))
	MeshBuilder.add_mesh_part(_torso_pivot, "BackCape", MeshBuilder.create_faceted_box(Vector3(0.68, 0.88, 0.10)), mat_cloak, Vector3(0.0, 0.14, -0.21), Vector3(8.0, 0.0, 0.0))

	# Articulated Head Pivot with Hood + Prominent White Low-Poly Skull Mask
	_head_pivot = Node3D.new()
	_head_pivot.name = "HeadPivot"
	_head_pivot.position = Vector3(0.0, 0.68, 0.02)
	_torso_pivot.add_child(_head_pivot)

	# Dark peaked hood wrapping behind & over the skull mask
	MeshBuilder.add_mesh_part(_head_pivot, "HoodBack", MeshBuilder.create_faceted_box(Vector3(0.48, 0.48, 0.36)), mat_cloak, Vector3(0.0, 0.22, -0.08))
	MeshBuilder.add_mesh_part(_head_pivot, "HoodPeak", MeshBuilder.create_faceted_prism(Vector3(0.50, 0.22, 0.48)), mat_cloak, Vector3(0.0, 0.52, -0.05))
	MeshBuilder.add_mesh_part(_head_pivot, "HoodSideL", MeshBuilder.create_faceted_box(Vector3(0.09, 0.44, 0.26)), mat_cloak_trim, Vector3(-0.23, 0.20, 0.09))
	MeshBuilder.add_mesh_part(_head_pivot, "HoodSideR", MeshBuilder.create_faceted_box(Vector3(0.09, 0.44, 0.26)), mat_cloak_trim, Vector3(0.23, 0.20, 0.09))

	# Prominent ivory-white low-poly skull mask facing +Z
	MeshBuilder.add_mesh_part(_head_pivot, "SkullCranium", MeshBuilder.create_faceted_box(Vector3(0.35, 0.26, 0.26)), mat_skull, Vector3(0.0, 0.28, 0.10))
	MeshBuilder.add_mesh_part(_head_pivot, "SkullBrow", MeshBuilder.create_faceted_box(Vector3(0.37, 0.08, 0.12)), mat_skull, Vector3(0.0, 0.28, 0.21))
	MeshBuilder.add_mesh_part(_head_pivot, "SkullCheekL", MeshBuilder.create_faceted_box(Vector3(0.11, 0.13, 0.14)), mat_skull, Vector3(-0.12, 0.14, 0.18))
	MeshBuilder.add_mesh_part(_head_pivot, "SkullCheekR", MeshBuilder.create_faceted_box(Vector3(0.11, 0.13, 0.14)), mat_skull, Vector3(0.12, 0.14, 0.18))
	MeshBuilder.add_mesh_part(_head_pivot, "SkullJaw", MeshBuilder.create_faceted_box(Vector3(0.24, 0.11, 0.18)), mat_skull, Vector3(0.0, 0.04, 0.16))
	# Teeth ridge slits
	for t_idx in range(-2, 3):
		MeshBuilder.add_mesh_part(_head_pivot, "ToothGap_%d" % t_idx, MeshBuilder.create_faceted_box(Vector3(0.016, 0.055, 0.03)), mat_socket, Vector3(float(t_idx) * 0.042, 0.06, 0.25))

	# Recessed dark eye sockets + nose cavity + eerie glowing cyan eyes
	MeshBuilder.add_mesh_part(_head_pivot, "SocketL", MeshBuilder.create_faceted_box(Vector3(0.10, 0.085, 0.06)), mat_socket, Vector3(-0.085, 0.21, 0.215))
	MeshBuilder.add_mesh_part(_head_pivot, "SocketR", MeshBuilder.create_faceted_box(Vector3(0.10, 0.085, 0.06)), mat_socket, Vector3(0.085, 0.21, 0.215))
	MeshBuilder.add_mesh_part(_head_pivot, "NoseCavity", MeshBuilder.create_faceted_prism(Vector3(0.065, 0.075, 0.05)), mat_socket, Vector3(0.0, 0.135, 0.23))

	var glow_eye := MeshBuilder.create_faceted_box(Vector3(0.055, 0.042, 0.035))
	MeshBuilder.add_mesh_part(_head_pivot, "GlowEyeL", glow_eye, mat_eye_glow, Vector3(-0.085, 0.21, 0.238), Vector3.ZERO, false)
	MeshBuilder.add_mesh_part(_head_pivot, "GlowEyeR", glow_eye, mat_eye_glow, Vector3(0.085, 0.21, 0.238), Vector3.ZERO, false)

	# Articulated Left Arm (resting forward toward counter)
	_left_arm_pivot = Node3D.new()
	_left_arm_pivot.name = "LeftArmPivot"
	_left_arm_pivot.position = Vector3(-0.42, 0.50, 0.0)
	_torso_pivot.add_child(_left_arm_pivot)
	MeshBuilder.add_mesh_part(_left_arm_pivot, "SleeveL", MeshBuilder.create_faceted_box(Vector3(0.18, 0.58, 0.19)), mat_cloak, Vector3(0.0, -0.28, 0.04))
	MeshBuilder.add_mesh_part(_left_arm_pivot, "GloveL", MeshBuilder.create_faceted_box(Vector3(0.12, 0.14, 0.13)), mat_leather, Vector3(0.0, -0.60, 0.06))

	# Articulated Right Arm (holding a glowing skull-charm lantern charm)
	_right_arm_pivot = Node3D.new()
	_right_arm_pivot.name = "RightArmPivot"
	_right_arm_pivot.position = Vector3(0.42, 0.50, 0.0)
	_torso_pivot.add_child(_right_arm_pivot)
	MeshBuilder.add_mesh_part(_right_arm_pivot, "SleeveR", MeshBuilder.create_faceted_box(Vector3(0.18, 0.58, 0.19)), mat_cloak, Vector3(0.0, -0.28, 0.04))
	MeshBuilder.add_mesh_part(_right_arm_pivot, "GloveR", MeshBuilder.create_faceted_box(Vector3(0.12, 0.14, 0.13)), mat_leather, Vector3(0.0, -0.60, 0.06))
	MeshBuilder.add_mesh_part(_right_arm_pivot, "CharmOrb", MeshBuilder.create_faceted_sphere(0.065, 6, 4), mat_eye_glow, Vector3(0.0, -0.64, 0.14), Vector3.ZERO, false)

	_charm_light = OmniLight3D.new()
	_charm_light.name = "MerchantGlow"
	_charm_light.position = Vector3(0.0, 1.75, 0.45)
	_charm_light.light_color = Color(0.35, 0.95, 0.88)
	_charm_light.light_energy = 1.05
	_charm_light.omni_range = 4.5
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
