class_name GameHUD
extends CanvasLayer

## Programmatic Milestone 2 HUD, Hub Overlay, Interaction Prompts, Pause Menu, and Game Over screen.
## Built entirely in GDScript with zero external UI assets.

signal resume_requested()
signal save_data_requested()
signal return_to_hub_requested()
signal debug_add_scraps_requested()
signal quit_requested()

enum HUDMode {
	HUB,
	COMBAT,
}

var _mode: HUDMode = HUDMode.HUB
var _modal_active: bool = false

var _hud_root: Control
var _combat_group: Control
var _hub_group: Control

var _crosshair: CrosshairOverlay
var _hub_center_dot: ColorRect
var _damage_vignette: ColorRect
var _headshot_toast: Label

# Combat HUD controls
var _health_bar: ProgressBar
var _health_fill_style: StyleBoxFlat
var _health_label: Label

var _weapon_name_label: Label
var _ammo_label: Label
var _grenade_label: Label
var _reload_bar: ProgressBar
var _reload_hint_label: Label

var _wave_label: Label
var _remaining_label: Label
var _kills_label: Label
var _banner_label: Label

# Hub HUD controls
var _hub_scraps_label: Label
var _hub_loadout_label: Label
var _interact_prompt_panel: PanelContainer
var _interact_prompt_label: Label

# Pause menu controls
var _pause_overlay: ColorRect
var _pause_title_label: Label
var _sens_slider: HSlider
var _sens_value_label: Label
var _audio_toggle: CheckButton
var _volume_slider: HSlider
var _volume_value_label: Label
var _btn_return_hub_pause: Button
var _btn_debug_scraps_pause: Button

# Game Over controls
var _game_over_overlay: ColorRect
var _summary_wave_label: Label
var _summary_kills_label: Label
var _summary_headshots_label: Label
var _summary_scraps_label: Label

var _damage_flash_alpha: float = 0.0
var _low_health_ratio: float = 1.0
var _banner_timer: float = 0.0
var _headshot_toast_timer: float = 0.0


func _ready() -> void:
	layer = 10
	process_mode = Node.PROCESS_MODE_ALWAYS
	_build_ui()
	set_pause_visible(false)
	set_game_over_visible(false)
	set_mode(HUDMode.HUB)
	MetaProgression.progression_changed.connect(refresh_hub_profile)
	refresh_hub_profile()


func _process(delta: float) -> void:
	if _mode == HUDMode.COMBAT:
		if _damage_flash_alpha > 0.0:
			_damage_flash_alpha = maxf(0.0, _damage_flash_alpha - delta * 2.4)

		var low_hp_pulse: float = 0.0
		if _low_health_ratio < 0.38:
			var pulse: float = 0.5 + 0.5 * sin(Time.get_ticks_msec() * 0.008)
			low_hp_pulse = (1.0 - _low_health_ratio / 0.38) * (0.18 + 0.14 * pulse)

		_damage_vignette.color = Color(0.72, 0.04, 0.04, clampf(_damage_flash_alpha + low_hp_pulse, 0.0, 0.62))
	else:
		_damage_flash_alpha = 0.0
		_damage_vignette.color = Color(0.72, 0.04, 0.04, 0.0)

	if _banner_timer > 0.0:
		_banner_timer -= delta
		if _banner_timer <= 0.0:
			_banner_label.visible = false
		elif _banner_timer < 0.6:
			_banner_label.modulate.a = clampf(_banner_timer / 0.6, 0.0, 1.0)

	if _headshot_toast_timer > 0.0:
		_headshot_toast_timer -= delta
		if _headshot_toast_timer <= 0.0:
			_headshot_toast.visible = false
		else:
			_headshot_toast.modulate.a = clampf(_headshot_toast_timer / 0.45, 0.0, 1.0)


func set_mode(new_mode: HUDMode) -> void:
	_mode = new_mode
	_combat_group.visible = (_mode == HUDMode.COMBAT)
	_hub_group.visible = (_mode == HUDMode.HUB)
	if _mode == HUDMode.HUB:
		_low_health_ratio = 1.0
		_damage_flash_alpha = 0.0
		_headshot_toast.visible = false
		refresh_hub_profile()
	else:
		set_interaction_prompt("")
	_update_reticle_visibility()
	_update_pause_context_buttons()


func set_modal_active(active: bool) -> void:
	_modal_active = active
	if active:
		set_interaction_prompt("")
	_update_reticle_visibility()


