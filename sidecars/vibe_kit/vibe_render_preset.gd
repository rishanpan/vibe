class_name VibeRenderPreset
extends RefCounted

static func apply(root: Node, preset: String = "cinematic", hdri_res_path: String = "") -> WorldEnvironment:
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
				pmat.energy_multiplier = 1.05 if preset != "horror" else 0.18
				sky.sky_material = pmat
				loaded_hdri = true

	if not loaded_hdri:
		var smat := ProceduralSkyMaterial.new()
		if preset == "horror":
			smat.sky_top_color = Color(0.015, 0.02, 0.032)
			smat.sky_horizon_color = Color(0.035, 0.045, 0.065)
			smat.ground_bottom_color = Color(0.01, 0.012, 0.018)
			smat.ground_horizon_color = Color(0.025, 0.03, 0.045)
			smat.sun_angle_max = 2.0
		elif preset == "sunny_beach":
			smat.sky_top_color = Color(0.14, 0.45, 0.85)
			smat.sky_horizon_color = Color(0.76, 0.86, 0.95)
			smat.ground_bottom_color = Color(0.08, 0.34, 0.48)
			smat.ground_horizon_color = Color(0.55, 0.78, 0.86)
			smat.sky_energy_multiplier = 1.15
		elif preset == "medieval_castle":
			smat.sky_top_color = Color(0.20, 0.42, 0.74)
			smat.sky_horizon_color = Color(0.84, 0.76, 0.64)
			smat.ground_bottom_color = Color(0.18, 0.22, 0.16)
			smat.ground_horizon_color = Color(0.58, 0.60, 0.54)
			smat.sky_energy_multiplier = 1.05
		else:
			smat.sky_top_color = Color(0.22, 0.42, 0.70)
			smat.sky_horizon_color = Color(0.70, 0.78, 0.86)
			smat.sky_energy_multiplier = 1.0
		sky.sky_material = smat

	env.background_mode = Environment.BG_SKY
	env.sky = sky
	env.tonemap_mode = Environment.TONE_MAPPER_ACES
	env.ssao_enabled = true
	env.ssao_radius = 1.2
	env.ssao_intensity = 1.5
	if RenderingServer.get_current_rendering_method() == "forward_plus":
		env.ssil_enabled = true
	env.glow_enabled = true

	if preset == "horror":
		# Dark, desaturated, cold/neutral fill — red ONLY as small emissive accents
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
	elif preset == "sunny_beach":
		# Crisp golden-hour / clear tropical HDRI, NO flat fog sky
		env.tonemap_exposure = 0.92
		env.tonemap_white = 6.5
		env.adjustment_enabled = true
		env.adjustment_saturation = 1.18
		env.adjustment_contrast = 1.06
		env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
		env.ambient_light_energy = 0.58
		env.glow_intensity = 0.22
		env.glow_bloom = 0.05
		env.fog_enabled = false
		env.volumetric_fog_enabled = false
	elif preset == "medieval_castle":
		# Golden-hour highland daylight with crisp sky and distant depth haze only
		env.tonemap_exposure = 0.95
		env.tonemap_white = 6.0
		env.adjustment_enabled = true
		env.adjustment_saturation = 1.08
		env.adjustment_contrast = 1.08
		env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
		env.ambient_light_energy = 0.52
		env.glow_intensity = 0.25
		env.glow_bloom = 0.06
		env.fog_enabled = true
		env.fog_mode = Environment.FOG_MODE_DEPTH
		env.fog_depth_begin = 65.0
		env.fog_depth_end = 260.0
		env.fog_light_color = Color(0.64, 0.72, 0.82)
		env.fog_light_energy = 0.85
		env.fog_sky_affect = 0.0
	else:
		env.tonemap_exposure = 0.90
		env.tonemap_white = 5.5
		env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
		env.ambient_light_energy = 0.55
		env.glow_intensity = 0.30
		env.glow_bloom = 0.06
		env.fog_enabled = false

	we.environment = env
	root.add_child(we)

	for c in root.get_children():
		if c is DirectionalLight3D:
			c.shadow_enabled = true
			c.shadow_blur = 1.6
	return we

static func make_ocean_material() -> ShaderMaterial:
	var sh := Shader.new()
	sh.code = """
shader_type spatial;
render_mode cull_disabled, specular_schlick_ggx;

uniform vec3 shallow_color : source_color = vec3(0.03, 0.58, 0.68);
uniform vec3 deep_color : source_color = vec3(0.01, 0.16, 0.36);
uniform vec3 foam_color : source_color = vec3(0.88, 0.96, 0.98);

void vertex() {
	float w = sin(VERTEX.x * 0.28 + TIME * 1.4) * 0.14 + cos(VERTEX.z * 0.35 + TIME * 1.1) * 0.11;
	VERTEX.y += w;
}

void fragment() {
	vec2 uv1 = UV * 24.0 + vec2(TIME * 0.04, TIME * 0.025);
	vec2 uv2 = UV * 38.0 - vec2(TIME * 0.03, TIME * 0.045);
	float r1 = sin(uv1.x * 6.283) * cos(uv1.y * 6.283);
	float r2 = sin(uv2.x * 6.283 + 1.2) * cos(uv2.y * 6.283 - 0.7);
	float fresnel = pow(1.0 - clamp(dot(NORMAL, VIEW), 0.0, 1.0), 3.0);
	vec3 col = mix(shallow_color, deep_color, clamp(fresnel * 0.85 + 0.25, 0.0, 1.0));
	float crest = smoothstep(0.65, 0.95, (r1 + r2) * 0.5 + 0.45);
	col = mix(col, foam_color, crest * 0.22);
	ALBEDO = col;
	ROUGHNESS = 0.08;
	METALLIC = 0.10;
	SPECULAR = 0.85;
}
"""
	var mat := ShaderMaterial.new()
	mat.shader = sh
	return mat
