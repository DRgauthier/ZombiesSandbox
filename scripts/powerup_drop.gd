class_name PowerUpDrop
extends Node3D

## Physical glowing 3D perk / power-up drop spawned at slain zombie locations.
## Supports MAX_AMMO (Gold ammo box), INSTA_KILL (Crimson skull), and NUKE (Neon green warhead).
## Rotates, bobs, emits a soft vertical light column + billboard label, and flashes rapidly
## during its final 7 seconds before despawning.

enum PowerUpType {
	MAX_AMMO,
	INSTA_KILL,
	NUKE,
}

const DEFAULT_LIFETIME: float = 25.0
const BLINK_WARNING_SECONDS: float = 7.0
const PICKUP_GRACE_DELAY: float = 0.22
const DEFAULT_PICKUP_RADIUS: float = 1.95
const FLOAT_BASE_HEIGHT: float = 0.95

var drop_id: int = 0
var drop_type: PowerUpType = PowerUpType.MAX_AMMO
var lifetime_remaining: float = DEFAULT_LIFETIME
var pickup_radius: float = DEFAULT_PICKUP_RADIUS
var collected: bool = false

var _age: float = 0.0
var _base_pos: Vector3 = Vector3.ZERO
var _icon_pivot: Node3D
var _aura_ring: Node3D
var _beam_mesh: MeshInstance3D
var _light: OmniLight3D
var _label: Label3D


static func get_display_name(ptype: int) -> String:
	match ptype:
		PowerUpType.MAX_AMMO:
			return "MAX AMMO"
		PowerUpType.INSTA_KILL:
			return "INSTA-KILL"
		PowerUpType.NUKE:
			return "NUKE"
		_:
			return "POWER-UP"


static func get_accent_color(ptype: int) -> Color:
	match ptype:
		PowerUpType.MAX_AMMO:
			return Color(1.0, 0.82, 0.22)
		PowerUpType.INSTA_KILL:
			return Color(1.0, 0.24, 0.22)
		PowerUpType.NUKE:
			return Color(0.32, 1.0, 0.38)
		_:
			return Color(0.42, 0.96, 0.74)


func configure(new_drop_id: int, new_type: int, world_pos: Vector3, lifetime: float = DEFAULT_LIFETIME) -> void:
	drop_id = new_drop_id
	match new_type:
		PowerUpType.INSTA_KILL:
			drop_type = PowerUpType.INSTA_KILL
		PowerUpType.NUKE:
			drop_type = PowerUpType.NUKE
		_:
			drop_type = PowerUpType.MAX_AMMO
	lifetime_remaining = maxf(lifetime, 2.0)
	_base_pos = Vector3(world_pos.x, maxf(world_pos.y, 0.0) + FLOAT_BASE_HEIGHT, world_pos.z)
	position = _base_pos


func _ready() -> void:
	add_to_group(&"powerup_drops")
	if _base_pos == Vector3.ZERO:
		_base_pos = position
	_build_visuals()
	scale = Vector3(0.2, 0.2, 0.2)


func _process(delta: float) -> void:
	if collected:
		return

	_age += delta
	lifetime_remaining = maxf(0.0, lifetime_remaining - delta)

	# Quick snappy pop-in scale when spawned
	if _age < 0.28:
		var s: float = lerpf(0.2, 1.0, clampf(_age / 0.28, 0.0, 1.0))
		scale = Vector3(s, s, s)
	elif scale != Vector3.ONE:
		scale = Vector3.ONE

	# Gentle bobbing & spinning
	var bob_y: float = sin(_age * 3.1) * 0.14
	position = _base_pos + Vector3(0.0, bob_y, 0.0)

	if _icon_pivot != null:
		_icon_pivot.rotation.y += delta * 1.95
	if _aura_ring != null:
		_aura_ring.rotation.y -= delta * 1.45

	# Pulse light energy & blink warning when about to expire
	var visible_now: bool = true
	if lifetime_remaining <= BLINK_WARNING_SECONDS:
		var urgency: float = 1.0 - clampf(lifetime_remaining / BLINK_WARNING_SECONDS, 0.0, 1.0)
		var blink_freq: float = lerpf(4.0, 16.0, urgency * urgency)
		visible_now = sin(_age * TAU * blink_freq) >= -0.1

	if _icon_pivot != null:
		_icon_pivot.visible = visible_now
	if _aura_ring != null:
		_aura_ring.visible = visible_now
	if _beam_mesh != null:
		_beam_mesh.visible = visible_now
	if _label != null:
		_label.visible = visible_now
	if _light != null:
		_light.visible = visible_now
		_light.light_energy = 1.8 + 0.55 * sin(_age * 4.2)