func refresh_hub_profile() -> void:
	if _hub_scraps_label == null:
		return
	_hub_scraps_label.text = "SKULL SCRAPS: %d" % MetaProgression.skull_scraps
	var frags: int = MetaProgression.get_starting_grenades()
	_hub_loadout_label.text = "%s  |  %d HP  |  %d FRAG%s" % [
		MetaProgression.get_selected_weapon_display_name(),
		int(MetaProgression.get_starting_max_health()),
		frags,
		"" if frags == 1 else "S",
	]


func set_interaction_prompt(prompt_text: String) -> void:
	if _interact_prompt_panel == null:
		return
	var show_prompt: bool = (not prompt_text.is_empty()) and _mode == HUDMode.HUB and (not _modal_active) and (not _pause_overlay.visible)
	_interact_prompt_panel.visible = show_prompt
	if show_prompt:
		_interact_prompt_label.text = prompt_text


func update_crosshair(spread: float, is_reloading: bool) -> void:
	_crosshair.spread_pixels = spread
	_crosshair.is_reloading = is_reloading


func show_hitmarker(is_headshot: bool, is_kill: bool) -> void:
	_crosshair.trigger_hitmarker(is_headshot, is_kill)
	if is_headshot:
		_headshot_toast.text = "HEADSHOT KILL!" if is_kill else "HEADSHOT!"
		_headshot_toast.visible = true
		_headshot_toast.modulate.a = 1.0
		_headshot_toast_timer = 0.55


func update_health(current_hp: float, max_hp: float) -> void:
	var ratio: float = clampf(current_hp / maxf(max_hp, 1.0), 0.0, 1.0)
	_low_health_ratio = ratio
	_health_bar.max_value = max_hp
	_health_bar.value = current_hp
	_health_label.text = "%d / %d HP" % [int(ceil(current_hp)), int(max_hp)]

	if ratio > 0.55:
		_health_fill_style.bg_color = Color(0.20, 0.78, 0.42)
	elif ratio > 0.28:
		_health_fill_style.bg_color = Color(0.92, 0.66, 0.16)
	else:
		_health_fill_style.bg_color = Color(0.88, 0.20, 0.18)


func flash_damage() -> void:
	_damage_flash_alpha = 0.44


func update_weapon_info(weapon_name: String, mag_ammo: int, reserve_ammo: int) -> void:
	_weapon_name_label.text = weapon_name
	_ammo_label.text = "%d / %d" % [mag_ammo, reserve_ammo]

	if mag_ammo == 0:
		_ammo_label.add_theme_color_override("font_color", Color(0.96, 0.26, 0.22))
	elif mag_ammo <= 2:
		_ammo_label.add_theme_color_override("font_color", Color(0.98, 0.74, 0.22))
	else:
		_ammo_label.add_theme_color_override("font_color", Color(0.96, 0.97, 0.99))

	if mag_ammo == 0 and reserve_ammo > 0:
		_reload_hint_label.text = "[R] RELOAD"
		_reload_hint_label.visible = true
	elif mag_ammo == 0 and reserve_ammo == 0:
		_reload_hint_label.text = "OUT OF AMMO"
		_reload_hint_label.visible = true
	elif mag_ammo <= 2 and reserve_ammo > 0:
		_reload_hint_label.text = "LOW AMMO [R]"
		_reload_hint_label.visible = true
	else:
		_reload_hint_label.visible = false


func update_grenades(current_count: int, max_count: int) -> void:
	if _grenade_label == null:
		return
	if max_count <= 0:
		_grenade_label.text = "FRAG [G]: 0 (Locked)"
		_grenade_label.add_theme_color_override("font_color", Color(0.48, 0.52, 0.58))
	else:
		_grenade_label.text = "FRAGS [G]: %d / %d" % [current_count, max_count]
		_grenade_label.add_theme_color_override("font_color", Color(0.98, 0.78, 0.30) if current_count > 0 else Color(0.55, 0.58, 0.62))


func update_reload_progress(is_reloading: bool, progress: float) -> void:
	_reload_bar.visible = is_reloading
	_reload_bar.value = progress * 100.0
	if is_reloading:
		_reload_hint_label.text = "RELOADING..."
		_reload_hint_label.visible = true


func update_wave_stats(wave_number: int, zombies_remaining: int, total_kills: int, headshots: int) -> void:
	_wave_label.text = "WAVE %d" % maxi(wave_number, 1)
	_remaining_label.text = "ZOMBIES LEFT: %d" % zombies_remaining
	_kills_label.text = "KILLS: %d   |   HEADSHOTS: %d" % [total_kills, headshots]


