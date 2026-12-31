class_name VibeTerrain
extends Node3D

# VibeTerrain (Vibe 0.1.7):
# Sculpted heightmap + full 2K Megascans PBR (Albedo + Normal + ORM) for ALL layers:
#   - Primary layer (grass or dry rippled sand) with dual-scale anti-tiling & macro variation
#   - Steep slope rock layer with true WORLD-SPACE TRIPLANAR projection (zero cliff stretching!)
#   - Lowland / forest-dirt blend layer
#   - Dedicated glossy wet shoreline sand layer (albedo + normal + ORM) with organic tide edge!

var size_x: float = 160.0
var size_z: float = 160.0
var grid_res: int = 96
var heights: PackedFloat32Array = PackedFloat32Array()
var mesh_instance: MeshInstance3D = null
var static_body: StaticBody3D = null

static func has_terrain3d_extension() -> bool:
	return ClassDB.class_exists("Terrain3D")

func initialize(width: float = 160.0, depth: float = 160.0, resolution: int = 96) -> void:
	size_x = width
	size_z = depth
	grid_res = clampi(resolution, 16, 512)
	heights.resize((grid_res + 1) * (grid_res + 1))
	heights.fill(0.0)

func _idx(ix: int, iz: int) -> int:
	return iz * (grid_res + 1) + ix

func _grid_to_world(ix: int, iz: int) -> Vector2:
	var wx := (float(ix) / float(grid_res) - 0.5) * size_x
	var wz := (float(iz) / float(grid_res) - 0.5) * size_z
	return Vector2(wx, wz)

func sculpt_hill(cx: float, cz: float, radius: float, peak_height: float, flat_top_ratio: float = 0.0) -> void:
	for iz in range(grid_res + 1):
		for ix in range(grid_res + 1):
			var w := _grid_to_world(ix, iz)
			var d := Vector2(w.x - cx, w.y - cz).length()
			if d < radius:
				var t := d / radius
				var falloff: float
				if flat_top_ratio > 0.0 and t < flat_top_ratio:
					falloff = 1.0
				else:
					var u := (t - flat_top_ratio) / maxf(1.0 - flat_top_ratio, 0.001)
					falloff = 0.5 * (1.0 + cos(PI * clampf(u, 0.0, 1.0)))
				heights[_idx(ix, iz)] += peak_height * falloff

func sculpt_ridged_range(cx: float, cz: float, radius: float, peak_height: float, seed_val: int = 7, ridge_freq: float = 0.035, elongation_x: float = 1.0) -> void:
	# Jagged alpine massif: a broad falloff multiplied by ridged multifractal noise,
	# so the silhouette breaks into peaks, ridges and gullies instead of smooth domes.
	var fn := FastNoiseLite.new()
	fn.seed = seed_val
	fn.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	fn.fractal_type = FastNoiseLite.FRACTAL_RIDGED
	fn.fractal_octaves = 4
	fn.frequency = ridge_freq
	var warp := FastNoiseLite.new()
	warp.seed = seed_val + 91
	warp.frequency = ridge_freq * 0.6
	for iz in range(grid_res + 1):
		for ix in range(grid_res + 1):
			var w := _grid_to_world(ix, iz)
			var d := Vector2((w.x - cx) / maxf(elongation_x, 0.01), w.y - cz).length()
			if d >= radius:
				continue
			var t := d / radius
			var falloff := pow(0.5 * (1.0 + cos(PI * t)), 1.25)
			var wx := w.x + warp.get_noise_2d(w.x, w.y) * 18.0
			var wz := w.y + warp.get_noise_2d(w.x + 311.0, w.y - 97.0) * 18.0
			var r := clampf(fn.get_noise_2d(wx, wz) * 0.5 + 0.5, 0.0, 1.0)
			# Keep the ridge tops rounded: raw ridged noise spikes read as icy shards from far away.
			var rr := pow(r, 1.2)
			rr = rr * rr * (3.0 - 2.0 * rr)
			var shape := 0.58 + 0.42 * rr
			heights[_idx(ix, iz)] += peak_height * falloff * shape

