class_name VibeCityDrivingKit
extends RefCounted

# "GTA 6" Golden-Hour Beach-City Driving Kit (Vibe 0.1.6)
# - Real 2K Poly Haven asphalt_02 PBR highway with double-yellow center line, dashed lane markings & crosswalks
# - Raised concrete_pavement_02 sidewalks, curbs, beachfront promenade & ocean boardwalk railing
# - Detailed Art-Deco beachfront hotels/condos (recessed reflective glass windows, protruding balconies
#   with railings, glowing ground-floor retail storefronts with striped awnings, rooftop penthouses)
# - Glossy metallic clearcoat hero car material + oncoming/lane traffic vehicles with glowing headlights/taillights
# - Pedestrian strollers on the boardwalk + CC0 street furniture props + sunlit VibePalm palms

static func make_pbr_asphalt_road_material(diff_tex: Texture2D, nor_tex: Texture2D = null, rough_tex: Texture2D = null) -> ShaderMaterial:
	var sh := Shader.new()
	sh.code = """
shader_type spatial;
render_mode specular_schlick_ggx;

uniform sampler2D tex_diff : source_color, filter_linear_mipmap, repeat_enable;
uniform sampler2D tex_nor : hint_normal, filter_linear_mipmap, repeat_enable;
uniform sampler2D tex_rough : filter_linear_mipmap, repeat_enable;
uniform bool has_diff = false;
uniform bool has_nor = false;
uniform bool has_rough = false;
uniform float road_width = 16.0;

varying vec3 v_wp;

void vertex() {
	v_wp = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	vec2 uv = v_wp.xz * 0.24;
	vec3 asp = has_diff ? texture(tex_diff, uv).rgb * 0.62 : vec3(0.08, 0.085, 0.095);
	float r = has_rough ? texture(tex_rough, uv).r * 0.72 : 0.42;
	if (has_nor) {
		NORMAL_MAP = texture(tex_nor, uv).rgb;
		NORMAL_MAP_DEPTH = 0.85;
	}

	// Subtle coastal evening dampness/sheen along tire tracks
	float tire_track = exp(-pow(abs(abs(v_wp.x) - 3.6) / 1.4, 2.0));
	r = mix(r, 0.16, tire_track * 0.55);

	float ax = abs(v_wp.x);
	// Double yellow center divider
	float dbl_y = step(0.11, ax) * (1.0 - step(0.25, ax));
	// Dashed white lane dividers at x = +/- 3.9m
	float dash = step(0.45, fract(v_wp.z * 0.11));
	float lane_w = step(3.82, ax) * (1.0 - step(3.98, ax)) * dash;
	// Solid white outer shoulder lines at x = +/- 7.25m
	float edge_w = step(7.16, ax) * (1.0 - step(7.34, ax));
	// Pedestrian crosswalk zebra stripes every 64m
	float cw_z = step(0.91, fract((v_wp.z + 18.0) / 64.0));
	float cw_bar = step(0.38, fract(v_wp.x * 0.75)) * (1.0 - step(7.0, ax));
	float crosswalk = cw_z * cw_bar;

	vec3 col = asp;
	col = mix(col, vec3(0.92, 0.72, 0.16), dbl_y * 0.90);
	col = mix(col, vec3(0.90, 0.90, 0.88), clamp(lane_w + edge_w + crosswalk, 0.0, 1.0) * 0.86);

	ALBEDO = col;
	ROUGHNESS = clamp(r, 0.14, 0.85);
	SPECULAR = 0.65;
}
"""
	var mat := ShaderMaterial.new()
	mat.shader = sh
	if diff_tex:
		mat.set_shader_parameter("tex_diff", diff_tex)
		mat.set_shader_parameter("has_diff", true)
	if nor_tex:
		mat.set_shader_parameter("tex_nor", nor_tex)
		mat.set_shader_parameter("has_nor", true)
	if rough_tex:
		mat.set_shader_parameter("tex_rough", rough_tex)
		mat.set_shader_parameter("has_rough", true)
	return mat

