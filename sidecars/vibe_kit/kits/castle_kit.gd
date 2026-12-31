class_name VibeCastleKit
extends RefCounted

# Flagship Modular Medieval Hilltop Fortress Builder (Vibe 0.1.6)
# - Weathered stonework with moss & grime vertical shader helper
# - Wide crenellated curtain walls (38m x 32m) with parapet walkways, buttresses & wooden defensive hoardings
# - Varied towers: 21.5m Central Keep w/ bartizan & gabled slate roof, tall square NW Command Tower,
#   flat-crenellated NE/SW Watchtowers, slender SE Corner Turret
# - Arched Gatehouse Barbican with iron portcullis, warm torches, iron drawbridge chains & timber causeway
# - Interior cobblestone courtyard with Great Hall, timber-framed barracks/stables & stone rampart stairs
# - Multi-arch stone river bridge & winding hillside cobblestone road with stone curbs

static func make_weathered_stone_material(albedo_tex: Texture2D, normal_tex: Texture2D = null, rough_tex: Texture2D = null, tint: Color = Color(0.82, 0.80, 0.75)) -> ShaderMaterial:
	var sh := Shader.new()
	sh.code = """
shader_type spatial;
render_mode specular_schlick_ggx;

uniform sampler2D tex_albedo : source_color, filter_linear_mipmap, repeat_enable;
uniform sampler2D tex_normal : hint_normal, filter_linear_mipmap, repeat_enable;
uniform sampler2D tex_rough : filter_linear_mipmap, repeat_enable;
uniform bool has_albedo = false;
uniform bool has_normal = false;
uniform bool has_rough = false;
uniform vec3 stone_tint : source_color = vec3(0.82, 0.80, 0.75);
uniform vec3 moss_color : source_color = vec3(0.18, 0.25, 0.12);
uniform float uv_scale = 0.24;

varying vec3 v_wp;
varying vec3 v_wn;

void vertex() {
	v_wp = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	v_wn = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
}

void fragment() {
	vec3 w = abs(v_wn);
	w = w / max(w.x + w.y + w.z, 0.001);
	vec2 uvx = v_wp.zy * uv_scale;
	vec2 uvy = v_wp.xz * uv_scale;
	vec2 uvz = v_wp.xy * uv_scale;

	vec3 col = stone_tint;
	if (has_albedo) {
		col = (texture(tex_albedo, uvx).rgb * w.x + texture(tex_albedo, uvy).rgb * w.y + texture(tex_albedo, uvz).rgb * w.z) * stone_tint;
	}
	// Grime streaks & damp moss creeping up from base + horizontal ledges
	float noise_patch = sin(v_wp.x * 0.42 + cos(v_wp.z * 0.37)) * cos(v_wp.y * 0.28 + sin(v_wp.x * 0.22)) * 0.5 + 0.5;
	float grime = smoothstep(0.35, 0.85, noise_patch) * 0.22;
	float moss = smoothstep(0.55, 0.92, noise_patch) * (0.28 + 0.45 * max(0.0, v_wn.y));
	col = col * (1.0 - grime);
	col = mix(col, moss_color, clamp(moss * 0.55, 0.0, 0.52));

	float r = 0.84;
	if (has_rough) {
		r = texture(tex_rough, uvx).r * w.x + texture(tex_rough, uvy).r * w.y + texture(tex_rough, uvz).r * w.z;
	}
	if (has_normal) {
		NORMAL_MAP = texture(tex_normal, uvx).rgb * w.x + texture(tex_normal, uvy).rgb * w.y + texture(tex_normal, uvz).rgb * w.z;
		NORMAL_MAP_DEPTH = 1.15;
	}
	ALBEDO = col;
	ROUGHNESS = clamp(r, 0.55, 0.96);
	SPECULAR = 0.24;
}
"""
	var mat := ShaderMaterial.new()
	mat.shader = sh
	if albedo_tex != null:
		mat.set_shader_parameter("tex_albedo", albedo_tex)
		mat.set_shader_parameter("has_albedo", true)
	if normal_tex != null:
		mat.set_shader_parameter("tex_normal", normal_tex)
		mat.set_shader_parameter("has_normal", true)
	if rough_tex != null:
		mat.set_shader_parameter("tex_rough", rough_tex)
		mat.set_shader_parameter("has_rough", true)
	mat.set_shader_parameter("stone_tint", Vector3(tint.r, tint.g, tint.b))
	return mat