func sculpt_valley_river(river_z: float, half_width: float, depth: float, curve_amp: float = 10.0) -> void:
	for iz in range(grid_res + 1):
		for ix in range(grid_res + 1):
			var w := _grid_to_world(ix, iz)
			var rz := river_z + sin(w.x * 0.032) * curve_amp
			var d := absf(w.y - rz)
			if d < half_width:
				var t := d / half_width
				var carve := 0.5 * (1.0 + cos(PI * t))
				heights[_idx(ix, iz)] -= depth * carve

func sculpt_noise(amplitude: float = 2.5, freq: float = 0.045, seed_val: int = 42) -> void:
	var fn := FastNoiseLite.new()
	fn.seed = seed_val
	fn.frequency = freq
	fn.fractal_octaves = 4
	for iz in range(grid_res + 1):
		for ix in range(grid_res + 1):
			var w := _grid_to_world(ix, iz)
			heights[_idx(ix, iz)] += fn.get_noise_2d(w.x, w.y) * amplitude

func sculpt_slope_z(z_start: float, z_end: float, y_start: float, y_end: float) -> void:
	for iz in range(grid_res + 1):
		for ix in range(grid_res + 1):
			var w := _grid_to_world(ix, iz)
			var t := clampf((w.y - z_start) / maxf(z_end - z_start, 0.001), 0.0, 1.0)
			var smooth := t * t * (3.0 - 2.0 * t)
			heights[_idx(ix, iz)] += lerpf(y_start, y_end, smooth)

func height_at(wx: float, wz: float) -> float:
	var fx := (wx / size_x + 0.5) * float(grid_res)
	var fz := (wz / size_z + 0.5) * float(grid_res)
	var ix := clampi(int(floor(fx)), 0, grid_res - 1)
	var iz := clampi(int(floor(fz)), 0, grid_res - 1)
	var tx := clampf(fx - float(ix), 0.0, 1.0)
	var tz := clampf(fz - float(iz), 0.0, 1.0)
	var h00 := heights[_idx(ix, iz)]
	var h10 := heights[_idx(ix + 1, iz)]
	var h01 := heights[_idx(ix, iz + 1)]
	var h11 := heights[_idx(ix + 1, iz + 1)]
	return lerpf(lerpf(h00, h10, tx), lerpf(h01, h11, tx), tz)

func normal_at(wx: float, wz: float) -> Vector3:
	var e := size_x / float(grid_res)
	return Vector3(height_at(wx - e, wz) - height_at(wx + e, wz), 2.0 * e, height_at(wx, wz - e) - height_at(wx, wz + e)).normalized()