func show_banner(text: String, duration: float = 2.4, color: Color = Color(0.98, 0.84, 0.36)) -> void:
	_banner_label.text = text
	_banner_label.add_theme_color_override("font_color", color)
	_banner_label.modulate.a = 1.0
	_banner_label.visible = true
	_banner_timer = duration


func set_pause_visible(show_pause: bool) -> void:
	_pause_overlay.visible = show_pause
	if show_pause:
		_sync_settings_controls()
		_update_pause_context_buttons()
		set_interaction_prompt("")
	_update_reticle_visibility()


func set_game_over_visible(
	show_over: bool,
	wave_reached: int = 1,
	waves_cleared: int = 0,
	kills: int = 0,
	headshots: int = 0,
	scraps_earned: int = 0,
	total_scraps: int = 0
) -> void:
	_game_over_overlay.visible = show_over
	_update_reticle_visibility()
	if show_over:
		_summary_wave_label.text = "WAVE REACHED:  %d   (CLEARED: %d)" % [maxi(wave_reached, 1), maxi(waves_cleared, 0)]
		_summary_kills_label.text = "TOTAL KILLS:  %d" % kills
		var hs_pct: int = int(round(float(headshots) / float(maxi(kills, 1)) * 100.0)) if kills > 0 else 0
		_summary_headshots_label.text = "HEADSHOTS:  %d (%d%%)" % [headshots, hs_pct]
		_summary_scraps_label.text = "SKULL SCRAPS EARNED:  +%d   (BALANCE: %d)" % [scraps_earned, total_scraps]


func _update_reticle_visibility() -> void:
	var blocked: bool = _pause_overlay.visible or _game_over_overlay.visible or _modal_active
	_crosshair.visible = (_mode == HUDMode.COMBAT) and (not blocked)
	_hub_center_dot.visible = (_mode == HUDMode.HUB) and (not blocked)


func _update_pause_context_buttons() -> void:
	if _pause_title_label == null:
		return
	if _mode == HUDMode.HUB:
		_pause_title_label.text = "HUB MENU"
		_btn_return_hub_pause.visible = false
		_btn_debug_scraps_pause.visible = true
	else:
		_pause_title_label.text = "PAUSED"
		_btn_return_hub_pause.visible = true
		_btn_debug_scraps_pause.visible = false


func _sync_settings_controls() -> void:
	_sens_slider.set_value_no_signal(GameSettings.mouse_sensitivity)
	_sens_value_label.text = "%.2f" % GameSettings.mouse_sensitivity
	_audio_toggle.set_pressed_no_signal(GameSettings.master_audio_enabled)
	_audio_toggle.text = "ON" if GameSettings.master_audio_enabled else "MUTED"
	_volume_slider.set_value_no_signal(GameSettings.master_volume_linear * 100.0)
	_volume_value_label.text = "%d%%" % int(round(GameSettings.master_volume_linear * 100.0))


