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

# Milestone 2 procedural SFX buffers
var _buf_revolver_shot: Array[PackedVector2Array] = []
var _buf_merchant_chime: PackedVector2Array
var _buf_purchase_confirm: PackedVector2Array
var _buf_ui_error: PackedVector2Array
var _buf_save_confirm: PackedVector2Array
var _buf_bus_depart: PackedVector2Array
var _buf_grenade_throw: PackedVector2Array
var _buf_explosion: PackedVector2Array

# Milestone 3 procedural SFX buffers
var _buf_bus_horn: PackedVector2Array
var _buf_bus_brakes: PackedVector2Array
var _buf_beacon_activate: PackedVector2Array
var _buf_beacon_complete: PackedVector2Array
var _buf_extraction_tick: PackedVector2Array
var _buf_extraction_victory: PackedVector2Array
var _buf_ammo_pickup: PackedVector2Array

# Milestone 4 procedural SFX buffers
var _buf_melee_swing: PackedVector2Array
var _buf_melee_hit: PackedVector2Array
var _buf_rifle_shot: Array[PackedVector2Array] = []
var _buf_smg_shot: Array[PackedVector2Array] = []
var _buf_shotgun_shot: PackedVector2Array
var _buf_wonder_ray: PackedVector2Array
var _buf_wonder_tesla: PackedVector2Array
var _buf_pap_layer: PackedVector2Array
var _buf_wall_buy: PackedVector2Array
var _buf_mystery_jingle: PackedVector2Array
var _buf_mystery_reveal: PackedVector2Array
var _buf_teddy_laugh: PackedVector2Array
var _buf_pap_process: PackedVector2Array
var _buf_pap_ready: PackedVector2Array
var _buf_elem_fire: PackedVector2Array
var _buf_elem_shock: PackedVector2Array
var _buf_elem_cryo: PackedVector2Array

# Perk / Power-Up drop procedural SFX buffers
var _buf_powerup_spawn: PackedVector2Array
var _buf_powerup_max_ammo: PackedVector2Array
var _buf_powerup_insta_kill: PackedVector2Array
var _buf_powerup_nuke: PackedVector2Array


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


func play_revolver_shot() -> void:
	if _buf_revolver_shot.is_empty():
		return
	var variant: PackedVector2Array = _buf_revolver_shot[_rng.randi() % _buf_revolver_shot.size()]
	_trigger_2d(variant, -1.0)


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


func play_merchant_chime() -> void:
	_trigger_2d(_buf_merchant_chime, -3.5)


func play_purchase_confirm() -> void:
	_trigger_2d(_buf_purchase_confirm, -3.5)


func play_ui_error() -> void:
	_trigger_2d(_buf_ui_error, -4.5)


func play_save_confirm() -> void:
	_trigger_2d(_buf_save_confirm, -3.5)


func play_bus_depart() -> void:
	_trigger_2d(_buf_bus_depart, -3.0)


func play_bus_horn(world_pos: Vector3 = Vector3.ZERO, spatial: bool = false) -> void:
	if spatial:
		_trigger_3d(_buf_bus_horn, world_pos, 1.0, 95.0)
	_trigger_2d(_buf_bus_horn, -2.5 if not spatial else -7.5)


func play_bus_brakes(world_pos: Vector3 = Vector3.ZERO, spatial: bool = false) -> void:
	if spatial:
		_trigger_3d(_buf_bus_brakes, world_pos, -1.5, 48.0)
	else:
		_trigger_2d(_buf_bus_brakes, -4.0)


func play_beacon_activate() -> void:
	_trigger_2d(_buf_beacon_activate, -3.0)


func play_beacon_complete() -> void:
	_trigger_2d(_buf_beacon_complete, -2.5)


func play_extraction_tick() -> void:
	_trigger_2d(_buf_extraction_tick, -4.5)


func play_extraction_victory() -> void:
	_trigger_2d(_buf_extraction_victory, -2.5)


func play_ammo_pickup() -> void:
	_trigger_2d(_buf_ammo_pickup, -3.5)


func play_grenade_throw() -> void:
	_trigger_2d(_buf_grenade_throw, -4.5)


func play_explosion(world_pos: Vector3) -> void:
	_trigger_3d(_buf_explosion, world_pos, 0.5, 42.0)
	_trigger_2d(_buf_explosion, -6.5)


func play_zombie_groan(world_pos: Vector3) -> void:
	if _buf_zombie_groans.is_empty():
		return
	var variant: PackedVector2Array = _buf_zombie_groans[_rng.randi() % _buf_zombie_groans.size()]
	_trigger_3d(variant, world_pos, -4.0, 28.0)


func play_zombie_death(world_pos: Vector3) -> void:
	_trigger_3d(_buf_zombie_death, world_pos, -4.0, 26.0)


func play_melee_swing() -> void:
	_trigger_2d(_buf_melee_swing, -3.5)


func play_melee_hit() -> void:
	_trigger_2d(_buf_melee_hit, -1.5)


func play_rifle_shot() -> void:
	if _buf_rifle_shot.is_empty():
		return
	var variant: PackedVector2Array = _buf_rifle_shot[_rng.randi() % _buf_rifle_shot.size()]
	_trigger_2d(variant, -1.5)


func play_smg_shot() -> void:
	if _buf_smg_shot.is_empty():
		return
	var variant: PackedVector2Array = _buf_smg_shot[_rng.randi() % _buf_smg_shot.size()]
	_trigger_2d(variant, -3.0)


func play_shotgun_shot() -> void:
	_trigger_2d(_buf_shotgun_shot, -0.5)


func play_wonder_ray() -> void:
	_trigger_2d(_buf_wonder_ray, -2.0)


func play_wonder_tesla() -> void:
	_trigger_2d(_buf_wonder_tesla, -1.5)


func play_pap_layer() -> void:
	_trigger_2d(_buf_pap_layer, -5.5)


func play_wall_buy() -> void:
	_trigger_2d(_buf_wall_buy, -3.0)


func play_mystery_box_jingle(world_pos: Vector3 = Vector3.ZERO, spatial: bool = false) -> void:
	if spatial:
		_trigger_3d(_buf_mystery_jingle, world_pos, -1.5, 42.0)
	_trigger_2d(_buf_mystery_jingle, -4.5 if spatial else -3.0)


func play_mystery_box_reveal(world_pos: Vector3 = Vector3.ZERO, spatial: bool = false) -> void:
	if spatial:
		_trigger_3d(_buf_mystery_reveal, world_pos, -1.5, 36.0)
	else:
		_trigger_2d(_buf_mystery_reveal, -3.0)


