class_name GameHUD
extends CanvasLayer

## Programmatic Milestone 3 HUD, Hub Overlay, Deployment Transition Screen,
## 3D-Projected Extraction Waypoints, Dynamic Threat Meter, Extraction Hold Bar,
## Interaction Prompts, Pause Menu, and Victory/Failure Debrief Screen.
## Built entirely in GDScript with zero external UI assets.

signal resume_requested()
signal multiplayer_lobby_requested()
signal save_data_requested()
signal return_to_hub_requested()
signal debug_add_scraps_requested()
signal debug_add_points_requested()
signal debug_summon_bus_requested()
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
var _nuke_flash_rect: ColorRect
var _headshot_toast: Label

# Combat HUD controls
var _health_bar: ProgressBar
var _health_fill_style: StyleBoxFlat
var _health_label: Label
var _points_label: Label
var _points_popup_container: Control
var _displayed_points: float = 500.0
var _target_points: int = 500

var _weapon_name_label: Label
var _ammo_label: Label
var _weapon_slots_label: Label
var _grenade_label: Label
var _reload_bar: ProgressBar
var _reload_hint_label: Label

var _wave_label: Label
var _objective_label: Label
var _threat_label: Label
var _threat_bar: ProgressBar
var _threat_fill_style: StyleBoxFlat
var _kills_label: Label
var _backpack_label: Label
var _seed_label: Label
var _banner_label: Label

# Active Perk / Power-Up Buff HUD (Insta-Kill timer)
var _perk_status_panel: PanelContainer
var _perk_status_label: Label
var _perk_status_bar: ProgressBar
var _perk_status_style: StyleBoxFlat

# Extraction HUD controls (3D waypoints + interior hold progress)
var _bus_waypoint_panel: PanelContainer
var _bus_waypoint_label: Label
var _beacon_waypoint_panel: PanelContainer
var _beacon_waypoint_label: Label
var _extraction_hold_panel: PanelContainer
var _extraction_hold_label: Label
var _extraction_hold_bar: ProgressBar

# Milestone 5 Downed, Revive & Multiplayer Squad HUD controls
var _downed_panel: PanelContainer
var _downed_label: Label
var _downed_bar: ProgressBar
var _revive_panel: PanelContainer
var _revive_label: Label
var _revive_bar: ProgressBar
var _downed_waypoint_panel: PanelContainer
var _downed_waypoint_label: Label
var _squad_panel: PanelContainer
var _squad_label: Label

# Hub HUD controls
var _hub_scraps_label: Label
var _hub_loadout_label: Label
var _interact_prompt_panel: PanelContainer
var _interact_prompt_label: Label

# Deployment transition overlay
var _deploy_overlay: ColorRect
var _deploy_title_label: Label
var _deploy_sector_label: Label
var _deploy_loadout_label: Label
var _deploy_status_label: Label

# Pause menu controls
var _pause_overlay: ColorRect
var _pause_title_label: Label
var _sens_slider: HSlider
var _sens_value_label: Label
var _audio_toggle: CheckButton
var _volume_slider: HSlider
var _volume_value_label: Label
var _dmg_numbers_toggle: CheckButton
var _btn_multiplayer_lobby: Button
var _btn_return_hub_pause: Button
var _btn_debug_scraps_pause: Button
var _btn_debug_points_pause: Button
var _btn_debug_bus_pause: Button

# Run Debrief / Game Over controls
var _game_over_overlay: ColorRect
var _debrief_title_label: Label
var _summary_sector_label: Label
var _summary_time_label: Label
var _summary_kills_label: Label
var _summary_headshots_label: Label
var _summary_scraps_label: Label
var _summary_balance_label: Label

# Milestone 6 combat polish: edge vignette shader, heartbeat audio cue, acid tint, floating damage numbers
const LOW_HEALTH_THRESHOLD: float = 0.30
const MAX_FLOATING_DAMAGE_NUMBERS: int = 24

var _vignette_material: ShaderMaterial
var _damage_numbers_container: Control
var _damage_flash_alpha: float = 0.0
var _nuke_flash_alpha: float = 0.0
var _low_health_ratio: float = 1.0
var _acid_hazard_blend: float = 0.0
var _acid_hazard_active: bool = false
var _heartbeat_timer: float = 0.0
var _banner_timer: float = 0.0
var _headshot_toast_timer: float = 0.0
var _insta_kill_active: bool = false
var _insta_kill_remaining: float = 0.0


func _ready() -> void:
	layer = 10
	process_mode = Node.PROCESS_MODE_ALWAYS
	_build_ui()
	set_pause_visible(false)
	set_run_debrief_visible(false)
	hide_deploy_transition()
	set_mode(HUDMode.HUB)
	MetaProgression.progression_changed.connect(refresh_hub_profile)
	refresh_hub_profile()


func _process(delta: float) -> void:
	if _mode == HUDMode.COMBAT:
		if _damage_flash_alpha > 0.0:
			_damage_flash_alpha = maxf(0.0, _damage_flash_alpha - delta * 2.4)

		var acid_target: float = 1.0 if _acid_hazard_active else 0.0
		_acid_hazard_blend = lerpf(_acid_hazard_blend, acid_target, minf(delta * 7.5, 1.0))

		var low_hp_edge: float = 0.0
		var low_hp_desat: float = 0.0
		var paused_or_over: bool = _pause_overlay.visible or _game_over_overlay.visible or _deploy_overlay.visible
		if _low_health_ratio > 0.0 and _low_health_ratio < LOW_HEALTH_THRESHOLD:
			var severity: float = clampf(1.0 - (_low_health_ratio / LOW_HEALTH_THRESHOLD), 0.0, 1.0)
			# Double-beat organic heartbeat curve synchronized with heartbeat SFX
			var beat_period: float = lerpf(0.96, 0.56, severity)
			var beat_u: float = fmod(Time.get_ticks_msec() * 0.001, beat_period) / beat_period
			var lub: float = exp(-pow((beat_u - 0.14) / 0.08, 2.0))
			var dub: float = exp(-pow((beat_u - 0.34) / 0.09, 2.0)) * 0.72
			var pulse: float = maxf(lub, dub)
			low_hp_edge = (0.34 + 0.44 * severity) + pulse * (0.20 + 0.18 * severity)
			low_hp_desat = severity * 0.34

			if not paused_or_over:
				_heartbeat_timer -= delta
				if _heartbeat_timer <= 0.0:
					_heartbeat_timer = beat_period
					AudioManager.play_heartbeat()
		else:
			_heartbeat_timer = 0.0

		var total_red: float = clampf(_damage_flash_alpha * 1.15 + low_hp_edge, 0.0, 0.95)
		_apply_vignette_shader_params(total_red, low_hp_desat, _acid_hazard_blend * 0.42)

		if _nuke_flash_alpha > 0.0 and _nuke_flash_rect != null:
			_nuke_flash_alpha = maxf(0.0, _nuke_flash_alpha - delta * 0.85)
			_nuke_flash_rect.color = Color(0.86, 1.0, 0.88, clampf(_nuke_flash_alpha, 0.0, 0.88))

		if _insta_kill_active and _perk_status_panel != null and _perk_status_panel.visible:
			if _insta_kill_remaining <= 5.0:
				var blink: float = 0.45 + 0.55 * absf(sin(Time.get_ticks_msec() * 0.015))
				_perk_status_panel.modulate.a = blink
			else:
				_perk_status_panel.modulate.a = 1.0

		# Smooth rolling points counter animation
		if _points_label != null and not is_equal_approx(_displayed_points, float(_target_points)):
			var diff: float = float(_target_points) - _displayed_points
			var roll_step: float = maxf(absf(diff) * 11.0, 260.0) * delta
			_displayed_points = move_toward(_displayed_points, float(_target_points), roll_step)
			_points_label.text = "%d PTS" % int(round(_displayed_points))
	else:
		_damage_flash_alpha = 0.0
		_acid_hazard_active = false
		_acid_hazard_blend = 0.0
		_heartbeat_timer = 0.0
		_apply_vignette_shader_params(0.0, 0.0, 0.0)
		_nuke_flash_alpha = 0.0
		if _nuke_flash_rect != null:
			_nuke_flash_rect.color = Color(0.86, 1.0, 0.88, 0.0)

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


func _apply_vignette_shader_params(red_strength: float, desat_strength: float, acid_strength: float) -> void:
	if _vignette_material != null:
		_vignette_material.set_shader_parameter("red_strength", red_strength)
		_vignette_material.set_shader_parameter("desat_strength", desat_strength)
		_vignette_material.set_shader_parameter("acid_strength", acid_strength)
		_damage_vignette.visible = (red_strength > 0.005 or desat_strength > 0.005 or acid_strength > 0.005)
	elif _damage_vignette != null:
		_damage_vignette.color = Color(0.72, 0.04, 0.04, clampf(red_strength * 0.45, 0.0, 0.55))


func set_acid_hazard_active(active: bool) -> void:
	_acid_hazard_active = active


