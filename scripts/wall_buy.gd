class_name WallBuy
extends Node3D

## Milestone 4 Interactive Chalk-Outline Wall Buy Prop.
## Mounted flush on zone wall surfaces; displays a glowing chalk weapon silhouette,
## weapon name, and cost. Initial purchase equips the weapon; subsequent interactions
## act as an ammo refill at roughly half the original weapon cost.

signal weapon_purchased(weapon_id: StringName, cost: int, is_ammo_refill: bool)
signal purchase_denied(weapon_id: StringName, reason: String)
signal prompt_updated(prompt_text: String)

@export var weapon_id: StringName = &"m1_garand"
@export var weapon_cost: int = 500
@export var ammo_cost: int = 250
@export var interact_radius: float = 3.0

var _visual_root: Node3D
var _silhouette_holder: Node3D
var _title_label: Label3D
var _cost_label: Label3D
var _glow_light: OmniLight3D
var _flash_timer: float = 0.0
var _pulse_time: float = 0.0
var _built_weapon_id: StringName = &""


func _ready() -> void:
	add_to_group(&"wall_buys")
	if ammo_cost <= 0:
		ammo_cost = maxi(100, int(round(float(weapon_cost) * 0.5)))
	_rebuild_visuals()


func configure(target_weapon_id: StringName, custom_weapon_cost: int = -1, custom_ammo_cost: int = -1) -> void:
	weapon_id = target_weapon_id
	weapon_cost = custom_weapon_cost if custom_weapon_cost > 0 else WeaponCatalog.get_wall_cost(target_weapon_id)
	ammo_cost = custom_ammo_cost if custom_ammo_cost > 0 else WeaponCatalog.get_ammo_cost(target_weapon_id)
	if is_inside_tree():
		_rebuild_visuals()


func _process(delta: float) -> void:
	_pulse_time += delta
	if _glow_light != null and is_instance_valid(_glow_light):
		if _flash_timer > 0.0:
			_flash_timer = maxf(0.0, _flash_timer - delta)
			_glow_light.light_energy = lerpf(1.4, 4.2, _flash_timer / 0.45)
		else:
			_glow_light.light_energy = 1.15 + 0.28 * sin(_pulse_time * 2.6)
			_glow_light.light_color = Color(0.76, 0.92, 1.0)


func is_player_in_range(player_pos: Vector3) -> bool:
	var flat_dist: float = Vector2(player_pos.x - global_position.x, player_pos.z - global_position.z).length()
	return flat_dist <= interact_radius and absf(player_pos.y - global_position.y) < 2.6


func get_weapon_display_name() -> String:
	return WeaponCatalog.get_weapon_name(weapon_id)


func get_interaction_prompt(player: PlayerController) -> String:
	var wname: String = get_weapon_display_name()
	var prompt: String = ""
	if player != null and player.has_weapon(weapon_id):
		var owned: WeaponBase = player.get_weapon_by_id(weapon_id)
		if owned != null and owned.is_ammo_full():
			prompt = "%s — AMMO FULL" % wname
		else:
			prompt = "[E / F] Refill %s Ammo [Cost: %d PTS]" % [wname, ammo_cost]
	else:
		prompt = "[E / F] Buy %s [Cost: %d PTS]" % [wname, weapon_cost]
	prompt_updated.emit(prompt)
	return prompt


var _peer_last_buy_msec: Dictionary = {}


func interact(player: PlayerController) -> Dictionary:
	if player == null or not is_instance_valid(player):
		return {"success": false, "reason": "NO_PLAYER"}

	var wname: String = get_weapon_display_name()
	if NetworkManager != null and NetworkManager.is_multiplayer_active():
		var already_owned: bool = player.has_weapon(weapon_id)
		var owned_full: bool = false
		if already_owned:
			var owned_w: WeaponBase = player.get_weapon_by_id(weapon_id)
			owned_full = (owned_w != null and owned_w.is_ammo_full())
		if already_owned and owned_full:
			AudioManager.play_ui_error()
			purchase_denied.emit(weapon_id, "AMMO_FULL")
			return {"success": false, "reason": "AMMO_FULL", "weapon_name": wname}
		rpc_request_wall_buy.rpc_id(1, already_owned, owned_full)
		return {"success": true, "mode": "pending_rpc", "weapon_name": wname}

	return _execute_local_purchase(player)