func play_teddy_laugh(world_pos: Vector3 = Vector3.ZERO, spatial: bool = false) -> void:
	if spatial:
		_trigger_3d(_buf_teddy_laugh, world_pos, 0.0, 50.0)
	_trigger_2d(_buf_teddy_laugh, -2.5)


func play_pap_process(world_pos: Vector3 = Vector3.ZERO, spatial: bool = false) -> void:
	if spatial:
		_trigger_3d(_buf_pap_process, world_pos, -1.0, 38.0)
	_trigger_2d(_buf_pap_process, -4.5 if spatial else -2.5)


func play_pap_ready(world_pos: Vector3 = Vector3.ZERO, spatial: bool = false) -> void:
	if spatial:
		_trigger_3d(_buf_pap_ready, world_pos, -0.5, 42.0)
	_trigger_2d(_buf_pap_ready, -3.0)


func play_elemental_proc(element: StringName, world_pos: Vector3 = Vector3.ZERO) -> void:
	var buf: PackedVector2Array
	match element:
		&"fire":
			buf = _buf_elem_fire
		&"shock":
			buf = _buf_elem_shock
		&"cryo":
			buf = _buf_elem_cryo
		_:
			return
	if world_pos != Vector3.ZERO:
		_trigger_3d(buf, world_pos, -2.0, 26.0)
	else:
		_trigger_2d(buf, -4.5)


func play_remote_gunshot(world_pos: Vector3, weapon_id: StringName = &"starter_pistol", pap_tier: int = 0) -> void:
	var buf: PackedVector2Array
	var wid: String = String(weapon_id)
	if wid == "ray_gun":
		buf = _buf_wonder_ray
	elif wid == "wunderwaffe":
		buf = _buf_wonder_tesla
	elif wid == "trench_gun" or wid == "spas_12":
		buf = _buf_shotgun_shot
	elif wid == "heavy_revolver" and not _buf_revolver_shot.is_empty():
		buf = _buf_revolver_shot[_rng.randi() % _buf_revolver_shot.size()]
	elif (wid == "mp40" or wid == "ppsh_41") and not _buf_smg_shot.is_empty():
		buf = _buf_smg_shot[_rng.randi() % _buf_smg_shot.size()]
	elif (wid == "m1_garand" or wid == "stg44" or wid == "galil_rifle" or wid == "rpk_lmg" or wid == "ptrs_41") and not _buf_rifle_shot.is_empty():
		buf = _buf_rifle_shot[_rng.randi() % _buf_rifle_shot.size()]
	elif not _buf_gunshot.is_empty():
		buf = _buf_gunshot[_rng.randi() % _buf_gunshot.size()]
	if not buf.is_empty():
		_trigger_3d(buf, world_pos, -2.0, 48.0)
	if pap_tier > 0 and not _buf_pap_layer.is_empty():
		_trigger_3d(_buf_pap_layer, world_pos, -6.5, 40.0)


func play_player_downed() -> void:
	_trigger_2d(_buf_wave_start, -1.5)


func play_revive_complete() -> void:
	_trigger_2d(_buf_beacon_complete, -2.0)


func play_powerup_spawn(world_pos: Vector3 = Vector3.ZERO) -> void:
	if world_pos != Vector3.ZERO:
		_trigger_3d(_buf_powerup_spawn, world_pos, -2.0, 38.0)
	_trigger_2d(_buf_powerup_spawn, -7.5)


func play_powerup_max_ammo() -> void:
	_trigger_2d(_buf_powerup_max_ammo, -1.5)


func play_powerup_insta_kill() -> void:
	_trigger_2d(_buf_powerup_insta_kill, -1.5)


func play_powerup_nuke() -> void:
	_trigger_2d(_buf_powerup_nuke, -0.5)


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

	# Milestone 2 SFX
	_buf_revolver_shot.clear()
	for i in range(3):
		var rev_pitch: float = 0.96 + float(i) * 0.04
		_buf_revolver_shot.append(_synth_revolver_shot(rev_pitch))

	_buf_merchant_chime = _synth_merchant_chime()
	_buf_purchase_confirm = _synth_purchase_confirm()
	_buf_ui_error = _synth_ui_error()
	_buf_save_confirm = _synth_save_confirm()
	_buf_bus_depart = _synth_bus_depart()
	_buf_grenade_throw = _synth_grenade_throw()
	_buf_explosion = _synth_explosion()

	# Milestone 3 SFX
	_buf_bus_horn = _synth_bus_horn()
	_buf_bus_brakes = _synth_bus_brakes()
	_buf_beacon_activate = _synth_beacon_activate()
	_buf_beacon_complete = _synth_beacon_complete()
	_buf_extraction_tick = _synth_extraction_tick()
	_buf_extraction_victory = _synth_extraction_victory()
	_buf_ammo_pickup = _synth_ammo_pickup()

	# Milestone 4 SFX
	_buf_melee_swing = _synth_melee_swing()
	_buf_melee_hit = _synth_melee_hit()
	_buf_rifle_shot.clear()
	for i in range(3):
		_buf_rifle_shot.append(_synth_rifle_shot(0.95 + float(i) * 0.05))
	_buf_smg_shot.clear()
	for i in range(3):
		_buf_smg_shot.append(_synth_smg_shot(0.95 + float(i) * 0.05))
	_buf_shotgun_shot = _synth_shotgun_shot()
	_buf_wonder_ray = _synth_wonder_ray()
	_buf_wonder_tesla = _synth_wonder_tesla()
	_buf_pap_layer = _synth_pap_layer()
	_buf_wall_buy = _synth_wall_buy()
	_buf_mystery_jingle = _synth_mystery_jingle()
	_buf_mystery_reveal = _synth_mystery_reveal()
	_buf_teddy_laugh = _synth_teddy_laugh()
	_buf_pap_process = _synth_pap_process()
	_buf_pap_ready = _synth_pap_ready()
	_buf_elem_fire = _synth_elem_fire()
	_buf_elem_shock = _synth_elem_shock()
	_buf_elem_cryo = _synth_elem_cryo()

	# Perk / Power-Up drop SFX
	_buf_powerup_spawn = _synth_powerup_spawn()
	_buf_powerup_max_ammo = _synth_powerup_max_ammo()
	_buf_powerup_insta_kill = _synth_powerup_insta_kill()
	_buf_powerup_nuke = _synth_powerup_nuke()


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


