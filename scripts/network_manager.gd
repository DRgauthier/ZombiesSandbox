extends Node

## Milestone 5 High-Level Multiplayer Network Manager (Autoload: NetworkManager).
## Supports BOTH:
##   1. Dedicated Headless Home Server mode (Peer 1 is pure authority with no local avatar;
##      dynamic Lobby Leader promoted from connected human players; auto-resets when empty).
##   2. Local Listen-Server Host mode (Peer 1 plays & hosts with non-blocking threaded UPnP).
## Includes 1 Hz UDP LAN discovery (discovering both dedicated & listen servers),
## saved callsign & favorite server IP/hostname persistence, ready-up roster, ping telemetry,
## and host-authoritative deployment / return-to-hub coordination.

signal peer_connected(peer_id: int)
signal peer_disconnected(peer_id: int)
signal server_disconnected()
signal connection_succeeded()
signal connection_failed(reason: String)
signal host_session_started(port: int)
signal dedicated_server_started(port: int, server_name: String)
signal before_client_connect()
signal session_closed()
signal lobby_updated()
signal player_info_updated(peer_id: int, info: Dictionary)
signal upnp_status_changed(status_text: String, is_active: bool, external_ip: String)
signal lan_lobbies_updated(lobbies: Array)
signal deployment_requested(zone_seed: int)
signal return_to_hub_requested(summary: Dictionary)

const DEFAULT_PORT: int = 7777
const LAN_DISCOVERY_PORT: int = 7778
const LAN_MAGIC: String = "ZOMBIESPC_M5_LOBBY"
const MAX_PLAYERS: int = 4
const CONNECT_TIMEOUT_SEC: float = 8.0
const LAN_BROADCAST_INTERVAL: float = 1.0
const LAN_LOBBY_STALE_SEC: float = 4.2
const PING_INTERVAL_SEC: float = 1.5
const PREFS_PATH: String = "user://network_prefs.json"

enum SessionMode {
	OFFLINE,
	HOSTING,
	CONNECTING,
	CLIENT,
}

var session_mode: SessionMode = SessionMode.OFFLINE
var active_port: int = DEFAULT_PORT
var max_players: int = MAX_PLAYERS
var is_dedicated_server: bool = false
var connected_to_dedicated_server: bool = false
var server_name: String = "ZombiesPC Home Server"
var leader_peer_id: int = 1

var local_player_name: String = "Survivor"
var last_server_address: String = "127.0.0.1:7777"
var local_lan_ip: String = "127.0.0.1"
var external_ip: String = ""
var upnp_active: bool = false
var upnp_status_text: String = "UPnP: Idle"
var in_combat_run: bool = false
var active_zone_seed: int = -1

# peer_id (int) -> { "peer_id": int, "name": String, "is_host": bool, "is_leader": bool, "ready": bool, "ping_ms": int, "loadout": Dictionary }
var players: Dictionary = {}

# Internal networking peers
var _enet_peer: ENetMultiplayerPeer = null
var _connect_timer: float = 0.0
var _connect_target_desc: String = ""
var _ping_timer: float = 0.0
var _pending_pings: Dictionary = {}

# Non-blocking UPnP worker thread
var _upnp_thread: Thread = null
var _upnp_running: bool = false
var _upnp_mapped_port: int = -1

# Lightweight UDP LAN broadcaster (host/dedicated server) & discovery listener (client)
var _lan_broadcaster: PacketPeerUDP = null
var _lan_broadcast_timer: float = 0.0
var _lan_listener: PacketPeerUDP = null
var _lan_listening: bool = false
var _discovered_lobbies: Dictionary = {} # "ip:port" -> Dictionary


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	local_lan_ip = detect_local_lan_ip()
	local_player_name = _generate_default_player_name()
	_load_network_prefs()

	multiplayer.peer_connected.connect(_on_multiplayer_peer_connected)
	multiplayer.peer_disconnected.connect(_on_multiplayer_peer_disconnected)
	multiplayer.connected_to_server.connect(_on_connected_to_server)
	multiplayer.connection_failed.connect(_on_connection_failed)
	multiplayer.server_disconnected.connect(_on_server_disconnected)


func _exit_tree() -> void:
	stop_lan_discovery()
	_stop_lan_broadcaster()
	_cleanup_upnp_mapping()
	if _upnp_thread != null and _upnp_thread.is_started():
		_upnp_thread.wait_to_finish()
		_upnp_thread = null
	if _enet_peer != null:
		_enet_peer.close()
		_enet_peer = null


