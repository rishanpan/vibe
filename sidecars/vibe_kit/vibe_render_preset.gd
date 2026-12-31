class_name VibeRenderPreset
extends RefCounted

# Vibe 0.1.5 Cinematic Rendering Presets & Quality Tiers
# Supports genres: horror, sunny_beach, medieval_castle, city_driving, sci_fi, voxel, cinematic
# Quality tiers: "low", "medium", "high", "cinematic"

static func apply(root: Node, preset: String = "cinematic", hdri_res_path: String = "", quality: String = "high") -> WorldEnvironment:
	var we := WorldEnvironment.new()
	we.name = "VibeWorldEnvironment"
	var env := Environment.new()
	var sky := Sky.new()

	var loaded_hdri := false
	if not hdri_res_path.is_empty():
		var abs_p := ProjectSettings.globalize_path(hdri_res_path)
		if FileAccess.file_exists(abs_p):
			var img := Image.load_from_file(abs_p)
			if img and not img.is_empty():
				var pmat := PanoramaSkyMaterial.new()
				pmat.panorama = ImageTexture.create_from_image(img)
				pmat.energy_multiplier = 1.05 if preset != "horror" else 0.16
				sky.sky_material = pmat
				loaded_hdri = true

	if not loaded_hdri:
		var smat := ProceduralSkyMaterial.new()
		if preset == "horror":
			smat.sky_top_color = Color(0.015, 0.02, 0.032)
			smat.sky_horizon_color = Color(0.035, 0.045, 0.065)
			smat.ground_bottom_color = Color(0.01, 0.012, 0.018)
			smat.ground_horizon_color = Color(0.025, 0.03, 0.045)
		elif preset == "sunny_beach":
			smat.sky_top_color = Color(0.12, 0.44, 0.86)
			smat.sky_horizon_color = Color(0.78, 0.88, 0.96)
			smat.ground_bottom_color = Color(0.06, 0.32, 0.48)
			smat.ground_horizon_color = Color(0.55, 0.78, 0.86)
			smat.sky_energy_multiplier = 1.15
		elif preset == "city_driving":
			# Warm golden-hour sunset highway sky
			smat.sky_top_color = Color(0.18, 0.32, 0.62)
			smat.sky_horizon_color = Color(0.95, 0.62, 0.36)
			smat.ground_bottom_color = Color(0.16, 0.16, 0.20)
			smat.ground_horizon_color = Color(0.68, 0.48, 0.36)
			smat.sky_energy_multiplier = 1.12
		elif preset == "sci_fi":
			smat.sky_top_color = Color(0.03, 0.06, 0.14)
			smat.sky_horizon_color = Color(0.12, 0.26, 0.42)
			smat.sky_energy_multiplier = 0.95
		elif preset == "medieval_castle":
			smat.sky_top_color = Color(0.18, 0.40, 0.74)
			smat.sky_horizon_color = Color(0.84, 0.76, 0.64)
			smat.sky_energy_multiplier = 1.05
		else:
			smat.sky_top_color = Color(0.22, 0.42, 0.70)
			smat.sky_horizon_color = Color(0.72, 0.80, 0.88)
			smat.sky_energy_multiplier = 1.0
		sky.sky_material = smat

	env.background_mode = Environment.BG_SKY
	env.sky = sky
	env.tonemap_mode = Environment.TONE_MAPPER_FILMIC

	var is_forward_plus := RenderingServer.get_current_rendering_method() == "forward_plus"
	if quality != "low":
		env.ssao_enabled = true
		env.ssao_radius = 1.3
		env.ssao_intensity = 1.55
		env.glow_enabled = true
	if is_forward_plus and (quality == "high" or quality == "cinematic"):
		env.ssil_enabled = true
		env.ssr_enabled = true
		env.sdfgi_enabled = (quality == "cinematic")

	if preset == "horror":
		env.tonemap_exposure = 1.05
		env.tonemap_white = 5.0
		env.adjustment_enabled = true
		env.adjustment_saturation = 0.62
		env.adjustment_contrast = 1.14
		env.adjustment_brightness = 0.96
		env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
		env.ambient_light_color = Color(0.14, 0.17, 0.22)
		env.ambient_light_energy = 0.28
		env.glow_intensity = 0.90
		env.glow_bloom = 0.18
		env.glow_hdr_threshold = 0.92
		env.fog_enabled = true
		env.fog_light_color = Color(0.055, 0.070, 0.090)
		env.fog_light_energy = 0.55
		env.fog_density = 0.020
		env.fog_sky_affect = 0.35
		if is_forward_plus and quality == "cinematic":
			env.volumetric_fog_enabled = true
			env.volumetric_fog_density = 0.024
			env.volumetric_fog_albedo = Color(0.12, 0.15, 0.20)
	elif preset == "sunny_beach":
		env.tonemap_exposure = 0.92
		env.tonemap_white = 6.5
		env.adjustment_enabled = true
		env.adjustment_saturation = 1.18
		env.adjustment_contrast = 1.02
		env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
		env.ambient_light_energy = 0.58
		env.glow_intensity = 0.22
		env.glow_bloom = 0.05
		env.fog_enabled = false
		env.volumetric_fog_enabled = false
	elif preset == "city_driving":
		env.tonemap_exposure = 0.98
		env.tonemap_white = 6.0
		env.adjustment_enabled = true
		env.adjustment_saturation = 1.14
		env.adjustment_contrast = 1.10
		env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
		env.ambient_light_energy = 0.52
		env.glow_intensity = 0.55
		env.glow_bloom = 0.14
		env.glow_hdr_threshold = 0.95
		env.fog_enabled = true
		env.fog_mode = Environment.FOG_MODE_DEPTH
		env.fog_depth_begin = 95.0
		env.fog_depth_end = 340.0
		env.fog_light_color = Color(0.88, 0.64, 0.44)
		env.fog_sky_affect = 0.0
	elif preset == "medieval_castle":
		env.tonemap_exposure = 0.95
		env.tonemap_white = 6.0
		env.adjustment_enabled = true
		env.adjustment_saturation = 1.08
		env.adjustment_contrast = 1.02
		env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
		env.ambient_light_energy = 0.54
		env.glow_intensity = 0.26
		env.glow_bloom = 0.06
		env.fog_enabled = true
		env.fog_mode = Environment.FOG_MODE_DEPTH
		env.fog_depth_begin = 75.0
		env.fog_depth_end = 280.0
		env.fog_light_color = Color(0.64, 0.72, 0.82)
		env.fog_light_energy = 0.85
		env.fog_sky_affect = 0.0
	elif preset == "sci_fi":
		env.tonemap_exposure = 1.0
		env.tonemap_white = 5.5
		env.adjustment_enabled = true
		env.adjustment_saturation = 1.10
		env.adjustment_contrast = 1.12
		env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
		env.ambient_light_energy = 0.42
		env.glow_intensity = 0.85
		env.glow_bloom = 0.18
	else:
		env.tonemap_exposure = 0.92
		env.tonemap_white = 5.5
		env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
		env.ambient_light_energy = 0.55
		env.glow_intensity = 0.30
		env.glow_bloom = 0.06
		env.fog_enabled = false

	we.environment = env
	root.add_child(we)

	# Subtle cinematic vignette & micro film grain overlay (non-intrusive!)
	if quality == "high" or quality == "cinematic":
		attach_cinematic_post_overlay(root, 0.22 if preset == "horror" else 0.10, 0.018 if preset == "horror" else 0.008)

	for c in root.get_children():
		if c is DirectionalLight3D:
			c.shadow_enabled = true
			c.shadow_blur = 1.5
	return we