func can_be_collected() -> bool:
	return (not collected) and _age >= PICKUP_GRACE_DELAY and lifetime_remaining > 0.0


func is_expired() -> bool:
	return (not collected) and lifetime_remaining <= 0.0


func is_player_in_pickup_range(player_pos: Vector3) -> bool:
	var dx: float = player_pos.x - _base_pos.x
	var dz: float = player_pos.z - _base_pos.z
	var flat_dist: float = sqrt(dx * dx + dz * dz)
	return flat_dist <= pickup_radius and absf(player_pos.y - (_base_pos.y - FLOAT_BASE_HEIGHT)) < 2.4


func spawn_pickup_burst() -> void:
	var parent_node: Node = get_parent()
	if parent_node == null or not is_instance_valid(parent_node):
		return
	var accent: Color = get_accent_color(drop_type)
	var fx_root := Node3D.new()
	fx_root.name = "PowerUpPickupFX"
	parent_node.add_child(fx_root)
	fx_root.global_position = global_position

	var sphere := MeshInstance3D.new()
	sphere.mesh = MeshBuilder.create_faceted_sphere(0.45, 8, 5)
	sphere.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var mat := MeshBuilder.create_unshaded_material(accent, 0.85)
	sphere.material_override = mat
	fx_root.add_child(sphere)

	var flash_light := OmniLight3D.new()
	flash_light.light_color = accent
	flash_light.light_energy = 6.5
	flash_light.omni_range = 10.0
	flash_light.shadow_enabled = false
	fx_root.add_child(flash_light)

	var tween: Tween = fx_root.create_tween()
	tween.set_parallel(true)
	tween.tween_property(sphere, "scale", Vector3(3.6, 3.6, 3.6), 0.26).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	tween.tween_property(mat, "albedo_color:a", 0.0, 0.28)
	tween.tween_property(flash_light, "light_energy", 0.0, 0.26)
	tween.chain().tween_callback(fx_root.queue_free)


func _build_visuals() -> void:
	var accent: Color = get_accent_color(drop_type)

	_icon_pivot = Node3D.new()
	_icon_pivot.name = "IconPivot"
	add_child(_icon_pivot)

	match drop_type:
		PowerUpType.MAX_AMMO:
			_build_max_ammo_mesh(accent)
		PowerUpType.INSTA_KILL:
			_build_insta_kill_mesh(accent)
		PowerUpType.NUKE:
			_build_nuke_mesh(accent)

	# Rotating faceted aura ring around the drop
	_aura_ring = Node3D.new()
	_aura_ring.name = "AuraRing"
	add_child(_aura_ring)
	var mat_ring := MeshBuilder.create_flat_material(accent, 0.25, 0.0, accent, 2.4)
	var segs: int = 8
	var ring_r: float = 0.52
	for i in range(segs):
		var ang: float = float(i) * TAU / float(segs)
		var pos := Vector3(cos(ang) * ring_r, -0.34, sin(ang) * ring_r)
		var deg_y: float = -rad_to_deg(ang)
		MeshBuilder.add_mesh_part(
			_aura_ring, "RingSeg_%d" % i,
			MeshBuilder.create_faceted_box(Vector3(0.055, 0.04, 0.26)),
			mat_ring, pos, Vector3(0.0, deg_y, 0.0), false
		)

	# Subtle translucent vertical beacon beam so drops stand out down dark alleys
	var mat_beam := MeshBuilder.create_unshaded_material(accent, 0.16)
	_beam_mesh = MeshBuilder.add_mesh_part(
		self, "BeaconBeam",
		MeshBuilder.create_faceted_cylinder(0.10, 0.34, 2.6, 8),
		mat_beam, Vector3(0.0, 0.45, 0.0), Vector3.ZERO, false
	)

	# Floating billboard Label3D
	_label = Label3D.new()
	_label.name = "DropLabel"
	_label.position = Vector3(0.0, 0.78, 0.0)
	_label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	_label.pixel_size = 0.0052
	_label.font_size = 38
	_label.outline_size = 10
	_label.text = get_display_name(drop_type)
	_label.modulate = accent.lightened(0.22)
	_label.outline_modulate = Color(0.03, 0.04, 0.06)
	add_child(_label)

	# Soft colored point light
	_light = OmniLight3D.new()
	_light.name = "DropLight"
	_light.position = Vector3(0.0, 0.15, 0.0)
	_light.light_color = accent
	_light.light_energy = 2.0
	_light.omni_range = 6.2
	_light.omni_attenuation = 1.4
	_light.shadow_enabled = false
	add_child(_light)