static func build_castle(parent: Node3D, origin: Vector3, mat_stone: Material, mat_cobble: Material, mat_dark_stone: Material = null) -> Node3D:
	var castle := Node3D.new()
	castle.name = "ModularMedievalCastle"
	castle.position = origin
	parent.add_child(castle)

	var mat_trim: Material = mat_dark_stone if mat_dark_stone != null else mat_stone

	var sh_slate := Shader.new()
	sh_slate.code = """
shader_type spatial;
varying vec3 v_wp;
void vertex() { v_wp = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz; }
void fragment() {
	float row = floor(v_wp.y * 5.2);
	float tile = fract((v_wp.x + v_wp.z) * 2.6 + mod(row, 2.0) * 0.5);
	float seam = smoothstep(0.0, 0.08, fract(v_wp.y * 5.2)) * smoothstep(0.0, 0.06, tile);
	float var_n = fract(sin(dot(vec2(row, floor((v_wp.x + v_wp.z) * 2.6)), vec2(12.9898, 78.233))) * 43758.5453);
	vec3 col = mix(vec3(0.022, 0.026, 0.036), vec3(0.048, 0.054, 0.068), var_n) * mix(0.58, 1.0, seam);
	// Subtle green lichen on weathered roof tiles
	float moss = smoothstep(0.62, 0.88, sin(v_wp.x * 0.7 + v_wp.z * 0.6) * 0.5 + 0.5) * 0.22;
	ALBEDO = mix(col, vec3(0.035, 0.055, 0.025), moss);
	ROUGHNESS = mix(0.72, 0.90, var_n);
	SPECULAR = 0.35;
}
"""
	var mat_slate := ShaderMaterial.new()
	mat_slate.shader = sh_slate

	var mat_iron := StandardMaterial3D.new()
	mat_iron.albedo_color = Color(0.11, 0.12, 0.14)
	mat_iron.metallic = 0.85
	mat_iron.roughness = 0.42

	var sh_timber := Shader.new()
	sh_timber.code = """
shader_type spatial;
varying vec3 v_wp;
void vertex() { v_wp = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz; }
void fragment() {
	float plank = floor(v_wp.y * 4.5);
	float seam_y = smoothstep(0.0, 0.07, fract(v_wp.y * 4.5)) * smoothstep(0.0, 0.07, 1.0 - fract(v_wp.y * 4.5));
	float seam_x = smoothstep(0.0, 0.028, fract((v_wp.x + v_wp.z) * 0.42 + mod(plank, 3.0) * 0.37));
	float grain = sin((v_wp.x + v_wp.z) * 20.0 + sin(v_wp.y * 44.0) * 1.4) * 0.5 + 0.5;
	float pvar = fract(sin(plank * 78.233) * 43758.5453);
	vec3 oak_a = vec3(0.036, 0.022, 0.012);
	vec3 oak_b = vec3(0.072, 0.046, 0.026);
	vec3 col = mix(oak_a, oak_b, grain * 0.55 + pvar * 0.45) * mix(0.42, 1.0, seam_y * seam_x);
	float moss = smoothstep(0.68, 0.92, sin(v_wp.x * 0.8 + v_wp.z * 0.7) * 0.5 + 0.5) * 0.16;
	ALBEDO = mix(col, vec3(0.026, 0.040, 0.018), moss);
	ROUGHNESS = mix(0.84, 0.96, grain);
	SPECULAR = 0.12;
}
"""
	var mat_timber := ShaderMaterial.new()
	mat_timber.shader = sh_timber

	var mat_plaster := StandardMaterial3D.new()
	mat_plaster.albedo_color = Color(0.76, 0.71, 0.61)
	mat_plaster.roughness = 0.90

	var sh_banner := Shader.new()
	sh_banner.code = """
shader_type spatial;
render_mode cull_disabled;
varying vec2 v_uv;
void vertex() {
	v_uv = UV;
	float flutter = sin(TIME * 2.1 + VERTEX.y * 2.8 + VERTEX.x * 1.4) * 0.035 * UV.y;
	VERTEX.z += flutter;
}
void fragment() {
	float weave = (sin(v_uv.x * 140.0) * sin(v_uv.y * 140.0)) * 0.5 + 0.5;
	float border = step(0.07, v_uv.x) * step(v_uv.x, 0.93) * step(0.05, v_uv.y) * step(v_uv.y, 0.93);
	float inner = step(0.11, v_uv.x) * step(v_uv.x, 0.89) * step(0.08, v_uv.y) * step(v_uv.y, 0.90);
	float gold_trim = clamp(border - inner, 0.0, 1.0);
	// Deep weathered medieval burgundy-crimson woven wool/linen with subtle grime toward hem
	vec3 crimson = mix(vec3(0.095, 0.014, 0.014), vec3(0.165, 0.024, 0.022), weave);
	vec3 gold = vec3(0.24, 0.16, 0.045);
	vec3 col = mix(crimson, gold, gold_trim * 0.85) * mix(1.0, 0.66, v_uv.y * v_uv.y);
	ALBEDO = col;
	ROUGHNESS = 0.94;
	SPECULAR = 0.05;
}
"""
	var mat_banner := ShaderMaterial.new()
	mat_banner.shader = sh_banner

	var mat_window := StandardMaterial3D.new()
	mat_window.albedo_color = Color(0.05, 0.05, 0.07)
	mat_window.roughness = 0.95

	var mat_lit_win := StandardMaterial3D.new()
	mat_lit_win.albedo_color = Color(1.0, 0.80, 0.46)
	mat_lit_win.emission_enabled = true
	mat_lit_win.emission = Color(1.0, 0.68, 0.28)
	mat_lit_win.emission_energy_multiplier = 2.6

	# 1. Deep stepped stone bedrock foundation plinth + cobblestone courtyard
	_box(castle, Vector3(44.0, 6.5, 38.0), Vector3(0, -3.0, 0), mat_trim, true)
	_box(castle, Vector3(39.5, 1.5, 33.5), Vector3(0, 0.75, 0), mat_stone, true)
	_box(castle, Vector3(36.0, 0.25, 30.0), Vector3(0, 1.52, 0), mat_cobble, true)

	# 2. Buttressed Curtain Walls with Parapet Walkways, Crenellations & Wooden Defensive Hoardings!
	_curtain_wall(castle, Vector3(0, 4.6, -15.2), 36.0, 7.2, 2.4, mat_stone, mat_trim, true)
	_curtain_wall(castle, Vector3(-18.2, 4.6, 0.0), 29.5, 7.2, 2.4, mat_stone, mat_trim, false)
	_curtain_wall(castle, Vector3( 18.2, 4.6, 0.0), 29.5, 7.2, 2.4, mat_stone, mat_trim, false)
	_curtain_wall(castle, Vector3(-11.8, 4.6, 15.2), 12.6, 7.2, 2.4, mat_stone, mat_trim, true)
	_curtain_wall(castle, Vector3( 11.8, 4.6, 15.2), 12.6, 7.2, 2.4, mat_stone, mat_trim, true)

	# Overhanging Wooden Defensive Hoarding Galleries on the South & East Curtain Walls!
	_wooden_hoarding(castle, Vector3(-11.8, 8.6, 16.3), 7.8, mat_timber, mat_slate, true)
	_wooden_hoarding(castle, Vector3( 11.8, 8.6, 16.3), 7.8, mat_timber, mat_slate, true)

	# 3. Varied Corner Towers (Asymmetrical Medieval Silhouette)
	_square_tower(castle, Vector3(-18.6, 0, -15.4), 5.8, 17.8, mat_stone, mat_trim, mat_window, mat_lit_win, mat_banner, true)
	_round_crenellated_tower(castle, Vector3(18.6, 0, -15.4), 3.4, 14.5, mat_stone, mat_trim, mat_window, mat_banner)
	_round_crenellated_tower(castle, Vector3(-18.6, 0, 15.4), 3.1, 12.8, mat_stone, mat_trim, mat_window, mat_banner)
	_turret_tower(castle, Vector3(18.6, 0, 15.4), 2.75, 13.8, 5.2, mat_stone, mat_slate, mat_window)

	# 4. Grand Arched Gatehouse Barbican + Iron Portcullis + Drawbridge + Stone Causeway
	_round_crenellated_tower(castle, Vector3(-4.6, 0, 15.8), 2.55, 11.8, mat_stone, mat_trim, mat_window, null)
	_round_crenellated_tower(castle, Vector3( 4.6, 0, 15.8), 2.55, 11.8, mat_stone, mat_trim, mat_window, null)
	_box(castle, Vector3(7.4, 4.4, 5.2), Vector3(0, 8.8, 15.4), mat_stone, true)
	for mx in [-2.8, -1.4, 0.0, 1.4, 2.8]:
		_box(castle, Vector3(0.75, 1.15, 0.65), Vector3(mx, 11.55, 17.7), mat_trim, false)
	_box(castle, Vector3(1.4, 6.8, 5.6), Vector3(-2.9, 4.4, 15.4), mat_stone, true)
	_box(castle, Vector3(1.4, 6.8, 5.6), Vector3( 2.9, 4.4, 15.4), mat_stone, true)
	for ai in range(9):
		var ang := lerpf(-1.32, 1.32, float(ai) / 8.0)
		var ap := Vector3(sin(ang) * 2.35, 5.15 + cos(ang) * 1.65, 18.05)
		var v := _box(castle, Vector3(0.65, 0.58, 0.58), ap, mat_trim, false)
		v.rotation.z = -ang
	for px in [-1.65, -1.1, -0.55, 0.0, 0.55, 1.1, 1.65]:
		_box(castle, Vector3(0.09, 3.3, 0.09), Vector3(px, 5.25, 17.65), mat_iron, false)
	for py in [4.0, 4.8, 5.6, 6.4]:
		_box(castle, Vector3(3.9, 0.10, 0.10), Vector3(0, py, 17.65), mat_iron, false)
	_box(castle, Vector3(5.4, 4.2, 8.4), Vector3(0, -0.6, 22.1), mat_stone, true)
	_box(castle, Vector3(4.5, 0.28, 7.8), Vector3(0, 1.58, 21.9), mat_timber, true)
	for sx in [-2.05, 2.05]:
		var chain := _box(castle, Vector3(0.08, 0.08, 6.8), Vector3(sx, 4.6, 21.2), mat_iron, false)
		chain.rotation.x = 0.68
		_box(castle, Vector3(0.55, 1.05, 8.4), Vector3(sx * 1.18, 2.02, 22.1), mat_trim, true)
	for sx in [-2.75, 2.75]:
		_box(castle, Vector3(0.14, 0.62, 0.14), Vector3(sx, 4.0, 18.35), mat_iron, false)
		var l := OmniLight3D.new()
		l.position = Vector3(sx, 4.5, 18.65)
		l.light_color = Color(1.0, 0.66, 0.28)
		l.light_energy = 4.8
		l.omni_range = 14.0
		castle.add_child(l)
	_box(castle, Vector3(1.15, 2.8, 0.06), Vector3(0, 9.0, 18.14), mat_banner, false)

	# 5. Grand Central Keep (22m Tall Buttressed Donjon with Bartizan, Hoarding & Gable Roof)
	_box(castle, Vector3(12.6, 19.5, 10.8), Vector3(-1.5, 10.8, -3.2), mat_stone, true)
	for bx in [-6.3, 6.3]:
		for bz in [-5.4, 5.4]:
			_box(castle, Vector3(1.7, 18.2, 1.7), Vector3(-1.5 + bx, 10.1, -3.2 + bz), mat_trim, true)
	for kx in range(-5, 6, 2):
		_box(castle, Vector3(1.1, 1.3, 0.7), Vector3(-1.5 + float(kx) * 1.12, 21.1, 2.0), mat_trim, false)
		_box(castle, Vector3(1.1, 1.3, 0.7), Vector3(-1.5 + float(kx) * 1.12, 21.1, -8.4), mat_trim, false)
	var roof_l := _box(castle, Vector3(11.2, 0.35, 5.6), Vector3(-1.5, 22.1, -5.2), mat_slate, false)
	roof_l.rotation.x = 0.56
	var roof_r := _box(castle, Vector3(11.2, 0.35, 5.6), Vector3(-1.5, 22.1, -1.2), mat_slate, false)
	roof_r.rotation.x = -0.56
	_round_crenellated_tower(castle, Vector3(-7.2, 12.2, 1.9), 1.7, 11.8, mat_stone, mat_trim, mat_window, mat_banner)
	for wx in [-4.5, -1.5, 1.5]:
		_box(castle, Vector3(0.75, 2.2, 0.2), Vector3(wx, 15.2, 2.28), mat_lit_win, false)
		_box(castle, Vector3(0.70, 1.9, 0.2), Vector3(wx, 10.5, 2.28), mat_window, false)
	_box(castle, Vector3(2.8, 4.2, 0.4), Vector3(-1.5, 3.6, 2.22), mat_timber, true)

	# 6. Courtyard Buildings (Great Hall Wing + Timber-Framed Barracks/Stables + Stone Rampart Stairs)
	_box(castle, Vector3(7.0, 6.4, 13.5), Vector3(12.2, 4.5, -3.0), mat_stone, true)
	var wing_roof := _box(castle, Vector3(7.8, 0.35, 14.0), Vector3(12.2, 8.4, -3.0), mat_slate, false)
	wing_roof.rotation.z = -0.32
	# Timber-framed courtyard barracks on West side
	_box(castle, Vector3(5.6, 3.2, 10.5), Vector3(-12.5, 3.1, 4.5), mat_stone, true)
	_box(castle, Vector3(5.8, 2.6, 10.7), Vector3(-12.5, 6.0, 4.5), mat_plaster, true)
	for tz in [-4.0, -1.3, 1.3, 4.0]:
		_box(castle, Vector3(6.0, 2.7, 0.26), Vector3(-12.5, 6.0, 4.5 + tz), mat_timber, false)
	var bar_roof := _box(castle, Vector3(6.6, 0.32, 11.2), Vector3(-12.5, 8.1, 4.5), mat_slate, false)
	bar_roof.rotation.z = 0.32
	# Stone rampart stairs
	for si in range(14):
		_box(castle, Vector3(2.0, 0.44, 0.78), Vector3(-15.6, 1.65 + float(si) * 0.44, 10.5 - float(si) * 0.72), mat_trim, true)

	return castle