func set_mode(new_mode: HUDMode) -> void:
	_mode = new_mode
	_combat_group.visible = (_mode == HUDMode.COMBAT)
	_hub_group.visible = (_mode == HUDMode.HUB)
	if _mode == HUDMode.HUB:
		_low_health_ratio = 1.0
		_damage_flash_alpha = 0.0
		_acid_hazard_active = false
		_acid_hazard_blend = 0.0
		_heartbeat_timer = 0.0
		_nuke_flash_alpha = 0.0
		_apply_vignette_shader_params(0.0, 0.0, 0.0)
		if _nuke_flash_rect != null:
			_nuke_flash_rect.color = Color(0.86, 1.0, 0.88, 0.0)
		if _perk_status_panel != null:
			_perk_status_panel.visible = false
		if _damage_numbers_container != null:
			for child in _damage_numbers_container.get_children():
				child.queue_free()
		_headshot_toast.visible = false
		_bus_waypoint_panel.visible = false
		_beacon_waypoint_panel.visible = false
		_extraction_hold_panel.visible = false
		if _downed_panel != null:
			_downed_panel.visible = false
		if _revive_panel != null:
			_revive_panel.visible = false
		if _downed_waypoint_panel != null:
			_downed_waypoint_panel.visible = false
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


func show_deploy_transition(sector_name: String, seed_value: int, loadout_summary: String, status_text: String, alpha: float = 1.0) -> void:
	_deploy_overlay.visible = true
	_deploy_overlay.modulate.a = clampf(alpha, 0.0, 1.0)
	_deploy_sector_label.text = "%s   |   SEED #%d" % [sector_name, seed_value]
	_deploy_loadout_label.text = "ACTIVE LOADOUT:  %s" % loadout_summary
	_deploy_status_label.text = status_text
	_update_reticle_visibility()


func update_deploy_transition_alpha(alpha: float, status_text: String = "") -> void:
	if _deploy_overlay == null:
		return
	_deploy_overlay.modulate.a = clampf(alpha, 0.0, 1.0)
	if not status_text.is_empty():
		_deploy_status_label.text = status_text


func hide_deploy_transition() -> void:
	if _deploy_overlay != null:
		_deploy_overlay.visible = false
		_deploy_overlay.modulate.a = 0.0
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
	var blocked: bool = _modal_active or _pause_overlay.visible or _game_over_overlay.visible or _deploy_overlay.visible
	var show_prompt: bool = (not prompt_text.is_empty()) and (not blocked)
	_interact_prompt_panel.visible = show_prompt
	if show_prompt:
		_interact_prompt_label.text = prompt_text


func update_crosshair(spread: float, is_reloading: bool) -> void:
	_crosshair.spread_pixels = spread
	_crosshair.is_reloading = is_reloading


func show_hitmarker(is_headshot: bool, is_kill: bool, is_armor: bool = false) -> void:
	_crosshair.trigger_hitmarker(is_headshot, is_kill, is_armor)
	if is_headshot:
		_headshot_toast.text = "HEADSHOT KILL!" if is_kill else "HEADSHOT!"
		_headshot_toast.add_theme_color_override("font_color", Color(1.0, 0.80, 0.25))
		_headshot_toast.visible = true
		_headshot_toast.modulate.a = 1.0
		_headshot_toast_timer = 0.55
	elif is_armor:
		_headshot_toast.text = "ARMORED"
		_headshot_toast.add_theme_color_override("font_color", Color(0.62, 0.84, 1.0))
		_headshot_toast.visible = true
		_headshot_toast.modulate.a = 0.95
		_headshot_toast_timer = 0.35


func spawn_damage_number(
	camera: Camera3D,
	world_pos: Vector3,
	damage_amount: float,
	is_headshot: bool = false,
	is_armor: bool = false,
	is_kill: bool = false
) -> void:
	if not GameSettings.show_damage_numbers or DisplayServer.get_name() == "headless":
		return
	if _mode != HUDMode.COMBAT or _damage_numbers_container == null or not is_inside_tree():
		return
	var dmg_int: int = int(round(damage_amount))
	if dmg_int <= 0:
		return

	# Keep floating damage popups bounded for clean readability under rapid SMG/shotgun fire
	while _damage_numbers_container.get_child_count() >= MAX_FLOATING_DAMAGE_NUMBERS:
		var oldest: Node = _damage_numbers_container.get_child(0)
		oldest.queue_free()
		_damage_numbers_container.remove_child(oldest)

	var vp_size: Vector2 = get_viewport().get_visible_rect().size
	var screen_pos: Vector2 = vp_size * 0.5 + Vector2(randf_range(-28.0, 28.0), randf_range(-26.0, -10.0))
	if camera != null and is_instance_valid(camera) and world_pos != Vector3.ZERO:
		var local_p: Vector3 = camera.to_local(world_pos)
		if local_p.z < -0.05:
			var projected: Vector2 = camera.unproject_position(world_pos)
			if projected.x >= 20.0 and projected.x <= vp_size.x - 20.0 and projected.y >= 20.0 and projected.y <= vp_size.y - 20.0:
				screen_pos = projected + Vector2(randf_range(-16.0, 16.0), randf_range(-18.0, -6.0))

	var lbl := Label.new()
	lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	lbl.text = "%d!" % dmg_int if is_headshot else ("%d" % dmg_int)
	var font_sz: int = 23 if (is_headshot and is_kill) else (20 if is_headshot else (15 if is_armor else 17))
	lbl.add_theme_font_size_override("font_size", font_sz)
	lbl.add_theme_color_override("font_outline_color", Color(0.0, 0.0, 0.0, 0.92))
	lbl.add_theme_constant_override("outline_size", 4)

	var col: Color
	if is_headshot:
		col = Color(1.0, 0.84, 0.22) if not is_kill else Color(1.0, 0.40, 0.16)
	elif is_armor:
		col = Color(0.62, 0.82, 1.0)
	elif is_kill:
		col = Color(1.0, 0.92, 0.58)
	else:
		col = Color(0.96, 0.97, 0.99)
	lbl.add_theme_color_override("font_color", col)
	lbl.position = screen_pos - Vector2(18.0, 12.0)
	lbl.scale = Vector2(1.28, 1.28) if is_headshot else Vector2(1.12, 1.12)
	_damage_numbers_container.add_child(lbl)

	var drift_x: float = randf_range(-20.0, 20.0)
	var rise_y: float = -54.0 if is_headshot else -40.0
	var tween: Tween = lbl.create_tween()
	tween.set_parallel(true)
	tween.tween_property(lbl, "position", lbl.position + Vector2(drift_x, rise_y), 0.62).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	tween.tween_property(lbl, "scale", Vector2.ONE, 0.16).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	tween.tween_property(lbl, "modulate:a", 0.0, 0.44).set_delay(0.18)
	tween.chain().tween_callback(lbl.queue_free)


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


func flash_nuke() -> void:
	_nuke_flash_alpha = 0.85
	if _nuke_flash_rect != null:
		_nuke_flash_rect.color = Color(0.86, 1.0, 0.88, _nuke_flash_alpha)


func update_points(new_total: int, delta_amount: int, reason: String = "") -> void:
	_target_points = new_total
	if reason == "RESET" or reason == "HUB":
		_displayed_points = float(new_total)
		if _points_label != null:
			_points_label.text = "%d PTS" % new_total
		return

	if delta_amount != 0 and _mode == HUDMode.COMBAT:
		_spawn_points_popup(delta_amount, reason)


func _spawn_points_popup(delta_amount: int, reason: String) -> void:
	if _points_popup_container == null or not is_inside_tree():
		return

	var lbl := Label.new()
	var prefix: String = "+" if delta_amount > 0 else ""
	var suffix: String = ""
	if delta_amount > 0 and (reason == "HEADSHOT" or reason == "MELEE"):
		suffix = " %s" % reason
	lbl.text = "%s%d%s" % [prefix, delta_amount, suffix]
	lbl.add_theme_font_size_override("font_size", 20 if abs(delta_amount) >= 100 else 16)
	lbl.add_theme_color_override("font_outline_color", Color(0.0, 0.0, 0.0, 0.90))
	lbl.add_theme_constant_override("outline_size", 4)

	var col: Color
	if delta_amount < 0:
		col = Color(1.0, 0.34, 0.28)
	elif reason == "MELEE":
		col = Color(0.42, 1.0, 0.62)
	elif reason == "HEADSHOT":
		col = Color(1.0, 0.86, 0.26)
	else:
		col = Color(0.98, 0.92, 0.56)
	lbl.add_theme_color_override("font_color", col)
	lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE

	var start_x: float = randf_range(0.0, 32.0)
	var start_y: float = randf_range(-6.0, 6.0)
	lbl.position = Vector2(start_x, start_y)
	_points_popup_container.add_child(lbl)

	var end_y: float = start_y - 44.0 if delta_amount > 0 else start_y + 34.0
	var tween: Tween = lbl.create_tween()
	tween.set_parallel(true)
	tween.tween_property(lbl, "position", Vector2(start_x + 18.0, end_y), 0.85).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	tween.tween_property(lbl, "modulate:a", 0.0, 0.85).set_delay(0.12)
	tween.chain().tween_callback(lbl.queue_free)


func update_weapon_info(
	weapon_name: String,
	mag_ammo: int,
	reserve_ammo: int,
	pap_tier: int = 0,
	elemental_mod: StringName = &""
) -> void:
	_weapon_name_label.text = weapon_name
	if pap_tier > 0:
		var accent: Color = WeaponBase.get_elemental_color(elemental_mod) if elemental_mod != &"" else Color(1.0, 0.44, 0.96)
		_weapon_name_label.add_theme_color_override("font_color", accent)
	else:
		_weapon_name_label.add_theme_color_override("font_color", Color(0.76, 0.82, 0.90))

	if mag_ammo < 0:
		_ammo_label.text = "-- / --"
		_ammo_label.add_theme_color_override("font_color", Color(0.76, 0.62, 0.94))
		_reload_bar.visible = false
		_reload_hint_label.text = "WEAPON IN PACK-A-PUNCH"
		_reload_hint_label.visible = true
		return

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


