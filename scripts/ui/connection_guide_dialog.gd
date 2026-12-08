class_name ConnectionGuideDialog
extends CanvasLayer

## Milestone 5 In-Game Connection Guide Modal (attached to scenes/connection_guide_dialog.tscn).
## Organized into 3 clean tabs:
##   - Tab A: Dedicated Home Server (Recommended — Windows & Linux headless server setup)
##   - Tab B: Local LAN / Same Household (with live detected Local LAN IP + Copy button)
##   - Tab C: External Internet Direct P2P / Local Host (UPnP auto-mapping + manual UDP 7777 fallback)

signal closed()

var _overlay: ColorRect
var _tabs: TabContainer
var _lan_ip_value_label: Label
var _upnp_status_value_label: Label
var _external_ip_value_label: Label
var _copy_ext_btn: Button
var _copy_feedback_label: Label


func _ready() -> void:
	layer = 40
	process_mode = Node.PROCESS_MODE_ALWAYS
	_build_ui()
	visible = false
	if NetworkManager != null:
		NetworkManager.upnp_status_changed.connect(_on_upnp_status_changed)


func _unhandled_input(event: InputEvent) -> void:
	if not visible:
		return
	if event.is_action_pressed(&"ui_cancel"):
		close()
		get_viewport().set_input_as_handled()


func open(initial_tab: int = 0) -> void:
	visible = true
	refresh_live_network_info()
	if _tabs != null and initial_tab >= 0 and initial_tab < _tabs.get_tab_count():
		_tabs.current_tab = initial_tab
	if _copy_feedback_label != null:
		_copy_feedback_label.text = ""


func close() -> void:
	if not visible:
		return
	visible = false
	closed.emit()


func is_open() -> bool:
	return visible


func get_tab_container() -> TabContainer:
	return _tabs


func refresh_live_network_info() -> void:
	if NetworkManager == null:
		return
	var lan_ip: String = NetworkManager.get_local_lan_ip()
	var port: int = NetworkManager.active_port
	if _lan_ip_value_label != null:
		_lan_ip_value_label.text = "%s  (UDP Port %d)" % [lan_ip, port]
	_update_upnp_labels(NetworkManager.upnp_status_text, NetworkManager.upnp_active, NetworkManager.external_ip)


func _on_upnp_status_changed(status_text: String, is_active: bool, ext_ip: String) -> void:
	_update_upnp_labels(status_text, is_active, ext_ip)


func _update_upnp_labels(status_text: String, is_active: bool, ext_ip: String) -> void:
	if _upnp_status_value_label != null:
		_upnp_status_value_label.text = status_text
		if is_active:
			_upnp_status_value_label.add_theme_color_override("font_color", Color(0.32, 0.96, 0.56))
		elif "Discovering" in status_text:
			_upnp_status_value_label.add_theme_color_override("font_color", Color(0.98, 0.84, 0.34))
		else:
			_upnp_status_value_label.add_theme_color_override("font_color", Color(1.0, 0.56, 0.32))

	if _external_ip_value_label != null:
		var port: int = NetworkManager.active_port if NetworkManager != null else 7777
		if is_active and not ext_ip.is_empty():
			_external_ip_value_label.text = "%s:%d" % [ext_ip, port]
			_external_ip_value_label.add_theme_color_override("font_color", Color(0.42, 0.96, 0.72))
			if _copy_ext_btn != null:
				_copy_ext_btn.disabled = false
		else:
			_external_ip_value_label.text = "Not mapped yet — Host Locally to run UPnP or forward UDP %d" % port
			_external_ip_value_label.add_theme_color_override("font_color", Color(0.74, 0.78, 0.86))
			if _copy_ext_btn != null:
				_copy_ext_btn.disabled = true


