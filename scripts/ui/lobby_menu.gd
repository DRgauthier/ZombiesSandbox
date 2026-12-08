class_name LobbyMenu
extends CanvasLayer

## Milestone 5 Multiplayer Lobby Menu (attached to scenes/lobby_menu.tscn).
## Dedicated-Server-First layout:
##   1. Primary: Connect to Dedicated Home Server (remembers last IP / DDNS hostname)
##   2. Local LAN Server Browser (auto-discovers [DEDICATED] & [LOCAL HOST] rooms on UDP 7778)
##   3. Optional Fallback: Host Locally (Listen Server with Port, Local LAN IP, UPnP status & 1-4 slots)
##   4. Connected Squad Roster (Peer names, [HOST]/[LEADER] badges, live ping, Ready Up checkboxes)
##   5. Start Deployment button (enabled for Host or Dedicated Server Lobby Leader once all players are Ready)
##   6. Connection Guide / Help (?) modal button

signal closed()
signal start_deployment_requested()

const CONNECTION_GUIDE_SCENE: PackedScene = preload("res://scenes/connection_guide_dialog.tscn")

var _overlay: ColorRect
var _name_input: LineEdit
var _port_input: SpinBox
var _local_ip_label: Label
var _upnp_status_label: Label
var _external_ip_label: Label
var _slots_label: Label
var _host_btn: Button

var _join_ip_input: LineEdit
var _join_btn: Button
var _inline_error_label: Label

var _discover_lan_btn: Button
var _lan_list_container: VBoxContainer
var _lan_empty_label: Label

var _roster_header_label: Label
var _server_banner_label: Label
var _roster_container: VBoxContainer
var _start_deploy_btn: Button
var _deploy_hint_label: Label
var _connection_guide: ConnectionGuideDialog
var _btn_connection_guide: Button


func _ready() -> void:
	layer = 28
	process_mode = Node.PROCESS_MODE_ALWAYS
	_build_ui()

	_connection_guide = CONNECTION_GUIDE_SCENE.instantiate() as ConnectionGuideDialog
	_connection_guide.name = "ConnectionGuideDialog"
	add_child(_connection_guide)

	visible = false
	_wire_network_signals()
	refresh()


func _unhandled_input(event: InputEvent) -> void:
	if not visible:
		return
	if _connection_guide != null and _connection_guide.is_open():
		return
	if event.is_action_pressed(&"ui_cancel"):
		close()
		get_viewport().set_input_as_handled()


func open() -> void:
	visible = true
	if _inline_error_label != null:
		_inline_error_label.text = ""
	if NetworkManager != null:
		if _name_input != null:
			_name_input.text = NetworkManager.local_player_name
		if _join_ip_input != null and _join_ip_input.editable:
			_join_ip_input.text = NetworkManager.last_server_address
	refresh()


func close() -> void:
	if not visible:
		return
	if _connection_guide != null and _connection_guide.is_open():
		_connection_guide.close()
	if NetworkManager != null:
		NetworkManager.stop_lan_discovery()
	visible = false
	closed.emit()


func is_open() -> bool:
	return visible


func open_connection_guide(initial_tab: int = 0) -> void:
	if _connection_guide != null:
		_connection_guide.open(initial_tab)


func get_connection_guide() -> ConnectionGuideDialog:
	return _connection_guide


func get_start_deployment_button() -> Button:
	return _start_deploy_btn


func get_connection_guide_button() -> Button:
	return _btn_connection_guide