func _execute_local_purchase(player: PlayerController) -> Dictionary:
	var wname: String = get_weapon_display_name()
	var eco: Node = get_node_or_null("/root/EconomyManager")
	if eco == null:
		return {"success": false, "reason": "NO_ECONOMY"}

	# Subsequent interaction when player already owns this weapon -> half-cost ammo refill
	if player.has_weapon(weapon_id):
		var owned: WeaponBase = player.get_weapon_by_id(weapon_id)
		if owned != null and owned.is_ammo_full():
			AudioManager.play_ui_error()
			purchase_denied.emit(weapon_id, "AMMO_FULL")
			return {"success": false, "reason": "AMMO_FULL", "weapon_name": wname}

		if not bool(eco.call("spend_points", ammo_cost, "%s Ammo" % wname)):
			AudioManager.play_ui_error()
			purchase_denied.emit(weapon_id, "INSUFFICIENT_POINTS")
			return {"success": false, "reason": "INSUFFICIENT_POINTS", "cost": ammo_cost, "weapon_name": wname}

		player.refill_weapon_by_id(weapon_id)
		AudioManager.play_ammo_pickup()
		_trigger_flash(Color(0.36, 1.0, 0.56))
		weapon_purchased.emit(weapon_id, ammo_cost, true)
		return {
			"success": true,
			"mode": "ammo",
			"weapon_id": weapon_id,
			"weapon_name": wname,
			"cost": ammo_cost,
		}

	# Initial purchase -> deduct points and equip weapon
	if not bool(eco.call("spend_points", weapon_cost, wname)):
		AudioManager.play_ui_error()
		purchase_denied.emit(weapon_id, "INSUFFICIENT_POINTS")
		return {"success": false, "reason": "INSUFFICIENT_POINTS", "cost": weapon_cost, "weapon_name": wname}

	var new_weapon: WeaponBase = WeaponCatalog.create_weapon(weapon_id)
	player.give_weapon(new_weapon, true)
	AudioManager.play_wall_buy()
	_trigger_flash(Color(1.0, 0.84, 0.28))
	weapon_purchased.emit(weapon_id, weapon_cost, false)
	return {
		"success": true,
		"mode": "weapon",
		"weapon_id": weapon_id,
		"weapon_name": wname,
		"cost": weapon_cost,
	}


@rpc("any_peer", "call_local", "reliable")
func rpc_request_wall_buy(already_owned: bool, ammo_full: bool) -> void:
	if NetworkManager == null or not NetworkManager.is_host():
		return
	var sender_id: int = multiplayer.get_remote_sender_id()
	if sender_id <= 0:
		sender_id = 1

	# Anti-double-buy debounce per peer
	var now_ms: int = Time.get_ticks_msec()
	var prev_ms: int = int(_peer_last_buy_msec.get(sender_id, -9999))
	if now_ms - prev_ms < 250:
		return

	if already_owned and ammo_full:
		return

	var wname: String = get_weapon_display_name()
	var cost: int = ammo_cost if already_owned else weapon_cost
	var label: String = ("%s Ammo" % wname) if already_owned else wname
	if not EconomyManager.spend_points_for_peer(sender_id, cost, label):
		rpc_wall_buy_denied.rpc_id(sender_id, "INSUFFICIENT_POINTS")
		return

	_peer_last_buy_msec[sender_id] = now_ms
	rpc_complete_wall_buy.rpc(sender_id, already_owned, cost)


