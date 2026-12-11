class_name GrimeMaterials
extends RefCounted

## Shared procedural material library for the gritty retro-industrial horror look.
##
## Everything here is generated from code at runtime: spatial shaders are compiled from
## embedded source strings and detail textures are NoiseTexture2D/FastNoiseLite resources,
## so exported builds never depend on external image, .gdshader, .glb or .fbx files.
##
## Two tiers are provided:
##   1. Hero ShaderMaterials (concrete(), wet_floor(), rusted_metal(), painted_metal(),
##      gunmetal(), corpse_skin(), ragged_cloth(), leather(), emissive_sign(), grimy_glass())
##      which use 3D procedural noise evaluated in-shader (no UVs required, so they work on
##      any faceted primitive produced by MeshBuilder).
##   2. Shared NoiseTexture2D grime detail maps (apply_grime_detail()) that upgrade any
##      StandardMaterial3D in place while keeping its type, so legacy code that mutates
##      albedo_color / emission keeps working.
##
## Shaders compile lazily on the rendering thread; headless/dedicated-server builds use the
## dummy renderer and never compile them, so CI exports stay clean.

enum Space { WORLD, OBJECT }

# ---------------------------------------------------------------------------------------
# Palette reference (cold sickly slate-green bunker look)
# ---------------------------------------------------------------------------------------
const CONCRETE_GREY := Color(0.227, 0.247, 0.239)      # #3a3f3d stained damp concrete
const CONCRETE_GRIME := Color(0.085, 0.095, 0.082)     # dark water damage streaks
const MOSS_TINT := Color(0.15, 0.18, 0.12)
const RUST_ORANGE := Color(0.50, 0.24, 0.10)
const RUST_DARK := Color(0.20, 0.09, 0.05)
const GUNMETAL := Color(0.075, 0.08, 0.09)
const CORPSE_SKIN := Color(0.56, 0.57, 0.50)
const BLOOD_DARK := Color(0.20, 0.03, 0.025)

static var _shader_cache: Dictionary = {}
static var _material_cache: Dictionary = {}
static var _tex_cache: Dictionary = {}


static func is_headless() -> bool:
	return DisplayServer.get_name() == "headless"


# =======================================================================================
# Shared GLSL helpers (value noise / fbm / cellular / screen-space bump)
# =======================================================================================
const _NOISE_LIB := """
float gm_hash(vec3 p) {
	p = fract(p * 0.3183099 + vec3(0.71, 0.113, 0.419));
	p *= 17.0;
	return fract(p.x * p.y * p.z * (p.x + p.y + p.z));
}

float gm_noise(vec3 x) {
	vec3 i = floor(x);
	vec3 f = fract(x);
	f = f * f * (3.0 - 2.0 * f);
	return mix(
		mix(mix(gm_hash(i + vec3(0.0, 0.0, 0.0)), gm_hash(i + vec3(1.0, 0.0, 0.0)), f.x),
			mix(gm_hash(i + vec3(0.0, 1.0, 0.0)), gm_hash(i + vec3(1.0, 1.0, 0.0)), f.x), f.y),
		mix(mix(gm_hash(i + vec3(0.0, 0.0, 1.0)), gm_hash(i + vec3(1.0, 0.0, 1.0)), f.x),
			mix(gm_hash(i + vec3(0.0, 1.0, 1.0)), gm_hash(i + vec3(1.0, 1.0, 1.0)), f.x), f.y),
		f.z);
}

float gm_fbm(vec3 p) {
	float v = 0.0;
	float a = 0.5;
	for (int i = 0; i < 5; i++) {
		v += a * gm_noise(p);
		p = p * 2.03 + vec3(1.7, 9.2, 3.1);
		a *= 0.5;
	}
	return v;
}

float gm_fbm3(vec3 p) {
	float v = 0.0;
	float a = 0.5;
	for (int i = 0; i < 3; i++) {
		v += a * gm_noise(p);
		p = p * 2.07 + vec3(5.3, 1.3, 7.7);
		a *= 0.5;
	}
	return v / 0.875;
}

// Distance to nearest feature point (F1 cellular / Worley)
float gm_cell(vec3 p) {
	vec3 i = floor(p);
	vec3 f = fract(p);
	float d = 1.0;
	for (int z = -1; z <= 1; z++) {
		for (int y = -1; y <= 1; y++) {
			for (int x = -1; x <= 1; x++) {
				vec3 o = vec3(float(x), float(y), float(z));
				vec3 r = o + vec3(gm_hash(i + o), gm_hash(i + o + 11.3), gm_hash(i + o + 27.1)) - f;
				d = min(d, dot(r, r));
			}
		}
	}
	return sqrt(d);
}

// Mikkelsen-style derivative bump mapping on unparametrized surfaces.
// Works without UVs/tangents, perfect for faceted procedural primitives.
vec3 gm_bump(vec3 view_pos, vec3 n, float h, float strength) {
	vec3 dpdx = dFdx(view_pos);
	vec3 dpdy = dFdy(view_pos);
	float dhx = dFdx(h);
	float dhy = dFdy(h);
	vec3 r1 = cross(dpdy, n);
	vec3 r2 = cross(n, dpdx);
	float det = dot(dpdx, r1);
	vec3 grad = sign(det) * (dhx * r1 + dhy * r2);
	return normalize(abs(det) * n - strength * grad);
}
"""

