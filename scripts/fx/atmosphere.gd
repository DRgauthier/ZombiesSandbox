class_name Atmosphere
extends RefCounted

## Shared WorldEnvironment, fog, color-grading and practical-lighting builder for the
## gritty retro-industrial horror look (dark concrete bunkers, sickly slate-green murk).
##
## All worlds (procedural zone, hub depot, test arena) build their Environment through
## create_environment() so tonemapping, SSAO, glow and grading stay consistent.

enum Profile {
	BUNKER, ## Default: dense cold slate-green murk, heavy SSAO, very low ambient
	HUB, ## Slightly warmer/safer safehouse yard, still dark and foggy
	TOXIC, ## Industrial hazard: greener, thicker low-lying fog
	MIDNIGHT, ## Urban midnight: bluer teal murk, stronger neon bloom
	DUSK, ## Overgrown suburb: olive-brown dusk murk
}

const FOG_DEEP := Color(0.094, 0.133, 0.118)   # #18221e
const FOG_LIGHT := Color(0.133, 0.173, 0.157)  # #222c28


## Builds a fully configured Environment for the requested profile.
static func create_environment(profile: Profile = Profile.BUNKER) -> Environment:
	var env := Environment.new()

	var fog_col: Color = FOG_DEEP
	var fog_high: Color = FOG_LIGHT
	var ambient_col := Color(0.22, 0.27, 0.26)
	var ambient_energy: float = 0.15
	var fog_density: float = 0.022
	var vol_density: float = 0.028
	var exposure: float = 1.7
	var glow_intensity: float = 0.55
	match profile:
		Profile.HUB:
			fog_col = Color(0.11, 0.135, 0.125)
			fog_high = Color(0.16, 0.17, 0.155)
			ambient_col = Color(0.27, 0.27, 0.25)
			ambient_energy = 0.15
			fog_density = 0.024
			vol_density = 0.022
			exposure = 1.8
		Profile.TOXIC:
			fog_col = Color(0.10, 0.15, 0.10)
			fog_high = Color(0.16, 0.21, 0.14)
			ambient_col = Color(0.22, 0.29, 0.21)
			ambient_energy = 0.15
			fog_density = 0.028
			vol_density = 0.034
		Profile.MIDNIGHT:
			fog_col = Color(0.075, 0.105, 0.115)
			fog_high = Color(0.11, 0.15, 0.165)
			ambient_col = Color(0.18, 0.23, 0.29)
			ambient_energy = 0.15
			fog_density = 0.022
			vol_density = 0.026
			glow_intensity = 0.7
		Profile.DUSK:
			fog_col = Color(0.12, 0.13, 0.10)
			fog_high = Color(0.19, 0.18, 0.14)
			ambient_col = Color(0.28, 0.26, 0.22)
			ambient_energy = 0.15
			fog_density = 0.026
			vol_density = 0.022
			exposure = 1.75

	# --- Background: near-black murky sky that the fog swallows ---
	var sky_mat := ProceduralSkyMaterial.new()
	sky_mat.sky_top_color = fog_col * 0.35
	sky_mat.sky_horizon_color = fog_high * 0.8
	sky_mat.ground_bottom_color = fog_col * 0.25
	sky_mat.ground_horizon_color = fog_high * 0.7
	sky_mat.sky_curve = 0.18
	sky_mat.sky_energy_multiplier = 0.35
	sky_mat.ground_energy_multiplier = 0.25
	sky_mat.sun_angle_max = 0.0
	var sky := Sky.new()
	sky.sky_material = sky_mat
	env.background_mode = Environment.BG_SKY
	env.sky = sky
	env.background_energy_multiplier = 0.6

	# --- Ambient: almost nothing; practical lights do the work ---
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = ambient_col
	env.ambient_light_energy = ambient_energy
	env.reflected_light_source = Environment.REFLECTION_SOURCE_SKY

	# --- Tonemapping ---
	env.tonemap_mode = Environment.TONE_MAPPER_ACES
	env.tonemap_exposure = exposure
	env.tonemap_white = 6.0

	# --- Exponential distance fog + low-lying height fog ---
	env.fog_enabled = true
	env.fog_mode = Environment.FOG_MODE_EXPONENTIAL
	env.fog_light_color = fog_col
	env.fog_light_energy = 1.0
	env.fog_sun_scatter = 0.05
	env.fog_density = fog_density
	env.fog_aerial_perspective = 0.35
	env.fog_sky_affect = 0.85
	env.fog_height = 1.4
	env.fog_height_density = 0.35

	# --- Volumetric fog so practical lights bloom into visible shafts ---
	env.volumetric_fog_enabled = true
	env.volumetric_fog_density = vol_density
	env.volumetric_fog_albedo = fog_high
	env.volumetric_fog_emission = fog_col * 0.12
	env.volumetric_fog_emission_energy = 1.0
	env.volumetric_fog_anisotropy = 0.45
	env.volumetric_fog_length = 48.0
	env.volumetric_fog_detail_spread = 1.6
	env.volumetric_fog_gi_inject = 0.6
	env.volumetric_fog_ambient_inject = 0.15
	env.volumetric_fog_sky_affect = 0.4
	env.volumetric_fog_temporal_reprojection_enabled = true

	# --- SSAO: heavy contact grime in corners and seams ---
	env.ssao_enabled = true
	env.ssao_radius = 1.6
	env.ssao_intensity = 3.2
	env.ssao_power = 1.8
	env.ssao_detail = 0.8
	env.ssao_horizon = 0.06
	env.ssao_sharpness = 0.98
	env.ssao_light_affect = 0.35
	env.ssao_ao_channel_affect = 0.4

	# --- Screen-space reflections so wet floor puddles mirror signage & machines ---
	env.ssr_enabled = true
	env.ssr_max_steps = 48
	env.ssr_fade_in = 0.2
	env.ssr_fade_out = 2.5
	env.ssr_depth_tolerance = 0.25

	# --- Glow / bloom: backlit signs, muzzle flashes and zombie eyes bleed into the fog ---
	env.glow_enabled = true
	env.glow_normalized = false
	env.glow_intensity = glow_intensity
	env.glow_strength = 1.05
	env.glow_bloom = 0.06
	env.glow_hdr_threshold = 0.95
	env.glow_hdr_scale = 2.0
	env.glow_blend_mode = Environment.GLOW_BLEND_MODE_SOFTLIGHT
	env.set_glow_level(0, 0.0)
	env.set_glow_level(1, 0.6)
	env.set_glow_level(2, 1.0)
	env.set_glow_level(3, 0.8)
	env.set_glow_level(4, 0.5)
	env.set_glow_level(5, 0.25)
	env.set_glow_level(6, 0.0)

	# --- Color grading: ~70% saturation, cool olive/cyan shadows, warm highlights ---
	env.adjustment_enabled = true
	env.adjustment_brightness = 1.05
	env.adjustment_contrast = 1.14
	env.adjustment_saturation = 0.7
	env.adjustment_color_correction = create_grade_lut()

	return env