func refresh() -> void:
	if NetworkManager == null or _local_ip_label == null:
		return

	var lan_ip: String = NetworkManager.get_local_lan_ip()
	var mode: int = NetworkManager.session_mode
	var active_port: int = NetworkManager.active_port
	var pcount: int = NetworkManager.get_player_count()

	_local_ip_label.text = "Local LAN IP:  %s   |   UDP Port:  %d" % [lan_ip, active_port]
	_slots_label.text = "Player Slots:  %d / %d" % [pcount, NetworkManager.max_players]
	_update_upnp_display(NetworkManager.upnp_status_text, NetworkManager.upnp_active, NetworkManager.external_ip)

	match mode:
		NetworkManager.SessionMode.OFFLINE:
			_join_btn.text = "CONNECT TO SERVER"
			_join_btn.disabled = false
			_join_ip_input.editable = true
			_discover_lan_btn.disabled = false
			_host_btn.text = "HOST LOCALLY (PORT %d)" % int(_port_input.value)
			_host_btn.disabled = false
			_port_input.editable = true
		NetworkManager.SessionMode.HOSTING:
			_join_btn.text = "LOCAL HOST ACTIVE"
			_join_btn.disabled = true
			_join_ip_input.editable = false
			_discover_lan_btn.disabled = true
			_host_btn.text = "STOP HOSTING"
			_host_btn.disabled = false
			_port_input.editable = false
		NetworkManager.SessionMode.CONNECTING:
			_join_btn.text = "CANCEL CONNECTING..."
			_join_btn.disabled = false
			_join_ip_input.editable = false
			_discover_lan_btn.disabled = true
			_host_btn.text = "HOST LOCALLY"
			_host_btn.disabled = true
			_port_input.editable = false
		NetworkManager.SessionMode.CLIENT:
			_join_btn.text = "DISCONNECT FROM SERVER"
			_join_btn.disabled = false
			_join_ip_input.editable = false
			_discover_lan_btn.disabled = true
			_host_btn.text = "HOST LOCALLY"
			_host_btn.disabled = true
			_port_input.editable = false

	_rebuild_roster_list()
	_update_start_deployment_button()


func _wire_network_signals() -> void:
	if NetworkManager == null:
		return
	NetworkManager.lobby_updated.connect(refresh)
	NetworkManager.upnp_status_changed.connect(_on_upnp_status_changed)
	NetworkManager.lan_lobbies_updated.connect(_on_lan_lobbies_updated)
	NetworkManager.connection_succeeded.connect(_on_connection_succeeded)
	NetworkManager.connection_failed.connect(_on_connection_failed)
	NetworkManager.server_disconnected.connect(_on_server_disconnected)
	NetworkManager.host_session_started.connect(_on_host_session_started)


func _on_host_session_started(port: int) -> void:
	_set_inline_status("Hosting locally on UDP Port %d — Share %s:%d for LAN play." % [port, NetworkManager.local_lan_ip, port], Color(0.36, 0.96, 0.58))
	refresh()


func _on_connection_succeeded() -> void:
	AudioManager.play_purchase_confirm()
	_set_inline_status("Connected to Server! Check Ready Up when prepared to deploy.", Color(0.36, 0.96, 0.58))
	refresh()


func _on_connection_failed(reason: String) -> void:
	AudioManager.play_ui_error()
	_set_inline_status("Error: %s" % reason, Color(1.0, 0.36, 0.30))
	refresh()


func _on_server_disconnected() -> void:
	AudioManager.play_ui_error()
	_set_inline_status("Disconnected: Server closed the session.", Color(1.0, 0.48, 0.28))
	refresh()


func _on_upnp_status_changed(status_text: String, is_active: bool, ext_ip: String) -> void:
	_update_upnp_display(status_text, is_active, ext_ip)


func _update_upnp_display(status_text: String, is_active: bool, ext_ip: String) -> void:
	if _upnp_status_label == null:
		return
	_upnp_status_label.text = status_text
	if is_active:
		_upnp_status_label.add_theme_color_override("font_color", Color(0.32, 0.96, 0.56))
	elif "Discovering" in status_text:
		_upnp_status_label.add_theme_color_override("font_color", Color(0.98, 0.84, 0.34))
	elif "Unavailable" in status_text:
		_upnp_status_label.add_theme_color_override("font_color", Color(1.0, 0.56, 0.30))
	else:
		_upnp_status_label.add_theme_color_override("font_color", Color(0.72, 0.78, 0.86))

	if _external_ip_label != null:
		if is_active and not ext_ip.is_empty():
			_external_ip_label.text = "Public Address:  %s:%d  (Share with external friends)" % [ext_ip, NetworkManager.active_port]
			_external_ip_label.visible = true
		else:
			_external_ip_label.visible = false


