class_name PlayerSpawner
extends MultiplayerSpawner

## Milestone 5 Multiplayer Player Spawner (extends Godot 4 MultiplayerSpawner).
## Dynamically instantiates res://scenes/player.tscn across all connected peers
## upon joining or zone entry, assigning network authority via set_multiplayer_authority(peer_id)
## and positioning squad members cleanly around the active Hub or Combat Zone spawn transform.

signal player_spawned(peer_id: int, player: PlayerController)
signal player_despawned(peer_id: int)
signal local_player_ready(player: PlayerController)

const PLAYER_SCENE_PATH: String = "res://scenes/player.tscn"
const PLAYER_SCENE: PackedScene = preload("res://scenes/player.tscn")

const SPAWN_OFFSETS: Array[Vector3] = [
	Vector3(0.0, 0.0, 0.0),
	Vector3(1.8, 0.0, 0.8),
	Vector3(-1.8, 0.0, 0.8),
	Vector3(0.0, 0.0, 2.2),
]

var players_container: Node3D
var projectile_container: Node3D
var _spawned_players: Dictionary = {} # peer_id (int) -> PlayerController
var _base_spawn_transform: Transform3D = Transform3D.IDENTITY
var _is_hub_mode: bool = true


func setup(target_container: Node3D, proj_container: Node3D) -> void:
	set_multiplayer_authority(1)
	players_container = target_container
	projectile_container = proj_container
	spawn_path = get_path_to(players_container)
	clear_spawnable_scenes()
	add_spawnable_scene(PLAYER_SCENE_PATH)
	spawn_function = _custom_spawn_player

	if not spawned.is_connected(_on_spawner_spawned):
		spawned.connect(_on_spawner_spawned)
	if not despawned.is_connected(_on_spawner_despawned):
		despawned.connect(_on_spawner_despawned)


func set_spawn_context(base_transform: Transform3D, is_hub: bool) -> void:
	_base_spawn_transform = base_transform
	_is_hub_mode = is_hub


func spawn_player_for_peer(peer_id: int, custom_transform: Transform3D = Transform3D.IDENTITY, use_custom_transform: bool = false) -> PlayerController:
	if players_container == null or not is_instance_valid(players_container):
		return null

	var existing: PlayerController = get_player_by_peer_id(peer_id)
	if existing != null and is_instance_valid(existing):
		return existing

	var slot_idx: int = _spawned_players.size() % SPAWN_OFFSETS.size()
	var xform: Transform3D = custom_transform if use_custom_transform else compute_spawn_transform_for_slot(slot_idx)
	var data: Dictionary = {
		"peer_id": peer_id,
		"transform": xform,
		"is_hub": _is_hub_mode,
		"name": NetworkManager.get_player_name(peer_id) if NetworkManager != null else "Survivor",
	}

	var spawned_node: Node
	if NetworkManager != null and NetworkManager.is_multiplayer_active():
		if not NetworkManager.is_host():
			return null
		spawned_node = spawn(data)
		if spawned_node is PlayerController:
			_register_player_instance(spawned_node as PlayerController)
	else:
		spawned_node = _custom_spawn_player(data)
		players_container.add_child(spawned_node, true)
		_register_player_instance(spawned_node as PlayerController)

	return spawned_node as PlayerController


func despawn_player_for_peer(peer_id: int) -> void:
	var p: PlayerController = get_player_by_peer_id(peer_id)
	_spawned_players.erase(peer_id)
	if p != null and is_instance_valid(p):
		p.queue_free()
		player_despawned.emit(peer_id)


func clear_remote_players() -> void:
	var local_id: int = NetworkManager.get_local_peer_id() if NetworkManager != null else 1
	for pid in _spawned_players.keys():
		if int(pid) != local_id:
			despawn_player_for_peer(int(pid))


func clear_all_players() -> void:
	for pid in _spawned_players.keys():
		var raw: Variant = _spawned_players[pid]
		if is_instance_valid(raw) and raw is Node:
			(raw as Node).queue_free()
	_spawned_players.clear()
	if players_container != null and is_instance_valid(players_container):
		for child in players_container.get_children():
			if is_instance_valid(child):
				child.queue_free()