func _process(delta: float) -> void:
	if session_mode == SessionMode.CONNECTING:
		_connect_timer -= delta
		if _connect_timer <= 0.0:
			_abort_failed_connection("Connection Timed Out")

	if session_mode == SessionMode.HOSTING and _lan_broadcaster != null:
		_lan_broadcast_timer += delta
		if _lan_broadcast_timer >= LAN_BROADCAST_INTERVAL:
			_lan_broadcast_timer = 0.0
			_send_lan_broadcast()

	if _lan_listening and _lan_listener != null:
		_poll_lan_listener()

	if session_mode == SessionMode.HOSTING and not players.is_empty():
		_ping_timer += delta
		if _ping_timer >= PING_INTERVAL_SEC:
			_ping_timer = 0.0
			_send_ping_sweep()


## Detects the best local LAN IPv4 address via IP.get_local_addresses().
func detect_local_lan_ip() -> String:
	var addresses: PackedStringArray = IP.get_local_addresses()
	var preferred_private: String = ""
	var fallback_ipv4: String = ""

	for raw_addr in addresses:
		var addr: String = String(raw_addr).strip_edges()
		if addr.is_empty() or ":" in addr:
			continue
		if addr == "127.0.0.1" or addr.begins_with("169.254."):
			continue
		if addr.begins_with("192.168."):
			return addr
		if addr.begins_with("10.") and preferred_private.is_empty():
			preferred_private = addr
		elif addr.begins_with("172.") and preferred_private.is_empty():
			var parts: PackedStringArray = addr.split(".")
			if parts.size() == 4:
				var second: int = parts[1].to_int()
				if second >= 16 and second <= 31:
					preferred_private = addr
		if fallback_ipv4.is_empty():
			fallback_ipv4 = addr

	if not preferred_private.is_empty():
		return preferred_private
	if not fallback_ipv4.is_empty():
		return fallback_ipv4
	return "127.0.0.1"


func get_local_lan_ip() -> String:
	local_lan_ip = detect_local_lan_ip()
	return local_lan_ip


func is_multiplayer_active() -> bool:
	return session_mode == SessionMode.HOSTING or session_mode == SessionMode.CLIENT


func is_host() -> bool:
	if session_mode == SessionMode.OFFLINE:
		return true
	return session_mode == SessionMode.HOSTING and multiplayer.is_server()


func is_dedicated_server_host() -> bool:
	return is_dedicated_server and session_mode == SessionMode.HOSTING and multiplayer.is_server()


func is_client() -> bool:
	return session_mode == SessionMode.CLIENT


func get_local_peer_id() -> int:
	if is_multiplayer_active():
		return multiplayer.get_unique_id()
	return 1


func get_player_count() -> int:
	if not is_multiplayer_active():
		return 1
	return players.size()


func get_player_info(peer_id: int) -> Dictionary:
	return players.get(peer_id, {})


func get_player_name(peer_id: int) -> String:
	var info: Dictionary = players.get(peer_id, {})
	var pname: String = String(info.get("name", ""))
	if pname.is_empty():
		return "Host" if peer_id == 1 else ("Survivor %d" % peer_id)
	return pname


func get_sorted_roster() -> Array[Dictionary]:
	var ids: Array = players.keys()
	ids.sort()
	var out: Array[Dictionary] = []
	for pid in ids:
		out.append(players[pid].duplicate(true))
	return out


func set_local_player_name(new_name: String) -> void:
	var cleaned: String = new_name.strip_edges()
	if cleaned.is_empty():
		cleaned = "Survivor"
	if cleaned.length() > 18:
		cleaned = cleaned.substr(0, 18)
	local_player_name = cleaned
	_save_network_prefs()
	if is_multiplayer_active() and not is_dedicated_server_host():
		var loadout: Dictionary = MetaProgression.get_effective_loadout()
		if is_host():
			_register_player_on_host(1, local_player_name, loadout)
		else:
			rpc_register_player.rpc_id(1, local_player_name, loadout)


func set_last_server_address(addr: String) -> void:
	var cleaned: String = addr.strip_edges()
	if not cleaned.is_empty():
		last_server_address = cleaned
		_save_network_prefs()


func can_local_player_start_deployment() -> bool:
	if not is_multiplayer_active():
		return false
	if is_dedicated_server_host():
		return true
	if connected_to_dedicated_server:
		return get_local_peer_id() == leader_peer_id
	return get_local_peer_id() == 1