func update_weapon_slots(slots_summary: Array, active_slot: int) -> void:
	if _weapon_slots_label == null:
		return
	if slots_summary.is_empty():
		_weapon_slots_label.text = "[1] EMPTY   |   [V] MELEE"
		return
	var parts: Array[String] = []
	for i in range(slots_summary.size()):
		var entry: Dictionary = slots_summary[i]
		var wname: String = String(entry.get("name", "GUN"))
		if wname.length() > 16:
			wname = wname.substr(0, 15) + "."
		if i == active_slot:
			parts.append("[%d] >%s<" % [i + 1, wname])
		else:
			parts.append("[%d] %s" % [i + 1, wname])
	_weapon_slots_label.text = "  |  ".join(parts)


func update_grenades(current_count: int, max_count: int) -> void:
	if _grenade_label == null:
		return
	if max_count <= 0:
		_grenade_label.text = "[V] MELEE  |  FRAG [G]: 0 (Locked)"
		_grenade_label.add_theme_color_override("font_color", Color(0.56, 0.62, 0.68))
	else:
		_grenade_label.text = "[V] MELEE  |  FRAGS [G]: %d / %d" % [current_count, max_count]
		_grenade_label.add_theme_color_override("font_color", Color(0.98, 0.78, 0.30) if current_count > 0 else Color(0.58, 0.62, 0.68))


func update_reload_progress(is_reloading: bool, progress: float) -> void:
	_reload_bar.visible = is_reloading
	_reload_bar.value = progress * 100.0
	if is_reloading:
		_reload_hint_label.text = "RELOADING..."
		_reload_hint_label.visible = true


func update_zone_telemetry(
	objective_text: String,
	objective_color: Color,
	threat_ratio: float,
	threat_label: String,
	active_hostiles: int
) -> void:
	_objective_label.text = objective_text
	_objective_label.add_theme_color_override("font_color", objective_color)
	_threat_label.text = "THREAT: %s   |   HOSTILES: %d" % [threat_label, active_hostiles]
	_threat_bar.value = clampf(threat_ratio * 100.0, 0.0, 100.0)

	if threat_ratio < 0.25:
		_threat_fill_style.bg_color = Color(0.28, 0.84, 0.58)
	elif threat_ratio < 0.55:
		_threat_fill_style.bg_color = Color(0.96, 0.76, 0.20)
	elif threat_ratio < 0.85:
		_threat_fill_style.bg_color = Color(0.96, 0.44, 0.16)
	else:
		_threat_fill_style.bg_color = Color(0.94, 0.18, 0.18)


func update_wave_telemetry(
	wave_number: int,
	wave_phase: int,
	next_wave: int,
	zombies_remaining: int,
	total_in_wave: int,
	intermission_left: float,
	intermission_dur: float,
	objective_text: String,
	objective_color: Color
) -> void:
	_objective_label.text = objective_text
	_objective_label.add_theme_color_override("font_color", objective_color)

	if wave_phase == Director.WavePhase.INTERMISSION:
		var secs: int = maxi(0, int(ceil(intermission_left)))
		if wave_number <= 0:
			_wave_label.text = "WAVE %d INCOMING" % maxi(next_wave, 1)
			_threat_label.text = "PREPARE FOR WAVE %d   —   %ds" % [maxi(next_wave, 1), secs]
		else:
			_wave_label.text = "INTERMISSION   —   WAVE %d" % maxi(next_wave, 1)
			_threat_label.text = "NEXT WAVE IN %ds  (REFILL AMMO)" % secs
		_wave_label.add_theme_color_override("font_color", Color(0.38, 0.94, 0.84))
		var ratio: float = clampf(intermission_left / maxf(intermission_dur, 0.1), 0.0, 1.0)
		_threat_bar.value = ratio * 100.0
		_threat_fill_style.bg_color = Color(0.28, 0.86, 0.78)
	else:
		var w: int = maxi(wave_number, 1)
		_wave_label.text = "WAVE %d" % w
		_wave_label.add_theme_color_override("font_color", Color(1.0, 0.34, 0.24))
		_threat_label.text = "ZOMBIES REMAINING:  %d / %d" % [maxi(zombies_remaining, 0), maxi(total_in_wave, 1)]
		var ratio: float = clampf(float(zombies_remaining) / float(maxi(total_in_wave, 1)), 0.0, 1.0)
		_threat_bar.value = ratio * 100.0
		if ratio > 0.50:
			_threat_fill_style.bg_color = Color(0.94, 0.22, 0.18)
		elif ratio > 0.20:
			_threat_fill_style.bg_color = Color(0.96, 0.56, 0.16)
		else:
			_threat_fill_style.bg_color = Color(0.98, 0.82, 0.22)


func update_insta_kill_hud(active: bool, seconds_remaining: float, max_duration: float = 30.0) -> void:
	_insta_kill_active = active and seconds_remaining > 0.0
	_insta_kill_remaining = maxf(seconds_remaining, 0.0)
	if _perk_status_panel == null:
		return
	var blocked: bool = (_mode != HUDMode.COMBAT) or _pause_overlay.visible or _game_over_overlay.visible or _deploy_overlay.visible
	_perk_status_panel.visible = _insta_kill_active and (not blocked)
	if _insta_kill_active:
		var secs: int = maxi(1, int(ceil(_insta_kill_remaining)))
		_perk_status_label.text = "INSTA-KILL ACTIVE  —  %02ds" % secs
		_perk_status_bar.value = clampf((_insta_kill_remaining / maxf(max_duration, 0.1)) * 100.0, 0.0, 100.0)
	else:
		_perk_status_panel.modulate.a = 1.0


func update_run_stats(kills: int, headshots: int, backpack_scraps: int, district_name: String, zone_seed: int, biome_name: String = "") -> void:
	_kills_label.text = "KILLS: %d   |   HEADSHOTS: %d" % [kills, headshots]
	_backpack_label.text = "BACKPACK LOOT: %d SCRAPS (1.5x EVAC)" % backpack_scraps
	if biome_name.is_empty():
		_seed_label.text = "%s  |  #%d" % [district_name, zone_seed]
	else:
		_seed_label.text = "%s (%s)  |  #%d" % [district_name, biome_name, zone_seed]


## Backward-compatible wave stats updater (kept for TestArena fallback)
func update_wave_stats(wave_number: int, zombies_remaining: int, total_kills: int, headshots: int) -> void:
	update_zone_telemetry("WAVE %d" % maxi(wave_number, 1), Color(0.95, 0.30, 0.22), 0.3, "ACTIVE", zombies_remaining)
	_kills_label.text = "KILLS: %d   |   HEADSHOTS: %d" % [total_kills, headshots]


func update_extraction_hold(is_inside: bool, progress: float, seconds_left: float) -> void:
	if _extraction_hold_panel == null:
		return
	var show_bar: bool = (_mode == HUDMode.COMBAT) and (is_inside or progress > 0.02) and (not _game_over_overlay.visible)
	_extraction_hold_panel.visible = show_bar
	if show_bar:
		_extraction_hold_bar.value = clampf(progress * 100.0, 0.0, 100.0)
		if is_inside:
			_extraction_hold_label.text = "EXTRACTING — HOLD INSIDE BUS (%.1fs)" % maxf(seconds_left, 0.0)
			_extraction_hold_label.add_theme_color_override("font_color", Color(0.38, 1.0, 0.64))
		else:
			_extraction_hold_label.text = "RETURN INSIDE BUS TO EXTRACT"
			_extraction_hold_label.add_theme_color_override("font_color", Color(1.0, 0.78, 0.26))


func update_bus_waypoint(camera: Camera3D, world_pos: Vector3, active: bool, title: String) -> void:
	_project_waypoint(_bus_waypoint_panel, _bus_waypoint_label, camera, world_pos, active, title)


func update_beacon_waypoint(camera: Camera3D, world_pos: Vector3, active: bool, title: String) -> void:
	_project_waypoint(_beacon_waypoint_panel, _beacon_waypoint_label, camera, world_pos, active, title)


func update_revive_hud(revive_info: Dictionary, camera: Camera3D) -> void:
	var blocked: bool = (_mode != HUDMode.COMBAT) or _pause_overlay.visible or _game_over_overlay.visible or _deploy_overlay.visible
	if _downed_panel != null:
		var is_downed: bool = bool(revive_info.get("is_local_downed", false)) and not blocked
		_downed_panel.visible = is_downed
		if is_downed:
			var bleed: float = float(revive_info.get("local_bleedout", 45.0))
			var being_rev: bool = bool(revive_info.get("local_being_revived", false))
			var rprog: float = float(revive_info.get("local_revive_progress", 0.0))
			if being_rev:
				_downed_label.text = "BEING REVIVED BY TEAMMATE... (%d%%)" % int(round(rprog * 100.0))
				_downed_label.add_theme_color_override("font_color", Color(0.36, 1.0, 0.62))
				_downed_bar.value = clampf(rprog * 100.0, 0.0, 100.0)
			else:
				_downed_label.text = "DOWNED — BLEEDING OUT IN %02ds  (CRAWL TO TEAMMATES)" % maxi(0, int(ceil(bleed)))
				_downed_label.add_theme_color_override("font_color", Color(1.0, 0.34, 0.24))
				_downed_bar.value = clampf((bleed / ReviveSystem.BLEEDOUT_DURATION) * 100.0, 0.0, 100.0)

	if _revive_panel != null:
		var is_reviving: bool = bool(revive_info.get("is_reviving", false)) and not blocked
		_revive_panel.visible = is_reviving
		if is_reviving:
			var tname: String = String(revive_info.get("revive_target_name", "TEAMMATE")).to_upper()
			var prog: float = float(revive_info.get("revive_progress", 0.0))
			var secs: float = float(revive_info.get("revive_seconds_left", 0.0))
			_revive_label.text = "REVIVING %s... (%.1fs)" % [tname, maxf(secs, 0.0)]
			_revive_bar.value = clampf(prog * 100.0, 0.0, 100.0)

	if _downed_waypoint_panel != null:
		var downed_list: Array = revive_info.get("downed_teammates", [])
		if downed_list.is_empty() or blocked:
			_downed_waypoint_panel.visible = false
		else:
			var first_d: Dictionary = downed_list[0]
			var dpos: Vector3 = first_d.get("position", Vector3.ZERO)
			var dname: String = String(first_d.get("name", "ALLY")).to_upper()
			var dbleed: int = maxi(0, int(ceil(float(first_d.get("bleedout", 45.0)))))
			_project_waypoint(_downed_waypoint_panel, _downed_waypoint_label, camera, dpos, true, "REVIVE %s (%ds)" % [dname, dbleed])