func clear_offline_players_immediately() -> void:
	_spawned_players.clear()
	if players_container != null and is_instance_valid(players_container):
		for child in players_container.get_children():
			if is_instance_valid(child):
				players_container.remove_child(child)
				child.free()


func reposition_all_players(base_transform: Transform3D, is_hub: bool) -> void:
	set_spawn_context(base_transform, is_hub)
	var peer_ids: Array = get_all_peer_ids()
	peer_ids.sort()
	for i in range(peer_ids.size()):
		var pid: int = int(peer_ids[i])
		var p: PlayerController = get_player_by_peer_id(pid)
		if p == null or not is_instance_valid(p):
			continue
		var slot_xform: Transform3D = compute_spawn_transform_for_slot(i)
		if NetworkManager != null and NetworkManager.is_multiplayer_active() and NetworkManager.is_host():
			p.rpc_teleport_to_spawn.rpc(slot_xform, is_hub)
		elif p.is_local_player():
			if is_hub:
				p.reset_for_hub(slot_xform)
			else:
				p.reset_for_new_run(slot_xform, MetaProgression.get_effective_loadout())


func compute_spawn_transform_for_slot(slot_idx: int) -> Transform3D:
	var off: Vector3 = SPAWN_OFFSETS[slot_idx % SPAWN_OFFSETS.size()]
	var xform := _base_spawn_transform
	xform.origin += xform.basis * off
	return xform


func get_player_by_peer_id(peer_id: int) -> PlayerController:
	if _spawned_players.has(peer_id):
		var raw: Variant = _spawned_players[peer_id]
		if is_instance_valid(raw) and raw is PlayerController and not (raw as Node).is_queued_for_deletion():
			return raw as PlayerController
		_spawned_players.erase(peer_id)
	if players_container != null and is_instance_valid(players_container):
		var node: Node = players_container.get_node_or_null(str(peer_id))
		if is_instance_valid(node) and node is PlayerController and not node.is_queued_for_deletion():
			_spawned_players[peer_id] = node
			return node as PlayerController
	return null


func get_local_player() -> PlayerController:
	var local_id: int = NetworkManager.get_local_peer_id() if NetworkManager != null else 1
	return get_player_by_peer_id(local_id)


func get_all_players() -> Array[PlayerController]:
	var out: Array[PlayerController] = []
	if players_container != null and is_instance_valid(players_container):
		for child in players_container.get_children():
			if child is PlayerController and is_instance_valid(child) and not child.is_queued_for_deletion():
				out.append(child as PlayerController)
	return out


func get_all_peer_ids() -> Array[int]:
	var ids: Array[int] = []
	for p in get_all_players():
		ids.append(p.peer_id)
	return ids


func refresh_player_nametags() -> void:
	if NetworkManager == null:
		return
	for p in get_all_players():
		p.set_display_name(NetworkManager.get_player_name(p.peer_id))


func _custom_spawn_player(data: Variant) -> Node:
	var info: Dictionary = data if typeof(data) == TYPE_DICTIONARY else {"peer_id": int(data)}
	var pid: int = int(info.get("peer_id", 1))
	var xform: Transform3D = info.get("transform", _base_spawn_transform)
	var is_hub: bool = bool(info.get("is_hub", _is_hub_mode))
	var pname: String = String(info.get("name", "Survivor"))

	var player := PLAYER_SCENE.instantiate() as PlayerController
	player.name = str(pid)
	player.peer_id = pid
	player.display_name = pname
	player.set_multiplayer_authority(pid)
	player.set_projectile_container(projectile_container)
	player.combat_enabled = not is_hub
	player.transform = xform
	player.sync_position = xform.origin
	player.sync_yaw = xform.basis.get_euler().y
	return player


func _on_spawner_spawned(node: Node) -> void:
	if node is PlayerController:
		_register_player_instance(node as PlayerController)


func _on_spawner_despawned(node: Node) -> void:
	if node is PlayerController:
		var p := node as PlayerController
		_spawned_players.erase(p.peer_id)
		player_despawned.emit(p.peer_id)


func _register_player_instance(player: PlayerController) -> void:
	if player == null or not is_instance_valid(player):
		return
	_spawned_players[player.peer_id] = player
	player.set_projectile_container(projectile_container)
	player.apply_authority_presentation()
	player_spawned.emit(player.peer_id, player)
	if player.is_local_player():
		local_player_ready.emit(player)
