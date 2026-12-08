class_name InputHelper
extends RefCounted

## Utility helpers for FPS input actions, mouse capture state, and pause management.


static func ensure_input_actions() -> void:
	_ensure_key_action(&"move_forward", [KEY_W, KEY_UP])
	_ensure_key_action(&"move_backward", [KEY_S, KEY_DOWN])
	_ensure_key_action(&"move_left", [KEY_A, KEY_LEFT])
	_ensure_key_action(&"move_right", [KEY_D, KEY_RIGHT])
	_ensure_key_action(&"sprint", [KEY_SHIFT])
	_ensure_key_action(&"jump", [KEY_SPACE])
	_ensure_key_action(&"reload", [KEY_R])
	_ensure_key_action(&"interact", [KEY_E])
	_ensure_key_action(&"throw_grenade", [KEY_G])
	_ensure_mouse_action(&"fire", MOUSE_BUTTON_LEFT)


static func capture_mouse() -> void:
	if DisplayServer.get_name() == "headless":
		return
	Input.set_mouse_mode(Input.MOUSE_MODE_CAPTURED)


static func release_mouse() -> void:
	if DisplayServer.get_name() == "headless":
		return
	Input.set_mouse_mode(Input.MOUSE_MODE_VISIBLE)


static func is_mouse_captured() -> bool:
	return Input.get_mouse_mode() == Input.MOUSE_MODE_CAPTURED


static func set_tree_paused(tree: SceneTree, paused: bool) -> void:
	if tree == null:
		return
	tree.paused = paused
	if paused:
		release_mouse()
	else:
		capture_mouse()


static func _ensure_key_action(action_name: StringName, keys: Array[Key]) -> void:
	if not InputMap.has_action(action_name):
		InputMap.add_action(action_name)
	if InputMap.action_get_events(action_name).is_empty():
		for key_code in keys:
			var ev := InputEventKey.new()
			ev.physical_keycode = key_code
			InputMap.action_add_event(action_name, ev)


static func _ensure_mouse_action(action_name: StringName, button: MouseButton) -> void:
	if not InputMap.has_action(action_name):
		InputMap.add_action(action_name)
	if InputMap.action_get_events(action_name).is_empty():
		var ev := InputEventMouseButton.new()
		ev.button_index = button
		InputMap.action_add_event(action_name, ev)