func _on_lan_lobbies_updated(lobbies: Array) -> void:
	if _lan_list_container == null:
		return
	for child in _lan_list_container.get_children():
		child.queue_free()

	if lobbies.is_empty():
		_lan_empty_label.visible = true
		_lan_empty_label.text = "Scanning local network on UDP 7778... No LAN or Dedicated servers found yet."
		return

	_lan_empty_label.visible = false
	for entry_var in lobbies:
		var entry: Dictionary = entry_var
		var is_ded: bool = bool(entry.get("dedicated", false))
		var row := PanelContainer.new()
		var rst := StyleBoxFlat.new()
		rst.bg_color = Color(0.06, 0.14, 0.14, 0.95) if is_ded else Color(0.08, 0.12, 0.17, 0.94)
		rst.border_color = Color(0.30, 0.92, 0.62, 0.82) if is_ded else Color(0.30, 0.56, 0.78, 0.72)
		rst.set_border_width_all(1)
		rst.set_corner_radius_all(5)
		rst.content_margin_left = 10
		rst.content_margin_right = 10
		rst.content_margin_top = 6
		rst.content_margin_bottom = 6
		row.add_theme_stylebox_override("panel", rst)
		_lan_list_container.add_child(row)

		var hbox := HBoxContainer.new()
		hbox.add_theme_constant_override("separation", 8)
		row.add_child(hbox)

		var ip_str: String = String(entry.get("ip", "127.0.0.1"))
		var port_num: int = int(entry.get("port", NetworkManager.DEFAULT_PORT))
		var hname: String = String(entry.get("host_name", "Server"))
		var cur_p: int = int(entry.get("players", 0))
		var max_p: int = int(entry.get("max_players", NetworkManager.MAX_PLAYERS))
		var tag: String = "[DEDICATED] " if is_ded else "[HOST] "

		var info_lbl := Label.new()
		info_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		info_lbl.text = "%s%s (%s:%d) — %d/%d" % [tag, hname, ip_str, port_num, cur_p, max_p]
		info_lbl.add_theme_font_size_override("font_size", 12)
		info_lbl.add_theme_color_override("font_color", Color(0.62, 0.98, 0.80) if is_ded else Color(0.90, 0.95, 1.0))
		hbox.add_child(info_lbl)

		var join_addr: String = "%s:%d" % [ip_str, port_num]
		var btn_j := _create_button("JOIN", Color(0.18, 0.56, 0.36))
		btn_j.custom_minimum_size = Vector2(68, 26)
		btn_j.disabled = (cur_p >= max_p) or NetworkManager.is_multiplayer_active()
		btn_j.pressed.connect(func() -> void:
			_join_ip_input.text = join_addr
			_on_join_pressed()
		)
		hbox.add_child(btn_j)


