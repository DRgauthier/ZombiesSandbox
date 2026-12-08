class_name MerchantUI
extends CanvasLayer

## Milestone 2 Skull Mask Merchant modal shop interface.
## Displays Skull Scraps currency, all 5 permanent Meta-Progression upgrades,
## Starter Sidearm selection (Kestrel 9mm vs Vulture .44), effective run loadout summary,
## and a M2 testing "+500 Scraps" debug button.

signal closed()

var _overlay: ColorRect
var _scraps_label: Label
var _loadout_summary_label: Label
var _feedback_label: Label

# Tiered upgrade row widgets indexed by upgrade_id
var _upgrade_rows: Dictionary = {}

# Starter Arsenal weapon buttons
var _pistol_btn: Button
var _revolver_btn: Button


func _ready() -> void:
	layer = 20
	process_mode = Node.PROCESS_MODE_ALWAYS
	_build_ui()
	visible = false
	MetaProgression.progression_changed.connect(refresh)


func open() -> void:
	visible = true
	_set_feedback("Browse permanent starter upgrades. Purchases save automatically.", Color(0.72, 0.78, 0.86))
	refresh()


func close() -> void:
	if not visible:
		return
	visible = false
	closed.emit()


func is_open() -> bool:
	return visible


func refresh() -> void:
	if _scraps_label == null:
		return

	_scraps_label.text = "SKULL SCRAPS: %d" % MetaProgression.skull_scraps

	# Refresh 4 tiered upgrades
	var tiered_ids: Array[String] = [
		MetaProgression.UPGRADE_TOUGHNESS,
		MetaProgression.UPGRADE_AMMO_HOARDER,
		MetaProgression.UPGRADE_QUICK_FINGERS,
		MetaProgression.UPGRADE_POCKET_ORDINANCE,
	]
	for upg_id in tiered_ids:
		if not _upgrade_rows.has(upg_id):
			continue
		var row: Dictionary = _upgrade_rows[upg_id]
		var tier: int = MetaProgression.get_upgrade_tier(upg_id)
		var max_tier: int = MetaProgression.get_upgrade_max_tier(upg_id)
		var cost: int = MetaProgression.get_upgrade_cost(upg_id)
		var tier_lbl := row["tier_label"] as Label
		var stat_lbl := row["stat_label"] as Label
		var buy_btn := row["buy_btn"] as Button

		tier_lbl.text = "TIER %d / %d" % [tier, max_tier]
		var current_fx: String = MetaProgression.get_upgrade_effect_summary(upg_id, tier)
		if tier >= max_tier:
			stat_lbl.text = "Current: %s  (MAX)" % current_fx
			buy_btn.text = "MAXED"
			buy_btn.disabled = true
			_style_button(buy_btn, Color(0.22, 0.26, 0.30))
		else:
			var next_fx: String = MetaProgression.get_upgrade_effect_summary(upg_id, tier + 1)
			stat_lbl.text = "%s  ->  %s" % [current_fx, next_fx]
			buy_btn.text = "BUY (%d)" % cost
			var affordable: bool = MetaProgression.skull_scraps >= cost
			buy_btn.disabled = false
			_style_button(buy_btn, Color(0.18, 0.56, 0.34) if affordable else Color(0.32, 0.24, 0.24))

	# Refresh Starter Arsenal sidearm buttons
	var selected: String = MetaProgression.selected_starter_weapon
	var rev_unlocked: bool = MetaProgression.is_weapon_unlocked(MetaProgression.WEAPON_HEAVY_REVOLVER)

	if selected == MetaProgression.WEAPON_STARTER_PISTOL:
		_pistol_btn.text = "EQUIPPED"
		_pistol_btn.disabled = true
		_style_button(_pistol_btn, Color(0.18, 0.48, 0.62))
	else:
		_pistol_btn.text = "EQUIP"
		_pistol_btn.disabled = false
		_style_button(_pistol_btn, Color(0.24, 0.34, 0.46))

	if not rev_unlocked:
		var rev_cost: int = MetaProgression.get_upgrade_cost(MetaProgression.UPGRADE_STARTER_ARSENAL)
		var can_buy_rev: bool = MetaProgression.skull_scraps >= rev_cost
		_revolver_btn.text = "UNLOCK (%d)" % rev_cost
		_revolver_btn.disabled = false
		_style_button(_revolver_btn, Color(0.70, 0.46, 0.14) if can_buy_rev else Color(0.32, 0.24, 0.24))
	elif selected == MetaProgression.WEAPON_HEAVY_REVOLVER:
		_revolver_btn.text = "EQUIPPED"
		_revolver_btn.disabled = true
		_style_button(_revolver_btn, Color(0.18, 0.48, 0.62))
	else:
		_revolver_btn.text = "EQUIP"
		_revolver_btn.disabled = false
		_style_button(_revolver_btn, Color(0.24, 0.34, 0.46))

	# Update bottom effective run loadout summary
	var reserve_val: int = MetaProgression.get_revolver_starting_reserve() if selected == MetaProgression.WEAPON_HEAVY_REVOLVER else MetaProgression.get_pistol_starting_reserve()
	var reload_pct: int = int(round(MetaProgression.get_reload_speed_bonus() * 100.0))
	_loadout_summary_label.text = "RUN LOADOUT:  %s  |  %d HP  |  %d RESERVE  |  +%d%% RELOAD  |  %d FRAG%s" % [
		MetaProgression.get_selected_weapon_display_name(),
		int(MetaProgression.get_starting_max_health()),
		reserve_val,
		reload_pct,
		MetaProgression.get_starting_grenades(),
		"" if MetaProgression.get_starting_grenades() == 1 else "S",
	]