static func build_stone_bridge(parent: Node3D, p0: Vector3, p1: Vector3, width: float, mat_stone: Material, mat_cobble: Material) -> Node3D:
	var br := Node3D.new()
	br.name = "ArchedStoneBridge"
	parent.add_child(br)
	var seg := p1 - p0
	var length := seg.length()
	var mid := (p0 + p1) * 0.5
	var yaw := atan2(seg.x, seg.z)
	br.position = mid
	br.rotation.y = yaw
	# Stone deck + cobble surface
	_box(br, Vector3(width, 0.9, length), Vector3(0, 0.0, 0), mat_stone, true)
	_box(br, Vector3(width - 0.8, 0.16, length + 0.3), Vector3(0, 0.48, 0), mat_cobble, false)
	# Parapet walls
	for sx in [-width * 0.46, width * 0.46]:
		_box(br, Vector3(0.48, 1.15, length), Vector3(sx, 0.98, 0), mat_stone, true)
	# Heavy stone bridge piers rooted deep into river bed
	for pz in [-length * 0.32, 0.0, length * 0.32]:
		_box(br, Vector3(width + 0.5, 6.5, 1.8), Vector3(0, -3.5, pz), mat_stone, true)
	return br

static func build_winding_road(parent: Node3D, points: Array, width: float, mat_cobble: Material, mat_curb: Material, height_fn: Callable = Callable(), lift: float = 0.05) -> Node3D:
	# Terrain-following path: a thin cobble ribbon draped over the ground.
	# When height_fn is given, the centre line is subdivided and every vertex is
	# sampled from the terrain, so the path hugs slopes instead of floating as a slab.
	var road := Node3D.new()
	road.name = "WindingHillRoad"
	parent.add_child(road)
	if points.size() < 2:
		return road

	# Smooth the control polyline (Catmull-Rom) and subdivide.
	var ctrl: Array[Vector3] = []
	for p in points:
		ctrl.append(p)
	var samples: Array[Vector3] = []
	var steps := 8 if height_fn.is_valid() else 1
	for i in range(ctrl.size() - 1):
		var p0: Vector3 = ctrl[maxi(i - 1, 0)]
		var p1: Vector3 = ctrl[i]
		var p2: Vector3 = ctrl[i + 1]
		var p3: Vector3 = ctrl[mini(i + 2, ctrl.size() - 1)]
		for k in range(steps):
			var t := float(k) / float(steps)
			samples.append(p1.cubic_interpolate(p2, p0, p3, t))
	samples.append(ctrl[ctrl.size() - 1])

	var ground := func(x: float, z: float, fallback: float) -> float:
		if height_fn.is_valid():
			return float(height_fn.call(x, z))
		return fallback

	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var edge_l: Array[Vector3] = []
	var edge_r: Array[Vector3] = []
	var dist_acc := 0.0
	var n := samples.size()
	var rows: Array = []
	for i in range(n):
		var c: Vector3 = samples[i]
		var prev: Vector3 = samples[maxi(i - 1, 0)]
		var next: Vector3 = samples[mini(i + 1, n - 1)]
		var dir := Vector2(next.x - prev.x, next.z - prev.z).normalized()
		var side := Vector2(-dir.y, dir.x)
		if i > 0:
			dist_acc += Vector2(c.x - prev.x, c.z - prev.z).length()
		# Slightly irregular edges so the path looks worn rather than machine cut
		var wob_l := 1.0 + 0.07 * sin(dist_acc * 1.7 + 0.4) + 0.04 * sin(dist_acc * 4.1)
		var wob_r := 1.0 + 0.07 * sin(dist_acc * 1.9 + 2.2) + 0.04 * sin(dist_acc * 3.7 + 1.0)
		var hw := width * 0.5
		var lx := c.x + side.x * hw * wob_l
		var lz := c.z + side.y * hw * wob_l
		var rx := c.x - side.x * hw * wob_r
		var rz := c.z - side.y * hw * wob_r
		var mx := c.x
		var mz := c.z
		var ly: float = ground.call(lx, lz, c.y) + lift
		var ry: float = ground.call(rx, rz, c.y) + lift
		var my: float = ground.call(mx, mz, c.y) + lift + 0.015
		rows.append([Vector3(lx, ly, lz), Vector3(mx, my, mz), Vector3(rx, ry, rz), dist_acc])
		edge_l.append(Vector3(lx, ly, lz))
		edge_r.append(Vector3(rx, ry, rz))

	var uv_scale := 0.32
	for i in range(n - 1):
		var a: Array = rows[i]
		var b: Array = rows[i + 1]
		for half in range(2):
			var a0: Vector3 = a[half]
			var a1: Vector3 = a[half + 1]
			var b0: Vector3 = b[half]
			var b1: Vector3 = b[half + 1]
			var ua := float(half) * 0.5
			var ub := float(half + 1) * 0.5
			var va: float = float(a[3]) * uv_scale
			var vb: float = float(b[3]) * uv_scale
			st.set_uv(Vector2(ua, va)); st.add_vertex(a0)
			st.set_uv(Vector2(ua, vb)); st.add_vertex(b0)
			st.set_uv(Vector2(ub, vb)); st.add_vertex(b1)
			st.set_uv(Vector2(ua, va)); st.add_vertex(a0)
			st.set_uv(Vector2(ub, vb)); st.add_vertex(b1)
			st.set_uv(Vector2(ub, va)); st.add_vertex(a1)
	st.generate_normals()
	st.generate_tangents()
	var mi := MeshInstance3D.new()
	mi.name = "PathRibbon"
	mi.mesh = st.commit()
	var pm: Material = mat_cobble
	if mat_cobble is BaseMaterial3D:
		var dup := (mat_cobble as BaseMaterial3D).duplicate() as BaseMaterial3D
		dup.cull_mode = BaseMaterial3D.CULL_DISABLED
		pm = dup
	mi.material_override = pm
	road.add_child(mi)

	# Flat, half-buried edging stones along both sides (no raised curbs).
	var rng := RandomNumberGenerator.new()
	rng.seed = 8123
	for edges in [edge_l, edge_r]:
		var arr: Array[Vector3] = edges
		var travelled := 0.0
		for i in range(arr.size() - 1):
			var seg_len := arr[i].distance_to(arr[i + 1])
			travelled += seg_len
			if rng.randf() < 0.35:
				continue
			var q := arr[i].lerp(arr[i + 1], rng.randf())
			var stone := _box(road, Vector3(rng.randf_range(0.28, 0.46), rng.randf_range(0.12, 0.2), rng.randf_range(0.34, 0.6)), q - Vector3(0, 0.05, 0), mat_curb, false)
			stone.rotation = Vector3(0.0, rng.randf_range(0.0, TAU), 0.0)
	return road

