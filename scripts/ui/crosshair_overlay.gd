class_name CrosshairOverlay
extends Control

## Programmatic dynamic tactical crosshair and standard / armored / critical-headshot hitmarker renderer.

var spread_pixels: float = 0.0
var is_reloading: bool = false

var _hitmarker_timer: float = 0.0
var _hitmarker_duration: float = 0.14
var _hitmarker_is_headshot: bool = false
var _hitmarker_is_kill: bool = false
var _hitmarker_is_armor: bool = false


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_preset(Control.PRESET_FULL_RECT)


func trigger_hitmarker(is_headshot: bool, is_kill: bool, is_armor: bool = false) -> void:
	_hitmarker_is_headshot = is_headshot
	_hitmarker_is_kill = is_kill
	_hitmarker_is_armor = is_armor and not is_headshot
	_hitmarker_duration = 0.24 if is_headshot else (0.18 if is_kill else 0.14)
	_hitmarker_timer = _hitmarker_duration
	queue_redraw()


func _process(delta: float) -> void:
	var needs_redraw: bool = false
	if _hitmarker_timer > 0.0:
		_hitmarker_timer = maxf(0.0, _hitmarker_timer - delta)
		needs_redraw = true
	if needs_redraw or is_visible_in_tree():
		queue_redraw()


func _draw() -> void:
	var center: Vector2 = size * 0.5
	var gap: float = 7.0 + spread_pixels
	var tick_len: float = 8.0
	var thickness: float = 2.0
	var crosshair_alpha: float = 0.35 if is_reloading else 0.88
	var base_color := Color(0.95, 0.97, 1.0, crosshair_alpha)
	var shadow_color := Color(0.0, 0.0, 0.0, crosshair_alpha * 0.65)

	# 4 tactical ticks (N, S, E, W) with subtle dark outline for readability against bright flashes
	var dirs: Array[Vector2] = [Vector2.UP, Vector2.DOWN, Vector2.LEFT, Vector2.RIGHT]
	for d in dirs:
		var p1: Vector2 = center + d * gap
		var p2: Vector2 = center + d * (gap + tick_len)
		draw_line(p1, p2, shadow_color, thickness + 2.0, true)
		draw_line(p1, p2, base_color, thickness, true)

	# Center precision dot
	draw_circle(center, 1.8, shadow_color)
	draw_circle(center, 1.1, base_color)

	# Hitmarker X flash with snappy pop-in scale impulse
	if _hitmarker_timer > 0.0:
		var t_norm: float = clampf(_hitmarker_timer / maxf(_hitmarker_duration, 0.01), 0.0, 1.0)
		var alpha: float = clampf(t_norm * 1.25, 0.0, 1.0)
		var pop: float = 1.0 + 0.32 * pow(t_norm, 2.0)

		var hm_color: Color
		if _hitmarker_is_headshot:
			hm_color = Color(1.0, 0.22, 0.14, alpha)
		elif _hitmarker_is_armor:
			hm_color = Color(0.56, 0.80, 1.0, alpha)
		elif _hitmarker_is_kill:
			hm_color = Color(1.0, 0.80, 0.22, alpha)
		else:
			hm_color = Color(1.0, 1.0, 1.0, alpha)

		var inner: float = (7.0 if _hitmarker_is_headshot else 5.5) * pop
		var outer: float = (20.5 if _hitmarker_is_headshot else (13.5 if _hitmarker_is_armor else 15.5)) * pop
		var width: float = 3.2 if _hitmarker_is_headshot else (2.6 if _hitmarker_is_kill else 2.3)

		var diags: Array[Vector2] = [
			Vector2(-1.0, -1.0).normalized(),
			Vector2(1.0, -1.0).normalized(),
			Vector2(-1.0, 1.0).normalized(),
			Vector2(1.0, 1.0).normalized(),
		]
		for diag in diags:
			draw_line(center + diag * inner, center + diag * outer, Color(0.0, 0.0, 0.0, alpha * 0.72), width + 2.0, true)
			draw_line(center + diag * inner, center + diag * outer, hm_color, width, true)

		# Extra crisp gold double-chevron outer accents on critical/headshot hits
		if _hitmarker_is_headshot:
			var accent := Color(1.0, 0.88, 0.28, alpha)
			for diag in diags:
				draw_line(center + diag * (outer + 2.5), center + diag * (outer + 7.5), Color(0.0, 0.0, 0.0, alpha * 0.65), 4.0, true)
				draw_line(center + diag * (outer + 2.5), center + diag * (outer + 7.5), accent, 2.2, true)
		elif _hitmarker_is_armor:
			# Subtle steel shield diamond cue around center when bullets glance off Brute armor
			var r: float = 10.0 * pop
			var pts: Array[Vector2] = [
				center + Vector2(0.0, -r),
				center + Vector2(r, 0.0),
				center + Vector2(0.0, r),
				center + Vector2(-r, 0.0),
			]
			var rim := Color(0.64, 0.86, 1.0, alpha * 0.8)
			for i in range(4):
				draw_line(pts[i], pts[(i + 1) % 4], rim, 1.6, true)
