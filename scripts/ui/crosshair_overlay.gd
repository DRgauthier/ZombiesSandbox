class_name CrosshairOverlay
extends Control

## Programmatic dynamic tactical crosshair and body/headshot hitmarker renderer.

var spread_pixels: float = 0.0
var is_reloading: bool = false

var _hitmarker_timer: float = 0.0
var _hitmarker_duration: float = 0.14
var _hitmarker_is_headshot: bool = false
var _hitmarker_is_kill: bool = false


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_preset(Control.PRESET_FULL_RECT)


func trigger_hitmarker(is_headshot: bool, is_kill: bool) -> void:
	_hitmarker_is_headshot = is_headshot
	_hitmarker_is_kill = is_kill
	_hitmarker_duration = 0.22 if is_headshot else 0.14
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

	# Hitmarker X flash
	if _hitmarker_timer > 0.0:
		var alpha: float = clampf(_hitmarker_timer / _hitmarker_duration, 0.0, 1.0)
		var hm_color: Color
		if _hitmarker_is_headshot:
			hm_color = Color(1.0, 0.24, 0.16, alpha)
		elif _hitmarker_is_kill:
			hm_color = Color(1.0, 0.78, 0.24, alpha)
		else:
			hm_color = Color(1.0, 1.0, 1.0, alpha)

		var inner: float = 6.0 if not _hitmarker_is_headshot else 7.0
		var outer: float = 15.0 if not _hitmarker_is_headshot else 20.0
		var width: float = 2.4 if not _hitmarker_is_headshot else 3.2

		var diags: Array[Vector2] = [
			Vector2(-1.0, -1.0).normalized(),
			Vector2(1.0, -1.0).normalized(),
			Vector2(-1.0, 1.0).normalized(),
			Vector2(1.0, 1.0).normalized(),
		]
		for diag in diags:
			draw_line(center + diag * inner, center + diag * outer, Color(0.0, 0.0, 0.0, alpha * 0.7), width + 2.0, true)
			draw_line(center + diag * inner, center + diag * outer, hm_color, width, true)

		# Extra crisp gold inner accent on headshots
		if _hitmarker_is_headshot:
			var accent := Color(1.0, 0.86, 0.30, alpha)
			for diag in diags:
				draw_line(center + diag * (outer + 2.0), center + diag * (outer + 6.0), accent, 2.0, true)