static func apply_glossy_car_materials(car_root: Node3D, paint_color: Color = Color(0.78, 0.14, 0.10)) -> void:
	var body_mat := StandardMaterial3D.new()
	body_mat.albedo_color = paint_color
	body_mat.metallic = 0.74
	body_mat.roughness = 0.16
	body_mat.clearcoat_enabled = true
	body_mat.clearcoat = 1.0
	body_mat.clearcoat_roughness = 0.08

	var glass_mat := StandardMaterial3D.new()
	glass_mat.albedo_color = Color(0.06, 0.09, 0.13)
	glass_mat.metallic = 0.35
	glass_mat.roughness = 0.06
	glass_mat.clearcoat_enabled = true
	glass_mat.clearcoat = 1.0

	var tire_mat := StandardMaterial3D.new()
	tire_mat.albedo_color = Color(0.06, 0.06, 0.07)
	tire_mat.roughness = 0.82

	var chrome_mat := StandardMaterial3D.new()
	chrome_mat.albedo_color = Color(0.88, 0.90, 0.92)
	chrome_mat.metallic = 0.95
	chrome_mat.roughness = 0.14

	var queue: Array[Node] = [car_root]
	while not queue.is_empty():
		var n: Node = queue.pop_back()
		for c in n.get_children():
			queue.append(c)
		if n is MeshInstance3D:
			var mi := n as MeshInstance3D
			if mi.mesh != null:
				for si in range(mi.mesh.get_surface_count()):
					var orig := mi.mesh.surface_get_material(si)
					if orig is StandardMaterial3D:
						var dup := (orig as StandardMaterial3D).duplicate() as StandardMaterial3D
						var lum := dup.albedo_color.r * 0.3 + dup.albedo_color.g * 0.59 + dup.albedo_color.b * 0.11
						if lum > 0.22 and dup.albedo_color.s > 0.20:
							dup.albedo_color = paint_color
							dup.metallic = 0.72
							dup.roughness = 0.16
							dup.clearcoat_enabled = true
							dup.clearcoat = 1.0
							dup.clearcoat_roughness = 0.08
						elif lum < 0.14:
							dup.roughness = 0.78
						else:
							dup.metallic = 0.55
							dup.roughness = 0.12
							dup.clearcoat_enabled = true
						mi.set_surface_override_material(si, dup)

static func build_art_deco_hotel(parent: Node3D, pos: Vector3, width: float, depth: float, floors: int, wall_col: Color, accent_col: Color, seed_val: int) -> Node3D:
	var b := Node3D.new()
	b.name = "ArtDecoBuilding_%d" % seed_val
	b.position = pos
	parent.add_child(b)

	var floor_h := 3.6
	var total_h := float(floors) * floor_h

	var mat_wall := StandardMaterial3D.new()
	mat_wall.albedo_color = wall_col
	mat_wall.roughness = 0.78

	var mat_trim := StandardMaterial3D.new()
	mat_trim.albedo_color = Color(0.92, 0.90, 0.85)
	mat_trim.roughness = 0.65

	var mat_glass := StandardMaterial3D.new()
	mat_glass.albedo_color = Color(0.14, 0.22, 0.30)
	mat_glass.metallic = 0.45
	mat_glass.roughness = 0.08

	var mat_lit := StandardMaterial3D.new()
	mat_lit.albedo_color = Color(1.0, 0.82, 0.52)
	mat_lit.emission_enabled = true
	mat_lit.emission = Color(1.0, 0.72, 0.36)
	mat_lit.emission_energy_multiplier = 0.65

	var mat_neon := StandardMaterial3D.new()
	mat_neon.albedo_color = accent_col
	mat_neon.emission_enabled = true
	mat_neon.emission = accent_col
	mat_neon.emission_energy_multiplier = 1.35

	var mat_awning := StandardMaterial3D.new()
	mat_awning.albedo_color = accent_col.darkened(0.18)
	mat_awning.roughness = 0.84

	var mat_rail := StandardMaterial3D.new()
	mat_rail.albedo_color = Color(0.18, 0.20, 0.23)
	mat_rail.metallic = 0.75
	mat_rail.roughness = 0.32

	# Main architectural body
	_box(b, Vector3(width, total_h, depth), Vector3(0, total_h * 0.5, 0), mat_wall, true)

	# Ground-floor glowing retail storefront facing +X (toward Ocean Boulevard!)
	var face_x := width * 0.5 + 0.08
	_box(b, Vector3(0.18, 2.8, depth * 0.78), Vector3(face_x, 1.8, 0.0), mat_lit, false)
	# Storefront mullions
	for mz in [-depth * 0.26, 0.0, depth * 0.26]:
		_box(b, Vector3(0.26, 3.0, 0.22), Vector3(face_x + 0.04, 1.8, mz), mat_rail, false)
	# Slanted cafe/shop awning over sidewalk!
	var awn := _box(b, Vector3(2.2, 0.16, depth * 0.86), Vector3(face_x + 0.95, 3.45, 0.0), mat_awning, false)
	awn.rotation.z = -0.26

	# Upper floors: recessed glass windows + protruding concrete balconies with railings + horizontal Art-Deco stringcourses!
	var cols := clampi(int(depth / 3.4), 2, 5)
	for fl in range(1, floors):
		var fy := float(fl) * floor_h
		# Concrete floor slab cornice ledge
		_box(b, Vector3(width + 0.5, 0.32, depth + 0.5), Vector3(0, fy, 0), mat_trim, false)
		for ci in range(cols):
			var cz := -depth * 0.36 + (float(ci) / maxf(1.0, float(cols - 1))) * (depth * 0.72)
			var is_lit := ((fl * 7 + ci * 13 + seed_val) % 3 == 0)
			# Recessed window
			_box(b, Vector3(0.18, 2.1, 2.1), Vector3(face_x, fy + 1.8, cz), mat_lit if is_lit else mat_glass, false)
			# Protruding balcony slab + iron railing on alternating bays
			if (fl + ci) % 2 == 0:
				_box(b, Vector3(1.35, 0.22, 2.45), Vector3(face_x + 0.65, fy + 0.15, cz), mat_trim, false)
				_box(b, Vector3(0.08, 0.95, 2.45), Vector3(face_x + 1.28, fy + 0.72, cz), mat_rail, false)
				_box(b, Vector3(1.32, 0.95, 0.08), Vector3(face_x + 0.65, fy + 0.72, cz - 1.2), mat_rail, false)
				_box(b, Vector3(1.32, 0.95, 0.08), Vector3(face_x + 0.65, fy + 0.72, cz + 1.2), mat_rail, false)

	# Rooftop Art-Deco stepped parapet, glowing neon roofline accent, and penthouse/AC units
	_box(b, Vector3(width + 0.4, 1.1, depth + 0.4), Vector3(0, total_h + 0.55, 0), mat_trim, false)
	_box(b, Vector3(0.16, 0.26, depth * 0.92), Vector3(face_x + 0.22, total_h + 0.85, 0), mat_neon, false)
	_box(b, Vector3(width * 0.48, 2.8, depth * 0.45), Vector3(-width * 0.1, total_h + 2.1, 0), mat_wall, false)
	return b