func _build_ui() -> void:
	_hud_root = Control.new()
	_hud_root.name = "HudRoot"
	_hud_root.set_anchors_preset(Control.PRESET_FULL_RECT)
	_hud_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_hud_root)

	# Fullscreen red damage vignette overlay
	_damage_vignette = ColorRect.new()
	_damage_vignette.name = "DamageVignette"
	_damage_vignette.set_anchors_preset(Control.PRESET_FULL_RECT)
	_damage_vignette.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_damage_vignette.color = Color(0.7, 0.04, 0.04, 0.0)
	_hud_root.add_child(_damage_vignette)

	# Combat HUD group
	_combat_group = Control.new()
	_combat_group.name = "CombatHudGroup"
	_combat_group.set_anchors_preset(Control.PRESET_FULL_RECT)
	_combat_group.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_hud_root.add_child(_combat_group)

	# Hub HUD group
	_hub_group = Control.new()
	_hub_group.name = "HubHudGroup"
	_hub_group.set_anchors_preset(Control.PRESET_FULL_RECT)
	_hub_group.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_hud_root.add_child(_hub_group)

	# Dynamic Crosshair + Hitmarkers (Combat)
	_crosshair = CrosshairOverlay.new()
	_crosshair.name = "CrosshairOverlay"
	_hud_root.add_child(_crosshair)

	# Subtle Center Reticle Dot (Hub)
	_hub_center_dot = ColorRect.new()
	_hub_center_dot.name = "HubCenterDot"
	_hub_center_dot.set_anchors_preset(Control.PRESET_CENTER)
	_hub_center_dot.offset_left = -2
	_hub_center_dot.offset_top = -2
	_hub_center_dot.offset_right = 2
	_hub_center_dot.offset_bottom = 2
	_hub_center_dot.color = Color(0.96, 0.96, 0.94, 0.72)
	_hub_center_dot.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_hud_root.add_child(_hub_center_dot)

	# Brief headshot popup near crosshair
	_headshot_toast = Label.new()
	_headshot_toast.name = "HeadshotToast"
	_headshot_toast.set_anchors_preset(Control.PRESET_CENTER)
	_headshot_toast.offset_left = -120
	_headshot_toast.offset_right = 120
	_headshot_toast.offset_top = 26
	_headshot_toast.offset_bottom = 54
	_headshot_toast.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_headshot_toast.add_theme_font_size_override("font_size", 16)
	_headshot_toast.add_theme_color_override("font_color", Color(1.0, 0.80, 0.25))
	_headshot_toast.add_theme_color_override("font_outline_color", Color(0.0, 0.0, 0.0, 0.85))
	_headshot_toast.add_theme_constant_override("outline_size", 4)
	_headshot_toast.visible = false
	_hud_root.add_child(_headshot_toast)

	# Centered Announcement Banner (shared)
	_banner_label = Label.new()
	_banner_label.name = "WaveBanner"
	_banner_label.set_anchors_preset(Control.PRESET_CENTER_TOP)
	_banner_label.offset_left = -360
	_banner_label.offset_right = 360
	_banner_label.offset_top = 86
	_banner_label.offset_bottom = 148
	_banner_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_banner_label.add_theme_font_size_override("font_size", 30)
	_banner_label.add_theme_color_override("font_outline_color", Color(0.0, 0.0, 0.0, 0.9))
	_banner_label.add_theme_constant_override("outline_size", 6)
	_banner_label.visible = false
	_hud_root.add_child(_banner_label)

	_build_hub_panels()
	_build_top_wave_panel()
	_build_bottom_health_panel()
	_build_bottom_ammo_panel()
	_build_pause_menu()
	_build_game_over_screen()


func _build_hub_panels() -> void:
	# Top-left: Safe Zone location card
	var hub_left := _create_hud_panel(Vector2.ZERO, Vector2(280, 68))
	hub_left.set_anchors_preset(Control.PRESET_TOP_LEFT)
	hub_left.offset_left = 24
	hub_left.offset_top = 20
	hub_left.offset_right = 314
	hub_left.offset_bottom = 88
	_hub_group.add_child(hub_left)

	var lbox := VBoxContainer.new()
	lbox.set_anchors_preset(Control.PRESET_FULL_RECT)
	lbox.offset_left = 14
	lbox.offset_top = 8
	lbox.offset_right = -14
	lbox.offset_bottom = -8
	hub_left.add_child(lbox)

	var zone_lbl := Label.new()
	zone_lbl.text = "SAFE ZONE — DEPOT HUB"
	zone_lbl.add_theme_font_size_override("font_size", 18)
	zone_lbl.add_theme_color_override("font_color", Color(0.42, 0.92, 0.72))
	lbox.add_child(zone_lbl)

	var sub_lbl := Label.new()
	sub_lbl.text = "Weapons Holstered  |  Visit Merchant or Bus"
	sub_lbl.add_theme_font_size_override("font_size", 12)
	sub_lbl.add_theme_color_override("font_color", Color(0.76, 0.80, 0.86))
	lbox.add_child(sub_lbl)

	# Top-right: Skull Scraps & Loadout summary card
	var hub_right := _create_hud_panel(Vector2.ZERO, Vector2(310, 68))
	hub_right.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	hub_right.offset_left = -334
	hub_right.offset_top = 20
	hub_right.offset_right = -24
	hub_right.offset_bottom = 88
	_hub_group.add_child(hub_right)

	var rbox := VBoxContainer.new()
	rbox.set_anchors_preset(Control.PRESET_FULL_RECT)
	rbox.offset_left = 14
	rbox.offset_top = 8
	rbox.offset_right = -14
	rbox.offset_bottom = -8
	hub_right.add_child(rbox)

	_hub_scraps_label = Label.new()
	_hub_scraps_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_hub_scraps_label.text = "SKULL SCRAPS: 0"
	_hub_scraps_label.add_theme_font_size_override("font_size", 20)
	_hub_scraps_label.add_theme_color_override("font_color", Color(1.0, 0.82, 0.30))
	rbox.add_child(_hub_scraps_label)

	_hub_loadout_label = Label.new()
	_hub_loadout_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_hub_loadout_label.text = "KESTREL 9MM  |  100 HP  |  0 FRAGS"
	_hub_loadout_label.add_theme_font_size_override("font_size", 12)
	_hub_loadout_label.add_theme_color_override("font_color", Color(0.80, 0.86, 0.92))
	rbox.add_child(_hub_loadout_label)

	# Bottom-left controls reminder
	var hints := _create_hud_panel(Vector2.ZERO, Vector2(430, 38))
	hints.set_anchors_preset(Control.PRESET_BOTTOM_LEFT)
	hints.offset_left = 24
	hints.offset_top = -60
	hints.offset_right = 468
	hints.offset_bottom = -22
	_hub_group.add_child(hints)

	var hint_lbl := Label.new()
	hint_lbl.set_anchors_preset(Control.PRESET_FULL_RECT)
	hint_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	hint_lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	hint_lbl.text = "[WASD] Move   |   [E] Interact   |   [ESC] Menu & Save Data"
	hint_lbl.add_theme_font_size_override("font_size", 13)
	hint_lbl.add_theme_color_override("font_color", Color(0.82, 0.86, 0.92))
	hints.add_child(hint_lbl)

	# Bottom-center interaction prompt pill
	_interact_prompt_panel = PanelContainer.new()
	_interact_prompt_panel.name = "InteractPrompt"
	_interact_prompt_panel.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	_interact_prompt_panel.offset_left = -220
	_interact_prompt_panel.offset_right = 220
	_interact_prompt_panel.offset_top = -126
	_interact_prompt_panel.offset_bottom = -78
	_interact_prompt_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var p_style := StyleBoxFlat.new()
	p_style.bg_color = Color(0.06, 0.08, 0.11, 0.88)
	p_style.border_color = Color(0.98, 0.80, 0.30, 0.92)
	p_style.set_border_width_all(2)
	p_style.set_corner_radius_all(8)
	p_style.content_margin_left = 18
	p_style.content_margin_right = 18
	p_style.content_margin_top = 8
	p_style.content_margin_bottom = 8
	_interact_prompt_panel.add_theme_stylebox_override("panel", p_style)
	_interact_prompt_panel.visible = false
	_hub_group.add_child(_interact_prompt_panel)

	_interact_prompt_label = Label.new()
	_interact_prompt_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_interact_prompt_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_interact_prompt_label.text = "[E] Interact"
	_interact_prompt_label.add_theme_font_size_override("font_size", 20)
	_interact_prompt_label.add_theme_color_override("font_color", Color(1.0, 0.92, 0.62))
	_interact_prompt_panel.add_child(_interact_prompt_label)