func _build_max_ammo_mesh(accent: Color) -> void:
	var mat_box := MeshBuilder.create_flat_material(Color(0.36, 0.28, 0.10), 0.45, 0.45, accent, 1.05)
	var mat_gold := MeshBuilder.create_flat_material(accent, 0.25, 0.72, accent, 2.1)
	var mat_dark := MeshBuilder.create_flat_material(Color(0.14, 0.12, 0.08), 0.65, 0.35)

	# Military ammo crate core + lid + latch + carry handle
	MeshBuilder.add_mesh_part(_icon_pivot, "AmmoCrateBody", MeshBuilder.create_faceted_box(Vector3(0.56, 0.34, 0.32)), mat_box, Vector3(0.0, -0.02, 0.0), Vector3.ZERO, false)
	MeshBuilder.add_mesh_part(_icon_pivot, "AmmoCrateLid", MeshBuilder.create_faceted_box(Vector3(0.60, 0.08, 0.36)), mat_gold, Vector3(0.0, 0.18, 0.0), Vector3.ZERO, false)
	MeshBuilder.add_mesh_part(_icon_pivot, "AmmoLatch", MeshBuilder.create_faceted_box(Vector3(0.10, 0.12, 0.38)), mat_dark, Vector3(0.0, 0.12, 0.0), Vector3.ZERO, false)
	MeshBuilder.add_mesh_part(_icon_pivot, "AmmoHandle", MeshBuilder.create_faceted_box(Vector3(0.24, 0.045, 0.05)), mat_gold, Vector3(0.0, 0.28, 0.0), Vector3.ZERO, false)

	# Three glowing brass cartridges across the front face
	for i in range(-1, 2):
		var x_off: float = float(i) * 0.13
		MeshBuilder.add_mesh_part(_icon_pivot, "BulletCasing_%d" % (i + 1), MeshBuilder.create_faceted_cylinder(0.032, 0.035, 0.18, 6), mat_gold, Vector3(x_off, -0.02, 0.185), Vector3.ZERO, false)
		MeshBuilder.add_mesh_part(_icon_pivot, "BulletTip_%d" % (i + 1), MeshBuilder.create_faceted_cylinder(0.008, 0.032, 0.075, 6), mat_gold, Vector3(x_off, 0.105, 0.185), Vector3.ZERO, false)


