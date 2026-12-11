class_name ScreenGrainOverlay
extends CanvasLayer

## Full-screen film grain + vignette + faint chromatic fringe overlay.
## Sits above the 3D view but below the HUD (GameHUD is layer 10) and never eats input.

const _SHADER_SRC := """
shader_type canvas_item;
render_mode unshaded;

uniform sampler2D screen_tex : hint_screen_texture, filter_linear_mipmap;
uniform float grain_amount : hint_range(0.0, 0.5) = 0.06;
uniform float grain_size : hint_range(0.5, 4.0) = 1.5;
uniform float vignette_strength : hint_range(0.0, 2.0) = 0.85;
uniform float vignette_softness : hint_range(0.05, 1.5) = 0.6;
uniform vec4 vignette_color : source_color = vec4(0.01, 0.02, 0.018, 1.0);
uniform float fringe_amount : hint_range(0.0, 0.01) = 0.0018;
uniform float damage_pulse : hint_range(0.0, 1.0) = 0.0;

float rand(vec2 co) {
	return fract(sin(dot(co, vec2(12.9898, 78.233))) * 43758.5453);
}

void fragment() {
	vec2 uv = SCREEN_UV;
	vec2 c = uv - vec2(0.5);
	vec2 ca = c;
	ca.x *= SCREEN_PIXEL_SIZE.y / SCREEN_PIXEL_SIZE.x;
	float d = length(ca);

	// Faint chromatic fringe toward the edges (old lens look)
	vec2 off = c * fringe_amount * d * 4.0;
	vec3 col;
	col.r = textureLod(screen_tex, uv + off, 0.0).r;
	col.g = textureLod(screen_tex, uv, 0.0).g;
	col.b = textureLod(screen_tex, uv - off, 0.0).b;

	// Animated luminance-weighted film grain (stronger in mid/dark tones)
	vec2 px = floor(FRAGCOORD.xy / grain_size);
	float t = floor(TIME * 24.0);
	float n = rand(px + vec2(t * 13.1, t * 7.7)) - 0.5;
	float lum = dot(col, vec3(0.299, 0.587, 0.114));
	col += n * grain_amount * (1.0 - lum * 0.6);

	// Vignette crush toward cold near-black
	float vig = smoothstep(0.78 - vignette_softness * 0.5, 0.78 + vignette_softness * 0.35, d) * vignette_strength;
	vec3 vcol = vignette_color.rgb + vec3(damage_pulse * 0.25, 0.0, 0.0);
	col = mix(col, vcol, clamp(vig, 0.0, 0.9));

	COLOR = vec4(max(col, vec3(0.0)), 1.0);
}
"""

var _rect: ColorRect
var _mat: ShaderMaterial


func _ready() -> void:
	layer = 5
	name = "ScreenGrainOverlay"
	_rect = ColorRect.new()
	_rect.name = "GrainVignette"
	_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_rect.set_anchors_preset(Control.PRESET_FULL_RECT)
	_rect.color = Color.WHITE
	var sh := Shader.new()
	sh.code = _SHADER_SRC
	_mat = ShaderMaterial.new()
	_mat.shader = sh
	_rect.material = _mat
	add_child(_rect)


func set_damage_pulse(amount: float) -> void:
	if _mat != null:
		_mat.set_shader_parameter("damage_pulse", clampf(amount, 0.0, 1.0))


func set_grain_amount(amount: float) -> void:
	if _mat != null:
		_mat.set_shader_parameter("grain_amount", amount)