func _build_top_wave_panel() -> void:
	# Top-left: Wave number + zombies remaining
	var top_left := _create_hud_panel(Vector2(24, 20), Vector2(250, 74))
	top_left.set_anchors_preset(Control.PRESET_TOP_LEFT)
	top_left.offset_left = 24
	top_left.offset_top = 20
	top_left.offset_right = 280
	top_left.offset_bottom = 96
	_combat_group.add_child(top_left)

	var vbox := VBoxContainer.new()
	vbox.set_anchors_preset(Control.PRESET_FULL_RECT)
	vbox.offset_left = 14
	vbox.offset_top = 8
	vbox.offset_right = -14
	vbox.offset_bottom = -8
	top_left.add_child(vbox)

	_wave_label = Label.new()
	_wave_label.text = "WAVE 1"
	_wave_label.add_theme_font_size_override("font_size", 26)
	_wave_label.add_theme_color_override("font_color", Color(0.95, 0.30, 0.22))
	vbox.add_child(_wave_label)

	_remaining_label = Label.new()
	_remaining_label.text = "ZOMBIES LEFT: 0"
	_remaining_label.add_theme_font_size_override("font_size", 15)
	_remaining_label.add_theme_color_override("font_color", Color(0.86, 0.89, 0.94))
	vbox.add_child(_remaining_label)

	# Top-right: Kills & Headshots
	var top_right := _create_hud_panel(Vector2.ZERO, Vector2(280, 46))
	top_right.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	top_right.offset_left = -310
	top_right.offset_top = 20
	top_right.offset_right = -24
	top_right.offset_bottom = 66
	_combat_group.add_child(top_right)

	_kills_label = Label.new()
	_kills_label.set_anchors_preset(Control.PRESET_FULL_RECT)
	_kills_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_kills_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_kills_label.text = "KILLS: 0   |   HEADSHOTS: 0"
	_kills_label.add_theme_font_size_override("font_size", 15)
	_kills_label.add_theme_color_override("font_color", Color(0.92, 0.94, 0.98))
	top_right.add_child(_kills_label)