const _SPACE_VERTEX := """
varying vec3 v_pos;
varying vec3 v_wpos;
varying vec3 v_wn;
uniform bool world_space = true;
uniform float noise_scale = 0.6;
"""


# =======================================================================================
# Shader sources
# =======================================================================================
const _CONCRETE_SRC := """
shader_type spatial;
render_mode blend_mix, depth_draw_opaque, cull_back, diffuse_burley, specular_schlick_ggx;

uniform vec4 base_color : source_color = vec4(0.227, 0.247, 0.239, 1.0);
uniform vec4 grime_color : source_color = vec4(0.085, 0.095, 0.082, 1.0);
uniform vec4 moss_color : source_color = vec4(0.15, 0.18, 0.12, 1.0);
uniform float stain_strength : hint_range(0.0, 1.0) = 0.7;
uniform float moss_strength : hint_range(0.0, 1.0) = 0.3;
uniform float puddle_amount : hint_range(0.0, 1.0) = 0.0;
uniform float roughness_dry : hint_range(0.0, 1.0) = 0.95;
uniform float roughness_wet : hint_range(0.0, 1.0) = 0.22;
uniform float metallic_base : hint_range(0.0, 1.0) = 0.0;
uniform float bump_strength = 0.55;
uniform float block_height = 0.0;
uniform float block_width = 1.2;
uniform float floor_grime_height = 1.1;
""" + _SPACE_VERTEX + _NOISE_LIB + """

void vertex() {
	v_wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	v_pos = world_space ? v_wpos : VERTEX;
	v_wn = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
}

void fragment() {
	vec3 p = v_pos * noise_scale;
	float up = abs(v_wn.y);
	float wall = 1.0 - up;

	// Vertical drip streaks on walls, broad blotches on floors/ceilings.
	float streak = gm_fbm(vec3(p.x * 3.0, p.y * 0.22, p.z * 3.0));
	float big = gm_fbm(p * 0.32 + vec3(4.1));
	float fine = gm_noise(p * 11.0);
	float pits = gm_cell(p * 5.0);

	float stain = smoothstep(0.40, 0.78, mix(big, max(streak, big * 0.85), wall));
	// Contact grime band where walls meet the floor (rising damp)
	float damp = wall * (1.0 - smoothstep(0.0, floor_grime_height, v_wpos.y)) * (0.55 + 0.45 * big);

	vec3 col = base_color.rgb * (0.80 + 0.32 * fine);
	col = mix(col, grime_color.rgb, clamp(stain * stain_strength + damp * 0.65, 0.0, 1.0));
	col = mix(col, moss_color.rgb, smoothstep(0.60, 0.80, big) * moss_strength * (0.4 + 0.6 * damp + 0.3 * up));

	// Formed concrete block seams (walls only)
	float seam = 0.0;
	if (block_height > 0.0) {
		float row = floor(v_wpos.y / block_height);
		float along = (abs(v_wn.x) > abs(v_wn.z)) ? v_wpos.z : v_wpos.x;
		float offs = mod(row, 2.0) * 0.5;
		float fy = fract(v_wpos.y / block_height);
		float fx = fract(along / block_width + offs);
		float sy = 1.0 - smoothstep(0.0, 0.035, min(fy, 1.0 - fy));
		float sx = 1.0 - smoothstep(0.0, 0.02, min(fx, 1.0 - fx));
		seam = max(sx, sy) * wall;
		col *= 1.0 - seam * 0.45;
	}

	// Standing water puddles on floors catching light specular
	float pud = 0.0;
	if (puddle_amount > 0.0) {
		float pn = gm_fbm(p * 0.45 + vec3(3.7, 0.0, 9.1));
		float thr = 0.66 - puddle_amount * 0.30;
		pud = smoothstep(thr, thr + 0.05, pn) * smoothstep(0.75, 0.95, up);
	}
	float wet_edge = clamp(pud + damp * 0.35, 0.0, 1.0);
	col *= mix(1.0, 0.52, wet_edge);

	float pit = 1.0 - smoothstep(0.0, 0.32, pits);
	float h = fine * 0.25 + (1.0 - pit) * 0.55 + big * 0.35 - seam * 0.8;
	h *= (1.0 - pud);

	ALBEDO = col;
	ROUGHNESS = clamp(mix(roughness_dry - fine * 0.10 + pit * 0.04, roughness_wet, wet_edge), 0.04, 1.0);
	METALLIC = metallic_base;
	SPECULAR = mix(0.45, 0.65, pud);
	NORMAL = gm_bump(VERTEX, NORMAL, h * 0.06, bump_strength * 6.0);
}
"""