static func apply_cutscene_dof(cam: Camera3D, focus_distance: float = 12.0, blur_amount: float = 0.08) -> void:
	var attr := CameraAttributesPractical.new()
	attr.dof_blur_far_enabled = true
	attr.dof_blur_far_distance = focus_distance + 18.0
	attr.dof_blur_far_transition = 14.0
	attr.dof_blur_amount = blur_amount
	cam.attributes = attr

static func attach_cinematic_post_overlay(root: Node, vignette_strength: float = 0.12, grain_strength: float = 0.01) -> CanvasLayer:
	var cl := CanvasLayer.new()
	cl.name = "VibeCinematicPost"
	cl.layer = 5
	var rect := ColorRect.new()
	rect.set_anchors_preset(Control.PRESET_FULL_RECT)
	rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var sh := Shader.new()
	sh.code = """
shader_type canvas_item;
uniform float vignette_strength = 0.12;
uniform float grain_strength = 0.01;
void fragment() {
	vec2 uv = SCREEN_UV - vec2(0.5);
	float d = dot(uv, uv) * 2.2;
	float vig = clamp(d * vignette_strength, 0.0, 0.55);
	float n = fract(sin(dot(SCREEN_UV * 1024.0 + TIME * 17.0, vec2(12.9898, 78.233))) * 43758.5453) - 0.5;
	COLOR = vec4(vec3(0.0) + n * grain_strength, vig);
}
"""
	var mat := ShaderMaterial.new()
	mat.shader = sh
	mat.set_shader_parameter("vignette_strength", vignette_strength)
	mat.set_shader_parameter("grain_strength", grain_strength)
	rect.material = mat
	cl.add_child(rect)
	root.add_child(cl)
	return cl