func _build_ui() -> void:
	_overlay = ColorRect.new()
	_overlay.name = "ConnectionGuideOverlay"
	_overlay.set_anchors_preset(Control.PRESET_FULL_RECT)
	_overlay.color = Color(0.02, 0.03, 0.05, 0.86)
	add_child(_overlay)

	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	_overlay.add_child(center)

	var card := Panel.new()
	card.name = "ConnectionGuideCard"
	card.custom_minimum_size = Vector2(860, 610)
	var card_style := StyleBoxFlat.new()
	card_style.bg_color = Color(0.08, 0.10, 0.14, 0.98)
	card_style.border_color = Color(0.36, 0.74, 0.96, 0.88)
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
	root_vbox.add_theme_constant_override("separation", 10)
	card.add_child(root_vbox)

	var title := Label.new()
	title.text = "HOW TO CONNECT — MULTIPLAYER GUIDE"
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.add_theme_font_size_override("font_size", 24)
	title.add_theme_color_override("font_color", Color(0.96, 0.98, 1.0))
	root_vbox.add_child(title)

	var subtitle := Label.new()
	subtitle.text = "1–4 Player Co-op on UDP Port 7777 — Dedicated Home Server, Local LAN, or Direct P2P Host"
	subtitle.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	subtitle.add_theme_font_size_override("font_size", 13)
	subtitle.add_theme_color_override("font_color", Color(0.66, 0.78, 0.90))
	root_vbox.add_child(subtitle)

	_tabs = TabContainer.new()
	_tabs.name = "ConnectionGuideTabs"
	_tabs.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_style_tabs(_tabs)
	root_vbox.add_child(_tabs)

	_build_tab_dedicated_server(_tabs)
	_build_tab_lan(_tabs)
	_build_tab_internet(_tabs)
	_tabs.set_tab_title(0, "Dedicated Home Server")
	_tabs.set_tab_title(1, "Local LAN / Same Household")
	_tabs.set_tab_title(2, "External Internet (Direct P2P)")

	var footer := HBoxContainer.new()
	footer.add_theme_constant_override("separation", 12)
	root_vbox.add_child(footer)

	_copy_feedback_label = Label.new()
	_copy_feedback_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_copy_feedback_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_copy_feedback_label.add_theme_font_size_override("font_size", 13)
	_copy_feedback_label.add_theme_color_override("font_color", Color(0.36, 0.96, 0.60))
	footer.add_child(_copy_feedback_label)

	var btn_close := _create_button("CLOSE GUIDE [ESC]", Color(0.24, 0.36, 0.50))
	btn_close.custom_minimum_size = Vector2(190, 38)
	btn_close.pressed.connect(close)
	footer.add_child(btn_close)


