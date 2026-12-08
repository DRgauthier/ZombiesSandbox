extends Node

## Procedural sound effects synthesizer (Autoload: AudioManager).
## Generates all Milestone 1 SFX in GDScript and plays them via AudioStreamGenerator
## with zero external audio assets.

const SAMPLE_RATE: float = 22050.0
const STREAM_BUFFER_LENGTH: float = 0.20
const POOL_2D_SIZE: int = 12
const POOL_3D_SIZE: int = 10

class SynthVoice:
	var player: Node
	var samples: PackedVector2Array
	var cursor: int = 0
	var tail_frames: int = 0
	var active: bool = false

var _voices_2d: Array[SynthVoice] = []
var _voices_3d: Array[SynthVoice] = []
var _next_2d_idx: int = 0
var _next_3d_idx: int = 0

var _rng := RandomNumberGenerator.new()

# Pre-synthesized base buffers for instant low-latency playback (with slight variation variants)
var _buf_gunshot: Array[PackedVector2Array] = []
var _buf_dry_fire: PackedVector2Array
var _buf_reload: PackedVector2Array
var _buf_hitmarker: PackedVector2Array
var _buf_headshot: PackedVector2Array
var _buf_player_hit: PackedVector2Array
var _buf_zombie_groans: Array[PackedVector2Array] = []
var _buf_zombie_death: PackedVector2Array
var _buf_wave_start: PackedVector2Array
var _buf_wave_clear: PackedVector2Array


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_rng.randomize()
	_build_voice_pools()
	_presynthesize_sfx()


func _process(_delta: float) -> void:
	_service_voice_pool(_voices_2d)
	_service_voice_pool(_voices_3d)


func play_gunshot() -> void:
	if _buf_gunshot.is_empty():
		return
	var variant: PackedVector2Array = _buf_gunshot[_rng.randi() % _buf_gunshot.size()]
	_trigger_2d(variant, -2.5)


func play_dry_fire() -> void:
	_trigger_2d(_buf_dry_fire, -5.0)


func play_reload() -> void:
	_trigger_2d(_buf_reload, -4.0)


func play_hitmarker() -> void:
	_trigger_2d(_buf_hitmarker, -3.5)


func play_headshot_ping() -> void:
	_trigger_2d(_buf_headshot, -2.0)


func play_player_hit() -> void:
	_trigger_2d(_buf_player_hit, -1.5)


func play_wave_start() -> void:
	_trigger_2d(_buf_wave_start, -5.0)


func play_wave_clear() -> void:
	_trigger_2d(_buf_wave_clear, -5.0)


func play_zombie_groan(world_pos: Vector3) -> void:
	if _buf_zombie_groans.is_empty():
		return
	var variant: PackedVector2Array = _buf_zombie_groans[_rng.randi() % _buf_zombie_groans.size()]
	_trigger_3d(variant, world_pos, -4.0, 28.0)


func play_zombie_death(world_pos: Vector3) -> void:
	_trigger_3d(_buf_zombie_death, world_pos, -4.0, 26.0)


func _build_voice_pools() -> void:
	for i in range(POOL_2D_SIZE):
		var p := AudioStreamPlayer.new()
		p.name = "Sfx2D_%d" % i
		var gen := AudioStreamGenerator.new()
		gen.mix_rate = SAMPLE_RATE
		gen.buffer_length = STREAM_BUFFER_LENGTH
		p.stream = gen
		p.bus = &"Master"
		add_child(p)
		var voice := SynthVoice.new()
		voice.player = p
		_voices_2d.append(voice)

	for i in range(POOL_3D_SIZE):
		var p3 := AudioStreamPlayer3D.new()
		p3.name = "Sfx3D_%d" % i
		var gen3 := AudioStreamGenerator.new()
		gen3.mix_rate = SAMPLE_RATE
		gen3.buffer_length = STREAM_BUFFER_LENGTH
		p3.stream = gen3
		p3.bus = &"Master"
		p3.attenuation_model = AudioStreamPlayer3D.ATTENUATION_INVERSE_DISTANCE
		p3.unit_size = 5.5
		p3.max_distance = 32.0
		add_child(p3)
		var voice3 := SynthVoice.new()
		voice3.player = p3
		_voices_3d.append(voice3)


