class_name SaveDataUI
extends CanvasLayer

## Milestone 2 Persistent Save Data modal dialog.
## Provides Base64/JSON Save Export (selectable TextEdit + Copy to Clipboard),
## Save Import (paste & validate with descriptive error/success notices),
## and a two-step Profile Reset button for easy testing.

signal closed()

var _overlay: ColorRect
var _profile_summary_label: Label
var _export_text: TextEdit
var _import_text: TextEdit
var _status_label: Label
var _reset_btn: Button

var _reset_armed: bool = false


func _ready() -> void:
	layer = 30
	process_mode = Node.PROCESS_MODE_ALWAYS
	_build_ui()
	visible = false
	MetaProgression.progression_changed.connect(_on_progression_changed)


func open() -> void:
	visible = true
	_reset_armed = false
	_update_reset_button_style()
	_import_text.text = ""
	_set_status("Local profile auto-saves to %s." % SaveManager.SAVE_PATH, Color(0.72, 0.78, 0.86))
	refresh()


func close() -> void:
	if not visible:
		return
	visible = false
	_reset_armed = false
	closed.emit()


func is_open() -> bool:
	return visible


func refresh() -> void:
	if _profile_summary_label == null:
		return
	_profile_summary_label.text = "PROFILE:  %d Skull Scraps  |  %d Upgrade Tiers  |  Sidearm: %s  |  Best Wave: %d" % [
		MetaProgression.skull_scraps,
		MetaProgression.get_total_upgrade_tiers(),
		MetaProgression.get_selected_weapon_display_name(),
		MetaProgression.best_wave,
	]
	_export_text.text = SaveManager.export_save_string()


func _on_progression_changed() -> void:
	if visible:
		refresh()