## 1D per-channel LUT: lifts green/blue in the shadows (cold olive-cyan) and warms highlights,
## so amber/tungsten practicals and neon signage stay punchy against the murk.
static func create_grade_lut() -> GradientTexture1D:
	var g := Gradient.new()
	g.offsets = PackedFloat32Array([0.0, 0.12, 0.3, 0.55, 0.8, 1.0])
	g.colors = PackedColorArray([
		Color(0.0, 0.012, 0.012),
		Color(0.095, 0.125, 0.125),
		Color(0.27, 0.305, 0.30),
		Color(0.55, 0.56, 0.54),
		Color(0.83, 0.80, 0.74),
		Color(1.0, 0.97, 0.90),
	])
	var tex := GradientTexture1D.new()
	tex.gradient = g
	tex.width = 256
	return tex


static func create_world_environment(profile: Profile = Profile.BUNKER, node_name: String = "WorldEnvironment") -> WorldEnvironment:
	var we := WorldEnvironment.new()
	we.name = node_name
	we.environment = create_environment(profile)
	return we


## Dim cold moonlight key so large outdoor zones keep readable silhouettes without flattening
## the practical lighting. Soft PCF shadows.
static func create_moon_light(energy: float = 0.22, color: Color = Color(0.55, 0.68, 0.70), pitch_deg: float = -52.0, yaw_deg: float = 30.0) -> DirectionalLight3D:
	var moon := DirectionalLight3D.new()
	moon.name = "MoonKeyLight"
	moon.light_color = color
	moon.light_energy = energy
	moon.light_volumetric_fog_energy = 0.4
	moon.shadow_enabled = true
	moon.shadow_bias = 0.04
	moon.shadow_blur = 2.0
	moon.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_4_SPLITS
	moon.directional_shadow_max_distance = 80.0
	moon.rotation_degrees = Vector3(pitch_deg, yaw_deg, 0.0)
	return moon