func are_all_players_ready() -> bool:
	if not is_multiplayer_active():
		return false
	if players.is_empty():
		return false
	if is_dedicated_server or connected_to_dedicated_server:
		for pid in players.keys():
			if not bool(players[pid].get("ready", false)):
				return false
		return true
	# Listen-server: host (peer 1) may deploy solo or once all connected peers are ready
	for pid in players.keys():
		if int(pid) != 1 and not bool(players[pid].get("ready", false)):
			return false
	return true


func set_local_ready(ready_state: bool) -> void:
	if not is_multiplayer_active() or is_dedicated_server_host():
		return
	if is_host():
		if players.has(1):
			players[1]["ready"] = ready_state
			_broadcast_roster()
	else:
		rpc_set_ready.rpc_id(1, ready_state)


## Starts a pure Headless Dedicated Home Server (Peer 1 is authority only; up to max_players human slots).
func host_dedicated_server(
	port: int = DEFAULT_PORT,
	slot_limit: int = MAX_PLAYERS,
	srv_name: String = "ZombiesPC Home Server",
	enable_upnp: bool = false
) -> Dictionary:
	disconnect_session()

	if port < 1024 or port > 65535:
		return {"ok": false, "error": "Invalid Port (use 1024–65535)"}

	max_players = clampi(slot_limit, 1, MAX_PLAYERS)
	server_name = srv_name.strip_edges()
	if server_name.is_empty():
		server_name = "ZombiesPC Home Server"

	var peer := ENetMultiplayerPeer.new()
	var err: Error = peer.create_server(port, max_players)
	if err != OK:
		return {"ok": false, "error": "Failed to bind UDP port %d (code %d)" % [port, int(err)]}

	_enet_peer = peer
	multiplayer.multiplayer_peer = peer
	active_port = port
	session_mode = SessionMode.HOSTING
	is_dedicated_server = true
	connected_to_dedicated_server = true
	leader_peer_id = -1
	in_combat_run = false
	local_lan_ip = detect_local_lan_ip()
	players.clear()

	_start_lan_broadcaster()
	if enable_upnp:
		start_upnp_discovery(port)
	else:
		upnp_status_text = "Dedicated Server (Static UDP %d Forward)" % port

	dedicated_server_started.emit(port, server_name)
	host_session_started.emit(port)
	lobby_updated.emit()
	return {"ok": true, "port": port, "local_ip": local_lan_ip, "server_name": server_name}


## Starts hosting a local Listen-Server on UDP `port` (Peer 1 plays + hosts, with threaded UPnP).
func host_game(port: int = DEFAULT_PORT, player_name: String = "") -> Dictionary:
	disconnect_session()

	if port < 1024 or port > 65535:
		return {"ok": false, "error": "Invalid Port (use 1024–65535)"}

	if not player_name.strip_edges().is_empty():
		local_player_name = player_name.strip_edges().substr(0, 18)
		_save_network_prefs()

	max_players = MAX_PLAYERS
	server_name = "%s's Lobby" % local_player_name

	var peer := ENetMultiplayerPeer.new()
	var err: Error = peer.create_server(port, max_players - 1)
	if err != OK:
		return {"ok": false, "error": "Failed to bind UDP port %d (code %d)" % [port, int(err)]}

	_enet_peer = peer
	multiplayer.multiplayer_peer = peer
	active_port = port
	session_mode = SessionMode.HOSTING
	is_dedicated_server = false
	connected_to_dedicated_server = false
	leader_peer_id = 1
	in_combat_run = false
	local_lan_ip = detect_local_lan_ip()
	players.clear()

	_register_player_on_host(1, local_player_name, MetaProgression.get_effective_loadout())
	_start_lan_broadcaster()
	start_upnp_discovery(port)

	host_session_started.emit(port)
	lobby_updated.emit()
	return {"ok": true, "port": port, "local_ip": local_lan_ip}


## Joins a Dedicated Server or Listen-Host using "IP", "IP:Port", or "hostname:Port".
func join_game(address_input: String, player_name: String = "") -> Dictionary:
	var parsed: Dictionary = parse_address_input(address_input)
	if not bool(parsed.get("ok", false)):
		var err_msg: String = String(parsed.get("error", "Invalid Address"))
		connection_failed.emit(err_msg)
		return {"ok": false, "error": err_msg}

	disconnect_session()

	if not player_name.strip_edges().is_empty():
		local_player_name = player_name.strip_edges().substr(0, 18)

	var host_addr: String = String(parsed["ip"])
	var port: int = int(parsed["port"])
	set_last_server_address(address_input.strip_edges())

	var peer := ENetMultiplayerPeer.new()
	var err: Error = peer.create_client(host_addr, port)
	if err != OK:
		var msg: String = "Unable to connect to %s:%d" % [host_addr, port]
		connection_failed.emit(msg)
		return {"ok": false, "error": msg}

	before_client_connect.emit()
	_enet_peer = peer
	multiplayer.multiplayer_peer = peer
	active_port = port
	session_mode = SessionMode.CONNECTING
	is_dedicated_server = false
	connected_to_dedicated_server = false
	leader_peer_id = 1
	_connect_timer = CONNECT_TIMEOUT_SEC
	_connect_target_desc = "%s:%d" % [host_addr, port]
	players.clear()
	lobby_updated.emit()
	return {"ok": true, "ip": host_addr, "port": port}