func _trigger_2d(samples: PackedVector2Array, volume_db: float) -> void:
	if samples.is_empty():
		return
	var voice: SynthVoice = _voices_2d[_next_2d_idx]
	_next_2d_idx = (_next_2d_idx + 1) % _voices_2d.size()
	var p := voice.player as AudioStreamPlayer
	p.stop()
	p.volume_db = volume_db
	p.play()
	_arm_voice(voice, samples)


func _trigger_3d(samples: PackedVector2Array, world_pos: Vector3, volume_db: float, max_dist: float) -> void:
	if samples.is_empty():
		return
	var voice: SynthVoice = _voices_3d[_next_3d_idx]
	_next_3d_idx = (_next_3d_idx + 1) % _voices_3d.size()
	var p := voice.player as AudioStreamPlayer3D
	p.stop()
	p.global_position = world_pos
	p.volume_db = volume_db
	p.max_distance = max_dist
	p.play()
	_arm_voice(voice, samples)


func _arm_voice(voice: SynthVoice, samples: PackedVector2Array) -> void:
	voice.samples = samples
	voice.cursor = 0
	voice.tail_frames = int(SAMPLE_RATE * 0.08)
	voice.active = true
	_push_available_frames(voice)


func _service_voice_pool(pool: Array[SynthVoice]) -> void:
	for voice in pool:
		if not voice.active:
			continue
		_push_available_frames(voice)


func _push_available_frames(voice: SynthVoice) -> void:
	var playback_variant: Variant = voice.player.call("get_stream_playback")
	if not (playback_variant is AudioStreamGeneratorPlayback):
		voice.active = false
		return
	var pb := playback_variant as AudioStreamGeneratorPlayback
	var available: int = pb.get_frames_available()
	if available <= 0:
		return

	var remaining_samples: int = voice.samples.size() - voice.cursor
	if remaining_samples > 0:
		var count: int = mini(available, remaining_samples)
		var chunk: PackedVector2Array = voice.samples.slice(voice.cursor, voice.cursor + count)
		pb.push_buffer(chunk)
		voice.cursor += count
		available -= count

	if voice.cursor >= voice.samples.size() and available > 0:
		var silence_count: int = mini(available, voice.tail_frames)
		if silence_count > 0:
			var silence := PackedVector2Array()
			silence.resize(silence_count)
			pb.push_buffer(silence)
			voice.tail_frames -= silence_count
		if voice.tail_frames <= 0:
			voice.active = false
			voice.player.call("stop")


func _presynthesize_sfx() -> void:
	_buf_gunshot.clear()
	for i in range(4):
		var pitch_scale: float = 0.94 + float(i) * 0.04
		_buf_gunshot.append(_synth_gunshot(pitch_scale))

	_buf_dry_fire = _synth_dry_fire()
	_buf_reload = _synth_reload()
	_buf_hitmarker = _synth_hitmarker()
	_buf_headshot = _synth_headshot_ping()
	_buf_player_hit = _synth_player_hit()

	_buf_zombie_groans.clear()
	for i in range(4):
		_buf_zombie_groans.append(_synth_zombie_groan(82.0 + float(i) * 14.0, 0.72 + float(i) * 0.14))

	_buf_zombie_death = _synth_zombie_death()
	_buf_wave_start = _synth_wave_stinger(false)
	_buf_wave_clear = _synth_wave_stinger(true)


func _synth_gunshot(pitch_scale: float) -> PackedVector2Array:
	var duration: float = 0.24
	var total: int = int(SAMPLE_RATE * duration)
	var out := PackedVector2Array()
	out.resize(total)

	var phase_body: float = 0.0
	var lp_noise: float = 0.0
	var hp_prev_in: float = 0.0
	var hp_prev_out: float = 0.0

	for i in range(total):
		var t: float = float(i) / SAMPLE_RATE
		var white: float = _rng.randf_range(-1.0, 1.0)

		# High-passed muzzle crack transient
		var hp: float = 0.78 * (hp_prev_out + white - hp_prev_in)
		hp_prev_in = white
		hp_prev_out = hp
		var crack_env: float = exp(-t * 58.0)

		# Punchy downward bass thump
		var freq: float = (230.0 * exp(-t * 36.0) + 54.0) * pitch_scale
		phase_body += TAU * freq / SAMPLE_RATE
		var thump: float = sin(phase_body) * exp(-t * 24.0)

		# Low-passed blast body + metallic slide tail
		lp_noise = lerpf(lp_noise, white, 0.22)
		var blast_env: float = exp(-t * 17.5)
		var slide_clack: float = 0.0
		if t > 0.025 and t < 0.065:
			var st: float = t - 0.025
			slide_clack = sin(TAU * 1850.0 * pitch_scale * st) * exp(-st * 95.0) * 0.28

		var sample: float = hp * crack_env * 0.85 + thump * 0.75 + lp_noise * blast_env * 0.55 + slide_clack
		# Soft clip saturation for punch
		sample = tanh(sample * 1.45) * 0.88
		out[i] = Vector2(sample, sample)
	return out