func _build_tab_dedicated_server(tabs: TabContainer) -> void:
	var scroll := ScrollContainer.new()
	scroll.name = "Dedicated Home Server"
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	tabs.add_child(scroll)

	var margin := MarginContainer.new()
	margin.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	margin.add_theme_constant_override("margin_left", 16)
	margin.add_theme_constant_override("margin_right", 16)
	margin.add_theme_constant_override("margin_top", 14)
	margin.add_theme_constant_override("margin_bottom", 14)
	scroll.add_child(margin)

	var vbox := VBoxContainer.new()
	vbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	vbox.add_theme_constant_override("separation", 10)
	margin.add_child(vbox)

	var intro := _create_info_card(Color(0.06, 0.14, 0.12, 0.95), Color(0.30, 0.92, 0.62, 0.85))
	vbox.add_child(intro)
	var intro_lbl := Label.new()
	intro_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	intro_lbl.text = "RECOMMENDED FOR HOME SERVERS: Run the lightweight headless ZombiesPC_Server binary on a dedicated Windows or Linux PC. No GPU required, zero host-disconnect crashes, and one-time port forwarding!"
	intro_lbl.add_theme_font_size_override("font_size", 13)
	intro_lbl.add_theme_color_override("font_color", Color(0.56, 0.98, 0.74))
	intro.add_child(intro_lbl)

	vbox.add_child(_create_step_card(
		"STEP 1 — START THE SERVER ON YOUR HOME SERVER PC",
		"Download zombies-pc-m5-server-windows (ZombiesPC_Server.exe + start_server.bat) or zombies-pc-m5-server-linux (ZombiesPC_Server.x86_64 + start_server.sh) from GitHub Actions.\nRun start_server.bat (Windows) or ./start_server.sh (Linux). It listens headless on UDP Port 7777 and broadcasts on LAN UDP 7778."
	))
	vbox.add_child(_create_step_card(
		"STEP 2 — SAME HOUSEHOLD / LAN PLAYERS",
		"Open Multiplayer Lobby [M] -> click [Discover LAN Games] to see your [DEDICATED] home server automatically, OR enter ServerLocalIP:7777 (e.g., 192.168.1.50:7777) in the Server Address box."
	))
	vbox.add_child(_create_step_card(
		"STEP 3 — ONE-TIME ROUTER FORWARD FOR EXTERNAL FRIENDS",
		"On your router, assign your home server PC a static LAN IP and add ONE port-forwarding rule:\n  • External UDP Port 7777  ->  Server Local LAN IP : UDP Port 7777\nAllow ZombiesPC_Server through your server firewall (Windows Defender Firewall or Linux ufw allow 7777/udp)."
	))
	vbox.add_child(_create_step_card(
		"STEP 4 — FRIENDS CONNECT & READY UP (SAVED AUTOMATICALLY)",
		"Friends enter your PublicIP:7777 or DDNS hostname (e.g. myserver.duckdns.org:7777) and click [Connect]. The lobby remembers the address automatically. Once all connected players check Ready Up, the Lobby Leader clicks [Start Deployment] (or auto-deploy starts in 3s)."
	))


func _build_tab_lan(tabs: TabContainer) -> void:
	var scroll := ScrollContainer.new()
	scroll.name = "Local LAN / Same Household"
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	tabs.add_child(scroll)

	var margin := MarginContainer.new()
	margin.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	margin.add_theme_constant_override("margin_left", 16)
	margin.add_theme_constant_override("margin_right", 16)
	margin.add_theme_constant_override("margin_top", 14)
	margin.add_theme_constant_override("margin_bottom", 14)
	scroll.add_child(margin)

	var vbox := VBoxContainer.new()
	vbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	vbox.add_theme_constant_override("separation", 10)
	margin.add_child(vbox)

	var ip_box := _create_info_card(Color(0.06, 0.13, 0.16, 0.95), Color(0.28, 0.80, 0.96, 0.80))
	vbox.add_child(ip_box)

	var ip_row := HBoxContainer.new()
	ip_row.add_theme_constant_override("separation", 10)
	ip_box.add_child(ip_row)

	var ip_col := VBoxContainer.new()
	ip_col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	ip_row.add_child(ip_col)

	var ip_hdr := Label.new()
	ip_hdr.text = "YOUR DETECTED LOCAL LAN IP (Auto-detected via IP.get_local_addresses())"
	ip_hdr.add_theme_font_size_override("font_size", 11)
	ip_hdr.add_theme_color_override("font_color", Color(0.62, 0.86, 0.98))
	ip_col.add_child(ip_hdr)

	_lan_ip_value_label = Label.new()
	_lan_ip_value_label.text = "127.0.0.1  (UDP Port 7777)"
	_lan_ip_value_label.add_theme_font_size_override("font_size", 18)
	_lan_ip_value_label.add_theme_color_override("font_color", Color(0.42, 0.98, 0.72))
	ip_col.add_child(_lan_ip_value_label)

	var btn_copy_lan := _create_button("COPY LAN IP", Color(0.18, 0.48, 0.62))
	btn_copy_lan.custom_minimum_size = Vector2(130, 34)
	btn_copy_lan.pressed.connect(_on_copy_lan_ip)
	ip_row.add_child(btn_copy_lan)

	vbox.add_child(_create_step_card(
		"STEP 1 — HOST STARTS THE LOBBY",
		"The Host clicks [Host Locally] in the Multiplayer Lobby (runs on UDP port 7777) OR launches the Dedicated Server on the local network."
	))
	vbox.add_child(_create_step_card(
		"STEP 2 — VIEW LOCAL LAN IP",
		"The Host views their Local LAN IP (e.g., 192.168.x.x), which the Multiplayer Menu detects and displays automatically via IP.get_local_addresses(). Testing on the same PC? Use 127.0.0.1:7777."
	))
	vbox.add_child(_create_step_card(
		"STEP 3 — GUESTS JOIN OR AUTO-DISCOVER",
		"Guests on the same Wi-Fi/network type the host's LAN IP into the Connect/Join field or click [Discover LAN Games] to connect with one click."
	))

	var note_card := _create_info_card(Color(0.06, 0.14, 0.09, 0.95), Color(0.32, 0.92, 0.56, 0.85))
	vbox.add_child(note_card)
	var note_lbl := Label.new()
	note_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	note_lbl.text = "NOTE: No router configuration or port forwarding needed for LAN play!"
	note_lbl.add_theme_font_size_override("font_size", 13)
	note_lbl.add_theme_color_override("font_color", Color(0.56, 0.98, 0.72))
	note_card.add_child(note_lbl)