# =======================================================================================
# Practical light fixtures
# =======================================================================================

## Hanging fluorescent tube fixture (housing + emissive tube + OmniLight3D + flicker).
## Returns the fixture root. Pass `flicker_mode` = -1 for a steady light.
static func add_fluorescent_fixture(
	parent: Node3D,
	pos: Vector3,
	length: float = 1.4,
	yaw_deg: float = 0.0,
	color: Color = Color(0.80, 0.95, 0.88),
	energy: float = 2.2,
	light_range: float = 9.0,
	flicker_mode: int = FlickerLight.Mode.FLUORESCENT,
	cast_shadows: bool = true,
	hang: float = 0.35
) -> Node3D:
	var root := Node3D.new()
	root.name = "FluorescentFixture"
	root.position = pos
	root.rotation_degrees.y = yaw_deg
	parent.add_child(root)

	var housing_mat := GrimeMaterials.rusted_metal(Color(0.32, 0.33, 0.31), 0.35, 0.7)
	var tube_mat := GrimeMaterials.glow(color, 5.0)

	# Suspension chains/rods
	if hang > 0.01:
		for sx in [-0.42, 0.42]:
			MeshBuilder.add_mesh_part(root, "Rod", MeshBuilder.create_faceted_cylinder(0.008, 0.008, hang, 4), housing_mat, Vector3(sx * length, hang * 0.5, 0.0), Vector3.ZERO, false)
	# Housing (trough) + reflector lip
	MeshBuilder.add_mesh_part(root, "Housing", MeshBuilder.create_faceted_box(Vector3(length + 0.08, 0.06, 0.2)), housing_mat, Vector3.ZERO)
	MeshBuilder.add_mesh_part(root, "LipL", MeshBuilder.create_faceted_box(Vector3(length + 0.08, 0.05, 0.015)), housing_mat, Vector3(0.0, -0.045, 0.1))
	MeshBuilder.add_mesh_part(root, "LipR", MeshBuilder.create_faceted_box(Vector3(length + 0.08, 0.05, 0.015)), housing_mat, Vector3(0.0, -0.045, -0.1))
	# Twin tubes
	for tz in [-0.045, 0.045]:
		MeshBuilder.add_mesh_part(root, "Tube", MeshBuilder.create_faceted_cylinder(0.018, 0.018, length, 6), tube_mat, Vector3(0.0, -0.05, tz), Vector3(0.0, 0.0, 90.0), false)

	var light := OmniLight3D.new()
	light.name = "TubeLight"
	light.position = Vector3(0.0, -0.18, 0.0)
	light.light_color = color
	light.light_energy = energy
	light.omni_range = light_range
	light.omni_attenuation = 1.4
	light.light_volumetric_fog_energy = 1.4
	light.shadow_enabled = cast_shadows
	light.shadow_blur = 1.5
	light.light_specular = 0.8
	root.add_child(light)
	if flicker_mode >= 0:
		FlickerLight.attach(light, flicker_mode, 0.7, tube_mat)
	return root