const _METAL_SRC := """
shader_type spatial;
render_mode blend_mix, depth_draw_opaque, cull_back, diffuse_burley, specular_schlick_ggx;

uniform vec4 metal_color : source_color = vec4(0.30, 0.31, 0.32, 1.0);
uniform vec4 paint_color : source_color = vec4(0.30, 0.31, 0.32, 1.0);
uniform vec4 rust_color : source_color = vec4(0.50, 0.24, 0.10, 1.0);
uniform vec4 rust_dark : source_color = vec4(0.20, 0.09, 0.05, 1.0);
uniform float paint_amount : hint_range(0.0, 1.0) = 0.0;
uniform float paint_roughness : hint_range(0.0, 1.0) = 0.55;
uniform float rust_amount : hint_range(0.0, 1.0) = 0.45;
uniform float metallic_value : hint_range(0.0, 1.0) = 0.8;
uniform float roughness_value : hint_range(0.0, 1.0) = 0.42;
uniform float bump_strength = 0.7;
uniform float edge_wear : hint_range(0.0, 1.0) = 0.5;
""" + _SPACE_VERTEX + _NOISE_LIB + """

void vertex() {
	v_wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	v_pos = world_space ? v_wpos : VERTEX;
	v_wn = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
}

void fragment() {
	vec3 p = v_pos * noise_scale;
	float up = abs(v_wn.y);
	float blotch = gm_fbm(p * 1.4);
	float drip = gm_fbm(vec3(p.x * 4.0, p.y * 0.5, p.z * 4.0));
	float fine = gm_noise(p * 24.0);
	float scratch = gm_noise(vec3(p.x * 60.0, p.y * 3.0, p.z * 60.0));

	float rust_n = mix(blotch, max(blotch, drip * 0.95), 1.0 - up);
	float thr = 1.0 - rust_amount * 0.62;
	float rust = smoothstep(thr - 0.06, thr + 0.08, rust_n + fine * 0.06);

	// Chipped paint layer: paint covers metal except worn chips near high-frequency peaks
	float chip_n = gm_fbm3(p * 3.5 + vec3(7.0));
	float chip = smoothstep(0.62 - edge_wear * 0.18, 0.66 - edge_wear * 0.18, chip_n);
	float paint = paint_amount * (1.0 - chip) * (1.0 - rust);

	vec3 bare = metal_color.rgb * (0.85 + 0.3 * scratch);
	vec3 rcol = mix(rust_dark.rgb, rust_color.rgb, smoothstep(0.3, 0.8, fine * 0.5 + blotch));
	vec3 col = mix(bare, rcol, rust);
	vec3 pcol = paint_color.rgb * (0.86 + 0.18 * fine) * mix(1.0, 0.72, smoothstep(0.45, 0.8, drip));
	col = mix(col, pcol, paint);

	float metal = mix(metallic_value, 0.12, rust);
	metal = mix(metal, 0.05, paint);
	float rough = mix(roughness_value + scratch * 0.12, 0.92, rust);
	rough = mix(rough, paint_roughness + fine * 0.1, paint);

	float h = rust * (0.4 + fine * 0.6) + (1.0 - chip) * paint_amount * 0.25 + scratch * 0.05;

	ALBEDO = col;
	METALLIC = clamp(metal, 0.0, 1.0);
	ROUGHNESS = clamp(rough, 0.05, 1.0);
	NORMAL = gm_bump(VERTEX, NORMAL, h * 0.05, bump_strength * 6.0);
}
"""

const _GUNMETAL_SRC := """
shader_type spatial;
render_mode blend_mix, depth_draw_opaque, cull_back, diffuse_burley, specular_schlick_ggx;

uniform vec4 base_color : source_color = vec4(0.075, 0.08, 0.09, 1.0);
uniform vec4 wear_color : source_color = vec4(0.42, 0.43, 0.44, 1.0);
uniform float metallic_value : hint_range(0.0, 1.0) = 0.9;
uniform float roughness_value : hint_range(0.0, 1.0) = 0.28;
uniform float wear_amount : hint_range(0.0, 1.0) = 0.35;
uniform float noise_scale = 18.0;
uniform float bump_strength = 0.25;
varying vec3 v_obj;
""" + _NOISE_LIB + """

void vertex() {
	v_obj = VERTEX;
}

void fragment() {
	vec3 p = v_obj * noise_scale;
	float scratch = gm_noise(vec3(p.x * 2.0, p.y * 14.0, p.z * 14.0));
	float scratch2 = gm_noise(vec3(p.x * 16.0, p.y * 2.0, p.z * 9.0));
	float blot = gm_fbm3(p * 0.6);
	float wear = smoothstep(0.78 - wear_amount * 0.2, 0.9, max(scratch, scratch2) * 0.7 + blot * 0.45);
	vec3 col = mix(base_color.rgb * (0.9 + 0.2 * blot), wear_color.rgb, wear * 0.55);
	// Faint oily bluing sheen
	col += vec3(0.0, 0.006, 0.014) * blot;
	ALBEDO = col;
	METALLIC = metallic_value;
	ROUGHNESS = clamp(roughness_value + (blot - 0.5) * 0.14 - wear * 0.08, 0.05, 1.0);
	NORMAL = gm_bump(VERTEX, NORMAL, (scratch + scratch2) * 0.004, bump_strength * 4.0);
}
"""

