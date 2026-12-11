class_name FlickerLight
extends Node

## Procedural light flicker driver. Attach as a child of any Light3D (OmniLight3D / SpotLight3D).
## Optionally drives an emissive material in sync (StandardMaterial3D emission energy or a
## GrimeMaterials sign ShaderMaterial "energy" parameter) so the tube/bulb mesh dims with the light.

enum Mode {
	FLUORESCENT, ## Mostly steady tube with random stutters, dropouts and a faint mains hum
	WARM, ## Smooth organic wobble (amber machine glow, tungsten bulbs, fire)
	STROBE, ## Red emergency strobe: sharp periodic pulse
	DYING, ## Failing tube: long dark periods punctuated by sputtering bursts
}

@export var mode: Mode = Mode.FLUORESCENT
@export var strength: float = 0.6
@export var speed: float = 1.0

var _light: Light3D
var _base_energy: float = 1.0
var _material: Material
var _mat_base_energy: float = 1.0
var _t: float = 0.0
var _seed: float = 0.0
var _stutter_timer: float = 0.0
var _stutter_left: float = 0.0
var _next_stutter: float = 2.0


static func attach(light: Light3D, flicker_mode: Mode = Mode.FLUORESCENT, flicker_strength: float = 0.6, emissive: Material = null) -> FlickerLight:
	var f := FlickerLight.new()
	f.name = "Flicker"
	f.mode = flicker_mode
	f.strength = flicker_strength
	f._material = emissive
	light.add_child(f)
	return f


func _ready() -> void:
	_light = get_parent() as Light3D
	if _light == null:
		set_process(false)
		return
	_base_energy = _light.light_energy
	_seed = randf() * 100.0
	_t = randf() * 10.0
	_next_stutter = randf_range(1.5, 7.0)
	if _material is StandardMaterial3D:
		_mat_base_energy = (_material as StandardMaterial3D).emission_energy_multiplier
	elif _material is ShaderMaterial:
		var e = (_material as ShaderMaterial).get_shader_parameter("energy")
		_mat_base_energy = float(e) if e != null else 1.0
	# Lights are pure visuals; never run flicker work on a headless server.
	if DisplayServer.get_name() == "headless":
		set_process(false)


func _process(delta: float) -> void:
	_t += delta * speed
	var f: float = 1.0
	match mode:
		Mode.FLUORESCENT:
			f = 1.0 - 0.03 * sin(_t * 377.0)
			_stutter_timer += delta
			if _stutter_left > 0.0:
				_stutter_left -= delta
				f *= 0.15 + 0.85 * float(int(_t * 31.0 + _seed) % 3 != 0)
			elif _stutter_timer >= _next_stutter:
				_stutter_timer = 0.0
				_stutter_left = randf_range(0.06, 0.45)
				_next_stutter = randf_range(2.0, 9.0)
		Mode.WARM:
			f = 0.9 + 0.06 * sin(_t * 2.3 + _seed) + 0.04 * sin(_t * 7.1 + _seed * 2.0)
		Mode.STROBE:
			var ph: float = fmod(_t * 1.1 + _seed, 1.0)
			f = 0.08 + 0.92 * pow(maxf(0.0, 1.0 - ph * 3.2), 2.0)
		Mode.DYING:
			_stutter_timer += delta
			if _stutter_left > 0.0:
				_stutter_left -= delta
				f = 0.2 + 0.8 * float(randf() > 0.45)
			else:
				f = 0.05
				if _stutter_timer >= _next_stutter:
					_stutter_timer = 0.0
					_stutter_left = randf_range(0.3, 1.6)
					_next_stutter = randf_range(1.0, 4.5)
	var k: float = lerpf(1.0, f, clampf(strength, 0.0, 1.0)) if mode != Mode.STROBE else f
	_light.light_energy = _base_energy * k
	if _material is StandardMaterial3D:
		(_material as StandardMaterial3D).emission_energy_multiplier = _mat_base_energy * k
	elif _material is ShaderMaterial:
		(_material as ShaderMaterial).set_shader_parameter("energy", _mat_base_energy * k)
