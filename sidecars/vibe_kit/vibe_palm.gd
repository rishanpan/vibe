class_name VibePalm
extends RefCounted

# Realistic Tropical Coconut Palm Builder (Vibe 0.1.6)
# - Curved, organically ring-segmented trunk with root flare & Poly Haven palm_tree_bark PBR
# - Realistic desaturated yellow-green drooping coconut fronds (14 live in 2 tiers)
# - 3 sun-dried dead golden-brown fronds hanging steeply below the live crown
# - Textured coconut cluster beneath the crown + GPU vertex wind-sway + sunlit translucency

const FROND_SHADER_CODE := """
shader_type spatial;
render_mode cull_disabled, depth_draw_opaque, diffuse_burley, specular_schlick_ggx;

uniform sampler2D frond_tex : source_color, filter_linear_mipmap;
uniform float wind_strength : hint_range(0.0, 0.5) = 0.13;
uniform float wind_speed : hint_range(0.1, 4.0) = 1.35;
uniform float phase_offset = 0.0;
uniform vec3 tint_color : source_color = vec3(1.0, 1.0, 1.0);
uniform vec3 backlight_col : source_color = vec3(0.32, 0.34, 0.14);

void vertex() {
	float tip = clamp(1.0 - UV.y, 0.0, 1.0);
	float sway = sin(TIME * wind_speed + phase_offset + VERTEX.x * 0.65) * wind_strength * tip * tip;
	float flutter = cos(TIME * (wind_speed * 2.0) + phase_offset + UV.x * 5.5) * (wind_strength * 0.22) * tip;
	VERTEX.x += sway;
	VERTEX.y += flutter * 0.55;
	VERTEX.z += sway * 0.45;
}

void fragment() {
	vec4 c = texture(frond_tex, UV);
	if (c.a < 0.40) {
		discard;
	}
	ALBEDO = c.rgb * tint_color;
	ROUGHNESS = 0.66;
	SPECULAR = 0.20;
	BACKLIGHT = backlight_col * 0.26;
	AO = mix(0.68, 1.0, clamp(1.0 - UV.y, 0.0, 1.0));
}
"""

static func build_palm(
	parent: Node3D,
	pos: Vector3,
	height: float,
	lean_amount: float,
	lean_angle: float,
	bark_mat: Material,
	frond_tex: Texture2D,
	seed_val: int = 1,
	dead_frond_tex: Texture2D = null
) -> Node3D:
	var root := Node3D.new()
	root.name = "CoconutPalm_%d" % seed_val
	root.position = pos - Vector3(0.0, 0.55, 0.0)
	root.rotation.y = lean_angle
	parent.add_child(root)

	# 1. Curved, organically ring-segmented trunk with root flare
	var trunk_mesh := _build_curved_trunk_mesh(height + 0.55, lean_amount, seed_val)
	var trunk_inst := MeshInstance3D.new()
	trunk_inst.name = "Trunk"
	trunk_inst.mesh = trunk_mesh
	trunk_inst.material_override = bark_mat
	trunk_inst.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
	root.add_child(trunk_inst)

	var top_pos := _trunk_point(1.0, height + 0.55, lean_amount)
	var prev_pos := _trunk_point(0.92, height + 0.55, lean_amount)
	var up_dir := (top_pos - prev_pos).normalized()

	var crown := Node3D.new()
	crown.name = "Crown"
	crown.position = top_pos
	crown.rotation.z = -atan2(up_dir.x, max(0.2, up_dir.y)) * 0.42
	root.add_child(crown)

	# 2. Coconuts nestled beneath the crown
	var mat_coco := StandardMaterial3D.new()
	mat_coco.albedo_color = Color(0.32, 0.24, 0.13)
	mat_coco.roughness = 0.84
	var coco_mesh := SphereMesh.new()
	coco_mesh.radius = 0.155
	coco_mesh.height = 0.35
	coco_mesh.radial_segments = 10
	coco_mesh.rings = 6
	for ci in range(6):
		var a := float(ci) * TAU / 6.0 + float(seed_val) * 0.7
		var cm := MeshInstance3D.new()
		cm.mesh = coco_mesh
		cm.material_override = mat_coco
		cm.position = Vector3(cos(a) * 0.25, -0.24 - float(ci % 2) * 0.10, sin(a) * 0.25)
		cm.rotation = Vector3(0.35 * sin(a), a, -0.35 * cos(a))
		crown.add_child(cm)

	# 3. Live desaturated olive/yellow-green drooping fronds (2 tiers)
	var sh := Shader.new()
	sh.code = FROND_SHADER_CODE
	var frond_mat := ShaderMaterial.new()
	frond_mat.shader = sh
	frond_mat.set_shader_parameter("frond_tex", frond_tex)
	frond_mat.set_shader_parameter("wind_strength", 0.13)
	frond_mat.set_shader_parameter("wind_speed", 1.30 + float(seed_val % 5) * 0.11)
	frond_mat.set_shader_parameter("phase_offset", float(seed_val) * 1.7)
	frond_mat.set_shader_parameter("tint_color", Color(0.84, 0.84, 0.72))
	frond_mat.set_shader_parameter("backlight_col", Color(0.16, 0.18, 0.07))

	# Graceful long drooping arcs (authentic coconut palm silhouette!)
	var frond_mesh_lower := _build_frond_ribbon_mesh(4.15, 1.42, 2.05, 0.58)
	var frond_mesh_upper := _build_frond_ribbon_mesh(3.25, 1.22, 1.22, 0.92)

	for fi in range(8):
		var ang := float(fi) * TAU / 8.0 + float(seed_val) * 0.31
		var f := MeshInstance3D.new()
		f.mesh = frond_mesh_lower
		f.material_override = frond_mat
		f.rotation = Vector3(0.18 + float(fi % 3) * 0.08, ang, float((fi + seed_val) % 3 - 1) * 0.09)
		f.position = Vector3(0.0, -0.06, 0.0)
		crown.add_child(f)

	for fi in range(6):
		var ang := float(fi) * TAU / 6.0 + 0.52 + float(seed_val) * 0.47
		var f := MeshInstance3D.new()
		f.mesh = frond_mesh_upper
		f.material_override = frond_mat
		f.rotation = Vector3(-0.28 + float(fi % 2) * 0.10, ang, float((fi + seed_val) % 3 - 1) * 0.07)
		f.position = Vector3(0.0, 0.16, 0.0)
		crown.add_child(f)

	# 4. 3 Dead sun-dried brown fronds drooping steeply below the live crown!
	var dead_mat := ShaderMaterial.new()
	dead_mat.shader = sh
	dead_mat.set_shader_parameter("frond_tex", dead_frond_tex if dead_frond_tex != null else frond_tex)
	dead_mat.set_shader_parameter("wind_strength", 0.09)
	dead_mat.set_shader_parameter("wind_speed", 1.15)
	dead_mat.set_shader_parameter("phase_offset", float(seed_val) * 2.3)
	dead_mat.set_shader_parameter("tint_color", Vector3(1.0, 0.96, 0.88) if dead_frond_tex != null else Vector3(0.86, 0.66, 0.42))
	dead_mat.set_shader_parameter("backlight_col", Vector3(0.22, 0.16, 0.07))

	var frond_mesh_dead := _build_frond_ribbon_mesh(3.40, 1.24, 2.75, 0.18)
	for di in range(3):
		var dang := float(di) * TAU / 3.0 + float(seed_val) * 1.13
		var df := MeshInstance3D.new()
		df.mesh = frond_mesh_dead
		df.material_override = dead_mat
		df.rotation = Vector3(0.46 + float(di % 2) * 0.14, dang, float(di - 1) * 0.12)
		df.position = Vector3(0.0, -0.26, 0.0)
		crown.add_child(df)

	return root

