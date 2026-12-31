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

static func make_ocean_material() -> ShaderMaterial:
	var sh := Shader.new()
	sh.code = """
shader_type spatial;
render_mode cull_disabled, specular_schlick_ggx;

uniform vec3 shallow_color : source_color = vec3(0.02, 0.54, 0.64);
uniform vec3 deep_color : source_color = vec3(0.01, 0.14, 0.34);
uniform vec3 sky_tint : source_color = vec3(0.45, 0.72, 0.92);
uniform vec3 foam_color : source_color = vec3(0.92, 0.97, 0.99);

void vertex() {
	float w = sin(VERTEX.x * 0.22 + TIME * 1.3) * 0.13 + cos(VERTEX.z * 0.28 + TIME * 1.0) * 0.10;
	VERTEX.y += w;
}

void fragment() {
	vec2 p1 = UV * 34.0 + vec2(TIME * 0.03, TIME * 0.02);
	vec2 p2 = UV * 58.0 - vec2(TIME * 0.025, TIME * 0.035);
	float ripple = (sin(p1.x) * cos(p1.y) + sin(p2.x + 1.4) * cos(p2.y - 0.8)) * 0.25 + 0.5;
	float fresnel = pow(1.0 - clamp(dot(NORMAL, VIEW), 0.0, 1.0), 2.8);
	vec3 col = mix(shallow_color, deep_color, clamp(fresnel * 0.72 + 0.18, 0.0, 1.0));
	col = mix(col, sky_tint, fresnel * 0.35);
	col = mix(col, foam_color, smoothstep(0.84, 0.97, ripple) * 0.12);
	ALBEDO = col;
	ROUGHNESS = 0.05;
	METALLIC = 0.14;
	SPECULAR = 0.92;
}
"""
	var mat := ShaderMaterial.new()
	mat.shader = sh
	return mat