func _build_tab_internet(tabs: TabContainer) -> void:
	var scroll := ScrollContainer.new()
	scroll.name = "External Internet (Direct P2P)"
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	tabs.add_child(scroll)

	var margin := MarginContainer.new()
	margin.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	margin.add_theme_constant_override("margin_left", 16)
	margin.add_theme_constant_override("margin_right", 16)
	margin.add_theme_constant_override("margin_top", 14)
	margin.add_theme_constant_override("margin_bottom", 14)
	scroll.add_child(margin)

	var vbox := VBoxContainer.new()
	vbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	vbox.add_theme_constant_override("separation", 10)
	margin.add_child(vbox)

	var status_card := _create_info_card(Color(0.10, 0.09, 0.15, 0.95), Color(0.76, 0.48, 0.96, 0.80))
	vbox.add_child(status_card)

	var status_row := HBoxContainer.new()
	status_row.add_theme_constant_override("separation", 10)
	status_card.add_child(status_row)

	var status_col := VBoxContainer.new()
	status_col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	status_row.add_child(status_col)

	_upnp_status_value_label = Label.new()
	_upnp_status_value_label.text = "UPnP: Idle"
	_upnp_status_value_label.add_theme_font_size_override("font_size", 15)
	_upnp_status_value_label.add_theme_color_override("font_color", Color(0.98, 0.84, 0.34))
	status_col.add_child(_upnp_status_value_label)

	_external_ip_value_label = Label.new()
	_external_ip_value_label.text = "Host Locally to run automatic UPnP discovery"
	_external_ip_value_label.add_theme_font_size_override("font_size", 13)
	_external_ip_value_label.add_theme_color_override("font_color", Color(0.76, 0.82, 0.90))
	status_col.add_child(_external_ip_value_label)

	_copy_ext_btn = _create_button("COPY PUBLIC IP", Color(0.46, 0.28, 0.64))
	_copy_ext_btn.custom_minimum_size = Vector2(145, 34)
	_copy_ext_btn.disabled = true
	_copy_ext_btn.pressed.connect(_on_copy_external_ip)
	status_row.add_child(_copy_ext_btn)

	vbox.add_child(_create_step_card(
		"STEP 1 — HOST LAUNCHES & ATTEMPTS AUTOMATIC UPnP",
		"If playing without a dedicated server, the Host clicks [Host Locally] and the game automatically attempts port forwarding via UPnP in a background thread."
	))
	vbox.add_child(_create_step_card(
		"STEP 2 — UPnP SUCCESS",
		"If UPnP succeeds, the game displays the host's external address and confirms UDP Port 7777 is mapped ('UPnP: Active (Port 7777 Open)')."
	))
	vbox.add_child(_create_step_card(
		"STEP 3 — MANUAL FALLBACK (IF UPnP UNAVAILABLE)",
		"If UPnP reports inactive/unavailable, ONLY the host needs to forward UDP Port 7777 to their PC's local IP in their home router settings and allow ZombiesPC.exe through Windows Defender Firewall."
	))
	vbox.add_child(_create_step_card(
		"STEP 4 — EXTERNAL GUESTS CONNECT",
		"External guests connect by entering HostPublicIP:7777. Guests never need to open router ports."
	))