## Parses "IP", "IP:Port", or "hostname:Port" strings into { ok, ip, port, error }.
static func parse_address_input(raw_input: String) -> Dictionary:
	var trimmed: String = raw_input.strip_edges()
	if trimmed.is_empty():
		return {"ok": false, "error": "Enter a Server IP or Hostname (e.g. 192.168.1.50:7777)"}

	var host_ip: String = trimmed
	var port: int = DEFAULT_PORT

	if ":" in trimmed:
		var parts: PackedStringArray = trimmed.rsplit(":", true, 1)
		host_ip = parts[0].strip_edges()
		var port_str: String = parts[1].strip_edges()
		if not port_str.is_valid_int():
			return {"ok": false, "error": "Invalid Port: '%s'" % port_str}
		port = port_str.to_int()
		if port < 1 or port > 65535:
			return {"ok": false, "error": "Port out of range (1–65535)"}

	if host_ip.is_empty():
		return {"ok": false, "error": "Server address cannot be empty"}
	if host_ip.to_lower() == "localhost":
		host_ip = "127.0.0.1"

	return {"ok": true, "ip": host_ip, "port": port}


func disconnect_session() -> void:
	var was_active: bool = session_mode != SessionMode.OFFLINE
	_stop_lan_broadcaster()
	_cleanup_upnp_mapping()

	if _enet_peer != null:
		_enet_peer.close()
		_enet_peer = null

	multiplayer.multiplayer_peer = OfflineMultiplayerPeer.new()
	session_mode = SessionMode.OFFLINE
	is_dedicated_server = false
	connected_to_dedicated_server = false
	leader_peer_id = 1
	in_combat_run = false
	_connect_timer = 0.0
	_pending_pings.clear()
	players.clear()
	upnp_active = false
	external_ip = ""
	upnp_status_text = "UPnP: Idle"
	upnp_status_changed.emit(upnp_status_text, false, "")

	if was_active:
		session_closed.emit()
		lobby_updated.emit()


# ------------------------------------------------------------------------------
# Non-Blocking Threaded UPnP Auto-Port-Mapping
# ------------------------------------------------------------------------------

func start_upnp_discovery(port: int = DEFAULT_PORT) -> void:
	if _upnp_running:
		return
	if _upnp_thread != null and _upnp_thread.is_started():
		_upnp_thread.wait_to_finish()
		_upnp_thread = null

	_upnp_running = true
	upnp_active = false
	external_ip = ""
	upnp_status_text = "UPnP: Discovering..."
	upnp_status_changed.emit(upnp_status_text, false, "")

	_upnp_thread = Thread.new()
	var err: Error = _upnp_thread.start(_upnp_worker.bind(port))
	if err != OK:
		_upnp_running = false
		upnp_status_text = "UPnP: Unavailable (Manual Forward Required)"
		upnp_status_changed.emit(upnp_status_text, false, "")


func _upnp_worker(port: int) -> void:
	var upnp := UPNP.new()
	var discover_result: int = upnp.discover(1500, 2, "InternetGatewayDevice")
	var mapped_ok: bool = false
	var ext_ip: String = ""

	if discover_result == UPNP.UPNP_RESULT_SUCCESS:
		var gateway: UPNPDevice = upnp.get_gateway()
		if gateway != null and gateway.is_valid_gateway():
			var map_result: int = upnp.add_port_mapping(port, port, "ZombiesPC", "UDP")
			if map_result == UPNP.UPNP_RESULT_SUCCESS:
				mapped_ok = true
				ext_ip = upnp.query_external_address()

	call_deferred("_on_upnp_worker_finished", port, mapped_ok, ext_ip)