const _SKIN_SRC := """
shader_type spatial;
render_mode blend_mix, depth_draw_opaque, cull_back, diffuse_burley, specular_schlick_ggx;

uniform vec4 skin_color : source_color = vec4(0.56, 0.57, 0.50, 1.0);
uniform vec4 mottle_color : source_color = vec4(0.36, 0.40, 0.32, 1.0);
uniform vec4 bruise_color : source_color = vec4(0.33, 0.22, 0.30, 1.0);
uniform vec4 vein_color : source_color = vec4(0.22, 0.25, 0.36, 1.0);
uniform vec4 blood_color : source_color = vec4(0.20, 0.03, 0.025, 1.0);
uniform float blood_amount : hint_range(0.0, 1.0) = 0.25;
uniform float vein_strength : hint_range(0.0, 1.0) = 0.55;
uniform float noise_scale = 7.0;
uniform float seed = 0.0;
instance uniform vec4 instance_tint : source_color = vec4(1.0, 1.0, 1.0, 1.0);
varying vec3 v_obj;
""" + _NOISE_LIB + """

void vertex() {
	v_obj = VERTEX;
}

void fragment() {
	vec3 p = v_obj * noise_scale + vec3(seed * 13.7);
	float mottle = gm_fbm(p * 0.8);
	float bruise = smoothstep(0.62, 0.8, gm_fbm3(p * 0.45 + vec3(3.3)));
	float vein = 1.0 - smoothstep(0.0, 0.045, abs(gm_noise(p * 2.2) - 0.5));
	vein *= smoothstep(0.4, 0.7, gm_noise(p * 0.7 + vec3(9.0)));
	float blood = smoothstep(1.0 - blood_amount * 0.5, 1.02 - blood_amount * 0.5, gm_fbm3(p * 0.9 + vec3(21.0)));
	float fine = gm_noise(p * 6.0);

	vec3 col = skin_color.rgb * instance_tint.rgb * (0.88 + 0.18 * fine);
	col = mix(col, mottle_color.rgb, smoothstep(0.35, 0.75, mottle) * 0.6);
	col = mix(col, bruise_color.rgb, bruise * 0.55);
	col = mix(col, vein_color.rgb, vein * vein_strength);
	col = mix(col, blood_color.rgb, blood);

	ALBEDO = col;
	ROUGHNESS = mix(0.68 - fine * 0.08, 0.32, blood);
	METALLIC = 0.0;
	SPECULAR = 0.35;
	NORMAL = gm_bump(VERTEX, NORMAL, (mottle * 0.6 + fine * 0.4) * 0.006, 2.2);
}
"""