## Caged red emergency strobe / rotating beacon (wall or ceiling mounted).
static func add_emergency_strobe(parent: Node3D, pos: Vector3, energy: float = 3.0, light_range: float = 7.0) -> Node3D:
	var root := Node3D.new()
	root.name = "EmergencyStrobe"
	root.position = pos
	parent.add_child(root)
	var cage_mat := GrimeMaterials.rusted_metal(Color(0.2, 0.2, 0.2), 0.4, 0.7, GrimeMaterials.Space.WORLD, 3.0)
	var bulb_mat := GrimeMaterials.glow(Color(1.0, 0.08, 0.04), 6.0)
	MeshBuilder.add_mesh_part(root, "Base", MeshBuilder.create_faceted_cylinder(0.09, 0.1, 0.05, 8), cage_mat, Vector3.ZERO)
	MeshBuilder.add_mesh_part(root, "Bulb", MeshBuilder.create_faceted_sphere(0.065, 8, 5), bulb_mat, Vector3(0.0, -0.06, 0.0), Vector3.ZERO, false)
	for i in range(4):
		var a: float = float(i) * PI * 0.5
		MeshBuilder.add_mesh_part(root, "CageBar", MeshBuilder.create_faceted_box(Vector3(0.008, 0.11, 0.008)), cage_mat, Vector3(cos(a) * 0.075, -0.06, sin(a) * 0.075), Vector3.ZERO, false)
	var light := OmniLight3D.new()
	light.name = "StrobeLight"
	light.position = Vector3(0.0, -0.12, 0.0)
	light.light_color = Color(1.0, 0.12, 0.06)
	light.light_energy = energy
	light.omni_range = light_range
	light.light_volumetric_fog_energy = 2.0
	light.shadow_enabled = false
	root.add_child(light)
	FlickerLight.attach(light, FlickerLight.Mode.STROBE, 1.0, bulb_mat)
	return root


## Warm practical glow (amber machine light, tungsten bulb, fire). Not a mesh, just the light.
static func add_warm_practical(
	parent: Node3D,
	pos: Vector3,
	color: Color = Color(1.0, 0.62, 0.28),
	energy: float = 2.0,
	light_range: float = 6.0,
	flicker: bool = true,
	cast_shadows: bool = true
) -> OmniLight3D:
	var light := OmniLight3D.new()
	light.name = "WarmPractical"
	light.position = pos
	light.light_color = color
	light.light_energy = energy
	light.omni_range = light_range
	light.omni_attenuation = 1.6
	light.light_volumetric_fog_energy = 1.6
	light.shadow_enabled = cast_shadows
	light.shadow_blur = 2.0
	parent.add_child(light)
	if flicker:
		FlickerLight.attach(light, FlickerLight.Mode.WARM, 0.8)
	return light


## Caged tungsten bulb hanging from a cord (warm pools of light in corridors).
static func add_caged_bulb(parent: Node3D, pos: Vector3, energy: float = 1.8, light_range: float = 6.5, cord: float = 0.5) -> Node3D:
	var root := Node3D.new()
	root.name = "CagedBulb"
	root.position = pos
	parent.add_child(root)
	var cord_mat := MeshBuilder.create_flat_material(Color(0.05, 0.05, 0.05), 0.8, 0.0)
	var cage_mat := GrimeMaterials.rusted_metal(Color(0.25, 0.24, 0.22), 0.5, 0.7, GrimeMaterials.Space.WORLD, 3.0)
	var bulb_mat := GrimeMaterials.glow(Color(1.0, 0.7, 0.38), 6.0)
	MeshBuilder.add_mesh_part(root, "Cord", MeshBuilder.create_faceted_cylinder(0.006, 0.006, cord, 4), cord_mat, Vector3(0.0, cord * 0.5, 0.0), Vector3.ZERO, false)
	MeshBuilder.add_mesh_part(root, "Socket", MeshBuilder.create_faceted_cylinder(0.025, 0.03, 0.06, 6), cage_mat, Vector3(0.0, -0.02, 0.0))
	MeshBuilder.add_mesh_part(root, "Bulb", MeshBuilder.create_faceted_sphere(0.045, 8, 5), bulb_mat, Vector3(0.0, -0.09, 0.0), Vector3.ZERO, false)
	for i in range(4):
		var a: float = float(i) * PI * 0.5 + PI * 0.25
		MeshBuilder.add_mesh_part(root, "Cage", MeshBuilder.create_faceted_box(Vector3(0.006, 0.12, 0.006)), cage_mat, Vector3(cos(a) * 0.06, -0.09, sin(a) * 0.06), Vector3.ZERO, false)
	var light := OmniLight3D.new()
	light.name = "BulbLight"
	light.position = Vector3(0.0, -0.12, 0.0)
	light.light_color = Color(1.0, 0.66, 0.34)
	light.light_energy = energy
	light.omni_range = light_range
	light.omni_attenuation = 1.5
	light.light_volumetric_fog_energy = 1.5
	light.shadow_enabled = true
	light.shadow_blur = 2.0
	root.add_child(light)
	FlickerLight.attach(light, FlickerLight.Mode.WARM, 0.6, bulb_mat)
	return root