func _on_upnp_worker_finished(port: int, mapped_ok: bool, ext_ip: String) -> void:
	if _upnp_thread != null and _upnp_thread.is_started():
		_upnp_thread.wait_to_finish()
		_upnp_thread = null
	_upnp_running = false

	if session_mode != SessionMode.HOSTING:
		return

	upnp_active = mapped_ok
	external_ip = ext_ip.strip_edges()
	if mapped_ok:
		_upnp_mapped_port = port
		upnp_status_text = "UPnP: Active (Port %d Open)" % port
	else:
		_upnp_mapped_port = -1
		upnp_status_text = "UPnP: Unavailable (Manual Forward Required)"

	upnp_status_changed.emit(upnp_status_text, upnp_active, external_ip)
	lobby_updated.emit()


func _cleanup_upnp_mapping() -> void:
	if _upnp_mapped_port > 0:
		var port_to_clear: int = _upnp_mapped_port
		_upnp_mapped_port = -1
		var upnp := UPNP.new()
		if upnp.discover(400, 2, "InternetGatewayDevice") == UPNP.UPNP_RESULT_SUCCESS:
			var gw: UPNPDevice = upnp.get_gateway()
			if gw != null and gw.is_valid_gateway():
				upnp.delete_port_mapping(port_to_clear, "UDP")


# ------------------------------------------------------------------------------
# Lightweight UDP LAN Discovery Broadcaster (Host / Dedicated Server) & Listener
# ------------------------------------------------------------------------------

func _start_lan_broadcaster() -> void:
	_stop_lan_broadcaster()
	_lan_broadcaster = PacketPeerUDP.new()
	_lan_broadcaster.set_broadcast_enabled(true)
	_lan_broadcaster.set_dest_address("255.255.255.255", LAN_DISCOVERY_PORT)
	_lan_broadcast_timer = LAN_BROADCAST_INTERVAL


func _stop_lan_broadcaster() -> void:
	if _lan_broadcaster != null:
		_lan_broadcaster.close()
		_lan_broadcaster = null


func _send_lan_broadcast() -> void:
	if _lan_broadcaster == null:
		return
	var payload: Dictionary = {
		"magic": LAN_MAGIC,
		"host_name": server_name if is_dedicated_server else local_player_name,
		"dedicated": is_dedicated_server,
		"port": active_port,
		"players": players.size(),
		"max_players": max_players,
		"in_run": in_combat_run,
		"local_ip": local_lan_ip,
		"version": "0.5.0",
	}
	var raw_bytes: PackedByteArray = JSON.stringify(payload).to_utf8_buffer()
	_lan_broadcaster.set_dest_address("255.255.255.255", LAN_DISCOVERY_PORT)
	_lan_broadcaster.put_packet(raw_bytes)
	_lan_broadcaster.set_dest_address("127.0.0.1", LAN_DISCOVERY_PORT)
	_lan_broadcaster.put_packet(raw_bytes)


func start_lan_discovery() -> bool:
	stop_lan_discovery()
	_discovered_lobbies.clear()
	_lan_listener = PacketPeerUDP.new()
	var err: Error = _lan_listener.bind(LAN_DISCOVERY_PORT)
	if err != OK:
		_lan_listener.close()
		_lan_listener = null
		_lan_listening = false
		lan_lobbies_updated.emit([])
		return false
	_lan_listening = true
	lan_lobbies_updated.emit([])
	return true


func stop_lan_discovery() -> void:
	_lan_listening = false
	if _lan_listener != null:
		_lan_listener.close()
		_lan_listener = null


func get_discovered_lan_lobbies() -> Array:
	return _discovered_lobbies.values()


func _poll_lan_listener() -> void:
	if _lan_listener == null:
		return
	var changed: bool = false
	var now_sec: float = Time.get_ticks_msec() * 0.001

	while _lan_listener.get_available_packet_count() > 0:
		var pkt: PackedByteArray = _lan_listener.get_packet()
		var sender_ip: String = _lan_listener.get_packet_ip()
		var parsed_var: Variant = JSON.parse_string(pkt.get_string_from_utf8())
		if typeof(parsed_var) != TYPE_DICTIONARY:
			continue
		var data: Dictionary = parsed_var
		if String(data.get("magic", "")) != LAN_MAGIC:
			continue

		var host_port: int = int(data.get("port", DEFAULT_PORT))
		var display_ip: String = sender_ip if not sender_ip.is_empty() else String(data.get("local_ip", "127.0.0.1"))
		var key: String = "%s:%d" % [display_ip, host_port]
		_discovered_lobbies[key] = {
			"ip": display_ip,
			"port": host_port,
			"host_name": String(data.get("host_name", "Server")),
			"dedicated": bool(data.get("dedicated", false)),
			"players": int(data.get("players", 1)),
			"max_players": int(data.get("max_players", MAX_PLAYERS)),
			"in_run": bool(data.get("in_run", false)),
			"last_seen": now_sec,
		}
		changed = true

	for key in _discovered_lobbies.keys():
		var entry: Dictionary = _discovered_lobbies[key]
		if now_sec - float(entry.get("last_seen", 0.0)) > LAN_LOBBY_STALE_SEC:
			_discovered_lobbies.erase(key)
			changed = true

	if changed:
		lan_lobbies_updated.emit(_discovered_lobbies.values())