func update_squad_status(players_list: Array[PlayerController]) -> void:
	if _squad_panel == null or _squad_label == null:
		return
	var show_squad: bool = NetworkManager != null and NetworkManager.is_multiplayer_active() and players_list.size() > 0
	_squad_panel.visible = show_squad
	if not show_squad:
		return
	var lines: Array[String] = []
	for p in players_list:
		if p == null or not is_instance_valid(p):
			continue
		var tag: String = "[HOST] " if p.peer_id == 1 else ""
		var status_str: String
		if p.is_dead:
			status_str = "DEAD"
		elif p.is_downed:
			status_str = "DOWNED (%ds)" % maxi(0, int(ceil(p.sync_bleedout_remaining)))
		else:
			status_str = "%d HP" % int(ceil(p.current_health))
		var pts: int = EconomyManager.get_peer_points(p.peer_id) if (_mode == HUDMode.COMBAT) else 0
		if _mode == HUDMode.COMBAT:
			lines.append("%s%s  |  %s  |  %d PTS" % [tag, p.display_name, status_str, pts])
		else:
			lines.append("%s%s  |  IN HUB" % [tag, p.display_name])
	_squad_label.text = "\n".join(lines)


func _project_waypoint(
	panel: PanelContainer,
	lbl: Label,
	camera: Camera3D,
	world_pos: Vector3,
	active: bool,
	title: String
) -> void:
	if panel == null:
		return
	var blocked: bool = (_mode != HUDMode.COMBAT) or _pause_overlay.visible or _game_over_overlay.visible or _deploy_overlay.visible
	if not active or blocked or camera == null or not is_instance_valid(camera):
		panel.visible = false
		return

	var vp_size: Vector2 = get_viewport().get_visible_rect().size
	if vp_size.x < 10.0 or vp_size.y < 10.0:
		panel.visible = false
		return

	var dist_m: int = int(round(camera.global_position.distance_to(world_pos)))
	var local_cam_pos: Vector3 = camera.to_local(world_pos)
	var is_behind: bool = local_cam_pos.z >= 0.0
	var safe_world_pos: Vector3 = world_pos
	if absf(local_cam_pos.z) < 0.12:
		local_cam_pos.z = 0.12 if is_behind else -0.12
		safe_world_pos = camera.to_global(local_cam_pos)
	var screen_pos: Vector2 = camera.unproject_position(safe_world_pos)
	if is_behind:
		# Flip projected coordinate across screen center so off-screen indicator points toward target
		screen_pos = vp_size - screen_pos
		if screen_pos.y < vp_size.y * 0.5:
			screen_pos.y = vp_size.y - 54.0
		else:
			screen_pos.y = 54.0

	var pad_x: float = 76.0
	var pad_y: float = 64.0
	var off_screen: bool = is_behind or screen_pos.x < pad_x or screen_pos.x > vp_size.x - pad_x or screen_pos.y < pad_y or screen_pos.y > vp_size.y - pad_y
	var clamped := Vector2(
		clampf(screen_pos.x, pad_x, vp_size.x - pad_x),
		clampf(screen_pos.y, pad_y, vp_size.y - pad_y)
	)

	var arrow: String = ""
	if off_screen:
		if clamped.x <= pad_x + 2.0:
			arrow = "< "
		elif clamped.x >= vp_size.x - pad_x - 2.0:
			arrow = " >"
		elif clamped.y <= pad_y + 2.0:
			arrow = "^ "
		else:
			arrow = "v "

	lbl.text = "%s%s\n%dm" % [arrow, title, dist_m]
	panel.visible = true
	var half_sz: Vector2 = panel.size * 0.5
	if half_sz.x < 20.0:
		half_sz = Vector2(58.0, 24.0)
	panel.position = clamped - half_sz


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


func set_run_debrief_visible(show_debrief: bool, data: Dictionary = {}) -> void:
	_game_over_overlay.visible = show_debrief
	if show_debrief:
		_bus_waypoint_panel.visible = false
		_beacon_waypoint_panel.visible = false
		_extraction_hold_panel.visible = false
		if _perk_status_panel != null:
			_perk_status_panel.visible = false
		set_interaction_prompt("")

		var extracted: bool = bool(data.get("extracted", false))
		var reason: String = String(data.get("reason", "OVERRUN"))
		var sector: String = String(data.get("district_name", "QUARANTINE SECTOR"))
		var seed_val: int = int(data.get("zone_seed", 0))
		var wave_reached: int = int(data.get("wave_reached", 1))
		var survival_sec: float = float(data.get("survival_seconds", 0.0))
		var kills: int = int(data.get("kills", 0))
		var headshots: int = int(data.get("headshots", 0))
		var base_scraps: int = int(data.get("base_scraps", 0))
		var banked_scraps: int = int(data.get("banked_scraps", 0))
		var lost_scraps: int = int(data.get("lost_scraps", 0))
		var mult: float = float(data.get("multiplier", 1.5))
		var total_balance: int = int(data.get("total_scraps", MetaProgression.skull_scraps))
		var saved_ok: bool = bool(data.get("saved_to_disk", true))

		var mins: int = int(floor(survival_sec / 60.0))
		var secs: int = int(floor(fmod(survival_sec, 60.0)))
		var hs_pct: int = int(round(float(headshots) / float(maxi(kills, 1)) * 100.0)) if kills > 0 else 0

		if extracted:
			_game_over_overlay.color = Color(0.03, 0.14, 0.08, 0.88)
			_debrief_title_label.text = "EXTRACTED — SAFE RETURN"
			_debrief_title_label.add_theme_color_override("font_color", Color(0.32, 0.96, 0.56))
			_summary_scraps_label.text = "BACKPACK %d  x  %.1fx EVAC BONUS  =  +%d SCRAPS" % [base_scraps, mult, banked_scraps]
			_summary_scraps_label.add_theme_color_override("font_color", Color(1.0, 0.86, 0.30))
			_summary_balance_label.text = "HUB BALANCE: %d SKULL SCRAPS   [%s]" % [total_balance, "SAVED TO DISK" if saved_ok else "IN MEMORY"]
			_summary_balance_label.add_theme_color_override("font_color", Color(0.56, 0.94, 0.72))
		else:
			_game_over_overlay.color = Color(0.16, 0.03, 0.03, 0.88)
			_debrief_title_label.text = "EXTRACTION MISSED — BUS DEPARTED" if reason == "MISSED_BUS" else "YOU WERE OVERRUN"
			_debrief_title_label.add_theme_color_override("font_color", Color(0.98, 0.28, 0.22))
			_summary_scraps_label.text = "BACKPACK LOOT LOST: %d SCRAPS  (Extract via Bus to bank 1.5x)" % lost_scraps
			_summary_scraps_label.add_theme_color_override("font_color", Color(0.96, 0.44, 0.36))
			_summary_balance_label.text = "HUB BALANCE: %d SCRAPS   |   BASE META-UPGRADES PRESERVED" % total_balance
			_summary_balance_label.add_theme_color_override("font_color", Color(0.84, 0.86, 0.90))

		_summary_sector_label.text = "SECTOR:  %s   (SEED #%d)" % [sector, seed_val]
		_summary_time_label.text = "WAVE REACHED:  %d   |   TIME SURVIVED:  %02d:%02d" % [maxi(wave_reached, 1), mins, secs]
		_summary_kills_label.text = "TOTAL KILLS:  %d" % kills
		_summary_headshots_label.text = "HEADSHOTS:  %d (%d%%)" % [headshots, hs_pct]

	_update_reticle_visibility()


func set_game_over_visible(
	show_over: bool,
	_wave_reached: int = 1,
	_waves_cleared: int = 0,
	kills: int = 0,
	headshots: int = 0,
	scraps_earned: int = 0,
	total_scraps: int = 0
) -> void:
	set_run_debrief_visible(show_over, {
		"extracted": false,
		"reason": "OVERRUN",
		"kills": kills,
		"headshots": headshots,
		"lost_scraps": scraps_earned,
		"total_scraps": total_scraps,
	})


func _update_reticle_visibility() -> void:
	var blocked: bool = _pause_overlay.visible or _game_over_overlay.visible or _modal_active or _deploy_overlay.visible
	_crosshair.visible = (_mode == HUDMode.COMBAT) and (not blocked)
	_hub_center_dot.visible = (_mode == HUDMode.HUB) and (not blocked)