@rpc("authority", "call_local", "reliable")
func rpc_complete_wall_buy(buyer_peer_id: int, is_ammo: bool, cost: int) -> void:
	_trigger_flash(Color(0.36, 1.0, 0.56) if is_ammo else Color(1.0, 0.84, 0.28))
	if NetworkManager != null and buyer_peer_id == NetworkManager.get_local_peer_id():
		var local_p: PlayerController = _find_local_player()
		if local_p != null:
			if is_ammo:
				local_p.refill_weapon_by_id(weapon_id)
				AudioManager.play_ammo_pickup()
			else:
				local_p.give_weapon(WeaponCatalog.create_weapon(weapon_id), true)
				AudioManager.play_wall_buy()
		weapon_purchased.emit(weapon_id, cost, is_ammo)


@rpc("authority", "call_local", "reliable")
func rpc_wall_buy_denied(reason: String) -> void:
	AudioManager.play_ui_error()
	purchase_denied.emit(weapon_id, reason)


func _find_local_player() -> PlayerController:
	var tree: SceneTree = get_tree()
	if tree == null:
		return null
	for node in tree.get_nodes_in_group(&"players"):
		if node is PlayerController and (node as PlayerController).is_local_player():
			return node as PlayerController
	return null


func _trigger_flash(color: Color) -> void:
	_flash_timer = 0.45
	if _glow_light != null and is_instance_valid(_glow_light):
		_glow_light.light_color = color
		_glow_light.light_energy = 4.2