const _CLOTH_SRC := """
shader_type spatial;
render_mode blend_mix, depth_draw_opaque, cull_disabled, diffuse_burley, specular_schlick_ggx;

uniform vec4 cloth_color : source_color = vec4(0.30, 0.29, 0.24, 1.0);
uniform vec4 grime_color : source_color = vec4(0.09, 0.08, 0.06, 1.0);
uniform vec4 blood_color : source_color = vec4(0.20, 0.03, 0.025, 1.0);
uniform float grime_amount : hint_range(0.0, 1.0) = 0.55;
uniform float blood_amount : hint_range(0.0, 1.0) = 0.2;
uniform float roughness_value : hint_range(0.0, 1.0) = 0.93;
uniform float wrinkle_strength = 1.0;
uniform float noise_scale = 9.0;
uniform float seed = 0.0;
// Fraying: local-space Y range outside of which the cloth tatters / gets torn holes.
uniform float hem_low = -10.0;
uniform float hem_high = 10.0;
uniform float fray_width = 0.05;
uniform float fray_displace = 0.012;
uniform float tear_amount : hint_range(0.0, 1.0) = 0.15;
instance uniform vec4 instance_tint : source_color = vec4(1.0, 1.0, 1.0, 1.0);
varying vec3 v_obj;
""" + _NOISE_LIB + """

void vertex() {
	v_obj = VERTEX;
	// Frayed, uneven hems: displace vertices near the hem lines with noise
	float dl = VERTEX.y - hem_low;
	float dh = hem_high - VERTEX.y;
	float near_hem = 1.0 - smoothstep(0.0, fray_width * 3.0, min(dl, dh));
	float n = gm_noise(VERTEX * 40.0 + vec3(seed)) - 0.5;
	VERTEX += NORMAL * n * fray_displace * (0.35 + near_hem);
	VERTEX.y -= near_hem * abs(n) * fray_displace * 1.5 * step(dl, dh);
}

void fragment() {
	vec3 p = v_obj * noise_scale + vec3(seed * 7.31);
	float weave = gm_noise(vec3(p.x * 18.0, p.y * 18.0, p.z * 18.0));
	float wrinkle = gm_fbm3(vec3(p.x * 0.8, p.y * 2.6, p.z * 0.8));
	float grime = smoothstep(0.45, 0.85, gm_fbm(p * 0.5) + (1.0 - smoothstep(hem_low, hem_low + 0.25, v_obj.y)) * 0.25);
	float blood = smoothstep(1.0 - blood_amount * 0.45, 1.03 - blood_amount * 0.45, gm_fbm3(p * 0.7 + vec3(15.0)));

	// Tattered hem edges + random torn holes
	float edge_n = gm_noise(vec3(v_obj.x * 55.0, 0.0, v_obj.z * 55.0) + vec3(seed)) * fray_width * 2.2;
	if (v_obj.y < hem_low + edge_n || v_obj.y > hem_high - edge_n) {
		discard;
	}
	float hole = gm_fbm3(p * 0.9 + vec3(31.0));
	if (hole > 1.0 - tear_amount * 0.32) {
		discard;
	}
	float hole_edge = smoothstep(1.0 - tear_amount * 0.32 - 0.05, 1.0 - tear_amount * 0.32, hole);

	vec3 col = cloth_color.rgb * instance_tint.rgb * (0.82 + 0.25 * weave) * (0.85 + 0.3 * wrinkle);
	col = mix(col, grime_color.rgb, clamp(grime * grime_amount + hole_edge * 0.6, 0.0, 1.0));
	col = mix(col, blood_color.rgb, blood);

	ALBEDO = col;
	ROUGHNESS = clamp(mix(roughness_value - weave * 0.06, 0.45, blood), 0.05, 1.0);
	METALLIC = 0.0;
	SPECULAR = 0.3;
	vec3 n = FRONT_FACING ? NORMAL : -NORMAL;
	NORMAL = gm_bump(VERTEX, n, (wrinkle * 0.8 + weave * 0.15) * 0.01 * wrinkle_strength, 3.0);
}
"""

const _SIGN_SRC := """
shader_type spatial;
render_mode blend_mix, depth_draw_opaque, cull_back, diffuse_burley, specular_schlick_ggx;

uniform vec4 base_color : source_color = vec4(0.08, 0.08, 0.08, 1.0);
uniform vec4 emission_color : source_color = vec4(1.0, 0.62, 0.22, 1.0);
uniform float energy = 3.0;
uniform float flicker_amount : hint_range(0.0, 1.0) = 0.25;
uniform float flicker_speed = 9.0;
uniform float hum_amount : hint_range(0.0, 1.0) = 0.06;
uniform float grime_amount : hint_range(0.0, 1.0) = 0.35;
uniform float seed = 0.0;
varying vec3 v_obj;
""" + _NOISE_LIB + """

void vertex() {
	v_obj = VERTEX;
}

void fragment() {
	float t = TIME * flicker_speed + seed * 17.0;
	float slot = floor(t);
	float r = gm_hash(vec3(slot, seed, 3.1));
	float drop = step(0.9, r) * (0.55 + 0.45 * gm_hash(vec3(slot, 7.0, seed)));
	float hum = 1.0 - hum_amount * (0.5 + 0.5 * sin(TIME * 120.0));
	float flick = (1.0 - drop * flicker_amount) * hum;
	float grime = smoothstep(0.4, 0.9, gm_fbm3(v_obj * 14.0 + vec3(seed))) * grime_amount;
	ALBEDO = base_color.rgb * (1.0 - grime * 0.5);
	EMISSION = emission_color.rgb * energy * flick * (1.0 - grime * 0.6);
	ROUGHNESS = 0.4;
	METALLIC = 0.0;
}
"""