func _synth_revolver_shot(pitch_scale: float) -> PackedVector2Array:
	var duration: float = 0.36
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

		var hp: float = 0.80 * (hp_prev_out + white - hp_prev_in)
		hp_prev_in = white
		hp_prev_out = hp
		var crack_env: float = exp(-t * 42.0)

		# Deep .44 cannon boom
		var freq: float = (175.0 * exp(-t * 22.0) + 38.0) * pitch_scale
		phase_body += TAU * freq / SAMPLE_RATE
		var boom: float = sin(phase_body) * exp(-t * 14.0)

		lp_noise = lerpf(lp_noise, white, 0.16)
		var blast_env: float = exp(-t * 10.5)
		var metallic_ring: float = sin(TAU * 1320.0 * pitch_scale * t) * exp(-t * 28.0) * 0.16

		var sample: float = hp * crack_env * 0.88 + boom * 0.95 + lp_noise * blast_env * 0.68 + metallic_ring
		sample = tanh(sample * 1.6) * 0.92
		out[i] = Vector2(sample, sample)
	return out


func _synth_merchant_chime() -> PackedVector2Array:
	# Unique eerie low-pitch Skull Merchant resonant synth chime (D2 / F2 / A2 / C#3 shadow bell)
	var duration: float = 1.15
	var total: int = int(SAMPLE_RATE * duration)
	var out := PackedVector2Array()
	out.resize(total)

	for i in range(total):
		var t: float = float(i) / SAMPLE_RATE
		var atk: float = minf(t / 0.035, 1.0)
		var env_low: float = atk * exp(-t * 2.1)
		var env_bell: float = atk * exp(-t * 3.6)

		var vibrato: float = 1.0 + sin(TAU * 4.2 * t) * 0.004
		var sub: float = sin(TAU * 73.42 * vibrato * t) * 0.45 * env_low
		var tone1: float = sin(TAU * 146.83 * vibrato * t) * 0.40 * env_low
		var tone2: float = sin(TAU * 174.61 * t) * 0.28 * env_bell
		var overtone: float = sin(TAU * 293.66 * t + sin(TAU * 146.83 * t) * 0.6) * 0.22 * env_bell
		# Second delayed bone-bell shimmer at t >= 0.18s
		var shimmer: float = 0.0
		if t >= 0.18:
			var lt: float = t - 0.18
			shimmer = (sin(TAU * 220.0 * lt) * 0.26 + sin(TAU * 440.0 * lt) * 0.12) * minf(lt / 0.02, 1.0) * exp(-lt * 3.4)

		var s: float = tanh((sub + tone1 + tone2 + overtone + shimmer) * 1.15) * 0.68
		out[i] = Vector2(s, s)
	return out


func _synth_purchase_confirm() -> PackedVector2Array:
	var duration: float = 0.42
	var total: int = int(SAMPLE_RATE * duration)
	var out := PackedVector2Array()
	out.resize(total)

	for i in range(total):
		var t: float = float(i) / SAMPLE_RATE
		var s: float = 0.0
		# First metallic scrap clink (C5)
		var env1: float = minf(t / 0.01, 1.0) * exp(-t * 14.0)
		s += (sin(TAU * 523.25 * t) * 0.50 + sin(TAU * 1046.5 * t) * 0.22) * env1
		# Second bright ascending chime (G5) at 0.09s
		if t >= 0.09:
			var lt: float = t - 0.09
			var env2: float = minf(lt / 0.01, 1.0) * exp(-lt * 9.5)
			s += (sin(TAU * 783.99 * lt) * 0.55 + sin(TAU * 1567.98 * lt) * 0.20) * env2
		out[i] = Vector2(clampf(s * 0.72, -0.95, 0.95), clampf(s * 0.72, -0.95, 0.95))
	return out


func _synth_ui_error() -> PackedVector2Array:
	var duration: float = 0.26
	var total: int = int(SAMPLE_RATE * duration)
	var out := PackedVector2Array()
	out.resize(total)

	for i in range(total):
		var t: float = float(i) / SAMPLE_RATE
		var s: float = 0.0
		if t < 0.11:
			var env1: float = sin(PI * (t / 0.11))
			s = (sin(TAU * 180.0 * t) * 0.55 + sin(TAU * 255.0 * t) * 0.35) * env1
		elif t >= 0.14 and t < 0.25:
			var lt: float = t - 0.14
			var env2: float = sin(PI * (lt / 0.11))
			s = (sin(TAU * 145.0 * lt) * 0.60 + sin(TAU * 205.0 * lt) * 0.35) * env2
		out[i] = Vector2(s * 0.65, s * 0.65)
	return out


func _synth_save_confirm() -> PackedVector2Array:
	var duration: float = 0.48
	var total: int = int(SAMPLE_RATE * duration)
	var out := PackedVector2Array()
	out.resize(total)

	for i in range(total):
		var t: float = float(i) / SAMPLE_RATE
		var s: float = 0.0
		# Crisp 3-step triad arpeggio (A4 -> C#5 -> E5)
		var env1: float = minf(t / 0.01, 1.0) * exp(-t * 12.0)
		s += sin(TAU * 440.0 * t) * 0.42 * env1
		if t >= 0.08:
			var lt2: float = t - 0.08
			s += sin(TAU * 554.37 * lt2) * 0.42 * minf(lt2 / 0.01, 1.0) * exp(-lt2 * 11.0)
		if t >= 0.16:
			var lt3: float = t - 0.16
			s += (sin(TAU * 659.25 * lt3) * 0.48 + sin(TAU * 1318.5 * lt3) * 0.15) * minf(lt3 / 0.01, 1.0) * exp(-lt3 * 7.5)
		out[i] = Vector2(clampf(s * 0.72, -0.95, 0.95), clampf(s * 0.72, -0.95, 0.95))
	return out