func _build_ui() -> void:
	_overlay = ColorRect.new()
	_overlay.name = "MerchantOverlay"
	_overlay.set_anchors_preset(Control.PRESET_FULL_RECT)
	_overlay.color = Color(0.03, 0.04, 0.06, 0.80)
	add_child(_overlay)

	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	_overlay.add_child(center)

	var card := Panel.new()
	card.custom_minimum_size = Vector2(860, 620)
	var card_style := StyleBoxFlat.new()
	card_style.bg_color = Color(0.08, 0.09, 0.12, 0.97)
	card_style.border_color = Color(0.32, 0.82, 0.76, 0.72)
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

	# Header bar
	var header := HBoxContainer.new()
	root_vbox.add_child(header)

	var title_box := VBoxContainer.new()
	title_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	header.add_child(title_box)

	var title := Label.new()
	title.text = "SKULL MASK MERCHANT"
	title.add_theme_font_size_override("font_size", 26)
	title.add_theme_color_override("font_color", Color(0.94, 0.93, 0.88))
	title_box.add_child(title)

	var subtitle := Label.new()
	subtitle.text = "Permanent Starter Upgrades — Applied to Every Future Run"
	subtitle.add_theme_font_size_override("font_size", 13)
	subtitle.add_theme_color_override("font_color", Color(0.62, 0.72, 0.78))
	title_box.add_child(subtitle)

	var scraps_pill := PanelContainer.new()
	var pill_style := StyleBoxFlat.new()
	pill_style.bg_color = Color(0.14, 0.13, 0.09, 0.95)
	pill_style.border_color = Color(0.92, 0.72, 0.24, 0.85)
	pill_style.set_border_width_all(1)
	pill_style.set_corner_radius_all(6)
	pill_style.content_margin_left = 14
	pill_style.content_margin_right = 14
	pill_style.content_margin_top = 8
	pill_style.content_margin_bottom = 8
	scraps_pill.add_theme_stylebox_override("panel", pill_style)
	header.add_child(scraps_pill)

	_scraps_label = Label.new()
	_scraps_label.text = "SKULL SCRAPS: 0"
	_scraps_label.add_theme_font_size_override("font_size", 18)
	_scraps_label.add_theme_color_override("font_color", Color(1.0, 0.82, 0.30))
	scraps_pill.add_child(_scraps_label)

	# Tiered Upgrades List
	var tiered_ids: Array[String] = [
		MetaProgression.UPGRADE_TOUGHNESS,
		MetaProgression.UPGRADE_AMMO_HOARDER,
		MetaProgression.UPGRADE_QUICK_FINGERS,
		MetaProgression.UPGRADE_POCKET_ORDINANCE,
	]
	for upg_id in tiered_ids:
		root_vbox.add_child(_build_upgrade_row(upg_id))

	# Starter Arsenal Section
	root_vbox.add_child(_build_starter_arsenal_panel())

	# Loadout Summary Strip
	var summary_panel := PanelContainer.new()
	var sum_style := StyleBoxFlat.new()
	sum_style.bg_color = Color(0.06, 0.08, 0.11, 0.95)
	sum_style.border_color = Color(0.28, 0.36, 0.44, 0.65)
	sum_style.set_border_width_all(1)
	sum_style.set_corner_radius_all(6)
	sum_style.content_margin_left = 12
	sum_style.content_margin_right = 12
	sum_style.content_margin_top = 7
	sum_style.content_margin_bottom = 7
	summary_panel.add_theme_stylebox_override("panel", sum_style)
	root_vbox.add_child(summary_panel)

	_loadout_summary_label = Label.new()
	_loadout_summary_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_loadout_summary_label.add_theme_font_size_override("font_size", 13)
	_loadout_summary_label.add_theme_color_override("font_color", Color(0.78, 0.92, 0.88))
	summary_panel.add_child(_loadout_summary_label)

	# Feedback status line
	_feedback_label = Label.new()
	_feedback_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_feedback_label.add_theme_font_size_override("font_size", 13)
	root_vbox.add_child(_feedback_label)

	# Footer bar (Debug +500 Scraps & Close)
	var footer := HBoxContainer.new()
	footer.add_theme_constant_override("separation", 12)
	root_vbox.add_child(footer)

	var btn_debug := Button.new()
	btn_debug.text = "[DEBUG] +500 SCRAPS"
	btn_debug.custom_minimum_size = Vector2(190, 38)
	btn_debug.add_theme_font_size_override("font_size", 13)
	_style_button(btn_debug, Color(0.38, 0.30, 0.16))
	btn_debug.pressed.connect(_on_debug_add_scraps)
	footer.add_child(btn_debug)

	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	footer.add_child(spacer)

	var btn_close := Button.new()
	btn_close.text = "CLOSE [ESC]"
	btn_close.custom_minimum_size = Vector2(160, 38)
	btn_close.add_theme_font_size_override("font_size", 15)
	_style_button(btn_close, Color(0.32, 0.36, 0.44))
	btn_close.pressed.connect(close)
	footer.add_child(btn_close)