static func _wooden_hoarding(parent: Node3D, center: Vector3, length: float, mat_timber: Material, mat_slate: Material, along_x: bool) -> void:
	# Overhanging timber defensive gallery with corbel beams & shingled pent roof!
	var body_sz := Vector3(length, 2.0, 1.55) if along_x else Vector3(1.55, 2.0, length)
	_box(parent, body_sz, center, mat_timber, false)
	var roof_sz := Vector3(length + 0.5, 0.22, 2.2) if along_x else Vector3(2.2, 0.22, length + 0.5)
	var rf := _box(parent, roof_sz, center + Vector3(0, 1.25, 0.15), mat_slate, false)
	rf.rotation.x = 0.28 if along_x else 0.0
	for k in [-0.38, -0.13, 0.13, 0.38]:
		var off: float = float(k) * length
		var cp := center + (Vector3(off, -1.25, -0.3) if along_x else Vector3(-0.3, -1.25, off))
		var c := _box(parent, Vector3(0.24, 0.24, 1.4), cp, mat_timber, false)
		c.rotation.x = 0.55

static func _curtain_wall(parent: Node3D, center: Vector3, length: float, height: float, thick: float, mat: Material, mat_trim: Material, along_x: bool) -> void:
	var sz := Vector3(length, height, thick) if along_x else Vector3(thick, height, length)
	_box(parent, sz, center, mat, true)
	var walk_sz := Vector3(length, 0.42, thick + 0.9) if along_x else Vector3(thick + 0.9, 0.42, length)
	_box(parent, walk_sz, center + Vector3(0, height * 0.5 + 0.15, 0), mat_trim, true)
	var count := int(length / 2.2)
	for i in range(count):
		var off := -length * 0.5 + 1.1 + float(i) * (length / float(count))
		var mp := center + (Vector3(off, height * 0.5 + 0.95, thick * 0.42) if along_x else Vector3(thick * 0.42, height * 0.5 + 0.95, off))
		var msz := Vector3(1.12, 1.25, 0.58) if along_x else Vector3(0.58, 1.25, 1.12)
		_box(parent, msz, mp, mat_trim, false)
		if i % 3 == 1:
			var bp := center + (Vector3(off, -0.5, thick * 0.58) if along_x else Vector3(thick * 0.58, -0.5, off))
			var bsz := Vector3(0.95, height * 0.85, 0.85) if along_x else Vector3(0.85, height * 0.85, 0.95)
			_box(parent, bsz, bp, mat_trim, false)