func _build_ui() -> void:
	_overlay = ColorRect.new()
	_overlay.name = "SaveDataOverlay"
	_overlay.set_anchors_preset(Control.PRESET_FULL_RECT)
	_overlay.color = Color(0.02, 0.03, 0.05, 0.84)
	add_child(_overlay)

	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	_overlay.add_child(center)

	var card := Panel.new()
	card.custom_minimum_size = Vector2(760, 595)
	var card_style := StyleBoxFlat.new()
	card_style.bg_color = Color(0.08, 0.10, 0.13, 0.98)
	card_style.border_color = Color(0.44, 0.56, 0.72, 0.82)
	card_style.set_border_width_all(2)
	card_style.set_corner_radius_all(10)
	card.add_theme_stylebox_override("panel", card_style)
	center.add_child(card)

	var vbox := VBoxContainer.new()
	vbox.set_anchors_preset(Control.PRESET_FULL_RECT)
	vbox.offset_left = 24
	vbox.offset_top = 18
	vbox.offset_right = -24
	vbox.offset_bottom = -18
	vbox.add_theme_constant_override("separation", 10)
	card.add_child(vbox)

	var title := Label.new()
	title.text = "SAVE DATA — EXPORT & IMPORT"
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.add_theme_font_size_override("font_size", 24)
	title.add_theme_color_override("font_color", Color(0.96, 0.97, 0.99))
	vbox.add_child(title)

	# Profile summary banner
	var summary_panel := PanelContainer.new()
	var sum_style := StyleBoxFlat.new()
	sum_style.bg_color = Color(0.06, 0.08, 0.10, 0.95)
	sum_style.border_color = Color(0.30, 0.38, 0.48, 0.65)
	sum_style.set_border_width_all(1)
	sum_style.set_corner_radius_all(6)
	sum_style.content_margin_left = 12
	sum_style.content_margin_right = 12
	sum_style.content_margin_top = 7
	sum_style.content_margin_bottom = 7
	summary_panel.add_theme_stylebox_override("panel", sum_style)
	vbox.add_child(summary_panel)

	_profile_summary_label = Label.new()
	_profile_summary_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_profile_summary_label.add_theme_font_size_override("font_size", 13)
	_profile_summary_label.add_theme_color_override("font_color", Color(1.0, 0.84, 0.36))
	summary_panel.add_child(_profile_summary_label)

	# --- EXPORT SECTION ---
	var exp_header := Label.new()
	exp_header.text = "EXPORT SAVE CODE (Base64 Encoded JSON + Checksum)"
	exp_header.add_theme_font_size_override("font_size", 14)
	exp_header.add_theme_color_override("font_color", Color(0.68, 0.84, 0.98))
	vbox.add_child(exp_header)

	_export_text = TextEdit.new()
	_export_text.name = "ExportTextEdit"
	_export_text.editable = false
	_export_text.wrap_mode = TextEdit.LINE_WRAPPING_BOUNDARY
	_export_text.custom_minimum_size = Vector2(0, 96)
	_export_text.add_theme_font_size_override("font_size", 13)
	_style_text_edit(_export_text)
	vbox.add_child(_export_text)

	var exp_btn_row := HBoxContainer.new()
	exp_btn_row.add_theme_constant_override("separation", 10)
	vbox.add_child(exp_btn_row)

	var btn_copy := _create_button("COPY TO CLIPBOARD", Color(0.18, 0.52, 0.66))
	btn_copy.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	btn_copy.pressed.connect(_on_copy_export)
	exp_btn_row.add_child(btn_copy)

	var btn_refresh := _create_button("REFRESH CODE", Color(0.24, 0.30, 0.38))
	btn_refresh.custom_minimum_size = Vector2(150, 36)
	btn_refresh.pressed.connect(_on_refresh_export)
	exp_btn_row.add_child(btn_refresh)

	# --- IMPORT SECTION ---
	var imp_header := Label.new()
	imp_header.text = "IMPORT SAVE CODE (Paste Exported Base64 String)"
	imp_header.add_theme_font_size_override("font_size", 14)
	imp_header.add_theme_color_override("font_color", Color(0.46, 0.92, 0.66))
	vbox.add_child(imp_header)

	_import_text = TextEdit.new()
	_import_text.name = "ImportTextEdit"
	_import_text.editable = true
	_import_text.wrap_mode = TextEdit.LINE_WRAPPING_BOUNDARY
	_import_text.placeholder_text = "Paste exported Base64 save string here..."
	_import_text.custom_minimum_size = Vector2(0, 96)
	_import_text.add_theme_font_size_override("font_size", 13)
	_style_text_edit(_import_text)
	vbox.add_child(_import_text)

	var imp_btn_row := HBoxContainer.new()
	imp_btn_row.add_theme_constant_override("separation", 10)
	vbox.add_child(imp_btn_row)

	var btn_paste := _create_button("PASTE FROM CLIPBOARD", Color(0.26, 0.34, 0.44))
	btn_paste.custom_minimum_size = Vector2(210, 38)
	btn_paste.pressed.connect(_on_paste_clipboard)
	imp_btn_row.add_child(btn_paste)

	var btn_import := _create_button("VALIDATE & IMPORT SAVE", Color(0.18, 0.58, 0.34))
	btn_import.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	btn_import.pressed.connect(_on_import_save)
	imp_btn_row.add_child(btn_import)

	# Status feedback box
	var status_panel := PanelContainer.new()
	var st_style := StyleBoxFlat.new()
	st_style.bg_color = Color(0.06, 0.07, 0.09, 0.95)
	st_style.border_color = Color(0.26, 0.30, 0.36, 0.6)
	st_style.set_border_width_all(1)
	st_style.set_corner_radius_all(5)
	st_style.content_margin_left = 10
	st_style.content_margin_right = 10
	st_style.content_margin_top = 8
	st_style.content_margin_bottom = 8
	status_panel.add_theme_stylebox_override("panel", st_style)
	vbox.add_child(status_panel)

	_status_label = Label.new()
	_status_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_status_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_status_label.add_theme_font_size_override("font_size", 14)
	status_panel.add_child(_status_label)

	# Footer bar (Reset Profile & Close)
	var footer := HBoxContainer.new()
	footer.add_theme_constant_override("separation", 12)
	vbox.add_child(footer)

	_reset_btn = _create_button("RESET PROFILE TO 0", Color(0.46, 0.18, 0.18))
	_reset_btn.custom_minimum_size = Vector2(220, 38)
	_reset_btn.pressed.connect(_on_reset_profile_pressed)
	footer.add_child(_reset_btn)

	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	footer.add_child(spacer)

	var btn_close := _create_button("CLOSE [ESC]", Color(0.32, 0.36, 0.44))
	btn_close.custom_minimum_size = Vector2(160, 38)
	btn_close.pressed.connect(close)
	footer.add_child(btn_close)