func _update_pause_context_buttons() -> void:
	if _pause_title_label == null:
		return
	if _mode == HUDMode.HUB:
		_pause_title_label.text = "HUB MENU"
		if _btn_multiplayer_lobby != null:
			_btn_multiplayer_lobby.visible = true
		_btn_return_hub_pause.visible = false
		_btn_debug_scraps_pause.visible = true
		_btn_debug_points_pause.visible = false
		_btn_debug_bus_pause.visible = false
	else:
		_pause_title_label.text = "PAUSED"
		if _btn_multiplayer_lobby != null:
			_btn_multiplayer_lobby.visible = false
		_btn_return_hub_pause.visible = true
		_btn_debug_scraps_pause.visible = false
		_btn_debug_points_pause.visible = true
		_btn_debug_bus_pause.visible = true


func _sync_settings_controls() -> void:
	_sens_slider.set_value_no_signal(GameSettings.mouse_sensitivity)
	_sens_value_label.text = "%.2f" % GameSettings.mouse_sensitivity
	_audio_toggle.set_pressed_no_signal(GameSettings.master_audio_enabled)
	_audio_toggle.text = "ON" if GameSettings.master_audio_enabled else "MUTED"
	_volume_slider.set_value_no_signal(GameSettings.master_volume_linear * 100.0)
	_volume_value_label.text = "%d%%" % int(round(GameSettings.master_volume_linear * 100.0))
	if _dmg_numbers_toggle != null:
		_dmg_numbers_toggle.set_pressed_no_signal(GameSettings.show_damage_numbers)
		_dmg_numbers_toggle.text = "ON" if GameSettings.show_damage_numbers else "OFF"


func _build_ui() -> void:
	_hud_root = Control.new()
	_hud_root.name = "HudRoot"
	_hud_root.set_anchors_preset(Control.PRESET_FULL_RECT)
	_hud_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_hud_root)

	# Fullscreen radial red edge vignette + low-health desaturation + acid edge cue (headless-safe)
	_damage_vignette = ColorRect.new()
	_damage_vignette.name = "DamageVignette"
	_damage_vignette.set_anchors_preset(Control.PRESET_FULL_RECT)
	_damage_vignette.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_damage_vignette.color = Color(0.7, 0.04, 0.04, 0.0)
	if DisplayServer.get_name() != "headless":
		var vig_shader := Shader.new()
		vig_shader.code = """
shader_type canvas_item;
uniform sampler2D SCREEN_TEXTURE : hint_screen_texture, filter_linear_mipmap;
uniform float red_strength : hint_range(0.0, 1.0) = 0.0;
uniform float desat_strength : hint_range(0.0, 1.0) = 0.0;
uniform float acid_strength : hint_range(0.0, 1.0) = 0.0;

void fragment() {
	vec2 centered = UV - vec2(0.5);
	float dist = length(centered * vec2(1.18, 1.08));
	float edge = smoothstep(0.28, 0.80, dist);
	vec3 screen_col = texture(SCREEN_TEXTURE, SCREEN_UV).rgb;
	float luma = dot(screen_col, vec3(0.299, 0.587, 0.114));
	vec3 col = mix(screen_col, vec3(luma), clamp(desat_strength * (0.45 + 0.55 * edge), 0.0, 0.60));
	col = mix(col, vec3(0.58, 0.03, 0.03), clamp(edge * red_strength * 0.78, 0.0, 0.82));
	col = mix(col, vec3(0.22, 0.78, 0.12), clamp(edge * acid_strength * 0.65, 0.0, 0.55));
	float out_alpha = clamp(max(max(red_strength, acid_strength) * edge * 0.95, desat_strength), 0.0, 1.0);
	COLOR = vec4(col, out_alpha);
}
"""
		_vignette_material = ShaderMaterial.new()
		_vignette_material.shader = vig_shader
		_damage_vignette.material = _vignette_material
		_damage_vignette.color = Color(1.0, 1.0, 1.0, 1.0)
		_damage_vignette.visible = false
	_hud_root.add_child(_damage_vignette)

	# Fullscreen white-green nuclear flash overlay (triggered by Nuke perk drop)
	_nuke_flash_rect = ColorRect.new()
	_nuke_flash_rect.name = "NukeFlashOverlay"
	_nuke_flash_rect.set_anchors_preset(Control.PRESET_FULL_RECT)
	_nuke_flash_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_nuke_flash_rect.color = Color(0.86, 1.0, 0.88, 0.0)
	_hud_root.add_child(_nuke_flash_rect)

	# Combat HUD group
	_combat_group = Control.new()
	_combat_group.name = "CombatHudGroup"
	_combat_group.set_anchors_preset(Control.PRESET_FULL_RECT)
	_combat_group.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_hud_root.add_child(_combat_group)

	# Toggleable projected floating damage numbers layer
	_damage_numbers_container = Control.new()
	_damage_numbers_container.name = "FloatingDamageNumbers"
	_damage_numbers_container.set_anchors_preset(Control.PRESET_FULL_RECT)
	_damage_numbers_container.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_combat_group.add_child(_damage_numbers_container)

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
	_banner_label.offset_left = -420
	_banner_label.offset_right = 420
	_banner_label.offset_top = 104
	_banner_label.offset_bottom = 166
	_banner_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_banner_label.add_theme_font_size_override("font_size", 28)
	_banner_label.add_theme_color_override("font_outline_color", Color(0.0, 0.0, 0.0, 0.9))
	_banner_label.add_theme_constant_override("outline_size", 6)
	_banner_label.visible = false
	_hud_root.add_child(_banner_label)

	# Shared Bottom-center interaction prompt pill (used in both Hub and Combat for Beacon/Crates)
	_interact_prompt_panel = PanelContainer.new()
	_interact_prompt_panel.name = "InteractPrompt"
	_interact_prompt_panel.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	_interact_prompt_panel.offset_left = -280
	_interact_prompt_panel.offset_right = 280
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
	_hud_root.add_child(_interact_prompt_panel)

	_interact_prompt_label = Label.new()
	_interact_prompt_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_interact_prompt_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_interact_prompt_label.text = "[E] Interact"
	_interact_prompt_label.add_theme_font_size_override("font_size", 19)
	_interact_prompt_label.add_theme_color_override("font_color", Color(1.0, 0.92, 0.62))
	_interact_prompt_panel.add_child(_interact_prompt_label)

	_build_hub_panels()
	_build_top_zone_panels()
	_build_waypoints_and_extraction_bar()
	_build_bottom_points_panel()
	_build_bottom_health_panel()
	_build_bottom_ammo_panel()
	_build_deploy_transition_overlay()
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
	var hints := _create_hud_panel(Vector2.ZERO, Vector2(560, 38))
	hints.set_anchors_preset(Control.PRESET_BOTTOM_LEFT)
	hints.offset_left = 24
	hints.offset_top = -60
	hints.offset_right = 604
	hints.offset_bottom = -22
	_hub_group.add_child(hints)

	var hint_lbl := Label.new()
	hint_lbl.set_anchors_preset(Control.PRESET_FULL_RECT)
	hint_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	hint_lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	hint_lbl.text = "[WASD] Move   |   [E] Interact   |   [M] Multiplayer Lobby   |   [ESC] Menu"
	hint_lbl.add_theme_font_size_override("font_size", 13)
	hint_lbl.add_theme_color_override("font_color", Color(0.82, 0.86, 0.92))
	hints.add_child(hint_lbl)