const _GLASS_SRC := """
shader_type spatial;
render_mode blend_mix, depth_draw_opaque, cull_back, diffuse_burley, specular_schlick_ggx;

uniform vec4 tint : source_color = vec4(0.06, 0.08, 0.075, 1.0);
uniform float opacity : hint_range(0.0, 1.0) = 0.35;
uniform float grime_amount : hint_range(0.0, 1.0) = 0.5;
uniform vec4 glow_color : source_color = vec4(0.0, 0.0, 0.0, 1.0);
uniform float glow_energy = 0.0;
varying vec3 v_obj;
""" + _NOISE_LIB + """

void vertex() {
	v_obj = VERTEX;
}

void fragment() {
	float grime = smoothstep(0.35, 0.85, gm_fbm(vec3(v_obj.x * 9.0, v_obj.y * 3.0, v_obj.z * 9.0)));
	float fres = pow(1.0 - clamp(dot(normalize(NORMAL), normalize(VIEW)), 0.0, 1.0), 3.0);
	ALBEDO = mix(tint.rgb, vec3(0.16, 0.17, 0.14), grime * grime_amount);
	ALPHA = clamp(opacity + fres * 0.45 + grime * grime_amount * 0.4, 0.0, 1.0);
	ROUGHNESS = mix(0.06, 0.7, grime * grime_amount);
	METALLIC = 0.0;
	SPECULAR = 0.8;
	EMISSION = glow_color.rgb * glow_energy * (1.0 - grime * 0.5);
}
"""


# =======================================================================================
# Shader / material factories
# =======================================================================================
static func _get_shader(key: StringName, src: String) -> Shader:
	if _shader_cache.has(key):
		return _shader_cache[key]
	var sh := Shader.new()
	sh.code = src
	_shader_cache[key] = sh
	return sh


static func _make(key: StringName, src: String, params: Dictionary) -> ShaderMaterial:
	var mat := ShaderMaterial.new()
	mat.shader = _get_shader(key, src)
	for k in params.keys():
		mat.set_shader_parameter(k, params[k])
	return mat


## Cached accessor: returns one shared material per (kind, cache_key). Use for static scenery
## to keep draw-call batching efficient.
static func shared(cache_key: String, factory: Callable) -> Material:
	if _material_cache.has(cache_key):
		return _material_cache[cache_key]
	var m: Material = factory.call()
	_material_cache[cache_key] = m
	return m


## Stained damp concrete (bunker walls, pillars, slabs). block_height > 0 adds formed block seams.
static func concrete(
	base: Color = CONCRETE_GREY,
	stain: float = 0.7,
	block_height: float = 0.0,
	scale: float = 0.6,
	space: Space = Space.WORLD
) -> ShaderMaterial:
	return _make(&"concrete", _CONCRETE_SRC, {
		"base_color": base,
		"grime_color": Color(base.r * 0.36, base.g * 0.38, base.b * 0.34),
		"stain_strength": stain,
		"block_height": block_height,
		"noise_scale": scale,
		"world_space": space == Space.WORLD,
	})


## Concrete / asphalt floor with standing-water puddles that catch specular highlights.
static func wet_floor(
	base: Color = Color(0.19, 0.205, 0.198),
	puddles: float = 0.55,
	scale: float = 0.5
) -> ShaderMaterial:
	return _make(&"concrete", _CONCRETE_SRC, {
		"base_color": base,
		"grime_color": Color(base.r * 0.4, base.g * 0.42, base.b * 0.38),
		"stain_strength": 0.6,
		"puddle_amount": puddles,
		"roughness_wet": 0.12,
		"noise_scale": scale,
		"world_space": true,
	})


## Rust-blotched bare metal (pipes, barricades, doors, hardware). metallic 0.7-0.85.
static func rusted_metal(
	metal: Color = Color(0.30, 0.31, 0.32),
	rust: float = 0.45,
	metallic: float = 0.8,
	space: Space = Space.WORLD,
	scale: float = 1.0
) -> ShaderMaterial:
	return _make(&"metal", _METAL_SRC, {
		"metal_color": metal,
		"rust_amount": rust,
		"metallic_value": metallic,
		"noise_scale": scale,
		"world_space": space == Space.WORLD,
	})


## Chipped painted sheet metal over rusty steel (vending cabinets, lockers, signs).
static func painted_metal(
	paint: Color,
	rust: float = 0.3,
	wear: float = 0.5,
	space: Space = Space.OBJECT,
	scale: float = 2.0
) -> ShaderMaterial:
	return _make(&"metal", _METAL_SRC, {
		"metal_color": Color(0.34, 0.34, 0.35),
		"paint_color": paint,
		"paint_amount": 1.0,
		"rust_amount": rust,
		"edge_wear": wear,
		"metallic_value": 0.75,
		"noise_scale": scale,
		"world_space": space == Space.WORLD,
	})


## Dark blued gunmetal for weapon slides/frames. metallic 0.9 / roughness 0.28 by default.
static func gunmetal(
	base: Color = GUNMETAL,
	roughness: float = 0.28,
	wear: float = 0.35,
	metallic: float = 0.9
) -> ShaderMaterial:
	return _make(&"gunmetal", _GUNMETAL_SRC, {
		"base_color": base,
		"roughness_value": roughness,
		"wear_amount": wear,
		"metallic_value": metallic,
	})