func _rebuild_roster_list() -> void:
	if _roster_container == null:
		return
	for child in _roster_container.get_children():
		child.queue_free()

	if not NetworkManager.is_multiplayer_active():
		_roster_header_label.text = "CONNECTED SQUAD ROSTER  (OFFLINE / SOLO)"
		if _server_banner_label != null:
			_server_banner_label.visible = false
		var solo_lbl := Label.new()
		solo_lbl.text = "Connect to your Dedicated Home Server (IP or DDNS hostname), click Discover LAN Games, or use Host Locally below.\n\nClick 'Connection Guide / Help (?)' for home server & port-forwarding steps."
		solo_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		solo_lbl.add_theme_font_size_override("font_size", 13)
		solo_lbl.add_theme_color_override("font_color", Color(0.72, 0.78, 0.86))
		_roster_container.add_child(solo_lbl)
		return

	var roster: Array[Dictionary] = NetworkManager.get_sorted_roster()
	var local_id: int = NetworkManager.get_local_peer_id()
	_roster_header_label.text = "CONNECTED SQUAD ROSTER  (%d / %d)" % [roster.size(), NetworkManager.max_players]

	if _server_banner_label != null:
		_server_banner_label.visible = true
		if NetworkManager.connected_to_dedicated_server:
			_server_banner_label.text = "DEDICATED SERVER: %s  (UDP %d)" % [NetworkManager.server_name, NetworkManager.active_port]
			_server_banner_label.add_theme_color_override("font_color", Color(0.36, 0.98, 0.68))
		else:
			_server_banner_label.text = "LOCAL HOST SESSION  (UDP %d)" % NetworkManager.active_port
			_server_banner_label.add_theme_color_override("font_color", Color(0.56, 0.86, 1.0))

	for entry in roster:
		var pid: int = int(entry.get("peer_id", 1))
		var pname: String = String(entry.get("name", "Survivor"))
		var is_h: bool = bool(entry.get("is_host", false))
		var is_ldr: bool = bool(entry.get("is_leader", false))
		var is_ready: bool = bool(entry.get("ready", false))
		var ping_ms: int = int(entry.get("ping_ms", 0))
		var is_me: bool = (pid == local_id)

		var row_panel := PanelContainer.new()
		var rst := StyleBoxFlat.new()
		rst.bg_color = Color(0.09, 0.13, 0.18, 0.95) if is_me else Color(0.07, 0.09, 0.13, 0.92)
		rst.border_color = Color(0.36, 0.78, 0.98, 0.85) if is_me else Color(0.24, 0.30, 0.40, 0.65)
		rst.set_border_width_all(1)
		rst.set_corner_radius_all(6)
		rst.content_margin_left = 12
		rst.content_margin_right = 12
		rst.content_margin_top = 8
		rst.content_margin_bottom = 8
		row_panel.add_theme_stylebox_override("panel", rst)
		_roster_container.add_child(row_panel)

		var hbox := HBoxContainer.new()
		hbox.add_theme_constant_override("separation", 10)
		row_panel.add_child(hbox)

		var name_lbl := Label.new()
		name_lbl.text = pname + (" (YOU)" if is_me else "")
		name_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		name_lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		name_lbl.add_theme_font_size_override("font_size", 15)
		name_lbl.add_theme_color_override("font_color", Color(0.96, 0.98, 1.0))
		hbox.add_child(name_lbl)

		if is_h:
			var badge := Label.new()
			badge.text = "[HOST]"
			badge.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
			badge.add_theme_font_size_override("font_size", 12)
			badge.add_theme_color_override("font_color", Color(1.0, 0.84, 0.28))
			hbox.add_child(badge)
		elif is_ldr:
			var lbadge := Label.new()
			lbadge.text = "[LEADER]"
			lbadge.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
			lbadge.add_theme_font_size_override("font_size", 12)
			lbadge.add_theme_color_override("font_color", Color(0.36, 0.96, 0.64))
			hbox.add_child(lbadge)

		var ping_lbl := Label.new()
		ping_lbl.text = "HOST" if is_h else ("%d ms" % ping_ms)
		ping_lbl.custom_minimum_size = Vector2(56, 0)
		ping_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		ping_lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		ping_lbl.add_theme_font_size_override("font_size", 12)
		var pcol: Color = Color(0.42, 0.94, 0.62) if ping_ms < 75 else (Color(0.98, 0.78, 0.26) if ping_ms < 150 else Color(0.98, 0.34, 0.26))
		ping_lbl.add_theme_color_override("font_color", pcol)
		hbox.add_child(ping_lbl)

		var ready_cb := CheckBox.new()
		ready_cb.text = "Ready" if is_ready else "Not Ready"
		ready_cb.button_pressed = is_ready
		ready_cb.disabled = (not is_me) or is_h
		ready_cb.add_theme_font_size_override("font_size", 13)
		ready_cb.add_theme_color_override("font_color", Color(0.36, 0.96, 0.56) if is_ready else Color(0.84, 0.86, 0.90))
		if is_me and not is_h:
			ready_cb.toggled.connect(func(pressed_val: bool) -> void:
				NetworkManager.set_local_ready(pressed_val)
			)
		hbox.add_child(ready_cb)


func _update_start_deployment_button() -> void:
	if _start_deploy_btn == null:
		return

	if not NetworkManager.is_multiplayer_active():
		_start_deploy_btn.text = "START DEPLOYMENT"
		_start_deploy_btn.disabled = true
		_deploy_hint_label.text = "Connect to your Home Server or Host Locally to deploy with a squad."
		return

	var can_start: bool = NetworkManager.can_local_player_start_deployment()
	var all_ready: bool = NetworkManager.are_all_players_ready()

	if not can_start:
		var role_lbl: String = "LEADER ONLY" if NetworkManager.connected_to_dedicated_server else "HOST ONLY"
		_start_deploy_btn.text = "START DEPLOYMENT (%s)" % role_lbl
		_start_deploy_btn.disabled = true
		var my_ready: bool = bool(NetworkManager.get_player_info(NetworkManager.get_local_peer_id()).get("ready", false))
		_deploy_hint_label.text = "Ready! Waiting for squad deployment..." if my_ready else "Check your [Ready] box so the squad can deploy!"
		_deploy_hint_label.add_theme_color_override("font_color", Color(0.45, 0.88, 1.0) if my_ready else Color(0.98, 0.80, 0.34))
		return

	_start_deploy_btn.text = "START DEPLOYMENT"
	_start_deploy_btn.disabled = not all_ready
	if all_ready:
		_deploy_hint_label.text = "All survivors ready! Click Start Deployment to drop into a Quarantine Zone."
		_deploy_hint_label.add_theme_color_override("font_color", Color(0.42, 0.98, 0.64))
	else:
		_deploy_hint_label.text = "Waiting for all connected survivors to check Ready Up..."
		_deploy_hint_label.add_theme_color_override("font_color", Color(0.98, 0.80, 0.34))