static func build_pedestrian(parent: Node3D, pos: Vector3, yaw: float, shirt_col: Color, pants_col: Color) -> Node3D:
	var p := Node3D.new()
	p.position = pos; p.rotation.y = yaw
	parent.add_child(p)
	var m_skin := StandardMaterial3D.new(); m_skin.albedo_color = Color(0.76, 0.58, 0.44); m_skin.roughness = 0.7
	var m_shirt := StandardMaterial3D.new(); m_shirt.albedo_color = shirt_col; m_shirt.roughness = 0.8
	var m_pants := StandardMaterial3D.new(); m_pants.albedo_color = pants_col; m_pants.roughness = 0.85
	var head := MeshInstance3D.new(); var hs := SphereMesh.new(); hs.radius = 0.13; hs.height = 0.26
	head.mesh = hs; head.material_override = m_skin; head.position = Vector3(0, 1.58, 0); p.add_child(head)
	_box(p, Vector3(0.38, 0.54, 0.22), Vector3(0, 1.16, 0), m_shirt, false)
	_box(p, Vector3(0.15, 0.74, 0.16), Vector3(-0.10, 0.46, 0.04), m_pants, false)
	_box(p, Vector3(0.15, 0.74, 0.16), Vector3( 0.10, 0.46, -0.04), m_pants, false)
	return p

static func build_boardwalk_bench(parent: Node3D, pos: Vector3, yaw: float) -> Node3D:
	var bn := Node3D.new()
	bn.position = pos; bn.rotation.y = yaw
	parent.add_child(bn)
	var wood := StandardMaterial3D.new(); wood.albedo_color = Color(0.34, 0.21, 0.11); wood.roughness = 0.82
	var iron := StandardMaterial3D.new(); iron.albedo_color = Color(0.12, 0.13, 0.15); iron.metallic = 0.8; iron.roughness = 0.35
	_box(bn, Vector3(1.8, 0.08, 0.52), Vector3(0, 0.46, 0), wood, false)
	_box(bn, Vector3(1.8, 0.46, 0.08), Vector3(0, 0.76, -0.22), wood, false)
	for sx in [-0.75, 0.75]:
		_box(bn, Vector3(0.08, 0.46, 0.48), Vector3(sx, 0.23, 0), iron, false)
	return bn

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