## Pale, mottled, bruised corpse skin with veins and dried blood. Object space (no swimming).
static func corpse_skin(
	tint: Color = CORPSE_SKIN,
	blood: float = 0.25,
	seed: float = 0.0
) -> ShaderMaterial:
	return _make(&"skin", _SKIN_SRC, {
		"skin_color": tint,
		"mottle_color": Color(tint.r * 0.64, tint.g * 0.70, tint.b * 0.62),
		"blood_amount": blood,
		"seed": seed,
	})


## Torn, grimy cloth. hem_low/hem_high are local-space Y limits where the hem frays.
static func ragged_cloth(
	color: Color,
	grime: float = 0.55,
	tear: float = 0.15,
	hem_low: float = -10.0,
	hem_high: float = 10.0,
	seed: float = 0.0,
	blood: float = 0.2
) -> ShaderMaterial:
	return _make(&"cloth", _CLOTH_SRC, {
		"cloth_color": color,
		"grime_amount": grime,
		"tear_amount": tear,
		"hem_low": hem_low,
		"hem_high": hem_high,
		"seed": seed,
		"blood_amount": blood,
	})


## Worn leather / wrapped glove material (no tears, tighter wrinkles, slight sheen).
static func leather(color: Color = Color(0.13, 0.10, 0.075), grime: float = 0.4) -> ShaderMaterial:
	return _make(&"cloth", _CLOTH_SRC, {
		"cloth_color": color,
		"grime_amount": grime,
		"tear_amount": 0.0,
		"blood_amount": 0.05,
		"roughness_value": 0.62,
		"wrinkle_strength": 1.6,
		"noise_scale": 22.0,
		"fray_displace": 0.0,
	})


## Flickering emissive signage / backlit panels / neon tubes.
static func emissive_sign(
	color: Color,
	energy: float = 3.0,
	flicker: float = 0.25,
	seed: float = 0.0,
	base: Color = Color(0.08, 0.08, 0.08)
) -> ShaderMaterial:
	return _make(&"sign", _SIGN_SRC, {
		"emission_color": color,
		"energy": energy,
		"flicker_amount": flicker,
		"seed": seed,
		"base_color": base,
	})


## Dirty translucent glass with fresnel edges (display bays, windows). Optional inner glow.
static func grimy_glass(
	tint: Color = Color(0.06, 0.08, 0.075),
	opacity: float = 0.3,
	glow: Color = Color.BLACK,
	glow_energy: float = 0.0
) -> ShaderMaterial:
	var m := _make(&"glass", _GLASS_SRC, {
		"tint": tint,
		"opacity": opacity,
		"glow_color": glow,
		"glow_energy": glow_energy,
	})
	m.render_priority = 1
	return m


## Simple emissive StandardMaterial (eye pinpricks, bulbs, tritium dots).
static func glow(color: Color, energy: float = 4.0, unshaded: bool = false) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = color
	m.emission_enabled = true
	m.emission = color
	m.emission_energy_multiplier = energy
	if unshaded:
		m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	return m


# =======================================================================================
# NoiseTexture2D grime detail maps for StandardMaterial3D (legacy material upgrade path)
# =======================================================================================
static func _noise_tex(key: StringName, build: Callable) -> NoiseTexture2D:
	if _tex_cache.has(key):
		return _tex_cache[key]
	var tex: NoiseTexture2D = build.call()
	_tex_cache[key] = tex
	return tex


static func _grad(points: Array) -> Gradient:
	var g := Gradient.new()
	var offsets := PackedFloat32Array()
	var colors := PackedColorArray()
	for pt in points:
		offsets.append(float(pt[0]))
		colors.append(pt[1])
	g.offsets = offsets
	g.colors = colors
	return g


static func grime_albedo_texture() -> NoiseTexture2D:
	return _noise_tex(&"grime_albedo", func() -> NoiseTexture2D:
		var n := FastNoiseLite.new()
		n.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
		n.seed = 1337
		n.frequency = 0.006
		n.fractal_type = FastNoiseLite.FRACTAL_FBM
		n.fractal_octaves = 6
		n.fractal_gain = 0.55
		n.domain_warp_enabled = true
		n.domain_warp_amplitude = 40.0
		n.domain_warp_frequency = 0.01
		var t := NoiseTexture2D.new()
		t.width = 512
		t.height = 512
		t.seamless = true
		t.noise = n
		t.color_ramp = _grad([
			[0.0, Color(0.34, 0.35, 0.32)],
			[0.35, Color(0.62, 0.63, 0.60)],
			[0.55, Color(0.86, 0.87, 0.85)],
			[1.0, Color(1.0, 1.0, 1.0)],
		])
		return t)