func _set_inline_status(msg: String, color: Color) -> void:
	if _inline_error_label == null:
		return
	_inline_error_label.text = msg
	_inline_error_label.add_theme_color_override("font_color", color)


func _on_host_pressed() -> void:
	if NetworkManager.session_mode == NetworkManager.SessionMode.HOSTING:
		NetworkManager.disconnect_session()
		_set_inline_status("Stopped local host session.", Color(0.80, 0.84, 0.90))
		refresh()
		return

	var port: int = int(_port_input.value)
	var res: Dictionary = NetworkManager.host_game(port, _name_input.text)
	if not bool(res.get("ok", false)):
		AudioManager.play_ui_error()
		_set_inline_status("Host Failed: %s" % String(res.get("error", "Unknown Error")), Color(1.0, 0.34, 0.28))
	else:
		AudioManager.play_purchase_confirm()
	refresh()


func _on_join_pressed() -> void:
	if NetworkManager.session_mode == NetworkManager.SessionMode.CLIENT or NetworkManager.session_mode == NetworkManager.SessionMode.CONNECTING:
		NetworkManager.disconnect_session()
		_set_inline_status("Disconnected from server.", Color(0.80, 0.84, 0.90))
		refresh()
		return

	var addr: String = _join_ip_input.text
	_set_inline_status("Connecting to %s..." % addr.strip_edges(), Color(0.98, 0.84, 0.34))
	var res: Dictionary = NetworkManager.join_game(addr, _name_input.text)
	if not bool(res.get("ok", false)):
		AudioManager.play_ui_error()
		_set_inline_status("Error: %s" % String(res.get("error", "Invalid Address")), Color(1.0, 0.34, 0.28))
	refresh()


func _on_discover_lan_pressed() -> void:
	if NetworkManager.start_lan_discovery():
		_set_inline_status("Scanning LAN on UDP Port %d for Dedicated & Local hosts..." % NetworkManager.LAN_DISCOVERY_PORT, Color(0.45, 0.88, 1.0))
	else:
		_set_inline_status("LAN discovery port %d is busy on this PC (enter Server IP manually)." % NetworkManager.LAN_DISCOVERY_PORT, Color(0.98, 0.72, 0.30))


func _on_start_deployment_pressed() -> void:
	if not NetworkManager.can_local_player_start_deployment() or not NetworkManager.are_all_players_ready():
		return
	AudioManager.play_bus_depart()
	close()
	start_deployment_requested.emit()


func _on_name_changed(new_text: String) -> void:
	if NetworkManager != null:
		NetworkManager.set_local_player_name(new_text)


func _on_copy_lan_ip_pressed() -> void:
	var addr: String = "%s:%d" % [NetworkManager.get_local_lan_ip(), NetworkManager.active_port]
	if DisplayServer.get_name() != "headless":
		DisplayServer.clipboard_set(addr)
	AudioManager.play_save_confirm()
	_set_inline_status("Copied Local LAN address (%s) to clipboard!" % addr, Color(0.36, 0.96, 0.58))