func _build_top_zone_panels() -> void:
	# Top-left: Wave Counter, Zombies Remaining / Intermission Bar & Evac Objective
	var top_left := _create_hud_panel(Vector2(24, 20), Vector2(332, 118))
	top_left.set_anchors_preset(Control.PRESET_TOP_LEFT)
	top_left.offset_left = 24
	top_left.offset_top = 20
	top_left.offset_right = 356
	top_left.offset_bottom = 138
	_combat_group.add_child(top_left)

	var vbox := VBoxContainer.new()
	vbox.set_anchors_preset(Control.PRESET_FULL_RECT)
	vbox.offset_left = 14
	vbox.offset_top = 8
	vbox.offset_right = -14
	vbox.offset_bottom = -8
	vbox.add_theme_constant_override("separation", 3)
	top_left.add_child(vbox)

	_wave_label = Label.new()
	_wave_label.text = "WAVE 1 INCOMING"
	_wave_label.add_theme_font_size_override("font_size", 24)
	_wave_label.add_theme_color_override("font_color", Color(1.0, 0.34, 0.24))
	_wave_label.add_theme_color_override("font_outline_color", Color(0.0, 0.0, 0.0, 0.85))
	_wave_label.add_theme_constant_override("outline_size", 4)
	vbox.add_child(_wave_label)

	_threat_label = Label.new()
	_threat_label.text = "PREPARE FOR WAVE 1   —   6s"
	_threat_label.add_theme_font_size_override("font_size", 13)
	_threat_label.add_theme_color_override("font_color", Color(0.86, 0.89, 0.94))
	vbox.add_child(_threat_label)

	_threat_bar = ProgressBar.new()
	_threat_bar.min_value = 0.0
	_threat_bar.max_value = 100.0
	_threat_bar.value = 100.0
	_threat_bar.show_percentage = false
	_threat_bar.custom_minimum_size = Vector2(0, 10)
	var t_bg := StyleBoxFlat.new()
	t_bg.bg_color = Color(0.10, 0.12, 0.15, 0.95)
	t_bg.set_corner_radius_all(3)
	_threat_bar.add_theme_stylebox_override("background", t_bg)
	_threat_fill_style = StyleBoxFlat.new()
	_threat_fill_style.bg_color = Color(0.28, 0.86, 0.78)
	_threat_fill_style.set_corner_radius_all(3)
	_threat_bar.add_theme_stylebox_override("fill", _threat_fill_style)
	vbox.add_child(_threat_bar)

	_objective_label = Label.new()
	_objective_label.text = "EVAC BUS IN 04:00"
	_objective_label.add_theme_font_size_override("font_size", 15)
	_objective_label.add_theme_color_override("font_color", Color(0.98, 0.84, 0.34))
	vbox.add_child(_objective_label)

	# Top-center: Active Perk Drop Status Pill (Insta-Kill countdown)
	_perk_status_panel = PanelContainer.new()
	_perk_status_panel.name = "ActivePerkStatusPanel"
	_perk_status_panel.set_anchors_preset(Control.PRESET_CENTER_TOP)
	_perk_status_panel.offset_left = -150
	_perk_status_panel.offset_right = 150
	_perk_status_panel.offset_top = 22
	_perk_status_panel.offset_bottom = 78
	_perk_status_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_perk_status_style = StyleBoxFlat.new()
	_perk_status_style.bg_color = Color(0.18, 0.04, 0.04, 0.90)
	_perk_status_style.border_color = Color(1.0, 0.28, 0.24, 0.96)
	_perk_status_style.set_border_width_all(2)
	_perk_status_style.set_corner_radius_all(8)
	_perk_status_style.content_margin_left = 14
	_perk_status_style.content_margin_right = 14
	_perk_status_style.content_margin_top = 6
	_perk_status_style.content_margin_bottom = 8
	_perk_status_panel.add_theme_stylebox_override("panel", _perk_status_style)
	_perk_status_panel.visible = false
	_combat_group.add_child(_perk_status_panel)

	var perk_box := VBoxContainer.new()
	perk_box.add_theme_constant_override("separation", 5)
	_perk_status_panel.add_child(perk_box)

	_perk_status_label = Label.new()
	_perk_status_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_perk_status_label.text = "INSTA-KILL ACTIVE  —  30s"
	_perk_status_label.add_theme_font_size_override("font_size", 16)
	_perk_status_label.add_theme_color_override("font_color", Color(1.0, 0.36, 0.30))
	_perk_status_label.add_theme_color_override("font_outline_color", Color(0.0, 0.0, 0.0, 0.90))
	_perk_status_label.add_theme_constant_override("outline_size", 4)
	perk_box.add_child(_perk_status_label)

	_perk_status_bar = ProgressBar.new()
	_perk_status_bar.min_value = 0.0
	_perk_status_bar.max_value = 100.0
	_perk_status_bar.value = 100.0
	_perk_status_bar.show_percentage = false
	_perk_status_bar.custom_minimum_size = Vector2(0, 8)
	var pk_bg := StyleBoxFlat.new()
	pk_bg.bg_color = Color(0.09, 0.03, 0.03, 0.95)
	pk_bg.set_corner_radius_all(3)
	_perk_status_bar.add_theme_stylebox_override("background", pk_bg)
	var pk_fill := StyleBoxFlat.new()
	pk_fill.bg_color = Color(1.0, 0.26, 0.22)
	pk_fill.set_corner_radius_all(3)
	_perk_status_bar.add_theme_stylebox_override("fill", pk_fill)
	perk_box.add_child(_perk_status_bar)

	# Top-right: Kills, Headshots, Run Backpack Loot & Sector Seed
	var top_right := _create_hud_panel(Vector2.ZERO, Vector2(336, 86))
	top_right.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	top_right.offset_left = -360
	top_right.offset_top = 20
	top_right.offset_right = -24
	top_right.offset_bottom = 106
	_combat_group.add_child(top_right)

	var rbox := VBoxContainer.new()
	rbox.set_anchors_preset(Control.PRESET_FULL_RECT)
	rbox.offset_left = 14
	rbox.offset_top = 8
	rbox.offset_right = -14
	rbox.offset_bottom = -8
	rbox.add_theme_constant_override("separation", 2)
	top_right.add_child(rbox)

	_kills_label = Label.new()
	_kills_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_kills_label.text = "KILLS: 0   |   HEADSHOTS: 0"
	_kills_label.add_theme_font_size_override("font_size", 15)
	_kills_label.add_theme_color_override("font_color", Color(0.92, 0.94, 0.98))
	rbox.add_child(_kills_label)

	_backpack_label = Label.new()
	_backpack_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_backpack_label.text = "BACKPACK LOOT: 0 SCRAPS (1.5x EVAC)"
	_backpack_label.add_theme_font_size_override("font_size", 14)
	_backpack_label.add_theme_color_override("font_color", Color(1.0, 0.84, 0.30))
	rbox.add_child(_backpack_label)

	_seed_label = Label.new()
	_seed_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_seed_label.text = "QUARANTINE SECTOR  |  #000000"
	_seed_label.add_theme_font_size_override("font_size", 11)
	_seed_label.add_theme_color_override("font_color", Color(0.64, 0.72, 0.80))
	rbox.add_child(_seed_label)


