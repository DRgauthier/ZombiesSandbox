extends Node

## Global runtime settings singleton (Autoload: GameSettings).
## Designed to extend naturally with persisted settings and roguelike meta-options in later milestones.

signal sensitivity_changed(new_value: float)
signal master_audio_toggled(enabled: bool)
signal master_volume_changed(linear_volume: float)
signal damage_numbers_toggled(enabled: bool)

const MIN_SENSITIVITY := 0.05
const MAX_SENSITIVITY := 0.60
const DEFAULT_SENSITIVITY := 0.18

var mouse_sensitivity: float = DEFAULT_SENSITIVITY
var master_audio_enabled: bool = true
var master_volume_linear: float = 0.85
var show_damage_numbers: bool = true
var base_fov: float = 78.0
var sprint_fov_bonus: float = 8.5
var ads_fov_offset: float = -10.0


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_apply_audio_bus_settings()


func set_mouse_sensitivity(value: float) -> void:
	var clamped: float = clampf(value, MIN_SENSITIVITY, MAX_SENSITIVITY)
	if is_equal_approx(clamped, mouse_sensitivity):
		return
	mouse_sensitivity = clamped
	sensitivity_changed.emit(mouse_sensitivity)


func set_master_audio_enabled(enabled: bool) -> void:
	if enabled == master_audio_enabled:
		return
	master_audio_enabled = enabled
	_apply_audio_bus_settings()
	master_audio_toggled.emit(master_audio_enabled)


func set_master_volume_linear(value: float) -> void:
	var clamped: float = clampf(value, 0.0, 1.0)
	if is_equal_approx(clamped, master_volume_linear):
		return
	master_volume_linear = clamped
	_apply_audio_bus_settings()
	master_volume_changed.emit(master_volume_linear)


func set_show_damage_numbers(enabled: bool) -> void:
	if enabled == show_damage_numbers:
		return
	show_damage_numbers = enabled
	damage_numbers_toggled.emit(show_damage_numbers)


func _apply_audio_bus_settings() -> void:
	if DisplayServer.get_name() == "headless":
		return
	var master_idx: int = AudioServer.get_bus_index("Master")
	if master_idx < 0:
		return
	AudioServer.set_bus_mute(master_idx, not master_audio_enabled)
	var db: float = linear_to_db(maxf(master_volume_linear, 0.0001))
	AudioServer.set_bus_volume_db(master_idx, db)