func _rebuild_visuals() -> void:
	if _visual_root != null and is_instance_valid(_visual_root) and _built_weapon_id == weapon_id:
		_refresh_labels()
		return

	if _visual_root != null and is_instance_valid(_visual_root):
		_visual_root.queue_free()

	_built_weapon_id = weapon_id
	_visual_root = Node3D.new()
	_visual_root.name = "WallBuyVisuals"
	add_child(_visual_root)

	# Weathered concrete/slate backing slab mounted slightly proud of wall (+Z faces street)
	var mat_backing := GrimeMaterials.shared(
		"wallbuy_slate",
		func() -> Material:
			return GrimeMaterials.concrete(Color(0.14, 0.15, 0.15), 0.75, 0.0, 2.5, GrimeMaterials.Space.OBJECT)
	)
	var mat_frame := GrimeMaterials.shared(
		"wallbuy_frame",
		func() -> Material:
			return GrimeMaterials.rusted_metal(Color(0.24, 0.24, 0.25), 0.62, 0.80, GrimeMaterials.Space.OBJECT, 3.0)
	)
	var w_seed: float = float(abs(weapon_id.hash()) % 97) + 1.3
	var mat_chalk := GrimeMaterials.emissive_sign(Color(0.62, 0.90, 1.0), 1.85, 0.28, w_seed, Color(0.05, 0.08, 0.10))

	MeshBuilder.add_mesh_part(
		_visual_root, "ChalkSlateBacking",
		_wb_box(Vector3(1.76, 0.94, 0.03)),
		mat_backing, Vector3(0.0, 0.0, 0.015), Vector3.ZERO, false
	)

	# Rusted iron frame rails & corner mounting bolts
	MeshBuilder.add_mesh_part(_visual_root, "FrameTop", _wb_box(Vector3(1.84, 0.055, 0.045)), mat_frame, Vector3(0.0, 0.47, 0.022), Vector3.ZERO, false)
	MeshBuilder.add_mesh_part(_visual_root, "FrameBottom", _wb_box(Vector3(1.84, 0.055, 0.045)), mat_frame, Vector3(0.0, -0.47, 0.022), Vector3.ZERO, false)
	MeshBuilder.add_mesh_part(_visual_root, "FrameLeft", _wb_box(Vector3(0.055, 0.99, 0.045)), mat_frame, Vector3(-0.89, 0.0, 0.022), Vector3.ZERO, false)
	MeshBuilder.add_mesh_part(_visual_root, "FrameRight", _wb_box(Vector3(0.055, 0.99, 0.045)), mat_frame, Vector3(0.89, 0.0, 0.022), Vector3.ZERO, false)
	for bx in [-0.87, 0.87]:
		for by in [-0.45, 0.45]:
			MeshBuilder.add_mesh_part(_visual_root, "CornerBolt", _wb_box(Vector3(0.075, 0.075, 0.058)), mat_frame, Vector3(bx, by, 0.026), Vector3.ZERO, false)

	# Eerie flickering recessed chalk-cyan border strips
	MeshBuilder.add_mesh_part(_visual_root, "BorderTop", _wb_box(Vector3(1.66, 0.018, 0.016)), mat_chalk, Vector3(0.0, 0.42, 0.034), Vector3.ZERO, false)
	MeshBuilder.add_mesh_part(_visual_root, "BorderBottom", _wb_box(Vector3(1.66, 0.018, 0.016)), mat_chalk, Vector3(0.0, -0.42, 0.034), Vector3.ZERO, false)
	MeshBuilder.add_mesh_part(_visual_root, "BorderLeft", _wb_box(Vector3(0.018, 0.85, 0.016)), mat_chalk, Vector3(-0.82, 0.0, 0.034), Vector3.ZERO, false)
	MeshBuilder.add_mesh_part(_visual_root, "BorderRight", _wb_box(Vector3(0.018, 0.85, 0.016)), mat_chalk, Vector3(0.82, 0.0, 0.034), Vector3.ZERO, false)

	# Glowing flattened 3D weapon chalk silhouette
	_silhouette_holder = Node3D.new()
	_silhouette_holder.name = "SilhouetteHolder"
	_silhouette_holder.position = Vector3(0.0, 0.03, 0.055)
	_visual_root.add_child(_silhouette_holder)
	var silhouette: Node3D = WeaponCatalog.build_chalk_silhouette(weapon_id)
	_silhouette_holder.add_child(silhouette)

	# Floating 3D chalk text for Weapon Name & Cost
	_title_label = Label3D.new()
	_title_label.name = "WeaponTitleLabel"
	_title_label.position = Vector3(0.0, 0.56, 0.06)
	_title_label.pixel_size = 0.0055
	_title_label.font_size = 40
	_title_label.outline_size = 10
	_title_label.modulate = Color(0.92, 0.97, 1.0)
	_title_label.outline_modulate = Color(0.04, 0.06, 0.10)
	_visual_root.add_child(_title_label)

	_cost_label = Label3D.new()
	_cost_label.name = "WeaponCostLabel"
	_cost_label.position = Vector3(0.0, -0.56, 0.06)
	_cost_label.pixel_size = 0.0048
	_cost_label.font_size = 34
	_cost_label.outline_size = 9
	_cost_label.modulate = Color(1.0, 0.86, 0.34)
	_cost_label.outline_modulate = Color(0.04, 0.06, 0.10)
	_visual_root.add_child(_cost_label)

	_refresh_labels()

	# Soft cool chalk illumination so wall buys pop out along dark alleys & corridors
	_glow_light = OmniLight3D.new()
	_glow_light.name = "ChalkGlow"
	_glow_light.position = Vector3(0.0, 0.0, 0.55)
	_glow_light.light_color = Color(0.76, 0.92, 1.0)
	_glow_light.light_energy = 1.25
	_glow_light.omni_range = 5.5
	_glow_light.omni_attenuation = 1.5
	_glow_light.light_volumetric_fog_energy = 1.2
	_glow_light.shadow_enabled = false
	_visual_root.add_child(_glow_light)


func _refresh_labels() -> void:
	if _title_label != null:
		_title_label.text = get_weapon_display_name().to_upper()
	if _cost_label != null:
		_cost_label.text = "%d PTS   |   AMMO %d PTS" % [weapon_cost, ammo_cost]


static func _wb_box(sz: Vector3) -> BoxMesh:
	var b := BoxMesh.new()
	b.size = sz
	return b
