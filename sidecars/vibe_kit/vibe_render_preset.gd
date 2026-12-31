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
				sky.sky_material = pmat
				loaded_hdri = true

	if not loaded_hdri:
		var smat := ProceduralSkyMaterial.new()
		if preset == "horror":
			smat.sky_top_color = Color(0.02, 0.025, 0.045)
			smat.sky_horizon_color = Color(0.045, 0.055, 0.08)
			smat.ground_bottom_color = Color(0.015, 0.015, 0.02)
			smat.ground_horizon_color = Color(0.03, 0.035, 0.05)
			smat.sun_angle_max = 2.0
		elif preset == "sunny_beach":
			smat.sky_top_color = Color(0.18, 0.44, 0.78)
			smat.sky_horizon_color = Color(0.68, 0.80, 0.88)
			smat.ground_bottom_color = Color(0.14, 0.34, 0.46)
			smat.ground_horizon_color = Color(0.55, 0.68, 0.74)
			smat.sky_energy_multiplier = 0.85
		else:
			smat.sky_top_color = Color(0.22, 0.38, 0.62)
			smat.sky_horizon_color = Color(0.62, 0.70, 0.78)
			smat.sky_energy_multiplier = 0.90
		sky.sky_material = smat

	env.background_mode = Environment.BG_SKY
	env.sky = sky
	env.tonemap_mode = Environment.TONE_MAPPER_ACES
	env.ssao_enabled = true
	env.ssao_radius = 1.2
	env.ssao_intensity = 1.6
	if RenderingServer.get_current_rendering_method() == "forward_plus":
		env.ssil_enabled = true
	env.glow_enabled = true

	if preset == "horror":
		env.tonemap_exposure = 0.95
		env.tonemap_white = 4.5
		env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
		env.ambient_light_color = Color(0.10, 0.13, 0.19)
		env.ambient_light_energy = 0.42
		env.glow_intensity = 1.05
		env.glow_bloom = 0.22
		env.glow_hdr_threshold = 0.85
		env.fog_enabled = true
		env.fog_light_color = Color(0.05, 0.065, 0.095)
		env.fog_light_energy = 0.65
		env.fog_density = 0.032
		env.volumetric_fog_enabled = true
		env.volumetric_fog_density = 0.035
		env.volumetric_fog_albedo = Color(0.08, 0.10, 0.14)
	elif preset == "sunny_beach":
		env.tonemap_exposure = 0.62
		env.tonemap_white = 6.0
		env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
		env.ambient_light_energy = 0.45
		env.glow_intensity = 0.25
		env.glow_bloom = 0.06
		env.fog_enabled = true
		env.fog_light_color = Color(0.70, 0.82, 0.90)
		env.fog_density = 0.0045
	else:
		env.tonemap_exposure = 0.80
		env.tonemap_white = 5.0
		env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
		env.ambient_light_energy = 0.55
		env.glow_intensity = 0.35
		env.glow_bloom = 0.08

	we.environment = env
	root.add_child(we)

	# Ensure soft shadows on any existing DirectionalLight3D
	for c in root.get_children():
		if c is DirectionalLight3D:
			c.shadow_enabled = true
			c.shadow_blur = 1.8
			if preset == "sunny_beach" and c.light_energy > 1.35:
				c.light_energy = 1.15
	return we