# ------------------------------------------------------------------------------
# Deployment & Hub Coordination RPCs (supports both Listen-Host & Dedicated Server Leader)
# ------------------------------------------------------------------------------

func request_start_deployment(seed_override: int = -1) -> bool:
	if not is_multiplayer_active():
		var chosen_offline: int = seed_override if seed_override >= 0 else _generate_zone_seed()
		active_zone_seed = chosen_offline
		in_combat_run = true
		deployment_requested.emit(chosen_offline)
		return true

	if is_host():
		if not are_all_players_ready():
			return false
		_start_deployment_on_server(seed_override)
		return true

	# Client acting as Dedicated Server Lobby Leader asks server to deploy
	if connected_to_dedicated_server and get_local_peer_id() == leader_peer_id:
		rpc_leader_request_deployment.rpc_id(1, seed_override)
		return true
	return false


func request_return_to_hub(summary: Dictionary = {}) -> void:
	if not is_multiplayer_active():
		in_combat_run = false
		return_to_hub_requested.emit(summary)
		return
	if is_host():
		_return_to_hub_on_server(summary)
	elif connected_to_dedicated_server and get_local_peer_id() == leader_peer_id:
		rpc_leader_request_return_to_hub.rpc_id(1, summary)


func _start_deployment_on_server(seed_override: int = -1) -> void:
	if in_combat_run:
		return
	var chosen_seed: int = seed_override if seed_override >= 0 else _generate_zone_seed()
	active_zone_seed = chosen_seed
	in_combat_run = true
	if is_dedicated_server:
		print("[SERVER] Deploying squad (%d players) into Zone Seed #%d" % [players.size(), chosen_seed])
	rpc_begin_deployment.rpc(chosen_seed)


func _return_to_hub_on_server(summary: Dictionary = {}) -> void:
	in_combat_run = false
	for pid in players.keys():
		players[pid]["ready"] = (not is_dedicated_server and int(pid) == 1)
	_broadcast_roster()
	if is_dedicated_server:
		print("[SERVER] Returning squad to Safe Hub standby.")
	rpc_return_to_hub.rpc(summary)


func _generate_zone_seed() -> int:
	var rng := RandomNumberGenerator.new()
	rng.randomize()
	return rng.randi_range(100000, 999999999)


@rpc("any_peer", "call_local", "reliable")
func rpc_leader_request_deployment(seed_override: int) -> void:
	if not is_host():
		return
	var sender_id: int = multiplayer.get_remote_sender_id()
	if sender_id <= 0:
		sender_id = 1
	if sender_id != leader_peer_id and sender_id != 1:
		return
	if not are_all_players_ready():
		return
	_start_deployment_on_server(seed_override)


@rpc("any_peer", "call_local", "reliable")
func rpc_leader_request_return_to_hub(summary: Dictionary) -> void:
	if not is_host():
		return
	var sender_id: int = multiplayer.get_remote_sender_id()
	if sender_id <= 0:
		sender_id = 1
	if sender_id != leader_peer_id and sender_id != 1:
		return
	_return_to_hub_on_server(summary)


@rpc("authority", "call_local", "reliable")
func rpc_begin_deployment(zone_seed: int) -> void:
	active_zone_seed = zone_seed
	in_combat_run = true
	deployment_requested.emit(zone_seed)


@rpc("authority", "call_local", "reliable")
func rpc_return_to_hub(summary: Dictionary) -> void:
	in_combat_run = false
	return_to_hub_requested.emit(summary)


# ------------------------------------------------------------------------------
# Roster, Server Metadata, Ready State & Ping RPCs
# ------------------------------------------------------------------------------

@rpc("any_peer", "call_local", "reliable")
func rpc_register_player(player_name: String, loadout: Dictionary) -> void:
	if not is_host():
		return
	var sender_id: int = multiplayer.get_remote_sender_id()
	if sender_id <= 0:
		sender_id = 1

	if not players.has(sender_id) and players.size() >= max_players:
		rpc_reject_join.rpc_id(sender_id, "Server Full")
		if _enet_peer != null:
			multiplayer.multiplayer_peer.disconnect_peer(sender_id)
		return

	_register_player_on_host(sender_id, player_name, loadout)