func _build_upgrade_row(upg_id: String) -> PanelContainer:
	var def: Dictionary = MetaProgression.UPGRADE_DEFS[upg_id]
	var panel := PanelContainer.new()
	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.11, 0.13, 0.17, 0.95)
	style.border_color = Color(0.28, 0.33, 0.40, 0.65)
	style.set_border_width_all(1)
	style.set_corner_radius_all(6)
	style.content_margin_left = 14
	style.content_margin_right = 14
	style.content_margin_top = 8
	style.content_margin_bottom = 8
	panel.add_theme_stylebox_override("panel", style)

	var hbox := HBoxContainer.new()
	hbox.add_theme_constant_override("separation", 12)
	panel.add_child(hbox)

	var info_vbox := VBoxContainer.new()
	info_vbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	info_vbox.add_theme_constant_override("separation", 2)
	hbox.add_child(info_vbox)

	var title_row := HBoxContainer.new()
	title_row.add_theme_constant_override("separation", 12)
	info_vbox.add_child(title_row)

	var name_lbl := Label.new()
	name_lbl.text = String(def["name"])
	name_lbl.add_theme_font_size_override("font_size", 16)
	name_lbl.add_theme_color_override("font_color", Color(0.95, 0.96, 0.98))
	title_row.add_child(name_lbl)

	var tier_lbl := Label.new()
	tier_lbl.text = "TIER 0 / %d" % int(def["max_tier"])
	tier_lbl.add_theme_font_size_override("font_size", 13)
	tier_lbl.add_theme_color_override("font_color", Color(0.45, 0.88, 0.82))
	title_row.add_child(tier_lbl)

	var desc_lbl := Label.new()
	desc_lbl.text = String(def["description"])
	desc_lbl.add_theme_font_size_override("font_size", 12)
	desc_lbl.add_theme_color_override("font_color", Color(0.70, 0.75, 0.82))
	info_vbox.add_child(desc_lbl)

	var right_vbox := VBoxContainer.new()
	right_vbox.alignment = BoxContainer.ALIGNMENT_CENTER
	right_vbox.custom_minimum_size = Vector2(215, 0)
	hbox.add_child(right_vbox)

	var stat_lbl := Label.new()
	stat_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	stat_lbl.add_theme_font_size_override("font_size", 13)
	stat_lbl.add_theme_color_override("font_color", Color(0.98, 0.84, 0.36))
	right_vbox.add_child(stat_lbl)

	var buy_btn := Button.new()
	buy_btn.text = "BUY"
	buy_btn.custom_minimum_size = Vector2(140, 34)
	buy_btn.add_theme_font_size_override("font_size", 14)
	buy_btn.pressed.connect(func() -> void: _on_buy_upgrade(upg_id))
	hbox.add_child(buy_btn)

	_upgrade_rows[upg_id] = {
		"tier_label": tier_lbl,
		"stat_label": stat_lbl,
		"buy_btn": buy_btn,
	}
	return panel


