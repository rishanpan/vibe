class_name VibeFogAtmosphere
extends Node3D

## Dense, layered mist-horror atmosphere in the style of Silent Hill / fog-forest horror.
## Combines Godot 4 volumetric fog (with forward-scattering anisotropy for flashlight cones),
## exponential depth + height fog, animated 3D-noise FogVolumes, and dim nocturnal moonlight.

@export var visibility_range: float = 11.5 # Effective sightline in meters (recommended 8..15)
@export var fog_density: float = 0.145
@export var fog_color: Color = Color(0.52, 0.58, 0.64)
@export var height_fog_density: float = 0.38
@export var rolling_mist_enabled: bool = true
@export var moonlight_energy: float = 0.24
@export var flashlight_volumetric_scatter: float = 2.6
@export var area_size: float = 72.0

var world_env: WorldEnvironment = null
var env: Environment = null
var moonlight: DirectionalLight3D = null
var ground_mist: FogVolume = null
var mid_mist: FogVolume = null
var mist_materials: Array[ShaderMaterial] = []


func _ready() -> void:
	_build_environment()
	_build_moonlight()
	if rolling_mist_enabled:
		_build_fog_volumes()
	apply_settings()


func configure(cfg: Dictionary) -> void:
	if cfg.has("visibility_range"):
		visibility_range = clampf(float(cfg["visibility_range"]), 5.0, 30.0)
	if cfg.has("fog_density"):
		fog_density = clampf(float(cfg["fog_density"]), 0.02, 0.45)
	if cfg.has("fog_color"):
		var fc = cfg["fog_color"]
		if fc is Color:
			fog_color = fc
		elif fc is Array and fc.size() >= 3:
			fog_color = Color(float(fc[0]), float(fc[1]), float(fc[2]))
	if cfg.has("height_fog_density"):
		height_fog_density = clampf(float(cfg["height_fog_density"]), 0.0, 1.5)
	if cfg.has("rolling_mist_enabled"):
		rolling_mist_enabled = bool(cfg["rolling_mist_enabled"])
	if cfg.has("moonlight_energy"):
		moonlight_energy = clampf(float(cfg["moonlight_energy"]), 0.0, 1.2)
	if cfg.has("flashlight_volumetric_scatter"):
		flashlight_volumetric_scatter = clampf(float(cfg["flashlight_volumetric_scatter"]), 0.2, 6.0)
	if cfg.has("area_size"):
		area_size = clampf(float(cfg["area_size"]), 24.0, 180.0)
	if is_inside_tree():
		if rolling_mist_enabled and ground_mist == null:
			_build_fog_volumes()
		elif not rolling_mist_enabled:
			if ground_mist:
				ground_mist.visible = false
			if mid_mist:
				mid_mist.visible = false
		apply_settings()


func set_visibility_range(meters: float) -> void:
	visibility_range = clampf(meters, 5.0, 30.0)
	# Scale volumetric & depth density smoothly from target visibility (8..15m sweet spot)
	fog_density = clampf(1.65 / maxf(visibility_range, 4.0), 0.06, 0.28)
	if is_inside_tree():
		apply_settings()


func tune_flashlight(flashlight: SpotLight3D) -> void:
	if flashlight == null:
		return
	flashlight.light_volumetric_fog_energy = flashlight_volumetric_scatter
	flashlight.shadow_enabled = true
	flashlight.spot_range = maxf(visibility_range * 2.1, 20.0)
	flashlight.spot_attenuation = 1.35
	flashlight.spot_angle_attenuation = 1.65


func _build_environment() -> void:
	world_env = WorldEnvironment.new()
	world_env.name = "MistWorldEnvironment"
	env = Environment.new()

	var sky := Sky.new()
	var sky_mat := ProceduralSkyMaterial.new()
	sky_mat.sky_top_color = Color(0.020, 0.028, 0.044)
	sky_mat.sky_horizon_color = Color(0.075, 0.095, 0.120)
	sky_mat.ground_bottom_color = Color(0.015, 0.018, 0.022)
	sky_mat.ground_horizon_color = Color(0.065, 0.082, 0.102)
	sky_mat.sky_energy_multiplier = 0.55
	sky.sky_material = sky_mat

	env.background_mode = Environment.BG_SKY
	env.sky = sky
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.11, 0.145, 0.185)
	env.ambient_light_energy = 0.26

	env.tonemap_mode = Environment.TONE_MAPPER_ACES
	env.tonemap_exposure = 1.05
	env.ssao_enabled = true
	env.ssao_radius = 1.2
	env.ssao_intensity = 1.5
	env.glow_enabled = true
	env.glow_intensity = 0.45
	env.glow_bloom = 0.12
	env.glow_hdr_threshold = 0.85

	# Depth + height fog (gives reliable impenetrable horizon beyond visibility_range)
	env.fog_enabled = true
	env.fog_mode = Environment.FOG_MODE_EXPONENTIAL
	env.fog_sky_affect = 0.88

	# Volumetric fog (flashlight god-rays, tree silhouettes, localized mist pockets)
	env.volumetric_fog_enabled = true
	env.volumetric_fog_anisotropy = 0.68
	env.volumetric_fog_detail_spread = 1.65
	env.volumetric_fog_ambient_inject = 0.24
	env.volumetric_fog_sky_affect = 0.82
	env.volumetric_fog_temporal_reprojection_enabled = false

	world_env.environment = env
	add_child(world_env)