func _synth_dry_fire() -> PackedVector2Array:
	var duration: float = 0.075
	var total: int = int(SAMPLE_RATE * duration)
	var out := PackedVector2Array()
	out.resize(total)

	for i in range(total):
		var t: float = float(i) / SAMPLE_RATE
		var env: float = exp(-t * 110.0)
		var click: float = (sin(TAU * 2400.0 * t) * 0.5 + sin(TAU * 4150.0 * t) * 0.35 + _rng.randf_range(-0.4, 0.4)) * env
		out[i] = Vector2(click * 0.7, click * 0.7)
	return out


func _synth_reload() -> PackedVector2Array:
	var duration: float = 1.25
	var total: int = int(SAMPLE_RATE * duration)
	var out := PackedVector2Array()
	out.resize(total)

	var lp: float = 0.0
	for i in range(total):
		var t: float = float(i) / SAMPLE_RATE
		var s: float = 0.0
		var white: float = _rng.randf_range(-1.0, 1.0)
		lp = lerpf(lp, white, 0.18)

		# 1) Mag release click + slide-out scrape (0.08s - 0.30s)
		if t >= 0.08 and t < 0.30:
			var lt: float = t - 0.08
			s += (sin(TAU * 1900.0 * lt) * exp(-lt * 95.0) * 0.45)
			s += lp * sin(PI * clampf(lt / 0.22, 0.0, 1.0)) * 0.22

		# 2) Mag insert thud + latch click (0.58s - 0.78s)
		if t >= 0.58 and t < 0.78:
			var lt: float = t - 0.58
			s += sin(TAU * 170.0 * lt) * exp(-lt * 32.0) * 0.65
			s += (sin(TAU * 1350.0 * lt) + white * 0.3) * exp(-lt * 65.0) * 0.35

		# 3) Slide rack pull & release (0.90s - 1.18s)
		if t >= 0.90 and t < 1.03:
			var lt: float = t - 0.90
			s += (sin(TAU * 2200.0 * lt) * 0.4 + white * 0.35) * exp(-lt * 48.0) * 0.55
		if t >= 1.04 and t < 1.20:
			var lt: float = t - 1.04
			s += (sin(TAU * 2900.0 * lt) * 0.45 + sin(TAU * 920.0 * lt) * 0.35 + white * 0.35) * exp(-lt * 42.0) * 0.65

		s = clampf(s, -0.95, 0.95)
		out[i] = Vector2(s, s)
	return out


func _synth_hitmarker() -> PackedVector2Array:
	var duration: float = 0.065
	var total: int = int(SAMPLE_RATE * duration)
	var out := PackedVector2Array()
	out.resize(total)

	for i in range(total):
		var t: float = float(i) / SAMPLE_RATE
		var env: float = exp(-t * 95.0)
		var tick: float = (sin(TAU * 2650.0 * t) * 0.65 + sin(TAU * 1450.0 * t) * 0.35 + _rng.randf_range(-0.25, 0.25)) * env
		out[i] = Vector2(tick * 0.72, tick * 0.72)
	return out


func _synth_headshot_ping() -> PackedVector2Array:
	var duration: float = 0.28
	var total: int = int(SAMPLE_RATE * duration)
	var out := PackedVector2Array()
	out.resize(total)

	for i in range(total):
		var t: float = float(i) / SAMPLE_RATE
		# Crisp impact crunch at t=0 + shimmering metallic helmet dink overtones
		var crunch: float = _rng.randf_range(-1.0, 1.0) * exp(-t * 95.0) * 0.45
		var ping1: float = sin(TAU * 1980.0 * t) * exp(-t * 14.0) * 0.52
		var ping2: float = sin(TAU * 3180.0 * t) * exp(-t * 19.0) * 0.34
		var ping3: float = sin(TAU * 4740.0 * t) * exp(-t * 28.0) * 0.22
		var s: float = tanh((crunch + ping1 + ping2 + ping3) * 1.15) * 0.85
		out[i] = Vector2(s, s)
	return out