func _build_bottom_health_panel() -> void:
	var panel := _create_hud_panel(Vector2.ZERO, Vector2(280, 74))
	panel.set_anchors_preset(Control.PRESET_BOTTOM_LEFT)
	panel.offset_left = 24
	panel.offset_top = -98
	panel.offset_right = 304
	panel.offset_bottom = -24
	_combat_group.add_child(panel)

	var vbox := VBoxContainer.new()
	vbox.set_anchors_preset(Control.PRESET_FULL_RECT)
	vbox.offset_left = 14
	vbox.offset_top = 10
	vbox.offset_right = -14
	vbox.offset_bottom = -10
	vbox.add_theme_constant_override("separation", 6)
	panel.add_child(vbox)

	_health_label = Label.new()
	_health_label.text = "100 / 100 HP"
	_health_label.add_theme_font_size_override("font_size", 16)
	_health_label.add_theme_color_override("font_color", Color(0.92, 0.95, 0.98))
	vbox.add_child(_health_label)

	_health_bar = ProgressBar.new()
	_health_bar.min_value = 0.0
	_health_bar.max_value = 100.0
	_health_bar.value = 100.0
	_health_bar.show_percentage = false
	_health_bar.custom_minimum_size = Vector2(0, 20)

	var bg_style := StyleBoxFlat.new()
	bg_style.bg_color = Color(0.10, 0.12, 0.15, 0.95)
	bg_style.set_corner_radius_all(4)
	_health_bar.add_theme_stylebox_override("background", bg_style)

	_health_fill_style = StyleBoxFlat.new()
	_health_fill_style.bg_color = Color(0.20, 0.78, 0.42)
	_health_fill_style.set_corner_radius_all(4)
	_health_bar.add_theme_stylebox_override("fill", _health_fill_style)
	vbox.add_child(_health_bar)


func _build_bottom_ammo_panel() -> void:
	var panel := _create_hud_panel(Vector2.ZERO, Vector2(276, 114))
	panel.set_anchors_preset(Control.PRESET_BOTTOM_RIGHT)
	panel.offset_left = -300
	panel.offset_top = -136
	panel.offset_right = -24
	panel.offset_bottom = -22
	_combat_group.add_child(panel)

	var vbox := VBoxContainer.new()
	vbox.set_anchors_preset(Control.PRESET_FULL_RECT)
	vbox.offset_left = 14
	vbox.offset_top = 8
	vbox.offset_right = -14
	vbox.offset_bottom = -8
	vbox.add_theme_constant_override("separation", 2)
	panel.add_child(vbox)

	_weapon_name_label = Label.new()
	_weapon_name_label.text = "KESTREL 9MM"
	_weapon_name_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_weapon_name_label.add_theme_font_size_override("font_size", 13)
	_weapon_name_label.add_theme_color_override("font_color", Color(0.70, 0.76, 0.84))
	vbox.add_child(_weapon_name_label)

	_ammo_label = Label.new()
	_ammo_label.text = "12 / 96"
	_ammo_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_ammo_label.add_theme_font_size_override("font_size", 30)
	_ammo_label.add_theme_color_override("font_color", Color(0.96, 0.97, 0.99))
	vbox.add_child(_ammo_label)

	_grenade_label = Label.new()
	_grenade_label.text = "FRAG [G]: 0 (Locked)"
	_grenade_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_grenade_label.add_theme_font_size_override("font_size", 13)
	_grenade_label.add_theme_color_override("font_color", Color(0.55, 0.60, 0.66))
	vbox.add_child(_grenade_label)

	_reload_bar = ProgressBar.new()
	_reload_bar.min_value = 0.0
	_reload_bar.max_value = 100.0
	_reload_bar.show_percentage = false
	_reload_bar.custom_minimum_size = Vector2(0, 6)
	_reload_bar.visible = false
	var r_fill := StyleBoxFlat.new()
	r_fill.bg_color = Color(0.95, 0.74, 0.22)
	_reload_bar.add_theme_stylebox_override("fill", r_fill)
	vbox.add_child(_reload_bar)

	_reload_hint_label = Label.new()
	_reload_hint_label.text = ""
	_reload_hint_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_reload_hint_label.add_theme_font_size_override("font_size", 12)
	_reload_hint_label.add_theme_color_override("font_color", Color(0.98, 0.74, 0.22))
	_reload_hint_label.visible = false
	vbox.add_child(_reload_hint_label)