func _build_moonlight() -> void:
	moonlight = DirectionalLight3D.new()
	moonlight.name = "MistMoonlight"
	moonlight.light_color = Color(0.58, 0.70, 0.88)
	moonlight.light_energy = moonlight_energy
	moonlight.light_volumetric_fog_energy = 2.4
	moonlight.shadow_enabled = true
	moonlight.shadow_bias = 0.04
	moonlight.directional_shadow_max_distance = 55.0
	# Low raking angle through forest canopy creates layered silhouettes & mist shafts
	moonlight.rotation_degrees = Vector3(-24.0, -32.0, 0.0)
	add_child(moonlight)


func _resolve_mist_shader() -> Shader:
	var candidates := [
		"res://vibe_kit/horror/shaders/rolling_mist.gdshader",
		"res://shaders/rolling_mist.gdshader",
		"res://horror/shaders/rolling_mist.gdshader",
	]
	for p in candidates:
		if ResourceLoader.exists(p):
			var sh = load(p)
			if sh is Shader:
				return sh
	var abs_p := "/workspace/vibe-horror/sidecars/vibe_kit/horror/shaders/rolling_mist.gdshader"
	if FileAccess.file_exists(abs_p):
		var sh := Shader.new()
		sh.code = FileAccess.get_file_as_string(abs_p)
		return sh
	return null


func _build_fog_volumes() -> void:
	var sh := _resolve_mist_shader()
	if sh == null:
		return

	# Layer 1: dense ground-hugging rolling mist (0..3.4m height)
	ground_mist = FogVolume.new()
	ground_mist.name = "GroundRollingMist"
	ground_mist.size = Vector3(area_size, 3.4, area_size)
	ground_mist.position = Vector3(0.0, 1.5, 0.0)
	var mat1 := ShaderMaterial.new()
	mat1.shader = sh
	mat1.set_shader_parameter("density_scale", 0.34)
	mat1.set_shader_parameter("mist_albedo", fog_color)
	mat1.set_shader_parameter("mist_emission", Color(0.010, 0.015, 0.022))
	mat1.set_shader_parameter("noise_scale", 0.15)
	mat1.set_shader_parameter("drift_velocity", Vector3(0.32, 0.02, 0.18))
	mat1.set_shader_parameter("height_falloff", 1.55)
	mat1.set_shader_parameter("contrast", 1.55)
	ground_mist.material = mat1
	add_child(ground_mist)
	mist_materials.append(mat1)

	# Layer 2: mid-height swirling mist banks (1.5..8.5m height, slower larger wisps)
	mid_mist = FogVolume.new()
	mid_mist.name = "MidCanopyMist"
	mid_mist.size = Vector3(area_size, 7.0, area_size)
	mid_mist.position = Vector3(0.0, 4.5, 0.0)
	var mat2 := ShaderMaterial.new()
	mat2.shader = sh
	mat2.set_shader_parameter("density_scale", 0.20)
	mat2.set_shader_parameter("mist_albedo", fog_color.darkened(0.12))
	mat2.set_shader_parameter("mist_emission", Color(0.006, 0.010, 0.015))
	mat2.set_shader_parameter("noise_scale", 0.085)
	mat2.set_shader_parameter("drift_velocity", Vector3(-0.18, 0.01, 0.26))
	mat2.set_shader_parameter("height_falloff", 0.85)
	mat2.set_shader_parameter("contrast", 1.35)
	mid_mist.material = mat2
	add_child(mid_mist)
	mist_materials.append(mat2)


func apply_settings() -> void:
	if env != null:
		env.volumetric_fog_density = fog_density
		env.volumetric_fog_albedo = fog_color
		env.volumetric_fog_emission = Color(
			fog_color.r * 0.022,
			fog_color.g * 0.028,
			fog_color.b * 0.036
		)
		env.volumetric_fog_length = clampf(visibility_range * 2.5, 22.0, 48.0)

		# Exponential depth fog calibrated to ~visibility_range
		var depth_d := clampf(0.85 / maxf(visibility_range, 4.0), 0.04, 0.14)
		env.fog_density = depth_d
		env.fog_light_color = Color(fog_color.r * 0.34, fog_color.g * 0.40, fog_color.b * 0.46)
		env.fog_light_energy = 0.72
		env.fog_height = 2.0
		env.fog_height_density = height_fog_density

	if moonlight != null:
		moonlight.light_energy = moonlight_energy

	if ground_mist != null:
		ground_mist.visible = rolling_mist_enabled
		ground_mist.size = Vector3(area_size, 3.4, area_size)
	if mid_mist != null:
		mid_mist.visible = rolling_mist_enabled
		mid_mist.size = Vector3(area_size, 7.0, area_size)
	for m in mist_materials:
		m.set_shader_parameter("mist_albedo", fog_color)