func _create_step_card(heading: String, body: String) -> PanelContainer:
	var card := _create_info_card(Color(0.07, 0.09, 0.12, 0.94), Color(0.28, 0.36, 0.48, 0.65))
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 4)
	card.add_child(box)

	var h := Label.new()
	h.text = heading
	h.add_theme_font_size_override("font_size", 14)
	h.add_theme_color_override("font_color", Color(1.0, 0.86, 0.36))
	box.add_child(h)

	var b := Label.new()
	b.text = body
	b.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	b.add_theme_font_size_override("font_size", 13)
	b.add_theme_color_override("font_color", Color(0.86, 0.90, 0.96))
	box.add_child(b)
	return card


func _create_info_card(bg_color: Color, border_color: Color) -> PanelContainer:
	var panel := PanelContainer.new()
	var style := StyleBoxFlat.new()
	style.bg_color = bg_color
	style.border_color = border_color
	style.set_border_width_all(1)
	style.set_corner_radius_all(6)
	style.content_margin_left = 14
	style.content_margin_right = 14
	style.content_margin_top = 10
	style.content_margin_bottom = 10
	panel.add_theme_stylebox_override("panel", style)
	return panel


func _style_tabs(tabs: TabContainer) -> void:
	var panel_st := StyleBoxFlat.new()
	panel_st.bg_color = Color(0.05, 0.07, 0.10, 0.96)
	panel_st.border_color = Color(0.28, 0.36, 0.48, 0.72)
	panel_st.set_border_width_all(1)
	panel_st.set_corner_radius_all(6)
	tabs.add_theme_stylebox_override("panel", panel_st)

	var tab_sel := StyleBoxFlat.new()
	tab_sel.bg_color = Color(0.14, 0.28, 0.42, 0.98)
	tab_sel.border_color = Color(0.42, 0.80, 1.0, 0.95)
	tab_sel.border_width_top = 2
	tab_sel.border_width_left = 1
	tab_sel.border_width_right = 1
	tab_sel.content_margin_left = 14
	tab_sel.content_margin_right = 14
	tab_sel.content_margin_top = 8
	tab_sel.content_margin_bottom = 8
	tabs.add_theme_stylebox_override("tab_selected", tab_sel)

	var tab_unsel := StyleBoxFlat.new()
	tab_unsel.bg_color = Color(0.08, 0.10, 0.14, 0.92)
	tab_unsel.content_margin_left = 14
	tab_unsel.content_margin_right = 14
	tab_unsel.content_margin_top = 8
	tab_unsel.content_margin_bottom = 8
	tabs.add_theme_stylebox_override("tab_unselected", tab_unsel)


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
	disabled.bg_color = Color(0.18, 0.20, 0.24, 0.70)
	disabled.set_corner_radius_all(6)
	btn.add_theme_stylebox_override("disabled", disabled)
	return btn


func _on_copy_lan_ip() -> void:
	var addr: String = "%s:%d" % [NetworkManager.get_local_lan_ip(), NetworkManager.active_port]
	if DisplayServer.get_name() != "headless":
		DisplayServer.clipboard_set(addr)
	AudioManager.play_save_confirm()
	_copy_feedback_label.text = "Copied Local LAN address (%s) to clipboard!" % addr


func _on_copy_external_ip() -> void:
	if NetworkManager.external_ip.is_empty():
		return
	var addr: String = "%s:%d" % [NetworkManager.external_ip, NetworkManager.active_port]
	if DisplayServer.get_name() != "headless":
		DisplayServer.clipboard_set(addr)
	AudioManager.play_save_confirm()
	_copy_feedback_label.text = "Copied Public address (%s) to clipboard!" % addr