func _synth_player_hit() -> PackedVector2Array:
	var duration: float = 0.26
	var total: int = int(SAMPLE_RATE * duration)
	var out := PackedVector2Array()
	out.resize(total)

	var phase: float = 0.0
	var lp: float = 0.0
	for i in range(total):
		var t: float = float(i) / SAMPLE_RATE
		var freq: float = 125.0 * exp(-t * 12.0) + 38.0
		phase += TAU * freq / SAMPLE_RATE
		var thud: float = sin(phase) * exp(-t * 14.0) * 0.82
		lp = lerpf(lp, _rng.randf_range(-1.0, 1.0), 0.16)
		var slash: float = lp * exp(-t * 24.0) * 0.55
		var s: float = tanh((thud + slash) * 1.35) * 0.88
		out[i] = Vector2(s, s)
	return out


func _synth_zombie_groan(base_freq: float, duration: float) -> PackedVector2Array:
	var total: int = int(SAMPLE_RATE * duration)
	var out := PackedVector2Array()
	out.resize(total)

	var phase: float = 0.0
	var lp: float = 0.0
	var formant_lp: float = 0.0
	for i in range(total):
		var t: float = float(i) / SAMPLE_RATE
		var u: float = t / duration
		var env: float = sin(PI * u)
		env = pow(maxf(env, 0.0), 0.75)

		# Pitch droop + guttural vocal rasp modulation
		var vibrato: float = sin(TAU * 7.5 * t) * 5.5 + sin(TAU * 23.0 * t) * 3.0
		var freq: float = base_freq * (1.05 - 0.34 * u) + vibrato
		phase += TAU * maxf(freq, 40.0) / SAMPLE_RATE

		# Saw-like pulse wave + throat noise
		var saw: float = fmod(phase / TAU, 1.0) * 2.0 - 1.0
		var sub: float = sin(phase * 0.5) * 0.45
		lp = lerpf(lp, _rng.randf_range(-1.0, 1.0), 0.12)
		var raw: float = saw * 0.48 + sub + lp * 0.25

		# Simple throat resonance filter
		formant_lp = lerpf(formant_lp, raw, 0.14)
		var s: float = tanh(formant_lp * 1.8) * env * 0.72
		out[i] = Vector2(s, s)
	return out


func _synth_zombie_death() -> PackedVector2Array:
	var duration: float = 0.46
	var total: int = int(SAMPLE_RATE * duration)
	var out := PackedVector2Array()
	out.resize(total)

	var phase: float = 0.0
	var lp: float = 0.0
	for i in range(total):
		var t: float = float(i) / SAMPLE_RATE
		var u: float = t / duration
		var env: float = (1.0 - u) * minf(u * 14.0, 1.0)
		var freq: float = 115.0 * exp(-t * 4.2) + 34.0
		phase += TAU * freq / SAMPLE_RATE
		var voice: float = (fmod(phase / TAU, 1.0) * 2.0 - 1.0) * 0.45
		lp = lerpf(lp, _rng.randf_range(-1.0, 1.0), 0.10)
		var s: float = tanh((voice + lp * 0.4) * 1.4) * env * 0.70
		out[i] = Vector2(s, s)
	return out


func _synth_wave_stinger(is_clear: bool) -> PackedVector2Array:
	var duration: float = 0.95
	var total: int = int(SAMPLE_RATE * duration)
	var out := PackedVector2Array()
	out.resize(total)

	var f1: float = 220.0 if is_clear else 146.83
	var f2: float = 277.18 if is_clear else 174.61
	var f3: float = 329.63 if is_clear else 220.0

	for i in range(total):
		var t: float = float(i) / SAMPLE_RATE
		var env: float = minf(t / 0.04, 1.0) * exp(-t * 2.6)
		var s: float = (
			sin(TAU * f1 * t) * 0.45 +
			sin(TAU * f2 * t) * 0.30 +
			sin(TAU * f3 * t) * 0.25 +
			sin(TAU * f1 * 0.5 * t) * 0.35
		) * env * 0.55
		out[i] = Vector2(s, s)
	return out