static func make_ocean_material(shore_z: float = -10.0, golden_hour: bool = false) -> ShaderMaterial:
	var sh := Shader.new()
	sh.code = """
shader_type spatial;
render_mode cull_disabled, specular_schlick_ggx;

uniform vec3 shallow_color : source_color = vec3(0.05, 0.46, 0.48);
uniform vec3 deep_color : source_color = vec3(0.015, 0.11, 0.26);
uniform vec3 sky_tint : source_color = vec3(0.54, 0.76, 0.94);
uniform vec3 sun_glint_col : source_color = vec3(1.0, 0.95, 0.84);
uniform vec3 foam_color : source_color = vec3(0.93, 0.96, 0.98);
uniform float shore_z = -10.0;

varying vec3 v_world_pos;

float wave_h(vec2 p, float t) {
	float h = 0.0;
	h += sin(p.x * 0.28 + p.y * 0.16 + t * 1.45) * 0.14;
	h += cos(p.y * 0.36 - p.x * 0.12 + t * 1.15) * 0.11;
	h += sin(p.x * 0.85 - p.y * 0.62 + t * 2.1) * 0.045;
	return h;
}

void vertex() {
	vec3 wp = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	float shore_dist = max(0.0, shore_z - wp.z);
	float damp = clamp(shore_dist / 12.0, 0.15, 1.0);
	float h = wave_h(wp.xz, TIME) * damp;
	VERTEX.y += h;
	v_world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	vec2 wp = v_world_pos.xz;
	float shore_dist = max(0.0, shore_z - wp.y);

	// Dual-scrolling multi-octave surface ripples for realistic normal perturbation & specular sparkle!
	vec2 p1 = wp * 0.45 + vec2(TIME * 0.35, TIME * 0.24);
	vec2 p2 = wp * 0.92 + vec2(-TIME * 0.28, TIME * 0.42);
	vec2 p3 = wp * 2.10 + vec2(TIME * 0.55, -TIME * 0.38);
	float nx = cos(p1.x) * sin(p1.y) * 0.22 + cos(p2.x + 1.1) * cos(p2.y) * 0.16 + sin(p3.x) * 0.09;
	float nz = sin(p1.x) * cos(p1.y) * 0.22 - sin(p2.x) * sin(p2.y - 0.7) * 0.16 + cos(p3.y) * 0.09;
	NORMAL = normalize(NORMAL + vec3(nx * 0.42, 0.0, nz * 0.42));

	// Real depth gradient: translucent emerald-turquoise shallows -> deep oceanic cobalt-indigo offshore
	float depth_t = clamp(shore_dist / 52.0, 0.0, 1.0);
	depth_t = pow(depth_t, 0.65);
	vec3 water_col = mix(shallow_color, deep_color, depth_t);
	// Shallow sunlit water caustics near shoreline
	float c1 = sin(wp.x * 2.2 + TIME * 1.6 + sin(wp.y * 1.8 - TIME)) * cos(wp.y * 2.4 - TIME * 1.3);
	float c2 = sin(wp.x * 3.5 - TIME * 1.2) * sin(wp.y * 3.1 + TIME * 1.5);
	float caustic = pow(clamp((c1 + c2) * 0.5 + 0.5, 0.0, 1.0), 4.0) * (1.0 - smoothstep(0.0, 16.0, shore_dist));
	water_col += vec3(0.12, 0.34, 0.32) * caustic * 0.65;

	// Dampen normal perturbation at distance so horizon stays smooth and never aliases or blows out
	float dist_fade = 1.0 - smoothstep(45.0, 260.0, shore_dist);
	NORMAL = normalize(mix(vec3(0.0, 1.0, 0.0), NORMAL, 0.25 + 0.75 * dist_fade));

	// Natural dielectric water Fresnel + calm coastal horizon blend (no white-out band!)
	float ndv = clamp(dot(NORMAL, VIEW), 0.0, 1.0);
	float fresnel = pow(1.0 - ndv, 4.2);
	vec3 col = mix(water_col, mix(deep_color * 1.35, sky_tint * 0.72, 0.45), fresnel * 0.32);
	// Smooth atmospheric horizon blend far offshore
	float horizon_t = smoothstep(140.0, 680.0, shore_dist);
	col = mix(col, mix(deep_color * 1.45, sky_tint * 0.78, 0.52), horizon_t * 0.68);

	// Animated breaking shore foam bands + organic lace where water meets wet sand
	float foam_noise = sin(wp.x * 0.75 + sin(wp.y * 0.5)) * 0.5 + 0.5;
	float foam_detail = sin(wp.x * 2.4 - TIME * 1.1) * cos(wp.y * 1.9 + TIME * 0.8) * 0.5 + 0.5;
	float shore_wave = shore_dist + sin(wp.x * 0.22 + TIME * 0.9) * 1.35 + (foam_noise - 0.5) * 1.6;
	float primary_foam = (1.0 - smoothstep(0.0, 2.8, shore_wave)) * (0.65 + 0.35 * foam_detail);
	float surf_band = smoothstep(4.2, 5.2, shore_wave) * (1.0 - smoothstep(5.4, 7.2, shore_wave)) * smoothstep(0.32, 0.78, foam_detail) * 0.62;
	// Subtle offshore wave-crest whitecaps (only in mid-distance, faded near horizon)
	float crest = smoothstep(0.30, 0.48, abs(nx) + abs(nz)) * 0.14 * clamp(shore_dist / 18.0, 0.0, 1.0) * dist_fade;
	float total_foam = clamp(primary_foam + surf_band + crest, 0.0, 0.92);
	col = mix(col, foam_color, total_foam);

	ALBEDO = col;
	// Real dielectric water (IOR 1.33): slightly rougher offshore so grazing reflections stay deep azure, not white
	ROUGHNESS = mix(mix(0.11, 0.36, horizon_t), 0.58, total_foam);
	METALLIC = 0.02;
	SPECULAR = mix(mix(0.48, 0.22, horizon_t), 0.18, total_foam);
}
"""
	var mat := ShaderMaterial.new()
	mat.shader = sh
	mat.set_shader_parameter("shore_z", shore_z)
	if golden_hour:
		mat.set_shader_parameter("shallow_color", Vector3(0.08, 0.34, 0.40))
		mat.set_shader_parameter("deep_color", Vector3(0.04, 0.10, 0.22))
		mat.set_shader_parameter("sky_tint", Vector3(0.92, 0.62, 0.44))
		mat.set_shader_parameter("foam_color", Vector3(0.96, 0.88, 0.80))
	return mat