func _build_ui() -> void:
	_overlay = ColorRect.new()
	_overlay.name = "LobbyOverlay"
	_overlay.set_anchors_preset(Control.PRESET_FULL_RECT)
	_overlay.color = Color(0.02, 0.03, 0.05, 0.84)
	add_child(_overlay)

	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	_overlay.add_child(center)

	var card := Panel.new()
	card.name = "LobbyCard"
	card.custom_minimum_size = Vector2(980, 640)
	var card_style := StyleBoxFlat.new()
	card_style.bg_color = Color(0.08, 0.10, 0.14, 0.98)
	card_style.border_color = Color(0.42, 0.56, 0.74, 0.85)
	card_style.set_border_width_all(2)
	card_style.set_corner_radius_all(10)
	card.add_theme_stylebox_override("panel", card_style)
	center.add_child(card)

	var root_vbox := VBoxContainer.new()
	root_vbox.set_anchors_preset(Control.PRESET_FULL_RECT)
	root_vbox.offset_left = 24
	root_vbox.offset_top = 18
	root_vbox.offset_right = -24
	root_vbox.offset_bottom = -18
	root_vbox.add_theme_constant_override("separation", 12)
	card.add_child(root_vbox)

	# --- Top Header Bar ---
	var header := HBoxContainer.new()
	header.add_theme_constant_override("separation", 12)
	root_vbox.add_child(header)

	var title := Label.new()
	title.text = "MULTIPLAYER CO-OP LOBBY"
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	title.add_theme_font_size_override("font_size", 24)
	title.add_theme_color_override("font_color", Color(0.96, 0.98, 1.0))
	header.add_child(title)

	var name_lbl := Label.new()
	name_lbl.text = "Callsign:"
	name_lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	name_lbl.add_theme_font_size_override("font_size", 13)
	name_lbl.add_theme_color_override("font_color", Color(0.76, 0.82, 0.90))
	header.add_child(name_lbl)

	_name_input = LineEdit.new()
	_name_input.name = "PlayerNameInput"
	_name_input.custom_minimum_size = Vector2(160, 34)
	_name_input.max_length = 18
	_name_input.text = "Survivor"
	_name_input.text_submitted.connect(_on_name_changed)
	_name_input.focus_exited.connect(func() -> void: _on_name_changed(_name_input.text))
	header.add_child(_name_input)

	_btn_connection_guide = _create_button("Connection Guide / Help (?)", Color(0.18, 0.44, 0.66))
	_btn_connection_guide.name = "ConnectionGuideButton"
	_btn_connection_guide.custom_minimum_size = Vector2(228, 36)
	_btn_connection_guide.pressed.connect(func() -> void: open_connection_guide(0))
	header.add_child(_btn_connection_guide)

	# --- Main Two-Column Body ---
	var body := HBoxContainer.new()
	body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	body.add_theme_constant_override("separation", 16)
	root_vbox.add_child(body)

	# Left Column (Dedicated-Server-First): Connect to Server -> LAN Browser -> Optional Local Host
	var left_col := VBoxContainer.new()
	left_col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	left_col.size_flags_stretch_ratio = 1.08
	left_col.add_theme_constant_override("separation", 10)
	body.add_child(left_col)

	_build_join_panel(left_col)
	_build_lan_discovery_panel(left_col)
	_build_host_panel(left_col)

	# Right Column: Connected Squad Roster + Start Deployment
	var right_col := VBoxContainer.new()
	right_col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	right_col.size_flags_stretch_ratio = 0.92
	right_col.add_theme_constant_override("separation", 10)
	body.add_child(right_col)

	_build_roster_panel(right_col)

	# --- Footer Bar ---
	var footer := HBoxContainer.new()
	footer.add_theme_constant_override("separation", 12)
	root_vbox.add_child(footer)

	_inline_error_label = Label.new()
	_inline_error_label.name = "InlineStatusLabel"
	_inline_error_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_inline_error_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_inline_error_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_inline_error_label.add_theme_font_size_override("font_size", 13)
	_inline_error_label.add_theme_color_override("font_color", Color(0.76, 0.84, 0.92))
	footer.add_child(_inline_error_label)

	var btn_close := _create_button("CLOSE LOBBY [ESC]", Color(0.32, 0.36, 0.44))
	btn_close.custom_minimum_size = Vector2(180, 38)
	btn_close.pressed.connect(close)
	footer.add_child(btn_close)


func _build_join_panel(parent: Control) -> void:
	var panel := _create_section_panel(Color(0.06, 0.11, 0.14, 0.98), Color(0.30, 0.82, 0.68, 0.82))
	parent.add_child(panel)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 7)
	panel.add_child(vbox)

	var hdr := Label.new()
	hdr.text = "CONNECT TO DEDICATED HOME SERVER (IP, IP:PORT, OR HOSTNAME)"
	hdr.add_theme_font_size_override("font_size", 13)
	hdr.add_theme_color_override("font_color", Color(0.40, 0.98, 0.72))
	vbox.add_child(hdr)

	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	vbox.add_child(row)

	_join_ip_input = LineEdit.new()
	_join_ip_input.name = "JoinAddressInput"
	_join_ip_input.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_join_ip_input.placeholder_text = "e.g. 192.168.1.50:7777 or zombies.duckdns.org:7777"
	_join_ip_input.text = NetworkManager.last_server_address if NetworkManager != null else "127.0.0.1:7777"
	_join_ip_input.custom_minimum_size = Vector2(0, 38)
	_join_ip_input.text_submitted.connect(func(_t: String) -> void: _on_join_pressed())
	row.add_child(_join_ip_input)

	_join_btn = _create_button("CONNECT TO SERVER", Color(0.18, 0.58, 0.38))
	_join_btn.name = "JoinGameButton"
	_join_btn.custom_minimum_size = Vector2(178, 38)
	_join_btn.pressed.connect(_on_join_pressed)
	row.add_child(_join_btn)