func _build_pause_menu() -> void:
	_pause_overlay = ColorRect.new()
	_pause_overlay.name = "PauseOverlay"
	_pause_overlay.set_anchors_preset(Control.PRESET_FULL_RECT)
	_pause_overlay.color = Color(0.04, 0.06, 0.09, 0.78)
	add_child(_pause_overlay)

	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	_pause_overlay.add_child(center)

	var card := _create_modal_card(Vector2(440, 460))
	center.add_child(card)

	var vbox := VBoxContainer.new()
	vbox.set_anchors_preset(Control.PRESET_FULL_RECT)
	vbox.offset_left = 26
	vbox.offset_top = 22
	vbox.offset_right = -26
	vbox.offset_bottom = -22
	vbox.add_theme_constant_override("separation", 12)
	card.add_child(vbox)

	_pause_title_label = Label.new()
	_pause_title_label.text = "PAUSED"
	_pause_title_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_pause_title_label.add_theme_font_size_override("font_size", 28)
	_pause_title_label.add_theme_color_override("font_color", Color(0.96, 0.97, 0.99))
	vbox.add_child(_pause_title_label)

	# Sensitivity slider row
	var sens_header := HBoxContainer.new()
	vbox.add_child(sens_header)
	var sens_lbl := Label.new()
	sens_lbl.text = "Mouse Sensitivity"
	sens_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sens_header.add_child(sens_lbl)
	_sens_value_label = Label.new()
	_sens_value_label.text = "%.2f" % GameSettings.mouse_sensitivity
	sens_header.add_child(_sens_value_label)

	_sens_slider = HSlider.new()
	_sens_slider.min_value = GameSettings.MIN_SENSITIVITY
	_sens_slider.max_value = GameSettings.MAX_SENSITIVITY
	_sens_slider.step = 0.01
	_sens_slider.value = GameSettings.mouse_sensitivity
	_sens_slider.value_changed.connect(_on_sensitivity_changed)
	vbox.add_child(_sens_slider)

	# Master Audio toggle row
	var audio_row := HBoxContainer.new()
	vbox.add_child(audio_row)
	var audio_lbl := Label.new()
	audio_lbl.text = "Master Audio"
	audio_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	audio_row.add_child(audio_lbl)
	_audio_toggle = CheckButton.new()
	_audio_toggle.button_pressed = GameSettings.master_audio_enabled
	_audio_toggle.text = "ON"
	_audio_toggle.toggled.connect(_on_audio_toggled)
	audio_row.add_child(_audio_toggle)

	# Master Volume slider row
	var vol_header := HBoxContainer.new()
	vbox.add_child(vol_header)
	var vol_lbl := Label.new()
	vol_lbl.text = "Master Volume"
	vol_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	vol_header.add_child(vol_lbl)
	_volume_value_label = Label.new()
	_volume_value_label.text = "85%"
	vol_header.add_child(_volume_value_label)

	_volume_slider = HSlider.new()
	_volume_slider.min_value = 0.0
	_volume_slider.max_value = 100.0
	_volume_slider.step = 1.0
	_volume_slider.value = GameSettings.master_volume_linear * 100.0
	_volume_slider.value_changed.connect(_on_volume_changed)
	vbox.add_child(_volume_slider)

	# Action buttons
	var btn_resume := _create_action_button("RESUME", Color(0.18, 0.56, 0.34))
	btn_resume.pressed.connect(func() -> void: resume_requested.emit())
	vbox.add_child(btn_resume)

	var btn_save_data := _create_action_button("SAVE DATA (EXPORT / IMPORT)", Color(0.20, 0.44, 0.60))
	btn_save_data.pressed.connect(func() -> void: save_data_requested.emit())
	vbox.add_child(btn_save_data)

	_btn_return_hub_pause = _create_action_button("RETURN TO HUB", Color(0.46, 0.36, 0.18))
	_btn_return_hub_pause.pressed.connect(func() -> void: return_to_hub_requested.emit())
	vbox.add_child(_btn_return_hub_pause)

	_btn_debug_scraps_pause = _create_action_button("[DEBUG] +500 SKULL SCRAPS", Color(0.42, 0.32, 0.16))
	_btn_debug_scraps_pause.pressed.connect(func() -> void: debug_add_scraps_requested.emit())
	vbox.add_child(_btn_debug_scraps_pause)

	var btn_quit := _create_action_button("QUIT TO DESKTOP", Color(0.56, 0.18, 0.18))
	btn_quit.pressed.connect(func() -> void: quit_requested.emit())
	vbox.add_child(btn_quit)