static func grime_roughness_texture() -> NoiseTexture2D:
	return _noise_tex(&"grime_rough", func() -> NoiseTexture2D:
		var n := FastNoiseLite.new()
		n.noise_type = FastNoiseLite.TYPE_CELLULAR
		n.seed = 4242
		n.frequency = 0.012
		n.cellular_return_type = FastNoiseLite.RETURN_DISTANCE
		n.fractal_type = FastNoiseLite.FRACTAL_FBM
		n.fractal_octaves = 3
		var t := NoiseTexture2D.new()
		t.width = 512
		t.height = 512
		t.seamless = true
		t.noise = n
		# Roughness channel multiplies material roughness: dark = wet glossy, light = dusty matte
		t.color_ramp = _grad([
			[0.0, Color(0.26, 0.26, 0.26)],
			[0.22, Color(0.55, 0.55, 0.55)],
			[0.45, Color(0.92, 0.92, 0.92)],
			[1.0, Color(1.0, 1.0, 1.0)],
		])
		return t)


static func grime_normal_texture() -> NoiseTexture2D:
	return _noise_tex(&"grime_normal", func() -> NoiseTexture2D:
		var n := FastNoiseLite.new()
		n.noise_type = FastNoiseLite.TYPE_CELLULAR
		n.seed = 777
		n.frequency = 0.03
		n.cellular_return_type = FastNoiseLite.RETURN_DISTANCE2_SUB
		n.fractal_type = FastNoiseLite.FRACTAL_FBM
		n.fractal_octaves = 4
		var t := NoiseTexture2D.new()
		t.width = 512
		t.height = 512
		t.seamless = true
		t.as_normal_map = true
		t.bump_strength = 7.0
		t.noise = n
		return t)


static func rust_albedo_texture() -> NoiseTexture2D:
	return _noise_tex(&"rust_albedo", func() -> NoiseTexture2D:
		var n := FastNoiseLite.new()
		n.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
		n.seed = 9001
		n.frequency = 0.011
		n.fractal_type = FastNoiseLite.FRACTAL_FBM
		n.fractal_octaves = 6
		n.domain_warp_enabled = true
		n.domain_warp_amplitude = 25.0
		var t := NoiseTexture2D.new()
		t.width = 512
		t.height = 512
		t.seamless = true
		t.noise = n
		# White keeps the base metal tint; orange/brown blotches tint toward rust
		t.color_ramp = _grad([
			[0.0, Color(0.95, 0.55, 0.32)],
			[0.28, Color(0.78, 0.46, 0.30)],
			[0.42, Color(0.92, 0.88, 0.84)],
			[1.0, Color(1.0, 1.0, 1.0)],
		])
		return t)


static func rust_metallic_texture() -> NoiseTexture2D:
	return _noise_tex(&"rust_metal", func() -> NoiseTexture2D:
		var n := FastNoiseLite.new()
		n.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
		n.seed = 9001
		n.frequency = 0.011
		n.fractal_type = FastNoiseLite.FRACTAL_FBM
		n.fractal_octaves = 6
		n.domain_warp_enabled = true
		n.domain_warp_amplitude = 25.0
		var t := NoiseTexture2D.new()
		t.width = 512
		t.height = 512
		t.seamless = true
		t.noise = n
		# Same pattern as rust_albedo: rust patches lose metalness
		t.color_ramp = _grad([
			[0.0, Color(0.12, 0.12, 0.12)],
			[0.34, Color(0.25, 0.25, 0.25)],
			[0.42, Color(1.0, 1.0, 1.0)],
			[1.0, Color(1.0, 1.0, 1.0)],
		])
		return t)


## Upgrades a StandardMaterial3D in place with tiled grime/rust detail maps.
## Uses object-local triplanar projection so it works on UV-less faceted primitives and
## does not swim on moving meshes.
static func apply_grime_detail(mat: StandardMaterial3D, metallic_hint: float, scale: float = 0.55) -> void:
	if mat == null or is_headless():
		return
	var is_metal: bool = metallic_hint >= 0.3
	mat.uv1_triplanar = true
	mat.uv1_world_triplanar = false
	mat.uv1_triplanar_sharpness = 4.0
	mat.uv1_scale = Vector3(scale, scale, scale)
	if is_metal:
		mat.albedo_texture = rust_albedo_texture()
		mat.metallic_texture = rust_metallic_texture()
		mat.metallic = maxf(mat.metallic, 0.7)
		mat.roughness_texture = grime_roughness_texture()
	else:
		mat.albedo_texture = grime_albedo_texture()
		mat.roughness_texture = grime_roughness_texture()
	mat.roughness_texture_channel = BaseMaterial3D.TEXTURE_CHANNEL_RED
	mat.normal_enabled = true
	mat.normal_texture = grime_normal_texture()
	mat.normal_scale = 0.8 if is_metal else 1.0