@rpc("authority", "call_remote", "reliable")
func rpc_reject_join(reason: String) -> void:
	_abort_failed_connection(reason)


@rpc("any_peer", "call_local", "reliable")
func rpc_set_ready(ready_state: bool) -> void:
	if not is_host():
		return
	var sender_id: int = multiplayer.get_remote_sender_id()
	if sender_id <= 0:
		sender_id = 1
	if players.has(sender_id):
		players[sender_id]["ready"] = ready_state
		if is_dedicated_server:
			var ready_count: int = 0
			for pid in players.keys():
				if bool(players[pid].get("ready", false)):
					ready_count += 1
			print("[SERVER] %s is %s (%d/%d ready)" % [String(players[sender_id]["name"]), "READY" if ready_state else "NOT READY", ready_count, players.size()])
		_broadcast_roster()


@rpc("authority", "call_local", "reliable")
func rpc_sync_roster(roster_data: Dictionary, meta_info: Dictionary) -> void:
	players = roster_data.duplicate(true)
	connected_to_dedicated_server = bool(meta_info.get("dedicated", false))
	server_name = String(meta_info.get("server_name", server_name))
	leader_peer_id = int(meta_info.get("leader_peer_id", 1))
	max_players = int(meta_info.get("max_players", MAX_PLAYERS))
	for pid in players.keys():
		player_info_updated.emit(int(pid), players[pid])
	lobby_updated.emit()


@rpc("authority", "call_remote", "unreliable")
func rpc_ping(sent_msec: int) -> void:
	rpc_pong.rpc_id(1, sent_msec)


@rpc("any_peer", "call_remote", "unreliable")
func rpc_pong(sent_msec: int) -> void:
	if not is_host():
		return
	var sender_id: int = multiplayer.get_remote_sender_id()
	if sender_id <= 0 or not players.has(sender_id):
		return
	var rtt: int = maxi(1, Time.get_ticks_msec() - sent_msec)
	players[sender_id]["ping_ms"] = rtt
	_pending_pings.erase(sender_id)
	var pings: Dictionary = {}
	for pid in players.keys():
		pings[int(pid)] = int(players[pid].get("ping_ms", 0))
	rpc_sync_pings.rpc(pings)


@rpc("authority", "call_local", "unreliable")
func rpc_sync_pings(pings: Dictionary) -> void:
	for pid in pings.keys():
		var ipid: int = int(pid)
		if players.has(ipid):
			players[ipid]["ping_ms"] = int(pings[pid])
	lobby_updated.emit()


# ------------------------------------------------------------------------------
# Internal Multiplayer Signal Callbacks & Prefs Persistence
# ------------------------------------------------------------------------------

func _register_player_on_host(peer_id: int, player_name: String, loadout: Dictionary) -> void:
	var cleaned_name: String = player_name.strip_edges()
	if cleaned_name.is_empty():
		cleaned_name = "Host" if (peer_id == 1 and not is_dedicated_server) else ("Survivor-%d" % (peer_id % 1000))
	if cleaned_name.length() > 18:
		cleaned_name = cleaned_name.substr(0, 18)

	var default_ready: bool = (not is_dedicated_server and peer_id == 1)
	var was_ready: bool = bool(players.get(peer_id, {}).get("ready", default_ready))
	players[peer_id] = {
		"peer_id": peer_id,
		"name": cleaned_name,
		"is_host": (not is_dedicated_server and peer_id == 1),
		"is_leader": false,
		"ready": was_ready,
		"ping_ms": 0 if (not is_dedicated_server and peer_id == 1) else int(players.get(peer_id, {}).get("ping_ms", 1)),
		"loadout": loadout.duplicate(true),
	}
	_recompute_leader()
	if is_dedicated_server:
		print("[SERVER] + Registered %s (peer %d) [%d/%d] | Leader: peer %d" % [cleaned_name, peer_id, players.size(), max_players, leader_peer_id])
	_broadcast_roster()


func _recompute_leader() -> void:
	if not is_dedicated_server:
		leader_peer_id = 1
	elif not players.has(leader_peer_id):
		if players.is_empty():
			leader_peer_id = -1
		else:
			var ids: Array = players.keys()
			ids.sort()
			leader_peer_id = int(ids[0])
	for pid in players.keys():
		players[pid]["is_leader"] = (int(pid) == leader_peer_id)


func _is_peer_enet_connected(pid: int) -> bool:
	if _enet_peer == null:
		return false
	var enet_peer: ENetPacketPeer = _enet_peer.get_peer(pid)
	return enet_peer != null and enet_peer.get_state() == ENetPacketPeer.STATE_CONNECTED