func _build_starter_arsenal_panel() -> PanelContainer:
	var panel := PanelContainer.new()
	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.11, 0.13, 0.17, 0.95)
	style.border_color = Color(0.68, 0.50, 0.22, 0.72)
	style.set_border_width_all(1)
	style.set_corner_radius_all(6)
	style.content_margin_left = 14
	style.content_margin_right = 14
	style.content_margin_top = 8
	style.content_margin_bottom = 10
	panel.add_theme_stylebox_override("panel", style)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 6)
	panel.add_child(vbox)

	var header := Label.new()
	header.text = "STARTER ARSENAL — SELECT STARTING SIDEARM"
	header.add_theme_font_size_override("font_size", 15)
	header.add_theme_color_override("font_color", Color(1.0, 0.80, 0.34))
	vbox.add_child(header)

	var weapons_row := HBoxContainer.new()
	weapons_row.add_theme_constant_override("separation", 12)
	vbox.add_child(weapons_row)

	# Standard Pistol Card
	var pistol_card := _create_weapon_subcard(
		"KESTREL 9MM (Standard Pistol)",
		"12-shot mag  |  34 dmg  |  Fast semi-auto fire rate",
		"EQUIPPED"
	)
	_pistol_btn = pistol_card["button"]
	_pistol_btn.pressed.connect(func() -> void: _on_select_weapon(MetaProgression.WEAPON_STARTER_PISTOL))
	weapons_row.add_child(pistol_card["panel"])

	# Heavy Revolver Card
	var revolver_card := _create_weapon_subcard(
		"VULTURE .44 (Heavy Revolver)",
		"6-shot cylinder  |  82 dmg (205 headshot)  |  Slower fire rate",
		"UNLOCK"
	)
	_revolver_btn = revolver_card["button"]
	_revolver_btn.pressed.connect(_on_revolver_action)
	weapons_row.add_child(revolver_card["panel"])

	return panel