func _build_waypoints_and_extraction_bar() -> void:
	# 3D-Projected Extraction Bus Waypoint Pill
	_bus_waypoint_panel = PanelContainer.new()
	_bus_waypoint_panel.name = "BusWaypointMarker"
	_bus_waypoint_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var bus_style := StyleBoxFlat.new()
	bus_style.bg_color = Color(0.08, 0.14, 0.10, 0.90)
	bus_style.border_color = Color(0.32, 0.98, 0.56, 0.95)
	bus_style.set_border_width_all(2)
	bus_style.set_corner_radius_all(6)
	bus_style.content_margin_left = 10
	bus_style.content_margin_right = 10
	bus_style.content_margin_top = 4
	bus_style.content_margin_bottom = 4
	_bus_waypoint_panel.add_theme_stylebox_override("panel", bus_style)
	_bus_waypoint_panel.visible = false
	_combat_group.add_child(_bus_waypoint_panel)

	_bus_waypoint_label = Label.new()
	_bus_waypoint_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_bus_waypoint_label.add_theme_font_size_override("font_size", 13)
	_bus_waypoint_label.add_theme_color_override("font_color", Color(0.42, 1.0, 0.64))
	_bus_waypoint_panel.add_child(_bus_waypoint_label)

	# 3D-Projected Extraction Beacon Waypoint Pill
	_beacon_waypoint_panel = PanelContainer.new()
	_beacon_waypoint_panel.name = "BeaconWaypointMarker"
	_beacon_waypoint_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var bcn_style := StyleBoxFlat.new()
	bcn_style.bg_color = Color(0.06, 0.11, 0.16, 0.86)
	bcn_style.border_color = Color(0.26, 0.88, 1.0, 0.90)
	bcn_style.set_border_width_all(2)
	bcn_style.set_corner_radius_all(6)
	bcn_style.content_margin_left = 10
	bcn_style.content_margin_right = 10
	bcn_style.content_margin_top = 4
	bcn_style.content_margin_bottom = 4
	_beacon_waypoint_panel.add_theme_stylebox_override("panel", bcn_style)
	_beacon_waypoint_panel.visible = false
	_combat_group.add_child(_beacon_waypoint_panel)

	_beacon_waypoint_label = Label.new()
	_beacon_waypoint_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_beacon_waypoint_label.add_theme_font_size_override("font_size", 12)
	_beacon_waypoint_label.add_theme_color_override("font_color", Color(0.42, 0.94, 1.0))
	_beacon_waypoint_panel.add_child(_beacon_waypoint_label)

	# Center-bottom Extraction Hold Progress Bar
	_extraction_hold_panel = PanelContainer.new()
	_extraction_hold_panel.name = "ExtractionHoldPanel"
	_extraction_hold_panel.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	_extraction_hold_panel.offset_left = -230
	_extraction_hold_panel.offset_right = 230
	_extraction_hold_panel.offset_top = -205
	_extraction_hold_panel.offset_bottom = -138
	_extraction_hold_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var eh_style := StyleBoxFlat.new()
	eh_style.bg_color = Color(0.05, 0.11, 0.08, 0.92)
	eh_style.border_color = Color(0.30, 0.96, 0.56, 0.95)
	eh_style.set_border_width_all(2)
	eh_style.set_corner_radius_all(8)
	eh_style.content_margin_left = 16
	eh_style.content_margin_right = 16
	eh_style.content_margin_top = 8
	eh_style.content_margin_bottom = 10
	_extraction_hold_panel.add_theme_stylebox_override("panel", eh_style)
	_extraction_hold_panel.visible = false
	_combat_group.add_child(_extraction_hold_panel)

	var eh_box := VBoxContainer.new()
	eh_box.add_theme_constant_override("separation", 6)
	_extraction_hold_panel.add_child(eh_box)

	_extraction_hold_label = Label.new()
	_extraction_hold_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_extraction_hold_label.text = "EXTRACTING — HOLD INSIDE BUS (3.0s)"
	_extraction_hold_label.add_theme_font_size_override("font_size", 16)
	_extraction_hold_label.add_theme_color_override("font_color", Color(0.38, 1.0, 0.64))
	eh_box.add_child(_extraction_hold_label)

	_extraction_hold_bar = ProgressBar.new()
	_extraction_hold_bar.min_value = 0.0
	_extraction_hold_bar.max_value = 100.0
	_extraction_hold_bar.value = 0.0
	_extraction_hold_bar.show_percentage = false
	_extraction_hold_bar.custom_minimum_size = Vector2(0, 16)
	var eh_bg := StyleBoxFlat.new()
	eh_bg.bg_color = Color(0.08, 0.12, 0.10, 0.95)
	eh_bg.set_corner_radius_all(4)
	_extraction_hold_bar.add_theme_stylebox_override("background", eh_bg)
	var eh_fill := StyleBoxFlat.new()
	eh_fill.bg_color = Color(0.24, 0.94, 0.52)
	eh_fill.set_corner_radius_all(4)
	_extraction_hold_bar.add_theme_stylebox_override("fill", eh_fill)
	eh_box.add_child(_extraction_hold_bar)

	# Milestone 5: Downed Bleedout Bar (center-bottom)
	_downed_panel = PanelContainer.new()
	_downed_panel.name = "DownedBleedoutPanel"
	_downed_panel.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	_downed_panel.offset_left = -260
	_downed_panel.offset_right = 260
	_downed_panel.offset_top = -225
	_downed_panel.offset_bottom = -152
	_downed_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var dn_style := StyleBoxFlat.new()
	dn_style.bg_color = Color(0.16, 0.04, 0.04, 0.94)
	dn_style.border_color = Color(1.0, 0.28, 0.20, 0.95)
	dn_style.set_border_width_all(2)
	dn_style.set_corner_radius_all(8)
	dn_style.content_margin_left = 16
	dn_style.content_margin_right = 16
	dn_style.content_margin_top = 8
	dn_style.content_margin_bottom = 10
	_downed_panel.add_theme_stylebox_override("panel", dn_style)
	_downed_panel.visible = false
	_combat_group.add_child(_downed_panel)

	var dn_box := VBoxContainer.new()
	dn_box.add_theme_constant_override("separation", 6)
	_downed_panel.add_child(dn_box)

	_downed_label = Label.new()
	_downed_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_downed_label.text = "DOWNED — BLEEDING OUT IN 45s"
	_downed_label.add_theme_font_size_override("font_size", 16)
	_downed_label.add_theme_color_override("font_color", Color(1.0, 0.34, 0.24))
	dn_box.add_child(_downed_label)

	_downed_bar = ProgressBar.new()
	_downed_bar.min_value = 0.0
	_downed_bar.max_value = 100.0
	_downed_bar.value = 100.0
	_downed_bar.show_percentage = false
	_downed_bar.custom_minimum_size = Vector2(0, 14)
	var dn_bg := StyleBoxFlat.new()
	dn_bg.bg_color = Color(0.08, 0.04, 0.04, 0.95)
	dn_bg.set_corner_radius_all(4)
	_downed_bar.add_theme_stylebox_override("background", dn_bg)
	var dn_fill := StyleBoxFlat.new()
	dn_fill.bg_color = Color(0.96, 0.24, 0.18)
	dn_fill.set_corner_radius_all(4)
	_downed_bar.add_theme_stylebox_override("fill", dn_fill)
	dn_box.add_child(_downed_bar)

	# Milestone 5: Teammate Revive Progress Bar (center-bottom)
	_revive_panel = PanelContainer.new()
	_revive_panel.name = "ReviveProgressPanel"
	_revive_panel.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	_revive_panel.offset_left = -220
	_revive_panel.offset_right = 220
	_revive_panel.offset_top = -196
	_revive_panel.offset_bottom = -132
	_revive_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var rv_style := StyleBoxFlat.new()
	rv_style.bg_color = Color(0.05, 0.13, 0.09, 0.94)
	rv_style.border_color = Color(0.32, 0.98, 0.58, 0.95)
	rv_style.set_border_width_all(2)
	rv_style.set_corner_radius_all(8)
	rv_style.content_margin_left = 14
	rv_style.content_margin_right = 14
	rv_style.content_margin_top = 8
	rv_style.content_margin_bottom = 8
	_revive_panel.add_theme_stylebox_override("panel", rv_style)
	_revive_panel.visible = false
	_combat_group.add_child(_revive_panel)

	var rv_box := VBoxContainer.new()
	rv_box.add_theme_constant_override("separation", 6)
	_revive_panel.add_child(rv_box)

	_revive_label = Label.new()
	_revive_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_revive_label.text = "REVIVING TEAMMATE... (3.0s)"
	_revive_label.add_theme_font_size_override("font_size", 15)
	_revive_label.add_theme_color_override("font_color", Color(0.42, 1.0, 0.66))
	rv_box.add_child(_revive_label)

	_revive_bar = ProgressBar.new()
	_revive_bar.min_value = 0.0
	_revive_bar.max_value = 100.0
	_revive_bar.value = 0.0
	_revive_bar.show_percentage = false
	_revive_bar.custom_minimum_size = Vector2(0, 14)
	var rv_bg := StyleBoxFlat.new()
	rv_bg.bg_color = Color(0.07, 0.11, 0.09, 0.95)
	rv_bg.set_corner_radius_all(4)
	_revive_bar.add_theme_stylebox_override("background", rv_bg)
	var rv_fill := StyleBoxFlat.new()
	rv_fill.bg_color = Color(0.28, 0.96, 0.56)
	rv_fill.set_corner_radius_all(4)
	_revive_bar.add_theme_stylebox_override("fill", rv_fill)
	rv_box.add_child(_revive_bar)

	# Milestone 5: 3D-Projected Downed Teammate Waypoint
	_downed_waypoint_panel = PanelContainer.new()
	_downed_waypoint_panel.name = "DownedWaypointMarker"
	_downed_waypoint_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var dw_style := StyleBoxFlat.new()
	dw_style.bg_color = Color(0.20, 0.04, 0.04, 0.92)
	dw_style.border_color = Color(1.0, 0.28, 0.22, 0.98)
	dw_style.set_border_width_all(2)
	dw_style.set_corner_radius_all(6)
	dw_style.content_margin_left = 10
	dw_style.content_margin_right = 10
	dw_style.content_margin_top = 4
	dw_style.content_margin_bottom = 4
	_downed_waypoint_panel.add_theme_stylebox_override("panel", dw_style)
	_downed_waypoint_panel.visible = false
	_combat_group.add_child(_downed_waypoint_panel)

	_downed_waypoint_label = Label.new()
	_downed_waypoint_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_downed_waypoint_label.add_theme_font_size_override("font_size", 13)
	_downed_waypoint_label.add_theme_color_override("font_color", Color(1.0, 0.42, 0.32))
	_downed_waypoint_panel.add_child(_downed_waypoint_label)

	# Milestone 5: Multiplayer Squad Roster Mini-Panel (left side below top HUD)
	_squad_panel = PanelContainer.new()
	_squad_panel.name = "SquadStatusPanel"
	_squad_panel.set_anchors_preset(Control.PRESET_TOP_LEFT)
	_squad_panel.offset_left = 24
	_squad_panel.offset_top = 148
	_squad_panel.offset_right = 356
	_squad_panel.offset_bottom = 226
	_squad_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var sq_style := StyleBoxFlat.new()
	sq_style.bg_color = Color(0.06, 0.08, 0.12, 0.78)
	sq_style.border_color = Color(0.32, 0.52, 0.74, 0.65)
	sq_style.set_border_width_all(1)
	sq_style.set_corner_radius_all(6)
	sq_style.content_margin_left = 10
	sq_style.content_margin_right = 10
	sq_style.content_margin_top = 6
	sq_style.content_margin_bottom = 6
	_squad_panel.add_theme_stylebox_override("panel", sq_style)
	_squad_panel.visible = false
	_hud_root.add_child(_squad_panel)

	_squad_label = Label.new()
	_squad_label.add_theme_font_size_override("font_size", 12)
	_squad_label.add_theme_color_override("font_color", Color(0.86, 0.92, 0.98))
	_squad_panel.add_child(_squad_label)


func _build_deploy_transition_overlay() -> void:
	_deploy_overlay = ColorRect.new()
	_deploy_overlay.name = "DeployTransitionOverlay"
	_deploy_overlay.set_anchors_preset(Control.PRESET_FULL_RECT)
	_deploy_overlay.color = Color(0.03, 0.04, 0.06, 0.98)
	_deploy_overlay.visible = false
	add_child(_deploy_overlay)

	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	_deploy_overlay.add_child(center)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 14)
	center.add_child(vbox)

	_deploy_title_label = Label.new()
	_deploy_title_label.text = "DEPLOYING TO QUARANTINE ZONE"
	_deploy_title_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_deploy_title_label.add_theme_font_size_override("font_size", 34)
	_deploy_title_label.add_theme_color_override("font_color", Color(0.98, 0.80, 0.28))
	vbox.add_child(_deploy_title_label)

	_deploy_sector_label = Label.new()
	_deploy_sector_label.text = "ASHFALL INDUSTRIAL  |  SEED #000000"
	_deploy_sector_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_deploy_sector_label.add_theme_font_size_override("font_size", 20)
	_deploy_sector_label.add_theme_color_override("font_color", Color(0.42, 0.94, 0.72))
	vbox.add_child(_deploy_sector_label)

	_deploy_loadout_label = Label.new()
	_deploy_loadout_label.text = "ACTIVE LOADOUT: KESTREL 9MM | 100 HP"
	_deploy_loadout_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_deploy_loadout_label.add_theme_font_size_override("font_size", 16)
	_deploy_loadout_label.add_theme_color_override("font_color", Color(0.84, 0.88, 0.94))
	vbox.add_child(_deploy_loadout_label)

	_deploy_status_label = Label.new()
	_deploy_status_label.text = "TRANSIT BUS EN ROUTE..."
	_deploy_status_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_deploy_status_label.add_theme_font_size_override("font_size", 14)
	_deploy_status_label.add_theme_color_override("font_color", Color(0.62, 0.68, 0.76))
	vbox.add_child(_deploy_status_label)