func _synth_bus_depart() -> PackedVector2Array:
	# Diesel engine rev + low dual-tone transit horn departure cue
	var duration: float = 1.05
	var total: int = int(SAMPLE_RATE * duration)
	var out := PackedVector2Array()
	out.resize(total)

	var eng_phase: float = 0.0
	var lp: float = 0.0
	for i in range(total):
		var t: float = float(i) / SAMPLE_RATE
		var u: float = t / duration
		var env: float = minf(t / 0.08, 1.0) * (1.0 - maxf(0.0, (u - 0.72) / 0.28))

		# Diesel chug rising in RPM
		var eng_freq: float = 34.0 + u * 44.0
		eng_phase += TAU * eng_freq / SAMPLE_RATE
		var rumble: float = (sin(eng_phase) * 0.55 + (fmod(eng_phase / TAU, 1.0) * 2.0 - 1.0) * 0.30)
		lp = lerpf(lp, _rng.randf_range(-1.0, 1.0), 0.10)

		# Brief deep bus horn honk from 0.12s to 0.56s
		var horn: float = 0.0
		if t >= 0.12 and t <= 0.58:
			var ht: float = t - 0.12
			var h_env: float = minf(ht / 0.03, 1.0) * minf((0.46 - ht) / 0.06, 1.0)
			horn = (sin(TAU * 185.0 * ht) * 0.35 + sin(TAU * 233.08 * ht) * 0.30) * maxf(h_env, 0.0)

		var s: float = tanh((rumble * 0.65 + lp * 0.30 + horn) * 1.25) * env * 0.72
		out[i] = Vector2(s, s)
	return out


func _synth_grenade_throw() -> PackedVector2Array:
	var duration: float = 0.24
	var total: int = int(SAMPLE_RATE * duration)
	var out := PackedVector2Array()
	out.resize(total)

	var lp: float = 0.0
	for i in range(total):
		var t: float = float(i) / SAMPLE_RATE
		var white: float = _rng.randf_range(-1.0, 1.0)
		lp = lerpf(lp, white, 0.24)
		# Metallic pin ring at start + soft air whoosh
		var pin: float = sin(TAU * 3100.0 * t) * exp(-t * 65.0) * 0.45
		var whoosh_env: float = sin(PI * clampf(t / duration, 0.0, 1.0))
		var whoosh: float = lp * whoosh_env * 0.55
		var s: float = clampf(pin + whoosh, -0.95, 0.95)
		out[i] = Vector2(s, s)
	return out


func _synth_explosion() -> PackedVector2Array:
	var duration: float = 0.92
	var total: int = int(SAMPLE_RATE * duration)
	var out := PackedVector2Array()
	out.resize(total)

	var phase: float = 0.0
	var lp1: float = 0.0
	var lp2: float = 0.0
	for i in range(total):
		var t: float = float(i) / SAMPLE_RATE
		var white: float = _rng.randf_range(-1.0, 1.0)

		# Heavy sub-bass drop
		var freq: float = 115.0 * exp(-t * 9.5) + 26.0
		phase += TAU * freq / SAMPLE_RATE
		var sub: float = sin(phase) * exp(-t * 4.5) * 0.95

		# Sharp initial detonation crack
		var crack: float = white * exp(-t * 34.0) * 0.85

		# Rolling low-passed blast roar & debris tail
		lp1 = lerpf(lp1, white, 0.14)
		lp2 = lerpf(lp2, lp1, 0.14)
		var roar: float = lp2 * exp(-t * 3.8) * 1.15

		var s: float = tanh((sub + crack + roar) * 1.45) * 0.94
		out[i] = Vector2(s, s)
	return out


func _synth_bus_horn() -> PackedVector2Array:
	# Powerful twin-blast transit air horn (F#3 + A#3 brass overtones) announcing bus arrival
	var duration: float = 1.45
	var total: int = int(SAMPLE_RATE * duration)
	var out := PackedVector2Array()
	out.resize(total)

	for i in range(total):
		var t: float = float(i) / SAMPLE_RATE
		var env: float = 0.0
		# Blast 1 (0.00s - 0.42s) + Blast 2 (0.56s - 1.38s)
		if t < 0.42:
			env = minf(t / 0.025, 1.0) * minf((0.42 - t) / 0.06, 1.0)
		elif t >= 0.56 and t < 1.38:
			var bt: float = t - 0.56
			env = minf(bt / 0.03, 1.0) * minf((0.82 - bt) / 0.14, 1.0)

		var vib: float = 1.0 + sin(TAU * 5.2 * t) * 0.004
		var f1: float = 185.0 * vib
		var f2: float = 233.08 * vib
		var h1: float = sin(TAU * f1 * t) * 0.42 + sin(TAU * f1 * 2.0 * t) * 0.22 + sin(TAU * f1 * 3.0 * t) * 0.10
		var h2: float = sin(TAU * f2 * t) * 0.38 + sin(TAU * f2 * 2.0 * t) * 0.18 + sin(TAU * f2 * 3.0 * t) * 0.08
		var s: float = tanh((h1 + h2) * 1.45) * maxf(env, 0.0) * 0.78
		out[i] = Vector2(s, s)
	return out


func _synth_bus_brakes() -> PackedVector2Array:
	# Pneumatic air-brake release hiss + hydraulic bus door latch clunk
	var duration: float = 0.85
	var total: int = int(SAMPLE_RATE * duration)
	var out := PackedVector2Array()
	out.resize(total)

	var hp_prev_in: float = 0.0
	var hp_prev_out: float = 0.0
	var lp: float = 0.0
	for i in range(total):
		var t: float = float(i) / SAMPLE_RATE
		var white: float = _rng.randf_range(-1.0, 1.0)
		var hp: float = 0.82 * (hp_prev_out + white - hp_prev_in)
		hp_prev_in = white
		hp_prev_out = hp
		lp = lerpf(lp, white, 0.18)

		# Air hiss (0.00s - 0.55s)
		var hiss_env: float = minf(t / 0.04, 1.0) * exp(-t * 4.2)
		var hiss: float = (hp * 0.65 + lp * 0.35) * hiss_env * 0.72

		# Pneumatic door clunk at 0.42s
		var clunk: float = 0.0
		if t >= 0.42:
			var ct: float = t - 0.42
			clunk = (sin(TAU * 135.0 * ct) * 0.55 + sin(TAU * 680.0 * ct) * 0.25) * exp(-ct * 26.0)

		var s: float = tanh((hiss + clunk) * 1.2) * 0.78
		out[i] = Vector2(s, s)
	return out


func _synth_beacon_activate() -> PackedVector2Array:
	# Tactical radio uplink ping (ascending dual beep)
	var duration: float = 0.44
	var total: int = int(SAMPLE_RATE * duration)
	var out := PackedVector2Array()
	out.resize(total)

	for i in range(total):
		var t: float = float(i) / SAMPLE_RATE
		var s: float = 0.0
		if t < 0.14:
			var env1: float = minf(t / 0.01, 1.0) * minf((0.14 - t) / 0.03, 1.0)
			s = sin(TAU * 660.0 * t) * 0.52 * env1
		elif t >= 0.18 and t < 0.40:
			var lt: float = t - 0.18
			var env2: float = minf(lt / 0.01, 1.0) * minf((0.22 - lt) / 0.05, 1.0)
			s = (sin(TAU * 880.0 * lt) * 0.52 + sin(TAU * 1320.0 * lt) * 0.20) * env2
		out[i] = Vector2(s * 0.76, s * 0.76)
	return out