static func _square_tower(parent: Node3D, base: Vector3, width: float, h: float, mat_stone: Material, mat_trim: Material, mat_win: Material, mat_lit: Material, mat_banner: Material, has_bartizan: bool) -> void:
	_box(parent, Vector3(width, h, width), base + Vector3(0, h * 0.5, 0), mat_stone, true)
	_box(parent, Vector3(width + 0.75, 0.65, width + 0.75), base + Vector3(0, h + 0.25, 0), mat_trim, false)
	for s in [-1.0, 1.0]:
		for k in [-1.0, 0.0, 1.0]:
			_box(parent, Vector3(0.95, 1.2, 0.55), base + Vector3(k * (width * 0.36), h + 1.15, s * (width * 0.52)), mat_trim, false)
			_box(parent, Vector3(0.55, 1.2, 0.95), base + Vector3(s * (width * 0.52), h + 1.15, k * (width * 0.36)), mat_trim, false)
	_box(parent, Vector3(0.45, 1.65, 0.2), base + Vector3(0, h * 0.45, width * 0.5 + 0.05), mat_win, false)
	_box(parent, Vector3(0.85, 1.9, 0.2), base + Vector3(0, h * 0.78, width * 0.5 + 0.05), mat_lit, false)
	if has_bartizan:
		_box(parent, Vector3(1.8, 3.6, 1.8), base + Vector3(-width * 0.48, h + 1.4, width * 0.48), mat_trim, false)
	if mat_banner != null:
		_box(parent, Vector3(0.08, 2.8, 0.08), base + Vector3(0, h + 2.4, 0), mat_trim, false)
		_box(parent, Vector3(1.5, 0.85, 0.06), base + Vector3(0.75, h + 3.2, 0), mat_banner, false)