func _build_game_over_screen() -> void:
	_game_over_overlay = ColorRect.new()
	_game_over_overlay.name = "GameOverOverlay"
	_game_over_overlay.set_anchors_preset(Control.PRESET_FULL_RECT)
	_game_over_overlay.color = Color(0.16, 0.03, 0.03, 0.86)
	add_child(_game_over_overlay)

	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	_game_over_overlay.add_child(center)

	var card := _create_modal_card(Vector2(500, 390))
	center.add_child(card)

	var vbox := VBoxContainer.new()
	vbox.set_anchors_preset(Control.PRESET_FULL_RECT)
	vbox.offset_left = 28
	vbox.offset_top = 24
	vbox.offset_right = -28
	vbox.offset_bottom = -24
	vbox.add_theme_constant_override("separation", 12)
	card.add_child(vbox)

	var title := Label.new()
	title.text = "YOU WERE OVERRUN"
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.add_theme_font_size_override("font_size", 32)
	title.add_theme_color_override("font_color", Color(0.98, 0.28, 0.22))
	vbox.add_child(title)

	_summary_wave_label = Label.new()
	_summary_wave_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_summary_wave_label.add_theme_font_size_override("font_size", 19)
	vbox.add_child(_summary_wave_label)

	_summary_kills_label = Label.new()
	_summary_kills_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_summary_kills_label.add_theme_font_size_override("font_size", 18)
	vbox.add_child(_summary_kills_label)

	_summary_headshots_label = Label.new()
	_summary_headshots_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_summary_headshots_label.add_theme_font_size_override("font_size", 18)
	_summary_headshots_label.add_theme_color_override("font_color", Color(0.92, 0.86, 0.68))
	vbox.add_child(_summary_headshots_label)

	_summary_scraps_label = Label.new()
	_summary_scraps_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_summary_scraps_label.add_theme_font_size_override("font_size", 20)
	_summary_scraps_label.add_theme_color_override("font_color", Color(1.0, 0.82, 0.26))
	vbox.add_child(_summary_scraps_label)

	var spacer := Control.new()
	spacer.custom_minimum_size = Vector2(0, 6)
	vbox.add_child(spacer)

	var btn_return_hub := _create_action_button("RETURN TO HUB", Color(0.20, 0.62, 0.36))
	btn_return_hub.pressed.connect(func() -> void: return_to_hub_requested.emit())
	vbox.add_child(btn_return_hub)

	var btn_quit := _create_action_button("QUIT TO DESKTOP", Color(0.56, 0.18, 0.18))
	btn_quit.pressed.connect(func() -> void: quit_requested.emit())
	vbox.add_child(btn_quit)


func _create_hud_panel(pos: Vector2, min_sz: Vector2) -> Panel:
	var panel := Panel.new()
	panel.position = pos
	panel.custom_minimum_size = min_sz
	panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.07, 0.09, 0.12, 0.74)
	style.border_color = Color(0.32, 0.38, 0.46, 0.55)
	style.set_border_width_all(1)
	style.set_corner_radius_all(6)
	panel.add_theme_stylebox_override("panel", style)
	return panel


func _create_modal_card(min_sz: Vector2) -> Panel:
	var card := Panel.new()
	card.custom_minimum_size = min_sz
	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.09, 0.11, 0.14, 0.96)
	style.border_color = Color(0.45, 0.52, 0.62, 0.75)
	style.set_border_width_all(2)
	style.set_corner_radius_all(10)
	card.add_theme_stylebox_override("panel", style)
	return card


func _create_action_button(label_text: String, bg_color: Color) -> Button:
	var btn := Button.new()
	btn.text = label_text
	btn.custom_minimum_size = Vector2(0, 40)
	btn.add_theme_font_size_override("font_size", 15)

	var normal := StyleBoxFlat.new()
	normal.bg_color = bg_color
	normal.set_corner_radius_all(6)
	btn.add_theme_stylebox_override("normal", normal)

	var hover := StyleBoxFlat.new()
	hover.bg_color = bg_color.lightened(0.14)
	hover.set_corner_radius_all(6)
	btn.add_theme_stylebox_override("hover", hover)

	var pressed := StyleBoxFlat.new()
	pressed.bg_color = bg_color.darkened(0.15)
	pressed.set_corner_radius_all(6)
	btn.add_theme_stylebox_override("pressed", pressed)

	return btn


func _on_sensitivity_changed(value: float) -> void:
	GameSettings.set_mouse_sensitivity(value)
	_sens_value_label.text = "%.2f" % value


func _on_audio_toggled(enabled: bool) -> void:
	GameSettings.set_master_audio_enabled(enabled)
	_audio_toggle.text = "ON" if enabled else "MUTED"


func _on_volume_changed(value: float) -> void:
	GameSettings.set_master_volume_linear(value / 100.0)
	_volume_value_label.text = "%d%%" % int(round(value))
