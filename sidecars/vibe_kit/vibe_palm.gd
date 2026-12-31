class_name VibePalm
extends RefCounted

# Studio-Grade Tropical Coconut Palm Builder (Vibe 0.1.5)
# Features:
# - Curved, organically ring-segmented trunk with root flare (no straight cylinders!)
# - Real Poly Haven CC0 palm_tree_bark PBR textures (diffuse + normal + roughness)
# - 14 drooping arched 3D alpha-card fronds with custom GPU vertex wind-sway shader
# - Textured coconut cluster beneath the crown
# - Varied lean, height, twist, and deep ground rooting (zero floating trees!)

const FROND_SHADER_CODE := """
shader_type spatial;
render_mode cull_disabled, depth_draw_opaque, diffuse_burley, specular_schlick_ggx;

uniform sampler2D frond_tex : source_color, filter_linear_mipmap;
uniform float wind_strength : hint_range(0.0, 0.5) = 0.14;
uniform float wind_speed : hint_range(0.1, 4.0) = 1.45;
uniform float phase_offset = 0.0;

void vertex() {
	float tip = clamp(1.0 - UV.y, 0.0, 1.0);
	float sway = sin(TIME * wind_speed + phase_offset + VERTEX.x * 0.7) * wind_strength * tip * tip;
	float flutter = cos(TIME * (wind_speed * 2.1) + phase_offset + UV.x * 6.0) * (wind_strength * 0.25) * tip;
	VERTEX.x += sway;
	VERTEX.y += flutter * 0.6;
	VERTEX.z += sway * 0.5;
}

void fragment() {
	vec4 c = texture(frond_tex, UV);
	if (c.a < 0.42) {
		discard;
	}
	ALBEDO = c.rgb * vec3(1.04, 1.06, 0.96);
	ROUGHNESS = 0.58;
	SPECULAR = 0.22;
	BACKLIGHT = vec3(0.24, 0.34, 0.10);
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
	seed_val: int = 1
) -> Node3D:
	var root := Node3D.new()
	root.name = "CoconutPalm_%d" % seed_val
	# Sink 0.55m into terrain so no palm ever floats on sloped sand!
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

	# Compute crown top transform (end of curve)
	var top_pos := _trunk_point(1.0, height + 0.55, lean_amount)
	var prev_pos := _trunk_point(0.92, height + 0.55, lean_amount)
	var up_dir := (top_pos - prev_pos).normalized()

	var crown := Node3D.new()
	crown.name = "Crown"
	crown.position = top_pos
	# Tilt crown slightly along trunk tangent
	crown.rotation.z = -atan2(up_dir.x, max(0.2, up_dir.y)) * 0.45
	root.add_child(crown)

	# 2. Coconuts nestled beneath the crown
	var mat_coco := StandardMaterial3D.new()
	mat_coco.albedo_color = Color(0.28, 0.21, 0.11)
	mat_coco.roughness = 0.84
	var coco_mesh := SphereMesh.new()
	coco_mesh.radius = 0.16
	coco_mesh.height = 0.36
	coco_mesh.radial_segments = 10
	coco_mesh.rings = 6
	for ci in range(6):
		var a := float(ci) * TAU / 6.0 + float(seed_val) * 0.7
		var cm := MeshInstance3D.new()
		cm.mesh = coco_mesh
		cm.material_override = mat_coco
		cm.position = Vector3(cos(a) * 0.26, -0.22 - float(ci % 2) * 0.10, sin(a) * 0.26)
		cm.rotation = Vector3(0.35 * sin(a), a, -0.35 * cos(a))
		crown.add_child(cm)

	# 3. 14 Arched, drooping alpha-card fronds in 2 natural tiers with GPU wind sway
	var sh := Shader.new()
	sh.code = FROND_SHADER_CODE
	var frond_mat := ShaderMaterial.new()
	frond_mat.shader = sh
	frond_mat.set_shader_parameter("frond_tex", frond_tex)
	frond_mat.set_shader_parameter("wind_strength", 0.13)
	frond_mat.set_shader_parameter("wind_speed", 1.35 + float(seed_val % 5) * 0.12)
	frond_mat.set_shader_parameter("phase_offset", float(seed_val) * 1.7)

	# Lower drooping tier (8 long fronds) + Upper arching tier (6 shorter fronds)
	var frond_mesh_lower := _build_frond_ribbon_mesh(3.55, 1.38, 1.35, 0.42)
	var frond_mesh_upper := _build_frond_ribbon_mesh(2.75, 1.15, 0.82, 0.72)

	for fi in range(8):
		var ang := float(fi) * TAU / 8.0 + float(seed_val) * 0.31
		var f := MeshInstance3D.new()
		f.mesh = frond_mesh_lower
		f.material_override = frond_mat
		f.rotation = Vector3(0.14 + float(fi % 3) * 0.06, ang, float((fi + seed_val) % 3 - 1) * 0.08)
		f.position = Vector3(0.0, -0.05, 0.0)
		crown.add_child(f)

	for fi in range(6):
		var ang := float(fi) * TAU / 6.0 + 0.52 + float(seed_val) * 0.47
		var f := MeshInstance3D.new()
		f.mesh = frond_mesh_upper
		f.material_override = frond_mat
		f.rotation = Vector3(-0.34 + float(fi % 2) * 0.10, ang, float((fi + seed_val) % 3 - 1) * 0.07)
		f.position = Vector3(0.0, 0.14, 0.0)
		crown.add_child(f)

	return root

static func _trunk_point(t: float, total_h: float, lean: float) -> Vector3:
	# Graceful S-bend tropical coconut palm silhouette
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
		# Root flare at base, slim taper toward crown, organic leaf-scar ring ridges!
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
	var steps := 10
	var rows := []
	for i in range(steps + 1):
		var t := float(i) / float(steps)  # 0 at crown -> 1 at frond tip
		var z := t * length
		var y := rise * sin(t * PI * 0.85) - droop * (t * t)
		var half_w := width * 0.5
		# V-fold across frond width so leaflets angle downward naturally instead of flat plane!
		var v_drop := 0.16 * sin(t * PI)
		var v_left := Vector3(-half_w, y - v_drop, z)
		var v_mid := Vector3(0.0, y + 0.04, z)
		var v_right := Vector3(half_w, y - v_drop, z)
		var uv_y := 1.0 - t  # base of PNG is bottom (UV.y = 1), tip is top (UV.y = 0)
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