## Natural river water for a carved valley river (see VibeTerrain.sculpt_valley_river).
## Dark green-brown depth tint that follows the river centre line, sky/SSR reflections at
## grazing angles, small flow ripples and a thin broken foam line where water meets the banks.
## river_z / curve_amp must match the sculpt_valley_river call; water_y is the plane height.
static func make_river_material(river_z: float = 22.0, half_width: float = 15.0, curve_amp: float = 9.0, water_y: float = -1.75) -> ShaderMaterial:
	var sh := Shader.new()
	sh.code = """
shader_type spatial;
render_mode cull_disabled, specular_schlick_ggx, depth_draw_opaque;

uniform float river_z = 22.0;
uniform float half_width = 15.0;
uniform float curve_amp = 9.0;
uniform float water_y = -1.75;
uniform vec3 shallow_color : source_color = vec3(0.20, 0.25, 0.17);
uniform vec3 deep_color : source_color = vec3(0.055, 0.11, 0.085);
uniform vec3 sky_reflect : source_color = vec3(0.46, 0.58, 0.72);
uniform sampler2D depth_tex : hint_depth_texture, filter_linear;
uniform vec3 foam_color : source_color = vec3(0.78, 0.80, 0.76);

varying vec3 v_world_pos;
varying float v_view_z;

float hash(vec2 p) {
	return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453);
}
float vnoise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash(i), hash(i + vec2(1.0, 0.0)), f.x), mix(hash(i + vec2(0.0, 1.0)), hash(i + vec2(1.0, 1.0)), f.x), f.y);
}

void vertex() {
	v_world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	v_view_z = -(VIEW_MATRIX * MODEL_MATRIX * vec4(VERTEX, 1.0)).z;
}

void fragment() {
	vec2 wp = v_world_pos.xz;
	float t = TIME;
	// Distance from the carved centre line, 0 in the middle, 1 at the bank top.
	float rz = river_z + sin(wp.x * 0.032) * curve_amp;
	float d = clamp(abs(wp.y - rz) / half_width, 0.0, 1.0);
	float depth = 0.5 * (1.0 + cos(PI * d));

	// Flowing ripples: stretched along the river (x), drifting downstream.
	vec2 q = vec2(wp.x * 0.55 - t * 0.55, wp.y * 1.35);
	float n1 = vnoise(q * 1.3);
	float n2 = vnoise(q * 3.1 + vec2(t * 0.35, -t * 0.2));
	float n3 = vnoise(vec2(wp.x * 2.6 - t * 0.9, wp.y * 4.2));
	float nx = (n1 - 0.5) * 0.16 + (n2 - 0.5) * 0.10 + (n3 - 0.5) * 0.05;
	float nz = (vnoise(q * 1.3 + 17.0) - 0.5) * 0.16 + (vnoise(q * 3.1 + 9.0) - 0.5) * 0.10;
	NORMAL = normalize(vec3(nx, 1.0, nz));

	vec3 water = mix(shallow_color, deep_color, smoothstep(0.05, 0.85, depth));
	// Slight murk variation from the large flow noise.
	water *= 0.90 + 0.20 * n1;

	float ndv = clamp(dot(NORMAL, VIEW), 0.0, 1.0);
	float fresnel = 0.02 + 0.98 * pow(1.0 - ndv, 5.0);
	// Let SSR add real reflections on top; the sky tint keeps grazing angles from going flat.
	vec3 col = mix(water, sky_reflect * 0.55, clamp(fresnel, 0.0, 1.0) * 0.45);

	// Water depth from the depth buffer: shallow where the riverbed or bank rises to the surface.
	float raw_d = texture(depth_tex, SCREEN_UV).x;
	vec4 vp = INV_PROJECTION_MATRIX * vec4(SCREEN_UV * 2.0 - 1.0, raw_d, 1.0);
	float scene_z = -vp.z / vp.w;
	float wdepth = max(scene_z - v_view_z, 0.0);
	// Thin broken foam at the banks, plus occasional streaks caught on the current.
	float bank = 1.0 - smoothstep(0.02, 0.45, wdepth);
	float foam_n = vnoise(vec2(wp.x * 1.1 - t * 0.4, wp.y * 2.2)) * 0.6 + vnoise(vec2(wp.x * 3.7 - t * 0.7, wp.y * 6.0)) * 0.4;
	float foam = bank * smoothstep(0.40, 0.68, foam_n + bank * 0.22) * 0.8;
	float streak = smoothstep(0.70, 0.86, n2) * smoothstep(0.55, 0.9, d) * 0.25;
	foam = clamp(foam + streak, 0.0, 0.85);
	water = mix(shallow_color * 1.15, water, smoothstep(0.0, 2.2, wdepth));
	col = mix(water, sky_reflect * 0.55, clamp(fresnel, 0.0, 1.0) * 0.45);
	col = mix(col, foam_color, foam);

	ALBEDO = col;
	ROUGHNESS = mix(0.06, 0.55, foam);
	METALLIC = 0.0;
	SPECULAR = 0.5;
}
"""
	var mat := ShaderMaterial.new()
	mat.shader = sh
	mat.set_shader_parameter("river_z", river_z)
	mat.set_shader_parameter("half_width", half_width)
	mat.set_shader_parameter("curve_amp", curve_amp)
	mat.set_shader_parameter("water_y", water_y)
	return mat