func _build_lan_discovery_panel(parent: Control) -> void:
	var panel := _create_section_panel(Color(0.06, 0.08, 0.11, 0.95), Color(0.26, 0.42, 0.58, 0.68))
	panel.size_flags_vertical = Control.SIZE_EXPAND_FILL
	parent.add_child(panel)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 8)
	panel.add_child(vbox)

	var top_row := HBoxContainer.new()
	top_row.add_theme_constant_override("separation", 8)
	vbox.add_child(top_row)

	var hdr := Label.new()
	hdr.text = "LOCAL LAN SERVER BROWSER"
	hdr.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	hdr.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	hdr.add_theme_font_size_override("font_size", 13)
	hdr.add_theme_color_override("font_color", Color(0.68, 0.88, 1.0))
	top_row.add_child(hdr)

	_discover_lan_btn = _create_button("Discover LAN Games", Color(0.22, 0.40, 0.60))
	_discover_lan_btn.name = "DiscoverLanButton"
	_discover_lan_btn.custom_minimum_size = Vector2(170, 30)
	_discover_lan_btn.pressed.connect(_on_discover_lan_pressed)
	top_row.add_child(_discover_lan_btn)

	_lan_empty_label = Label.new()
	_lan_empty_label.text = "Click 'Discover LAN Games' to find your Dedicated Home Server or local hosts on this network."
	_lan_empty_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_lan_empty_label.add_theme_font_size_override("font_size", 12)
	_lan_empty_label.add_theme_color_override("font_color", Color(0.66, 0.72, 0.80))
	vbox.add_child(_lan_empty_label)

	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	vbox.add_child(scroll)

	_lan_list_container = VBoxContainer.new()
	_lan_list_container.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_lan_list_container.add_theme_constant_override("separation", 6)
	scroll.add_child(_lan_list_container)


func _build_host_panel(parent: Control) -> void:
	var panel := _create_section_panel(Color(0.06, 0.08, 0.12, 0.94), Color(0.32, 0.40, 0.54, 0.62))
	parent.add_child(panel)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 6)
	panel.add_child(vbox)

	var hdr := Label.new()
	hdr.text = "HOST LOCALLY (OPTIONAL LISTEN-SERVER FALLBACK)"
	hdr.add_theme_font_size_override("font_size", 13)
	hdr.add_theme_color_override("font_color", Color(1.0, 0.84, 0.34))
	vbox.add_child(hdr)

	var ip_row := HBoxContainer.new()
	ip_row.add_theme_constant_override("separation", 8)
	vbox.add_child(ip_row)

	_local_ip_label = Label.new()
	_local_ip_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_local_ip_label.text = "Local LAN IP:  127.0.0.1   |   UDP Port:  7777"
	_local_ip_label.add_theme_font_size_override("font_size", 12)
	_local_ip_label.add_theme_color_override("font_color", Color(0.76, 0.88, 0.96))
	ip_row.add_child(_local_ip_label)

	var btn_copy := _create_button("COPY IP", Color(0.22, 0.32, 0.44))
	btn_copy.custom_minimum_size = Vector2(74, 24)
	btn_copy.pressed.connect(_on_copy_lan_ip_pressed)
	ip_row.add_child(btn_copy)

	_upnp_status_label = Label.new()
	_upnp_status_label.name = "UpnpStatusLabel"
	_upnp_status_label.text = "UPnP: Idle"
	_upnp_status_label.add_theme_font_size_override("font_size", 12)
	_upnp_status_label.add_theme_color_override("font_color", Color(0.74, 0.80, 0.88))
	vbox.add_child(_upnp_status_label)

	_external_ip_label = Label.new()
	_external_ip_label.visible = false
	_external_ip_label.add_theme_font_size_override("font_size", 12)
	_external_ip_label.add_theme_color_override("font_color", Color(0.42, 0.96, 0.64))
	vbox.add_child(_external_ip_label)

	var slot_port_row := HBoxContainer.new()
	slot_port_row.add_theme_constant_override("separation", 10)
	vbox.add_child(slot_port_row)

	_slots_label = Label.new()
	_slots_label.text = "Player Slots:  1 / 4"
	_slots_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_slots_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_slots_label.add_theme_font_size_override("font_size", 12)
	_slots_label.add_theme_color_override("font_color", Color(0.84, 0.88, 0.94))
	slot_port_row.add_child(_slots_label)

	var port_lbl := Label.new()
	port_lbl.text = "Port:"
	port_lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	port_lbl.add_theme_font_size_override("font_size", 12)
	slot_port_row.add_child(port_lbl)

	_port_input = SpinBox.new()
	_port_input.name = "HostPortSpinBox"
	_port_input.min_value = 1024
	_port_input.max_value = 65535
	_port_input.value = NetworkManager.DEFAULT_PORT
	_port_input.custom_minimum_size = Vector2(90, 26)
	_port_input.value_changed.connect(func(_v: float) -> void:
		if NetworkManager.session_mode == NetworkManager.SessionMode.OFFLINE:
			_host_btn.text = "HOST LOCALLY (PORT %d)" % int(_port_input.value)
	)
	slot_port_row.add_child(_port_input)

	_host_btn = _create_button("HOST LOCALLY (PORT 7777)", Color(0.28, 0.42, 0.56))
	_host_btn.name = "HostGameButton"
	_host_btn.custom_minimum_size = Vector2(0, 32)
	_host_btn.pressed.connect(_on_host_pressed)
	vbox.add_child(_host_btn)