func _synth_beacon_complete() -> PackedVector2Array:
	# Strong uplink confirmed triad + radio chime
	var duration: float = 0.78
	var total: int = int(SAMPLE_RATE * duration)
	var out := PackedVector2Array()
	out.resize(total)

	for i in range(total):
		var t: float = float(i) / SAMPLE_RATE
		var s: float = 0.0
		var env1: float = minf(t / 0.01, 1.0) * exp(-t * 9.0)
		s += sin(TAU * 523.25 * t) * 0.38 * env1
		if t >= 0.10:
			var t2: float = t - 0.10
			s += sin(TAU * 659.25 * t2) * 0.40 * minf(t2 / 0.01, 1.0) * exp(-t2 * 7.5)
		if t >= 0.20:
			var t3: float = t - 0.20
			s += (sin(TAU * 1046.5 * t3) * 0.48 + sin(TAU * 1567.98 * t3) * 0.18) * minf(t3 / 0.01, 1.0) * exp(-t3 * 4.5)
		out[i] = Vector2(clampf(s * 0.78, -0.95, 0.95), clampf(s * 0.78, -0.95, 0.95))
	return out


func _synth_extraction_tick() -> PackedVector2Array:
	var duration: float = 0.11
	var total: int = int(SAMPLE_RATE * duration)
	var out := PackedVector2Array()
	out.resize(total)

	for i in range(total):
		var t: float = float(i) / SAMPLE_RATE
		var env: float = minf(t / 0.008, 1.0) * exp(-t * 32.0)
		var s: float = (sin(TAU * 920.0 * t) * 0.55 + sin(TAU * 1840.0 * t) * 0.25) * env * 0.72
		out[i] = Vector2(s, s)
	return out


func _synth_extraction_victory() -> PackedVector2Array:
	# Triumphant low-poly synth extraction chord progression
	var duration: float = 1.35
	var total: int = int(SAMPLE_RATE * duration)
	var out := PackedVector2Array()
	out.resize(total)

	for i in range(total):
		var t: float = float(i) / SAMPLE_RATE
		var s: float = 0.0
		# Ascending hero notes: D4 -> F#4 -> A4 -> D5 sustained chord
		var e1: float = minf(t / 0.02, 1.0) * exp(-t * 3.0)
		s += (sin(TAU * 293.66 * t) * 0.35 + sin(TAU * 146.83 * t) * 0.25) * e1
		if t >= 0.14:
			var t2: float = t - 0.14
			s += sin(TAU * 369.99 * t2) * 0.32 * minf(t2 / 0.02, 1.0) * exp(-t2 * 2.5)
		if t >= 0.28:
			var t3: float = t - 0.28
			s += sin(TAU * 440.0 * t3) * 0.34 * minf(t3 / 0.02, 1.0) * exp(-t3 * 2.1)
		if t >= 0.42:
			var t4: float = t - 0.42
			var e4: float = minf(t4 / 0.02, 1.0) * exp(-t4 * 1.9)
			s += (sin(TAU * 587.33 * t4) * 0.42 + sin(TAU * 880.0 * t4) * 0.16) * e4
		s = tanh(s * 1.1) * 0.72
		out[i] = Vector2(s, s)
	return out


func _synth_ammo_pickup() -> PackedVector2Array:
	var duration: float = 0.22
	var total: int = int(SAMPLE_RATE * duration)
	var out := PackedVector2Array()
	out.resize(total)

	for i in range(total):
		var t: float = float(i) / SAMPLE_RATE
		var s: float = 0.0
		var e1: float = exp(-t * 48.0)
		s += (sin(TAU * 1480.0 * t) * 0.42 + _rng.randf_range(-0.25, 0.25)) * e1
		if t >= 0.07:
			var lt: float = t - 0.07
			var e2: float = exp(-lt * 28.0)
			s += (sin(TAU * 2120.0 * lt) * 0.48 + sin(TAU * 1060.0 * lt) * 0.28) * e2
		out[i] = Vector2(clampf(s * 0.75, -0.95, 0.95), clampf(s * 0.75, -0.95, 0.95))
	return out


func _synth_melee_swing() -> PackedVector2Array:
	var duration: float = 0.22
	var total: int = int(SAMPLE_RATE * duration)
	var out := PackedVector2Array()
	out.resize(total)
	var lp: float = 0.0
	for i in range(total):
		var t: float = float(i) / SAMPLE_RATE
		var u: float = t / duration
		var env: float = sin(PI * clampf(u, 0.0, 1.0))
		lp = lerpf(lp, _rng.randf_range(-1.0, 1.0), lerpf(0.10, 0.40, u))
		var blade: float = sin(TAU * lerpf(520.0, 210.0, u) * t) * 0.22
		var s: float = tanh((lp * 0.85 + blade) * env * 1.4) * 0.78
		out[i] = Vector2(s, s)
	return out


func _synth_melee_hit() -> PackedVector2Array:
	var duration: float = 0.20
	var total: int = int(SAMPLE_RATE * duration)
	var out := PackedVector2Array()
	out.resize(total)
	var phase: float = 0.0
	for i in range(total):
		var t: float = float(i) / SAMPLE_RATE
		var freq: float = 190.0 * exp(-t * 24.0) + 48.0
		phase += TAU * freq / SAMPLE_RATE
		var thud: float = sin(phase) * exp(-t * 22.0) * 0.90
		var crunch: float = _rng.randf_range(-1.0, 1.0) * exp(-t * 44.0) * 0.65
		var metallic: float = sin(TAU * 1650.0 * t) * exp(-t * 48.0) * 0.24
		var s: float = tanh((thud + crunch + metallic) * 1.5) * 0.88
		out[i] = Vector2(s, s)
	return out