static func _trunk_point(t: float, total_h: float, lean: float) -> Vector3:
	var x := lean * sin(t * PI * 0.72) + lean * 0.22 * (t * t)
	var y := total_h * t
	var z := lean * 0.14 * sin(t * PI)
	return Vector3(x, y, z)

static func _build_curved_trunk_mesh(total_h: float, lean: float, seed_val: int) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var rings := 26
	var segs := 12
	var pts := []
	for r in range(rings + 1):
		var t := float(r) / float(rings)
		var center := _trunk_point(t, total_h, lean)
		var base_rad := lerpf(0.32, 0.145, pow(t, 0.65))
		if t < 0.12:
			base_rad += (0.12 - t) * 1.15
		var ring_ridge := 1.0 + 0.055 * sin(t * 78.0 + float(seed_val))
		var rad := base_rad * ring_ridge
		var ring_verts := []
		for s in range(segs + 1):
			var u := float(s) / float(segs)
			var ang := u * TAU
			var v := center + Vector3(cos(ang) * rad, 0.0, sin(ang) * rad)
			ring_verts.append([v, Vector2(u * 2.0, t * total_h * 0.75)])
		pts.append(ring_verts)

	for r in range(rings):
		for s in range(segs):
			var a = pts[r][s]
			var b = pts[r][s + 1]
			var c = pts[r + 1][s + 1]
			var d = pts[r + 1][s]
			st.set_uv(a[1]); st.add_vertex(a[0])
			st.set_uv(c[1]); st.add_vertex(c[0])
			st.set_uv(b[1]); st.add_vertex(b[0])
			st.set_uv(a[1]); st.add_vertex(a[0])
			st.set_uv(d[1]); st.add_vertex(d[0])
			st.set_uv(c[1]); st.add_vertex(c[0])

	st.generate_normals()
	st.generate_tangents()
	return st.commit()

static func _build_frond_ribbon_mesh(length: float, width: float, droop: float, rise: float) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var steps := 12
	var rows := []
	for i in range(steps + 1):
		var t := float(i) / float(steps)
		var z := t * length
		var y := rise * sin(t * PI * 0.80) - droop * pow(t, 1.85)
		var half_w := width * 0.5
		var v_drop := 0.22 * sin(t * PI)
		var v_left := Vector3(-half_w, y - v_drop, z)
		var v_mid := Vector3(0.0, y + 0.04, z)
		var v_right := Vector3(half_w, y - v_drop, z)
		var uv_y := 1.0 - t
		rows.append([
			[v_left, Vector2(0.0, uv_y)],
			[v_mid, Vector2(0.5, uv_y)],
			[v_right, Vector2(1.0, uv_y)],
		])

	for i in range(steps):
		for col in range(2):
			var a = rows[i][col]
			var b = rows[i][col + 1]
			var c = rows[i + 1][col + 1]
			var d = rows[i + 1][col]
			st.set_uv(a[1]); st.add_vertex(a[0])
			st.set_uv(c[1]); st.add_vertex(c[0])
			st.set_uv(b[1]); st.add_vertex(b[0])
			st.set_uv(a[1]); st.add_vertex(a[0])
			st.set_uv(d[1]); st.add_vertex(d[0])
			st.set_uv(c[1]); st.add_vertex(c[0])

	st.generate_normals()
	return st.commit()