func _build_insta_kill_mesh(accent: Color) -> void:
	var mat_bone := MeshBuilder.create_flat_material(Color(0.95, 0.88, 0.82), 0.42, 0.12, accent, 0.85)
	var mat_eye := MeshBuilder.create_flat_material(accent, 0.15, 0.0, accent, 3.8)
	var mat_socket := MeshBuilder.create_flat_material(Color(0.08, 0.02, 0.02), 0.9, 0.0)

	# Low-poly stylized skull emblem
	MeshBuilder.add_mesh_part(_icon_pivot, "Cranium", MeshBuilder.create_faceted_sphere(0.26, 8, 6), mat_bone, Vector3(0.0, 0.10, 0.0), Vector3.ZERO, false)
	MeshBuilder.add_mesh_part(_icon_pivot, "Cheeks", MeshBuilder.create_faceted_box(Vector3(0.42, 0.18, 0.34)), mat_bone, Vector3(0.0, -0.02, 0.04), Vector3.ZERO, false)
	MeshBuilder.add_mesh_part(_icon_pivot, "Jaw", MeshBuilder.create_faceted_box(Vector3(0.26, 0.16, 0.24)), mat_bone, Vector3(0.0, -0.17, 0.06), Vector3.ZERO, false)

	# Deep sockets + glowing crimson reaper eyes
	MeshBuilder.add_mesh_part(_icon_pivot, "SocketL", MeshBuilder.create_faceted_box(Vector3(0.11, 0.10, 0.07)), mat_socket, Vector3(-0.095, 0.05, 0.21), Vector3.ZERO, false)
	MeshBuilder.add_mesh_part(_icon_pivot, "SocketR", MeshBuilder.create_faceted_box(Vector3(0.11, 0.10, 0.07)), mat_socket, Vector3(0.095, 0.05, 0.21), Vector3.ZERO, false)
	MeshBuilder.add_mesh_part(_icon_pivot, "EyeGlowL", MeshBuilder.create_faceted_sphere(0.036, 6, 4), mat_eye, Vector3(-0.095, 0.05, 0.235), Vector3.ZERO, false)
	MeshBuilder.add_mesh_part(_icon_pivot, "EyeGlowR", MeshBuilder.create_faceted_sphere(0.036, 6, 4), mat_eye, Vector3(0.095, 0.05, 0.235), Vector3.ZERO, false)

	# Nose & teeth cutouts
	MeshBuilder.add_mesh_part(_icon_pivot, "Nose", MeshBuilder.create_faceted_box(Vector3(0.06, 0.08, 0.06)), mat_socket, Vector3(0.0, -0.05, 0.22), Vector3.ZERO, false)
	MeshBuilder.add_mesh_part(_icon_pivot, "Teeth", MeshBuilder.create_faceted_box(Vector3(0.20, 0.04, 0.05)), mat_socket, Vector3(0.0, -0.18, 0.18), Vector3.ZERO, false)


func _build_nuke_mesh(accent: Color) -> void:
	var mat_shell := MeshBuilder.create_flat_material(Color(0.16, 0.24, 0.18), 0.42, 0.55, accent, 0.70)
	var mat_glow := MeshBuilder.create_flat_material(accent, 0.20, 0.25, accent, 2.8)
	var mat_fin := MeshBuilder.create_flat_material(Color(0.22, 0.30, 0.24), 0.55, 0.45, accent, 0.45)

	# Tilted iconic fat nuclear warhead with tail fins and radioactive core ring
	var bomb := Node3D.new()
	bomb.name = "NukeWarhead"
	bomb.rotation_degrees = Vector3(0.0, 0.0, -32.0)
	_icon_pivot.add_child(bomb)

	MeshBuilder.add_mesh_part(bomb, "BombBody", MeshBuilder.create_faceted_cylinder(0.20, 0.20, 0.34, 8), mat_shell, Vector3.ZERO, Vector3.ZERO, false)
	MeshBuilder.add_mesh_part(bomb, "BombNose", MeshBuilder.create_faceted_cylinder(0.05, 0.20, 0.20, 8), mat_glow, Vector3(0.0, 0.27, 0.0), Vector3.ZERO, false)
	MeshBuilder.add_mesh_part(bomb, "HazardBand", MeshBuilder.create_faceted_cylinder(0.215, 0.215, 0.08, 8), mat_glow, Vector3(0.0, 0.02, 0.0), Vector3.ZERO, false)
	MeshBuilder.add_mesh_part(bomb, "BombTail", MeshBuilder.create_faceted_cylinder(0.20, 0.11, 0.18, 8), mat_shell, Vector3(0.0, -0.26, 0.0), Vector3.ZERO, false)
	# Cruciform stabilizer fins
	MeshBuilder.add_mesh_part(bomb, "FinA", MeshBuilder.create_faceted_box(Vector3(0.46, 0.16, 0.035)), mat_fin, Vector3(0.0, -0.32, 0.0), Vector3.ZERO, false)
	MeshBuilder.add_mesh_part(bomb, "FinB", MeshBuilder.create_faceted_box(Vector3(0.035, 0.16, 0.46)), mat_fin, Vector3(0.0, -0.32, 0.0), Vector3.ZERO, false)