func _synth_rifle_shot(pitch_scale: float) -> PackedVector2Array:
	var duration: float = 0.30
	var total: int = int(SAMPLE_RATE * duration)
	var out := PackedVector2Array()
	out.resize(total)
	var phase: float = 0.0
	var lp: float = 0.0
	var hp_in: float = 0.0
	var hp_out: float = 0.0
	for i in range(total):
		var t: float = float(i) / SAMPLE_RATE
		var white: float = _rng.randf_range(-1.0, 1.0)
		var hp: float = 0.82 * (hp_out + white - hp_in)
		hp_in = white
		hp_out = hp
		var freq: float = (210.0 * exp(-t * 28.0) + 46.0) * pitch_scale
		phase += TAU * freq / SAMPLE_RATE
		var body: float = sin(phase) * exp(-t * 17.0) * 0.85
		lp = lerpf(lp, white, 0.20)
		var s: float = hp * exp(-t * 50.0) * 0.95 + body + lp * exp(-t * 13.0) * 0.65
		s = tanh(s * 1.55) * 0.90
		out[i] = Vector2(s, s)
	return out


func _synth_smg_shot(pitch_scale: float) -> PackedVector2Array:
	var duration: float = 0.16
	var total: int = int(SAMPLE_RATE * duration)
	var out := PackedVector2Array()
	out.resize(total)
	var phase: float = 0.0
	var lp: float = 0.0
	for i in range(total):
		var t: float = float(i) / SAMPLE_RATE
		var white: float = _rng.randf_range(-1.0, 1.0)
		var freq: float = (310.0 * exp(-t * 48.0) + 74.0) * pitch_scale
		phase += TAU * freq / SAMPLE_RATE
		lp = lerpf(lp, white, 0.28)
		var snap: float = white * exp(-t * 74.0) * 0.78
		var pop: float = sin(phase) * exp(-t * 32.0) * 0.68
		var tail: float = lp * exp(-t * 24.0) * 0.45
		var s: float = tanh((snap + pop + tail) * 1.35) * 0.82
		out[i] = Vector2(s, s)
	return out


func _synth_shotgun_shot() -> PackedVector2Array:
	var duration: float = 0.44
	var total: int = int(SAMPLE_RATE * duration)
	var out := PackedVector2Array()
	out.resize(total)
	var phase: float = 0.0
	var lp1: float = 0.0
	var lp2: float = 0.0
	for i in range(total):
		var t: float = float(i) / SAMPLE_RATE
		var white: float = _rng.randf_range(-1.0, 1.0)
		var freq: float = 155.0 * exp(-t * 15.0) + 34.0
		phase += TAU * freq / SAMPLE_RATE
		var boom: float = sin(phase) * exp(-t * 9.5) * 1.05
		var crack: float = white * exp(-t * 36.0) * 0.95
		lp1 = lerpf(lp1, white, 0.16)
		lp2 = lerpf(lp2, lp1, 0.18)
		var roar: float = lp2 * exp(-t * 7.5) * 0.95
		var s: float = tanh((boom + crack + roar) * 1.6) * 0.93
		out[i] = Vector2(s, s)
	return out


func _synth_wonder_ray() -> PackedVector2Array:
	var duration: float = 0.34
	var total: int = int(SAMPLE_RATE * duration)
	var out := PackedVector2Array()
	out.resize(total)
	var phase: float = 0.0
	for i in range(total):
		var t: float = float(i) / SAMPLE_RATE
		var freq: float = 1620.0 * exp(-t * 9.0) + 190.0
		phase += TAU * freq / SAMPLE_RATE
		var mod: float = sin(TAU * 42.0 * t) * 0.25 + 1.0
		var laser: float = (sin(phase) * 0.65 + sin(phase * 2.0) * 0.28) * mod * exp(-t * 9.5)
		var zap: float = _rng.randf_range(-1.0, 1.0) * exp(-t * 48.0) * 0.32
		var s: float = tanh((laser + zap) * 1.35) * 0.85
		out[i] = Vector2(s, s)
	return out


func _synth_wonder_tesla() -> PackedVector2Array:
	var duration: float = 0.56
	var total: int = int(SAMPLE_RATE * duration)
	var out := PackedVector2Array()
	out.resize(total)
	var phase: float = 0.0
	for i in range(total):
		var t: float = float(i) / SAMPLE_RATE
		var jitter: float = _rng.randf_range(-140.0, 140.0)
		var freq: float = maxf(60.0, 520.0 * exp(-t * 4.5) + 120.0 + jitter * exp(-t * 3.0))
		phase += TAU * freq / SAMPLE_RATE
		var saw: float = fmod(phase / TAU, 1.0) * 2.0 - 1.0
		var crackle: float = (_rng.randf_range(-1.0, 1.0) if _rng.randf() > 0.45 else 0.0) * exp(-t * 5.5) * 0.85
		var env: float = minf(t / 0.015, 1.0) * exp(-t * 4.8)
		var s: float = tanh((saw * 0.55 + crackle) * env * 1.65) * 0.88
		out[i] = Vector2(s, s)
	return out


func _synth_pap_layer() -> PackedVector2Array:
	var duration: float = 0.20
	var total: int = int(SAMPLE_RATE * duration)
	var out := PackedVector2Array()
	out.resize(total)
	var phase: float = 0.0
	for i in range(total):
		var t: float = float(i) / SAMPLE_RATE
		var freq: float = 1180.0 * exp(-t * 14.0) + 280.0
		phase += TAU * freq / SAMPLE_RATE
		var env: float = minf(t / 0.008, 1.0) * exp(-t * 16.0)
		var s: float = (sin(phase) * 0.55 + sin(phase * 1.5) * 0.35 + sin(TAU * 2240.0 * t) * 0.18) * env * 0.78
		out[i] = Vector2(s, s)
	return out


func _synth_wall_buy() -> PackedVector2Array:
	var duration: float = 0.46
	var total: int = int(SAMPLE_RATE * duration)
	var out := PackedVector2Array()
	out.resize(total)
	var lp: float = 0.0
	for i in range(total):
		var t: float = float(i) / SAMPLE_RATE
		var s: float = 0.0
		# Quick chalk scrape followed by bright metallic coin cha-ching
		if t < 0.12:
			lp = lerpf(lp, _rng.randf_range(-1.0, 1.0), 0.35)
			s += lp * sin(PI * (t / 0.12)) * 0.42
		if t >= 0.08:
			var lt: float = t - 0.08
			s += (sin(TAU * 1318.5 * lt) * 0.45 + sin(TAU * 2637.0 * lt) * 0.20) * exp(-lt * 13.0)
		if t >= 0.16:
			var lt2: float = t - 0.16
			s += (sin(TAU * 1975.5 * lt2) * 0.52 + sin(TAU * 3951.0 * lt2) * 0.18) * exp(-lt2 * 8.5)
		out[i] = Vector2(clampf(s * 0.78, -0.95, 0.95), clampf(s * 0.78, -0.95, 0.95))
	return out