static func _round_crenellated_tower(parent: Node3D, base: Vector3, r: float, h: float, mat_stone: Material, mat_trim: Material, mat_win: Material, mat_banner: Material) -> void:
	var cyl := CylinderMesh.new()
	cyl.top_radius = r * 0.96; cyl.bottom_radius = r * 1.08; cyl.height = h; cyl.radial_segments = 24
	var body := MeshInstance3D.new()
	body.mesh = cyl; body.material_override = mat_stone; body.position = base + Vector3(0, h * 0.5, 0)
	parent.add_child(body)
	var corb := CylinderMesh.new()
	corb.top_radius = r * 1.12; corb.bottom_radius = r * 0.97; corb.height = 0.95; corb.radial_segments = 24
	var cm := MeshInstance3D.new()
	cm.mesh = corb; cm.material_override = mat_trim; cm.position = base + Vector3(0, h + 0.4, 0)
	parent.add_child(cm)
	for i in range(10):
		var a := float(i) * TAU / 10.0
		var mp := base + Vector3(cos(a) * (r * 0.98), h + 1.4, sin(a) * (r * 0.98))
		var m := _box(parent, Vector3(0.88, 1.15, 0.52), mp, mat_trim, false)
		m.rotation.y = -a + PI * 0.5
	for ay in [h * 0.42, h * 0.72]:
		for ang in [0.0, PI * 0.5, PI, -PI * 0.5]:
			var sl := _box(parent, Vector3(0.24, 1.25, 0.24), base + Vector3(sin(ang) * (r * 0.99), ay, cos(ang) * (r * 0.99)), mat_win, false)
			sl.rotation.y = ang
	if mat_banner != null:
		_box(parent, Vector3(0.07, 2.4, 0.07), base + Vector3(0, h + 2.1, 0), mat_trim, false)
		_box(parent, Vector3(1.25, 0.72, 0.05), base + Vector3(0.62, h + 2.8, 0), mat_banner, false)