func _on_copy_export() -> void:
	var code: String = SaveManager.export_save_string()
	_export_text.text = code
	if DisplayServer.get_name() != "headless":
		DisplayServer.clipboard_set(code)
	_export_text.select_all()
	AudioManager.play_save_confirm()
	_set_status("Copied Base64 save string to clipboard!", Color(0.32, 0.94, 0.56))


func _on_refresh_export() -> void:
	refresh()
	_set_status("Export string refreshed from current profile.", Color(0.74, 0.84, 0.96))


func _on_paste_clipboard() -> void:
	if DisplayServer.get_name() != "headless":
		_import_text.text = DisplayServer.clipboard_get()
	_set_status("Pasted clipboard text. Click 'VALIDATE & IMPORT SAVE' to apply.", Color(0.78, 0.84, 0.92))


func _on_import_save() -> void:
	_reset_armed = false
	_update_reset_button_style()
	var result: Dictionary = SaveManager.import_save_string(_import_text.text)
	if bool(result.get("ok", false)):
		refresh()
		_set_status(String(result.get("message", "Save imported successfully!")), Color(0.32, 0.96, 0.52))
	else:
		AudioManager.play_ui_error()
		_set_status(String(result.get("error", "Invalid save string")), Color(0.98, 0.28, 0.24))


func _on_reset_profile_pressed() -> void:
	if not _reset_armed:
		_reset_armed = true
		_update_reset_button_style()
		_set_status("Click 'CONFIRM RESET TO 0?' again to wipe local scraps and upgrades.", Color(1.0, 0.72, 0.24))
		return

	_reset_armed = false
	_update_reset_button_style()
	MetaProgression.reset_to_defaults(true)
	refresh()
	AudioManager.play_ui_error()
	_set_status("Profile reset to 0 Skull Scraps & Tier 0 upgrades (saved to disk).", Color(1.0, 0.76, 0.30))


func _update_reset_button_style() -> void:
	if _reset_btn == null:
		return
	if _reset_armed:
		_reset_btn.text = "CONFIRM RESET TO 0?"
		_apply_btn_color(_reset_btn, Color(0.76, 0.16, 0.16))
	else:
		_reset_btn.text = "RESET PROFILE TO 0"
		_apply_btn_color(_reset_btn, Color(0.46, 0.18, 0.18))


func _set_status(text: String, color: Color) -> void:
	if _status_label == null:
		return
	_status_label.text = text
	_status_label.add_theme_color_override("font_color", color)


func _style_text_edit(te: TextEdit) -> void:
	var bg := StyleBoxFlat.new()
	bg.bg_color = Color(0.05, 0.06, 0.08, 0.98)
	bg.border_color = Color(0.32, 0.38, 0.46, 0.75)
	bg.set_border_width_all(1)
	bg.set_corner_radius_all(5)
	bg.content_margin_left = 10
	bg.content_margin_right = 10
	bg.content_margin_top = 8
	bg.content_margin_bottom = 8
	te.add_theme_stylebox_override("normal", bg)
	te.add_theme_stylebox_override("read_only", bg)


func _create_button(text_str: String, bg: Color) -> Button:
	var btn := Button.new()
	btn.text = text_str
	btn.custom_minimum_size = Vector2(0, 38)
	btn.add_theme_font_size_override("font_size", 14)
	_apply_btn_color(btn, bg)
	return btn


func _apply_btn_color(btn: Button, bg: Color) -> void:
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