func _build_roster_panel(parent: Control) -> void:
	var panel := _create_section_panel(Color(0.06, 0.08, 0.12, 0.96), Color(0.36, 0.48, 0.62, 0.72))
	panel.size_flags_vertical = Control.SIZE_EXPAND_FILL
	parent.add_child(panel)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 8)
	panel.add_child(vbox)

	_roster_header_label = Label.new()
	_roster_header_label.text = "CONNECTED SQUAD ROSTER  (OFFLINE / SOLO)"
	_roster_header_label.add_theme_font_size_override("font_size", 15)
	_roster_header_label.add_theme_color_override("font_color", Color(1.0, 0.86, 0.34))
	vbox.add_child(_roster_header_label)

	_server_banner_label = Label.new()
	_server_banner_label.visible = false
	_server_banner_label.add_theme_font_size_override("font_size", 12)
	vbox.add_child(_server_banner_label)

	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	vbox.add_child(scroll)

	_roster_container = VBoxContainer.new()
	_roster_container.name = "RosterList"
	_roster_container.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_roster_container.add_theme_constant_override("separation", 8)
	scroll.add_child(_roster_container)

	_deploy_hint_label = Label.new()
	_deploy_hint_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_deploy_hint_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_deploy_hint_label.add_theme_font_size_override("font_size", 12)
	_deploy_hint_label.add_theme_color_override("font_color", Color(0.76, 0.82, 0.90))
	vbox.add_child(_deploy_hint_label)

	_start_deploy_btn = _create_button("START DEPLOYMENT", Color(0.18, 0.62, 0.36))
	_start_deploy_btn.name = "StartDeploymentButton"
	_start_deploy_btn.custom_minimum_size = Vector2(0, 44)
	_start_deploy_btn.add_theme_font_size_override("font_size", 16)
	_start_deploy_btn.disabled = true
	_start_deploy_btn.pressed.connect(_on_start_deployment_pressed)
	vbox.add_child(_start_deploy_btn)


func _create_section_panel(bg_color: Color, border_color: Color) -> PanelContainer:
	var panel := PanelContainer.new()
	var style := StyleBoxFlat.new()
	style.bg_color = bg_color
	style.border_color = border_color
	style.set_border_width_all(1)
	style.set_corner_radius_all(6)
	style.content_margin_left = 12
	style.content_margin_right = 12
	style.content_margin_top = 10
	style.content_margin_bottom = 10
	panel.add_theme_stylebox_override("panel", style)
	return panel


func _create_button(text_label: String, bg: Color) -> Button:
	var btn := Button.new()
	btn.text = text_label
	btn.add_theme_font_size_override("font_size", 13)
	var normal := StyleBoxFlat.new()
	normal.bg_color = bg
	normal.set_corner_radius_all(6)
	btn.add_theme_stylebox_override("normal", normal)
	var hover := StyleBoxFlat.new()
	hover.bg_color = bg.lightened(0.14)
	hover.set_corner_radius_all(6)
	btn.add_theme_stylebox_override("hover", hover)
	var pressed := StyleBoxFlat.new()
	pressed.bg_color = bg.darkened(0.14)
	pressed.set_corner_radius_all(6)
	btn.add_theme_stylebox_override("pressed", pressed)
	var disabled := StyleBoxFlat.new()
	disabled.bg_color = Color(0.18, 0.20, 0.24, 0.72)
	disabled.set_corner_radius_all(6)
	btn.add_theme_stylebox_override("disabled", disabled)
	return btn