func _synth_mystery_jingle() -> PackedVector2Array:
	# Spooky classic music-box arpeggio jingle (~2.2s)
	var duration: float = 2.20
	var total: int = int(SAMPLE_RATE * duration)
	var out := PackedVector2Array()
	out.resize(total)
	var notes: Array[float] = [523.25, 622.25, 783.99, 987.77, 830.61, 698.46, 622.25, 783.99, 1046.50]
	var note_step: float = 0.21
	for i in range(total):
		var t: float = float(i) / SAMPLE_RATE
		var s: float = 0.0
		for idx in range(notes.size()):
			var start_t: float = float(idx) * note_step
			if t >= start_t:
				var lt: float = t - start_t
				var f: float = notes[idx]
				var env: float = minf(lt / 0.008, 1.0) * exp(-lt * 5.2)
				s += (sin(TAU * f * lt) * 0.38 + sin(TAU * f * 2.0 * lt) * 0.14 + sin(TAU * f * 3.0 * lt) * 0.06) * env
		s = tanh(s * 1.1) * 0.74
		out[i] = Vector2(s, s)
	return out


func _synth_mystery_reveal() -> PackedVector2Array:
	var duration: float = 0.62
	var total: int = int(SAMPLE_RATE * duration)
	var out := PackedVector2Array()
	out.resize(total)
	for i in range(total):
		var t: float = float(i) / SAMPLE_RATE
		var env: float = minf(t / 0.015, 1.0) * exp(-t * 4.5)
		var s: float = (
			sin(TAU * 587.33 * t) * 0.35 +
			sin(TAU * 880.00 * t) * 0.35 +
			sin(TAU * 1174.66 * t) * 0.28 +
			sin(TAU * 1760.00 * t) * 0.16
		) * env * 0.78
		out[i] = Vector2(s, s)
	return out


func _synth_teddy_laugh() -> PackedVector2Array:
	# Creepy high-pitched giggling ha-ha-ha-ha descending cadence
	var duration: float = 1.65
	var total: int = int(SAMPLE_RATE * duration)
	var out := PackedVector2Array()
	out.resize(total)
	var syllables: Array[Array] = [
		[0.04, 0.20, 620.0],
		[0.28, 0.20, 560.0],
		[0.52, 0.22, 680.0],
		[0.78, 0.24, 520.0],
		[1.06, 0.45, 440.0],
	]
	for i in range(total):
		var t: float = float(i) / SAMPLE_RATE
		var s: float = 0.0
		for syl in syllables:
			var st: float = float(syl[0])
			var dur: float = float(syl[1])
			var base_f: float = float(syl[2])
			if t >= st and t < st + dur:
				var lt: float = t - st
				var u: float = lt / dur
				var env: float = sin(PI * clampf(u, 0.0, 1.0))
				var vib: float = sin(TAU * 16.0 * lt) * 28.0
				var f: float = base_f * (1.0 - 0.18 * u) + vib
				var tone: float = sin(TAU * f * lt) * 0.55 + sin(TAU * f * 2.0 * lt) * 0.25 + sin(TAU * f * 3.0 * lt) * 0.12
				s += tone * env
		s = tanh(s * 1.25) * 0.76
		out[i] = Vector2(s, s)
	return out


func _synth_pap_process() -> PackedVector2Array:
	# Mechanical rollers, whirring gears, pneumatic clanks & energetic upgrade hum (~2.6s)
	var duration: float = 2.60
	var total: int = int(SAMPLE_RATE * duration)
	var out := PackedVector2Array()
	out.resize(total)
	var motor_phase: float = 0.0
	var lp: float = 0.0
	for i in range(total):
		var t: float = float(i) / SAMPLE_RATE
		var u: float = t / duration
		var env: float = minf(t / 0.08, 1.0) * minf((duration - t) / 0.18, 1.0)
		var rpm_freq: float = lerpf(75.0, 260.0, u)
		motor_phase += TAU * rpm_freq / SAMPLE_RATE
		var hum: float = (sin(motor_phase) * 0.42 + (fmod(motor_phase / TAU, 1.0) * 2.0 - 1.0) * 0.24)
		# Periodic mechanical gear clanks
		var clank: float = 0.0
		var beat: float = fmod(t, 0.32)
		if beat < 0.06:
			clank = (sin(TAU * 920.0 * beat) * 0.45 + _rng.randf_range(-0.35, 0.35)) * exp(-beat * 55.0)
		# Electric forge arc crackle
		lp = lerpf(lp, _rng.randf_range(-1.0, 1.0), 0.22)
		var spark: float = lp * (0.20 + 0.25 * sin(TAU * 9.0 * t))
		var s: float = tanh((hum + clank + spark) * 1.25) * maxf(env, 0.0) * 0.72
		out[i] = Vector2(s, s)
	return out


func _synth_pap_ready() -> PackedVector2Array:
	# Crisp toaster/forge bell DING + radiant power chord
	var duration: float = 0.95
	var total: int = int(SAMPLE_RATE * duration)
	var out := PackedVector2Array()
	out.resize(total)
	for i in range(total):
		var t: float = float(i) / SAMPLE_RATE
		var bell: float = (sin(TAU * 1567.98 * t) * 0.55 + sin(TAU * 3135.96 * t) * 0.28 + sin(TAU * 4703.94 * t) * 0.12) * minf(t / 0.006, 1.0) * exp(-t * 3.8)
		var chord: float = 0.0
		if t >= 0.08:
			var lt: float = t - 0.08
			var c_env: float = minf(lt / 0.02, 1.0) * exp(-lt * 2.8)
			chord = (sin(TAU * 392.0 * lt) * 0.30 + sin(TAU * 493.88 * lt) * 0.25 + sin(TAU * 587.33 * lt) * 0.25) * c_env
		var s: float = tanh((bell + chord) * 1.15) * 0.80
		out[i] = Vector2(s, s)
	return out


func _synth_elem_fire() -> PackedVector2Array:
	var duration: float = 0.36
	var total: int = int(SAMPLE_RATE * duration)
	var out := PackedVector2Array()
	out.resize(total)
	var lp: float = 0.0
	for i in range(total):
		var t: float = float(i) / SAMPLE_RATE
		lp = lerpf(lp, _rng.randf_range(-1.0, 1.0), 0.16)
		var env: float = minf(t / 0.02, 1.0) * exp(-t * 6.5)
		var s: float = tanh((lp * 1.1 + sin(TAU * 110.0 * t) * 0.35) * env * 1.4) * 0.78
		out[i] = Vector2(s, s)
	return out