func _broadcast_roster() -> void:
	_recompute_leader()
	var meta_info: Dictionary = {
		"dedicated": is_dedicated_server,
		"server_name": server_name,
		"leader_peer_id": leader_peer_id,
		"max_players": max_players,
	}
	if is_multiplayer_active() and is_host():
		var active_peers: PackedInt32Array = multiplayer.get_peers()
		for pid in active_peers:
			var ipid: int = int(pid)
			if players.has(ipid) and _is_peer_enet_connected(ipid):
				rpc_sync_roster.rpc_id(ipid, players, meta_info)
		lobby_updated.emit()
	else:
		lobby_updated.emit()


func _send_ping_sweep() -> void:
	var now_ms: int = Time.get_ticks_msec()
	for pid in players.keys():
		var ipid: int = int(pid)
		if ipid == 1:
			players[ipid]["ping_ms"] = 0
			continue
		if not _is_peer_enet_connected(ipid):
			continue
		_pending_pings[ipid] = now_ms
		rpc_ping.rpc_id(ipid, now_ms)


func _on_multiplayer_peer_connected(peer_id: int) -> void:
	if is_host():
		if players.size() >= max_players:
			rpc_reject_join.rpc_id(peer_id, "Server Full")
			return
		if not players.has(peer_id):
			players[peer_id] = {
				"peer_id": peer_id,
				"name": "Survivor %d" % (peer_id % 1000),
				"is_host": false,
				"is_leader": false,
				"ready": false,
				"ping_ms": 1,
				"loadout": {},
			}
			_broadcast_roster()
	peer_connected.emit(peer_id)


func _on_multiplayer_peer_disconnected(peer_id: int) -> void:
	if players.has(peer_id):
		var left_name: String = String(players[peer_id].get("name", "Peer %d" % peer_id))
		players.erase(peer_id)
		_pending_pings.erase(peer_id)
		if is_host():
			_recompute_leader()
			if is_dedicated_server:
				print("[SERVER] - Disconnected %s (peer %d) [%d/%d remaining]" % [left_name, peer_id, players.size(), max_players])
			_broadcast_roster()
		else:
			lobby_updated.emit()
	peer_disconnected.emit(peer_id)


func _on_connected_to_server() -> void:
	session_mode = SessionMode.CLIENT
	_connect_timer = 0.0
	stop_lan_discovery()
	rpc_register_player.rpc_id(1, local_player_name, MetaProgression.get_effective_loadout())
	connection_succeeded.emit()
	lobby_updated.emit()


func _on_connection_failed() -> void:
	_abort_failed_connection("Connection Timed Out or Server Full")


func _on_server_disconnected() -> void:
	disconnect_session()
	server_disconnected.emit()


func _abort_failed_connection(reason: String) -> void:
	if _enet_peer != null:
		_enet_peer.close()
		_enet_peer = null
	multiplayer.multiplayer_peer = OfflineMultiplayerPeer.new()
	session_mode = SessionMode.OFFLINE
	is_dedicated_server = false
	connected_to_dedicated_server = false
	leader_peer_id = 1
	_connect_timer = 0.0
	players.clear()
	connection_failed.emit(reason)
	lobby_updated.emit()


func _generate_default_player_name() -> String:
	var rng := RandomNumberGenerator.new()
	rng.randomize()
	return "Survivor-%03d" % rng.randi_range(100, 999)


func _load_network_prefs() -> void:
	if not FileAccess.file_exists(PREFS_PATH):
		return
	var f: FileAccess = FileAccess.open(PREFS_PATH, FileAccess.READ)
	if f == null:
		return
	var parsed: Variant = JSON.parse_string(f.get_as_text())
	f.close()
	if typeof(parsed) != TYPE_DICTIONARY:
		return
	var d: Dictionary = parsed
	var saved_name: String = String(d.get("player_name", "")).strip_edges()
	if not saved_name.is_empty():
		local_player_name = saved_name.substr(0, 18)
	var saved_addr: String = String(d.get("last_server_address", "")).strip_edges()
	if not saved_addr.is_empty():
		last_server_address = saved_addr


func _save_network_prefs() -> void:
	if is_dedicated_server:
		return
	var f: FileAccess = FileAccess.open(PREFS_PATH, FileAccess.WRITE)
	if f == null:
		return
	f.store_string(JSON.stringify({
		"player_name": local_player_name,
		"last_server_address": last_server_address,
	}))
	f.close()