func _build_bottom_points_panel() -> void:
	var panel := _create_hud_panel(Vector2.ZERO, Vector2(280, 62))
	panel.set_anchors_preset(Control.PRESET_BOTTOM_LEFT)
	panel.offset_left = 24
	panel.offset_top = -170
	panel.offset_right = 304
	panel.offset_bottom = -108
	var p_style := StyleBoxFlat.new()
	p_style.bg_color = Color(0.08, 0.09, 0.12, 0.84)
	p_style.border_color = Color(0.98, 0.80, 0.28, 0.72)
	p_style.set_border_width_all(1)
	p_style.set_corner_radius_all(6)
	panel.add_theme_stylebox_override("panel", p_style)
	_combat_group.add_child(panel)

	var hbox := HBoxContainer.new()
	hbox.set_anchors_preset(Control.PRESET_FULL_RECT)
	hbox.offset_left = 14
	hbox.offset_top = 6
	hbox.offset_right = -14
	hbox.offset_bottom = -6
	panel.add_child(hbox)

	var tag_lbl := Label.new()
	tag_lbl.text = "POINTS"
	tag_lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	tag_lbl.add_theme_font_size_override("font_size", 13)
	tag_lbl.add_theme_color_override("font_color", Color(0.84, 0.80, 0.64))
	tag_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	hbox.add_child(tag_lbl)

	_points_label = Label.new()
	_points_label.text = "500 PTS"
	_points_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_points_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_points_label.add_theme_font_size_override("font_size", 28)
	_points_label.add_theme_color_override("font_color", Color(1.0, 0.86, 0.30))
	_points_label.add_theme_color_override("font_outline_color", Color(0.0, 0.0, 0.0, 0.85))
	_points_label.add_theme_constant_override("outline_size", 4)
	hbox.add_child(_points_label)

	# Floating point gain/spend pop-up container anchored immediately to the right of the Points card
	_points_popup_container = Control.new()
	_points_popup_container.name = "PointsPopupContainer"
	_points_popup_container.set_anchors_preset(Control.PRESET_BOTTOM_LEFT)
	_points_popup_container.offset_left = 314
	_points_popup_container.offset_top = -168
	_points_popup_container.offset_right = 490
	_points_popup_container.offset_bottom = -110
	_points_popup_container.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_combat_group.add_child(_points_popup_container)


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
	var panel := _create_hud_panel(Vector2.ZERO, Vector2(316, 134))
	panel.set_anchors_preset(Control.PRESET_BOTTOM_RIGHT)
	panel.offset_left = -340
	panel.offset_top = -156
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
	_weapon_name_label.add_theme_font_size_override("font_size", 14)
	_weapon_name_label.add_theme_color_override("font_color", Color(0.76, 0.82, 0.90))
	vbox.add_child(_weapon_name_label)

	_ammo_label = Label.new()
	_ammo_label.text = "12 / 96"
	_ammo_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_ammo_label.add_theme_font_size_override("font_size", 30)
	_ammo_label.add_theme_color_override("font_color", Color(0.96, 0.97, 0.99))
	vbox.add_child(_ammo_label)

	_weapon_slots_label = Label.new()
	_weapon_slots_label.text = "[1] >KESTREL 9MM<"
	_weapon_slots_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_weapon_slots_label.add_theme_font_size_override("font_size", 11)
	_weapon_slots_label.add_theme_color_override("font_color", Color(0.68, 0.78, 0.88))
	vbox.add_child(_weapon_slots_label)

	_grenade_label = Label.new()
	_grenade_label.text = "[V] MELEE  |  FRAG [G]: 0 (Locked)"
	_grenade_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_grenade_label.add_theme_font_size_override("font_size", 12)
	_grenade_label.add_theme_color_override("font_color", Color(0.56, 0.62, 0.68))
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

	var card := _create_modal_card(Vector2(450, 632))
	center.add_child(card)

	var vbox := VBoxContainer.new()
	vbox.set_anchors_preset(Control.PRESET_FULL_RECT)
	vbox.offset_left = 26
	vbox.offset_top = 20
	vbox.offset_right = -26
	vbox.offset_bottom = -20
	vbox.add_theme_constant_override("separation", 9)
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

	# Floating Damage Numbers toggle row
	var dmg_row := HBoxContainer.new()
	vbox.add_child(dmg_row)
	var dmg_lbl := Label.new()
	dmg_lbl.text = "Floating Damage Numbers"
	dmg_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	dmg_row.add_child(dmg_lbl)
	_dmg_numbers_toggle = CheckButton.new()
	_dmg_numbers_toggle.button_pressed = GameSettings.show_damage_numbers
	_dmg_numbers_toggle.text = "ON" if GameSettings.show_damage_numbers else "OFF"
	_dmg_numbers_toggle.toggled.connect(_on_damage_numbers_toggled)
	dmg_row.add_child(_dmg_numbers_toggle)

	# Action buttons
	var btn_resume := _create_action_button("RESUME", Color(0.18, 0.56, 0.34))
	btn_resume.pressed.connect(func() -> void: resume_requested.emit())
	vbox.add_child(btn_resume)

	_btn_multiplayer_lobby = _create_action_button("MULTIPLAYER LOBBY (CO-OP / LAN)", Color(0.18, 0.42, 0.72))
	_btn_multiplayer_lobby.pressed.connect(func() -> void: multiplayer_lobby_requested.emit())
	vbox.add_child(_btn_multiplayer_lobby)

	var btn_save_data := _create_action_button("SAVE DATA (EXPORT / IMPORT)", Color(0.20, 0.44, 0.60))
	btn_save_data.pressed.connect(func() -> void: save_data_requested.emit())
	vbox.add_child(btn_save_data)

	_btn_debug_points_pause = _create_action_button("[DEBUG] +5000 RUN POINTS", Color(0.46, 0.24, 0.54))
	_btn_debug_points_pause.pressed.connect(func() -> void: debug_add_points_requested.emit())
	vbox.add_child(_btn_debug_points_pause)

	_btn_debug_bus_pause = _create_action_button("[DEBUG] SUMMON EVAC BUS NOW", Color(0.24, 0.48, 0.30))
	_btn_debug_bus_pause.pressed.connect(func() -> void: debug_summon_bus_requested.emit())
	vbox.add_child(_btn_debug_bus_pause)

	_btn_return_hub_pause = _create_action_button("ABORT RUN — RETURN TO HUB", Color(0.46, 0.36, 0.18))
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

	var card := _create_modal_card(Vector2(560, 440))
	center.add_child(card)

	var vbox := VBoxContainer.new()
	vbox.set_anchors_preset(Control.PRESET_FULL_RECT)
	vbox.offset_left = 28
	vbox.offset_top = 24
	vbox.offset_right = -28
	vbox.offset_bottom = -24
	vbox.add_theme_constant_override("separation", 10)
	card.add_child(vbox)

	_debrief_title_label = Label.new()
	_debrief_title_label.text = "YOU WERE OVERRUN"
	_debrief_title_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_debrief_title_label.add_theme_font_size_override("font_size", 30)
	_debrief_title_label.add_theme_color_override("font_color", Color(0.98, 0.28, 0.22))
	vbox.add_child(_debrief_title_label)

	_summary_sector_label = Label.new()
	_summary_sector_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_summary_sector_label.add_theme_font_size_override("font_size", 15)
	_summary_sector_label.add_theme_color_override("font_color", Color(0.72, 0.78, 0.86))
	vbox.add_child(_summary_sector_label)

	_summary_time_label = Label.new()
	_summary_time_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_summary_time_label.add_theme_font_size_override("font_size", 18)
	vbox.add_child(_summary_time_label)

	_summary_kills_label = Label.new()
	_summary_kills_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_summary_kills_label.add_theme_font_size_override("font_size", 18)
	vbox.add_child(_summary_kills_label)

	_summary_headshots_label = Label.new()
	_summary_headshots_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_summary_headshots_label.add_theme_font_size_override("font_size", 17)
	_summary_headshots_label.add_theme_color_override("font_color", Color(0.92, 0.86, 0.68))
	vbox.add_child(_summary_headshots_label)

	_summary_scraps_label = Label.new()
	_summary_scraps_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_summary_scraps_label.add_theme_font_size_override("font_size", 18)
	_summary_scraps_label.add_theme_color_override("font_color", Color(1.0, 0.82, 0.26))
	vbox.add_child(_summary_scraps_label)

	_summary_balance_label = Label.new()
	_summary_balance_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_summary_balance_label.add_theme_font_size_override("font_size", 14)
	_summary_balance_label.add_theme_color_override("font_color", Color(0.70, 0.90, 0.78))
	vbox.add_child(_summary_balance_label)

	var spacer := Control.new()
	spacer.custom_minimum_size = Vector2(0, 8)
	vbox.add_child(spacer)

	var btn_return_hub := _create_action_button("RETURN TO SAFE HUB", Color(0.20, 0.62, 0.36))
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
	style.bg_color = Color(0.07, 0.09, 0.12, 0.76)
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
	btn.custom_minimum_size = Vector2(0, 38)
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


func _on_damage_numbers_toggled(enabled: bool) -> void:
	GameSettings.set_show_damage_numbers(enabled)
	if _dmg_numbers_toggle != null:
		_dmg_numbers_toggle.text = "ON" if enabled else "OFF"