func _synth_elem_shock() -> PackedVector2Array:
	var duration: float = 0.28
	var total: int = int(SAMPLE_RATE * duration)
	var out := PackedVector2Array()
	out.resize(total)
	for i in range(total):
		var t: float = float(i) / SAMPLE_RATE
		var env: float = exp(-t * 11.0)
		var zap: float = (sin(TAU * (880.0 + _rng.randf_range(-220.0, 220.0)) * t) * 0.55 + _rng.randf_range(-0.5, 0.5)) * env
		out[i] = Vector2(clampf(zap * 0.8, -0.95, 0.95), clampf(zap * 0.8, -0.95, 0.95))
	return out


func _synth_elem_cryo() -> PackedVector2Array:
	var duration: float = 0.34
	var total: int = int(SAMPLE_RATE * duration)
	var out := PackedVector2Array()
	out.resize(total)
	for i in range(total):
		var t: float = float(i) / SAMPLE_RATE
		var env: float = minf(t / 0.01, 1.0) * exp(-t * 8.5)
		var chime: float = (sin(TAU * 2349.3 * t) * 0.38 + sin(TAU * 3520.0 * t) * 0.28 + _rng.randf_range(-0.25, 0.25) * exp(-t * 24.0)) * env
		out[i] = Vector2(clampf(chime * 0.8, -0.95, 0.95), clampf(chime * 0.8, -0.95, 0.95))
	return out


func _synth_powerup_spawn() -> PackedVector2Array:
	# Bright crystalline ascending shimmer when a perk drop materializes
	var duration: float = 0.55
	var total: int = int(SAMPLE_RATE * duration)
	var out := PackedVector2Array()
	out.resize(total)
	var notes: Array[float] = [659.25, 880.0, 1318.51]
	for i in range(total):
		var t: float = float(i) / SAMPLE_RATE
		var s: float = 0.0
		for idx in range(notes.size()):
			var st: float = float(idx) * 0.075
			if t >= st:
				var lt: float = t - st
				var env: float = minf(lt / 0.008, 1.0) * exp(-lt * 7.5)
				s += (sin(TAU * notes[idx] * lt) * 0.42 + sin(TAU * notes[idx] * 2.0 * lt) * 0.16) * env
		out[i] = Vector2(clampf(s * 0.72, -0.95, 0.95), clampf(s * 0.72, -0.95, 0.95))
	return out


func _synth_powerup_max_ammo() -> PackedVector2Array:
	# Heavy mechanical bolt rack + triumphant golden ascending chord
	var duration: float = 0.85
	var total: int = int(SAMPLE_RATE * duration)
	var out := PackedVector2Array()
	out.resize(total)
	for i in range(total):
		var t: float = float(i) / SAMPLE_RATE
		var s: float = 0.0
		# Quick metallic bolt clack at start
		if t < 0.14:
			s += (sin(TAU * 1820.0 * t) * 0.35 + _rng.randf_range(-0.4, 0.4)) * exp(-t * 38.0)
		# Ascending bright power chord (C5 -> E5 -> G5 -> C6)
		var chord_notes: Array[float] = [523.25, 659.25, 783.99, 1046.50]
		for idx in range(chord_notes.size()):
			var st: float = 0.05 + float(idx) * 0.055
			if t >= st:
				var lt: float = t - st
				var env: float = minf(lt / 0.012, 1.0) * exp(-lt * 3.8)
				s += (sin(TAU * chord_notes[idx] * lt) * 0.34 + sin(TAU * chord_notes[idx] * 0.5 * lt) * 0.18) * env
		s = tanh(s * 1.15) * 0.84
		out[i] = Vector2(s, s)
	return out


func _synth_powerup_insta_kill() -> PackedVector2Array:
	# Menacing dark sub-bass drop + razor metallic reaper ring
	var duration: float = 0.95
	var total: int = int(SAMPLE_RATE * duration)
	var out := PackedVector2Array()
	out.resize(total)
	var sub_phase: float = 0.0
	for i in range(total):
		var t: float = float(i) / SAMPLE_RATE
		var sub_freq: float = 110.0 * exp(-t * 2.8) + 36.0
		sub_phase += TAU * sub_freq / SAMPLE_RATE
		var sub: float = sin(sub_phase) * minf(t / 0.015, 1.0) * exp(-t * 2.4) * 0.72
		# Ominous minor-second metallic slash overtones
		var ring_env: float = minf(t / 0.008, 1.0) * exp(-t * 3.6)
		var ring: float = (
			sin(TAU * 587.33 * t) * 0.30 +
			sin(TAU * 622.25 * t) * 0.26 +
			sin(TAU * 1760.0 * t) * 0.18
		) * ring_env
		var slash: float = _rng.randf_range(-1.0, 1.0) * exp(-t * 32.0) * 0.42
		var s: float = tanh((sub + ring + slash) * 1.35) * 0.86
		out[i] = Vector2(s, s)
	return out


func _synth_powerup_nuke() -> PackedVector2Array:
	# Massive concussive nuclear shockwave boom + sizzling radiation tail
	var duration: float = 1.65
	var total: int = int(SAMPLE_RATE * duration)
	var out := PackedVector2Array()
	out.resize(total)
	var boom_phase: float = 0.0
	var lp: float = 0.0
	for i in range(total):
		var t: float = float(i) / SAMPLE_RATE
		var white: float = _rng.randf_range(-1.0, 1.0)
		lp = lerpf(lp, white, 0.09)
		# Initial blinding flash crack
		var crack: float = white * exp(-t * 24.0) * 0.75
		# Deep rumbling shockwave drop
		var freq: float = 140.0 * exp(-t * 4.5) + 28.0
		boom_phase += TAU * freq / SAMPLE_RATE
		var boom: float = sin(boom_phase) * minf(t / 0.012, 1.0) * exp(-t * 1.75) * 0.92
		# Low-passed blast wave + faint high-pitched radiation shimmer
		var rumble: float = lp * exp(-t * 1.65) * 0.85
		var shimmer: float = sin(TAU * (880.0 * exp(-t * 1.2) + 220.0) * t) * exp(-t * 2.8) * 0.22
		var s: float = tanh((crack + boom + rumble + shimmer) * 1.45) * 0.90
		out[i] = Vector2(s, s)
	return out