func _create_weapon_subcard(title_text: String, stats_text: String, btn_text: String) -> Dictionary:
	var sub := PanelContainer.new()
	sub.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var st := StyleBoxFlat.new()
	st.bg_color = Color(0.08, 0.09, 0.12, 0.95)
	st.border_color = Color(0.26, 0.31, 0.38, 0.65)
	st.set_border_width_all(1)
	st.set_corner_radius_all(5)
	st.content_margin_left = 10
	st.content_margin_right = 10
	st.content_margin_top = 6
	st.content_margin_bottom = 6
	sub.add_theme_stylebox_override("panel", st)

	var hbox := HBoxContainer.new()
	hbox.add_theme_constant_override("separation", 8)
	sub.add_child(hbox)

	var info := VBoxContainer.new()
	info.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	hbox.add_child(info)

	var t_lbl := Label.new()
	t_lbl.text = title_text
	t_lbl.add_theme_font_size_override("font_size", 14)
	t_lbl.add_theme_color_override("font_color", Color(0.95, 0.96, 0.98))
	info.add_child(t_lbl)

	var s_lbl := Label.new()
	s_lbl.text = stats_text
	s_lbl.add_theme_font_size_override("font_size", 11)
	s_lbl.add_theme_color_override("font_color", Color(0.68, 0.74, 0.82))
	info.add_child(s_lbl)

	var btn := Button.new()
	btn.text = btn_text
	btn.custom_minimum_size = Vector2(118, 34)
	btn.add_theme_font_size_override("font_size", 13)
	hbox.add_child(btn)

	return {"panel": sub, "button": btn}


func _on_buy_upgrade(upg_id: String) -> void:
	var cost: int = MetaProgression.get_upgrade_cost(upg_id)
	if cost < 0:
		return
	if MetaProgression.purchase_upgrade(upg_id):
		AudioManager.play_purchase_confirm()
		var tier: int = MetaProgression.get_upgrade_tier(upg_id)
		var name_str: String = String(MetaProgression.UPGRADE_DEFS[upg_id]["name"])
		_set_feedback("Upgraded %s to Tier %d! Saved automatically." % [name_str, tier], Color(0.32, 0.94, 0.54))
	else:
		AudioManager.play_ui_error()
		_set_feedback("Not enough Skull Scraps! Need %d Scraps." % cost, Color(0.96, 0.34, 0.28))


func _on_select_weapon(weapon_id: String) -> void:
	if MetaProgression.select_starter_weapon(weapon_id):
		AudioManager.play_purchase_confirm()
		_set_feedback("Equipped %s as starter sidearm." % MetaProgression.get_selected_weapon_display_name(), Color(0.42, 0.88, 0.96))


func _on_revolver_action() -> void:
	if not MetaProgression.is_weapon_unlocked(MetaProgression.WEAPON_HEAVY_REVOLVER):
		var cost: int = MetaProgression.get_upgrade_cost(MetaProgression.UPGRADE_STARTER_ARSENAL)
		if MetaProgression.purchase_upgrade(MetaProgression.UPGRADE_STARTER_ARSENAL):
			AudioManager.play_purchase_confirm()
			_set_feedback("Unlocked & equipped VULTURE .44 Heavy Revolver!", Color(0.32, 0.94, 0.54))
		else:
			AudioManager.play_ui_error()
			_set_feedback("Need %d Skull Scraps to unlock VULTURE .44." % cost, Color(0.96, 0.34, 0.28))
	else:
		_on_select_weapon(MetaProgression.WEAPON_HEAVY_REVOLVER)


func _on_debug_add_scraps() -> void:
	MetaProgression.add_scraps(500)
	AudioManager.play_purchase_confirm()
	_set_feedback("[DEBUG] Added +500 Skull Scraps (auto-saved).", Color(1.0, 0.84, 0.34))


func _set_feedback(text: String, color: Color) -> void:
	if _feedback_label == null:
		return
	_feedback_label.text = text
	_feedback_label.add_theme_color_override("font_color", color)


func _style_button(btn: Button, bg: Color) -> void:
	var normal := StyleBoxFlat.new()
	normal.bg_color = bg
	normal.set_corner_radius_all(5)
	btn.add_theme_stylebox_override("normal", normal)

	var hover := StyleBoxFlat.new()
	hover.bg_color = bg.lightened(0.14)
	hover.set_corner_radius_all(5)
	btn.add_theme_stylebox_override("hover", hover)

	var pressed := StyleBoxFlat.new()
	pressed.bg_color = bg.darkened(0.16)
	pressed.set_corner_radius_all(5)
	btn.add_theme_stylebox_override("pressed", pressed)

	var disabled := StyleBoxFlat.new()
	disabled.bg_color = bg.darkened(0.28)
	disabled.set_corner_radius_all(5)
	btn.add_theme_stylebox_override("disabled", disabled)