static func _turret_tower(parent: Node3D, base: Vector3, r: float, h: float, roof_h: float, mat_stone: Material, mat_slate: Material, mat_win: Material) -> void:
	var cyl := CylinderMesh.new()
	cyl.top_radius = r * 0.95; cyl.bottom_radius = r * 1.06; cyl.height = h; cyl.radial_segments = 24
	var body := MeshInstance3D.new()
	body.mesh = cyl; body.material_override = mat_stone; body.position = base + Vector3(0, h * 0.5, 0)
	parent.add_child(body)
	var corb := CylinderMesh.new()
	corb.top_radius = r * 1.10; corb.bottom_radius = r * 0.96; corb.height = 0.85; corb.radial_segments = 24
	var cm := MeshInstance3D.new()
	cm.mesh = corb; cm.material_override = mat_stone; cm.position = base + Vector3(0, h + 0.35, 0)
	parent.add_child(cm)
	var roof := CylinderMesh.new()
	roof.top_radius = 0.06; roof.bottom_radius = r * 1.24; roof.height = roof_h; roof.radial_segments = 24
	var rm := MeshInstance3D.new()
	rm.mesh = roof; rm.material_override = mat_slate; rm.position = base + Vector3(0, h + 0.75 + roof_h * 0.5, 0)
	parent.add_child(rm)
	for ay in [h * 0.45, h * 0.75]:
		_box(parent, Vector3(0.24, 1.2, 0.24), base + Vector3(0, ay, r * 0.99), mat_win, false)

static func _box(parent: Node3D, sz: Vector3, pos: Vector3, mat: Material, with_col: bool) -> MeshInstance3D:
	var bm := BoxMesh.new(); bm.size = sz
	var mi := MeshInstance3D.new()
	mi.mesh = bm; mi.material_override = mat; mi.position = pos
	parent.add_child(mi)
	if with_col:
		var sb := StaticBody3D.new(); sb.position = pos
		var cs := CollisionShape3D.new(); var sh := BoxShape3D.new(); sh.size = sz
		cs.shape = sh; sb.add_child(cs); parent.add_child(sb)
	return mi
