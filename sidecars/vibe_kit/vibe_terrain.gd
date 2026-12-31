class_name VibeTerrain
extends Node3D

# VibeTerrain (Vibe 0.1.6):
# Sculpted heightmap + 2K PBR normal/roughness + dual-scale macro anti-tiling +
# slope rock blend + height meadow/dirt blend + wet glossy shoreline sand + collision!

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
	grid_res = clampi(resolution, 16, 180)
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
	uv_scale_val: float = 0.18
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
uniform sampler2D tex_dirt : source_color, filter_linear_mipmap, repeat_enable;
uniform bool has_grass = false;
uniform bool has_grass_nor = false;
uniform bool has_grass_rough = false;
uniform bool has_rock = false;
uniform bool has_dirt = false;
uniform float rock_slope = 0.78;
uniform float dirt_max_y = -999.0;
uniform float uv_scale = 0.18;
uniform float wet_sand_y = -999.0;

varying vec3 v_world_pos;
varying vec3 v_world_norm;

vec2 rot2d(vec2 v, float a) {
	float c = cos(a);
	float s = sin(a);
	return vec2(v.x * c - v.y * s, v.x * s + v.y * c);
}

void vertex() {
	v_world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	v_world_norm = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
}

void fragment() {
	// Dual-scale rotated anti-tiling + low-frequency macro variation
	vec2 wuv1 = v_world_pos.xz * uv_scale;
	vec2 wuv2 = rot2d(v_world_pos.xz * (uv_scale * 0.37), 0.73);
	float macro = sin(v_world_pos.x * 0.065) * cos(v_world_pos.z * 0.058) * 0.5 + 0.5;
	float micro_patch = sin(v_world_pos.x * 0.21 + sin(v_world_pos.z * 0.18)) * 0.5 + 0.5;

	vec3 g_col = has_grass ? mix(texture(tex_grass, wuv1).rgb, texture(tex_grass, wuv2).rgb, 0.36) : vec3(0.22, 0.34, 0.15);
	g_col *= mix(vec3(0.88, 0.89, 0.84), vec3(1.08, 1.05, 0.96), macro * 0.65 + micro_patch * 0.35);

	vec3 r_col = has_rock ? mix(texture(tex_rock, wuv1 * 0.65).rgb, texture(tex_rock, wuv2 * 0.65).rgb, 0.35) : vec3(0.32, 0.30, 0.28);
	vec3 d_col = has_dirt ? texture(tex_dirt, wuv1 * 0.9).rgb : vec3(0.36, 0.28, 0.20);

	float rock_w = 1.0 - smoothstep(rock_slope - 0.10, rock_slope + 0.08, v_world_norm.y);
	float dirt_w = 1.0 - smoothstep(dirt_max_y - 1.5, dirt_max_y + 1.5, v_world_pos.y);
	vec3 col = mix(g_col, d_col, clamp(dirt_w, 0.0, 1.0));
	col = mix(col, r_col, clamp(rock_w, 0.0, 1.0));

	float base_rough = has_grass_rough ? mix(texture(tex_grass_rough, wuv1).r, texture(tex_grass_rough, wuv2).r, 0.35) : 0.86;
	base_rough = clamp(base_rough * mix(0.85, 1.12, macro), 0.35, 0.96);

	if (has_grass_nor) {
		vec3 n1 = texture(tex_grass_nor, wuv1).rgb;
		vec3 n2 = texture(tex_grass_nor, wuv2).rgb;
		NORMAL_MAP = mix(n1, n2, 0.35);
		NORMAL_MAP_DEPTH = 1.25;
	}

	// Wet darker reflective shoreline sand band
	float tide_wave = sin(v_world_pos.x * 0.17) * 0.18 + cos(v_world_pos.x * 0.41) * 0.09;
	float wet_band = 1.0 - smoothstep(wet_sand_y - 0.55 + tide_wave, wet_sand_y + 0.55 + tide_wave, v_world_pos.y);
	wet_band = wet_sand_y > -500.0 ? wet_band : 0.0;

	ALBEDO = col * mix(1.0, 0.44, wet_band);
	ROUGHNESS = mix(base_rough, 0.11, wet_band);
	SPECULAR = mix(0.30, 0.82, wet_band);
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
	mat.set_shader_parameter("rock_slope", rock_slope_threshold)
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