func build_mesh(
	grass_albedo: Texture2D = null,
	rock_albedo: Texture2D = null,
	dirt_albedo: Texture2D = null,
	rock_slope_threshold: float = 0.78,
	dirt_height_max: float = -999.0,
	wet_sand_level: float = -999.0,
	grass_normal: Texture2D = null,
	grass_rough: Texture2D = null,
	uv_scale_val: float = 0.18,
	extra_pbr: Dictionary = {}
) -> void:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for iz in range(grid_res):
		for ix in range(grid_res):
			var p00 := _grid_to_world(ix, iz)
			var p10 := _grid_to_world(ix + 1, iz)
			var p01 := _grid_to_world(ix, iz + 1)
			var p11 := _grid_to_world(ix + 1, iz + 1)
			var v00 := Vector3(p00.x, heights[_idx(ix, iz)], p00.y)
			var v10 := Vector3(p10.x, heights[_idx(ix + 1, iz)], p10.y)
			var v01 := Vector3(p01.x, heights[_idx(ix, iz + 1)], p01.y)
			var v11 := Vector3(p11.x, heights[_idx(ix + 1, iz + 1)], p11.y)
			var uv00 := Vector2(float(ix) / float(grid_res), float(iz) / float(grid_res))
			var uv10 := Vector2(float(ix + 1) / float(grid_res), float(iz) / float(grid_res))
			var uv01 := Vector2(float(ix) / float(grid_res), float(iz + 1) / float(grid_res))
			var uv11 := Vector2(float(ix + 1) / float(grid_res), float(iz + 1) / float(grid_res))
			st.set_uv(uv00); st.add_vertex(v00)
			st.set_uv(uv10); st.add_vertex(v10)
			st.set_uv(uv11); st.add_vertex(v11)
			st.set_uv(uv00); st.add_vertex(v00)
			st.set_uv(uv11); st.add_vertex(v11)
			st.set_uv(uv01); st.add_vertex(v01)
	st.generate_normals()
	st.generate_tangents()
	var arr_mesh := st.commit()

	var sh := Shader.new()
	sh.code = """
shader_type spatial;
render_mode specular_schlick_ggx;

uniform sampler2D tex_grass : source_color, filter_linear_mipmap, repeat_enable;
uniform sampler2D tex_grass_nor : hint_normal, filter_linear_mipmap, repeat_enable;
uniform sampler2D tex_grass_rough : filter_linear_mipmap, repeat_enable;
uniform sampler2D tex_rock : source_color, filter_linear_mipmap, repeat_enable;
uniform sampler2D tex_rock_nor : hint_normal, filter_linear_mipmap, repeat_enable;
uniform sampler2D tex_rock_orm : filter_linear_mipmap, repeat_enable;
uniform sampler2D tex_dirt : source_color, filter_linear_mipmap, repeat_enable;
uniform sampler2D tex_dirt_nor : hint_normal, filter_linear_mipmap, repeat_enable;
uniform sampler2D tex_wet : source_color, filter_linear_mipmap, repeat_enable;
uniform sampler2D tex_wet_nor : hint_normal, filter_linear_mipmap, repeat_enable;
uniform sampler2D tex_wet_orm : filter_linear_mipmap, repeat_enable;

uniform bool has_grass = false;
uniform bool has_grass_nor = false;
uniform bool has_grass_rough = false;
uniform bool grass_rough_is_orm = false;
uniform bool has_rock = false;
uniform bool has_rock_nor = false;
uniform bool has_rock_orm = false;
uniform bool has_dirt = false;
uniform bool has_dirt_nor = false;
uniform bool has_wet = false;
uniform bool has_wet_nor = false;
uniform bool has_wet_orm = false;

uniform vec3 grass_tint : source_color = vec3(1.0, 1.0, 1.0);
uniform vec3 rock_tint : source_color = vec3(1.0, 1.0, 1.0);
uniform vec3 dirt_tint : source_color = vec3(1.0, 1.0, 1.0);
uniform vec3 wet_tint : source_color = vec3(0.76, 0.72, 0.65);

uniform float rock_slope = 0.78;
uniform float dirt_max_y = -999.0;
uniform float uv_scale = 0.18;
uniform float rock_uv_scale = 0.10;
uniform float wet_sand_y = -999.0;
uniform float normal_strength = 1.25;
uniform float mtn_rock_y = 99999.0;
uniform float snow_y = 99999.0;
uniform vec3 snow_tint : source_color = vec3(0.86, 0.88, 0.91);

varying vec3 v_world_pos;
varying vec3 v_world_norm;

vec2 rot2d(vec2 v, float a) {
	float c = cos(a);
	float s = sin(a);
	return vec2(v.x * c - v.y * s, v.x * s + v.y * c);
}

vec3 sample_triplanar(sampler2D tex, vec3 wp, vec3 wn, float sc) {
	vec3 bw = pow(abs(wn), vec3(4.0));
	bw /= max(bw.x + bw.y + bw.z, 0.0001);
	vec3 cx = texture(tex, wp.zy * sc).rgb;
	vec3 cy = texture(tex, wp.xz * sc).rgb;
	vec3 cz = texture(tex, wp.xy * sc).rgb;
	return cx * bw.x + cy * bw.y + cz * bw.z;
}

void vertex() {
	v_world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	v_world_norm = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
}

void fragment() {
	vec2 wuv1 = v_world_pos.xz * uv_scale;
	vec2 wuv2 = rot2d(v_world_pos.xz * (uv_scale * 0.41), 0.73);
	float macro = sin(v_world_pos.x * 0.055) * cos(v_world_pos.z * 0.048) * 0.5 + 0.5;
	float micro_patch = sin(v_world_pos.x * 0.19 + sin(v_world_pos.z * 0.16)) * 0.5 + 0.5;

	// Layer 1: Primary (meadow grass or dry rippled beach sand)
	vec3 g_col = has_grass ? mix(texture(tex_grass, wuv1).rgb, texture(tex_grass, wuv2).rgb, 0.34) : vec3(0.22, 0.34, 0.15);
	g_col *= grass_tint * mix(vec3(0.92, 0.92, 0.88), vec3(1.07, 1.04, 0.98), macro * 0.65 + micro_patch * 0.35);

	// Layer 2: Dirt / forest floor
	vec3 d_col = has_dirt ? mix(texture(tex_dirt, wuv1 * 0.85).rgb, texture(tex_dirt, wuv2 * 0.85).rgb, 0.32) : vec3(0.34, 0.27, 0.20);
	d_col *= dirt_tint;

	// Layer 3: Steep cliff rock (world-space triplanar so cliffs never stretch!)
	vec3 r_col = has_rock ? sample_triplanar(tex_rock, v_world_pos, v_world_norm, rock_uv_scale) : vec3(0.34, 0.33, 0.31);
	r_col *= rock_tint * mix(vec3(0.88, 0.90, 0.86), vec3(1.08, 1.06, 1.02), macro);

	float rock_w = 1.0 - smoothstep(rock_slope - 0.11, rock_slope + 0.07, v_world_norm.y);
	float dirt_w = dirt_max_y > -500.0 ? (1.0 - smoothstep(dirt_max_y - 1.6, dirt_max_y + 1.8, v_world_pos.y)) : 0.0;
	// Organic patchiness in forest dirt blend
	dirt_w = clamp(dirt_w + (micro_patch - 0.5) * 0.16 * step(-500.0, dirt_max_y), 0.0, 1.0);

	vec3 col = mix(g_col, d_col, dirt_w);
	col = mix(col, r_col, clamp(rock_w, 0.0, 1.0));

	// Alpine slopes: grass gives way to bare rock with altitude, broken up by noise
	float alt_n = macro * 0.6 + micro_patch * 0.4;
	float mtn_rock = smoothstep(mtn_rock_y - 7.0 + (alt_n - 0.5) * 9.0, mtn_rock_y + 9.0 + (alt_n - 0.5) * 9.0, v_world_pos.y);
	// gentle faces keep some grass/scrub, steep faces are fully rock
	mtn_rock *= mix(0.55, 1.0, 1.0 - smoothstep(0.55, 0.9, v_world_norm.y));
	mtn_rock = clamp(max(mtn_rock, rock_w * step(mtn_rock_y - 14.0, v_world_pos.y)), 0.0, 1.0);
	vec3 mtn_col = r_col * mix(vec3(0.92, 0.92, 0.94), vec3(1.06, 1.04, 1.0), alt_n);
	col = mix(col, mtn_col, mtn_rock);

	// Snow caps on the highest peaks, settling on flatter faces and in patches
	float snow_line = snow_y + (alt_n - 0.5) * 12.0;
	float snow_w = smoothstep(snow_line - 5.0, snow_line + 6.0, v_world_pos.y);
	snow_w *= smoothstep(0.55, 0.82, v_world_norm.y);
	snow_w = clamp(snow_w, 0.0, 1.0);
	vec3 snow_col = snow_tint * mix(0.90, 1.0, micro_patch);
	// Snow never fully hides the rock grain underneath.
	snow_w *= 0.88;
	col = mix(col, snow_col, snow_w);

	// Roughness + AO from ORM (R=AO, G=Roughness) or single-channel roughness
	float base_rough = 0.84;
	float base_ao = 1.0;
	if (has_grass_rough) {
		vec3 s1 = texture(tex_grass_rough, wuv1).rgb;
		vec3 s2 = texture(tex_grass_rough, wuv2).rgb;
		vec3 sm = mix(s1, s2, 0.34);
		if (grass_rough_is_orm) {
			base_ao = mix(0.55, 1.0, sm.r);
			base_rough = sm.g;
		} else {
			base_rough = sm.r;
		}
	}
	if (has_rock_orm && rock_w > 0.02) {
		vec3 rorm = sample_triplanar(tex_rock_orm, v_world_pos, v_world_norm, rock_uv_scale);
		base_ao = mix(base_ao, mix(0.50, 1.0, rorm.r), rock_w);
		base_rough = mix(base_rough, rorm.g, rock_w);
	}
	base_rough = clamp(base_rough * mix(0.88, 1.08, macro), 0.32, 0.96);
	base_rough = mix(base_rough, 0.62, snow_w);

	// Normal map blend across primary, dirt, and cliff rock
	vec3 nmap = vec3(0.5, 0.5, 1.0);
	bool any_nor = false;
	if (has_grass_nor) {
		nmap = mix(texture(tex_grass_nor, wuv1).rgb, texture(tex_grass_nor, wuv2).rgb, 0.34);
		any_nor = true;
	}
	if (has_dirt_nor && dirt_w > 0.02) {
		vec3 dn = texture(tex_dirt_nor, wuv1 * 0.85).rgb;
		nmap = mix(nmap, dn, dirt_w);
		any_nor = true;
	}
	if (has_rock_nor && rock_w > 0.02) {
		vec3 rn = sample_triplanar(tex_rock_nor, v_world_pos, v_world_norm, rock_uv_scale);
		nmap = mix(nmap, rn, rock_w);
		any_nor = true;
	}

	// Dedicated wet glossy shoreline sand band (blends Megascans sand_wet when provided!)
	float tide_wave = sin(v_world_pos.x * 0.17) * 0.22 + cos(v_world_pos.x * 0.39) * 0.11;
	float wet_band = 1.0 - smoothstep(wet_sand_y - 0.65 + tide_wave, wet_sand_y + 0.65 + tide_wave, v_world_pos.y);
	wet_band = wet_sand_y > -500.0 ? clamp(wet_band, 0.0, 1.0) : 0.0;

	if (wet_band > 0.01) {
		if (has_wet) {
			vec3 wcol = mix(texture(tex_wet, wuv1 * 1.1).rgb, texture(tex_wet, wuv2 * 1.1).rgb, 0.30) * wet_tint;
			col = mix(col, wcol, wet_band * 0.88);
		} else {
			col = mix(col, col * 0.56, wet_band);
		}
		if (has_wet_nor) {
			vec3 wn = texture(tex_wet_nor, wuv1 * 1.1).rgb;
			nmap = mix(nmap, wn, wet_band);
			any_nor = true;
		}
		float w_rough = 0.14;
		if (has_wet_orm) {
			w_rough = clamp(texture(tex_wet_orm, wuv1 * 1.1).g * 0.35, 0.08, 0.28);
		}
		base_rough = mix(base_rough, w_rough, wet_band);
	}

	if (any_nor) {
		NORMAL_MAP = nmap;
		NORMAL_MAP_DEPTH = normal_strength;
	}

	ALBEDO = col;
	AO = base_ao;
	AO_LIGHT_AFFECT = 0.55;
	ROUGHNESS = base_rough;
	SPECULAR = mix(0.32, 0.72, wet_band);
}
"""
	var mat := ShaderMaterial.new()
	mat.shader = sh
	if grass_albedo != null:
		mat.set_shader_parameter("tex_grass", grass_albedo)
		mat.set_shader_parameter("has_grass", true)
	if grass_normal != null:
		mat.set_shader_parameter("tex_grass_nor", grass_normal)
		mat.set_shader_parameter("has_grass_nor", true)
	if grass_rough != null:
		mat.set_shader_parameter("tex_grass_rough", grass_rough)
		mat.set_shader_parameter("has_grass_rough", true)
	if rock_albedo != null:
		mat.set_shader_parameter("tex_rock", rock_albedo)
		mat.set_shader_parameter("has_rock", true)
	if dirt_albedo != null:
		mat.set_shader_parameter("tex_dirt", dirt_albedo)
		mat.set_shader_parameter("has_dirt", true)

	# Optional extended PBR maps & color calibration from extra_pbr dictionary
	if extra_pbr.has("grass_rough_is_orm"):
		mat.set_shader_parameter("grass_rough_is_orm", bool(extra_pbr["grass_rough_is_orm"]))
	if extra_pbr.has("rock_normal") and extra_pbr["rock_normal"] != null:
		mat.set_shader_parameter("tex_rock_nor", extra_pbr["rock_normal"])
		mat.set_shader_parameter("has_rock_nor", true)
	if extra_pbr.has("rock_orm") and extra_pbr["rock_orm"] != null:
		mat.set_shader_parameter("tex_rock_orm", extra_pbr["rock_orm"])
		mat.set_shader_parameter("has_rock_orm", true)
	if extra_pbr.has("dirt_normal") and extra_pbr["dirt_normal"] != null:
		mat.set_shader_parameter("tex_dirt_nor", extra_pbr["dirt_normal"])
		mat.set_shader_parameter("has_dirt_nor", true)
	if extra_pbr.has("wet_albedo") and extra_pbr["wet_albedo"] != null:
		mat.set_shader_parameter("tex_wet", extra_pbr["wet_albedo"])
		mat.set_shader_parameter("has_wet", true)
	if extra_pbr.has("wet_normal") and extra_pbr["wet_normal"] != null:
		mat.set_shader_parameter("tex_wet_nor", extra_pbr["wet_normal"])
		mat.set_shader_parameter("has_wet_nor", true)
	if extra_pbr.has("wet_orm") and extra_pbr["wet_orm"] != null:
		mat.set_shader_parameter("tex_wet_orm", extra_pbr["wet_orm"])
		mat.set_shader_parameter("has_wet_orm", true)
	if extra_pbr.has("grass_tint"):
		mat.set_shader_parameter("grass_tint", extra_pbr["grass_tint"])
	if extra_pbr.has("rock_tint"):
		mat.set_shader_parameter("rock_tint", extra_pbr["rock_tint"])
	if extra_pbr.has("dirt_tint"):
		mat.set_shader_parameter("dirt_tint", extra_pbr["dirt_tint"])
	if extra_pbr.has("wet_tint"):
		mat.set_shader_parameter("wet_tint", extra_pbr["wet_tint"])
	if extra_pbr.has("rock_uv_scale"):
		mat.set_shader_parameter("rock_uv_scale", float(extra_pbr["rock_uv_scale"]))
	if extra_pbr.has("normal_strength"):
		mat.set_shader_parameter("normal_strength", float(extra_pbr["normal_strength"]))

	mat.set_shader_parameter("rock_slope", rock_slope_threshold)
	if extra_pbr.has("mountain_rock_y"):
		mat.set_shader_parameter("mtn_rock_y", float(extra_pbr["mountain_rock_y"]))
	if extra_pbr.has("snow_y"):
		mat.set_shader_parameter("snow_y", float(extra_pbr["snow_y"]))
	if extra_pbr.has("snow_tint"):
		mat.set_shader_parameter("snow_tint", extra_pbr["snow_tint"])
	mat.set_shader_parameter("dirt_max_y", dirt_height_max)
	mat.set_shader_parameter("wet_sand_y", wet_sand_level)
	mat.set_shader_parameter("uv_scale", uv_scale_val)

	if mesh_instance != null:
		mesh_instance.queue_free()
	mesh_instance = MeshInstance3D.new()
	mesh_instance.name = "TerrainMesh"
	mesh_instance.mesh = arr_mesh
	mesh_instance.material_override = mat
	add_child(mesh_instance)

	if static_body != null:
		static_body.queue_free()
	static_body = StaticBody3D.new()
	static_body.name = "TerrainBody"
	var cs := CollisionShape3D.new()
	cs.shape = arr_mesh.create_trimesh_shape()
	static_body.add_child(cs)
	add_child(static_body)
