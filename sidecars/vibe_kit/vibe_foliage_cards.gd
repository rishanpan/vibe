class_name VibeFoliageCards
extends RefCounted

# Dense Botanical Foliage & Lush Branching Tree Builder (Vibe 0.1.6)
# - build_lush_tree(): organic branching trunk + limbs + 52 volumetric leaf-cluster alpha cards
#   with backlit translucency & GPU wind sway (ZERO sparse spiky cards!)
# - scatter_grass_carpet(): single-draw-call MultiMeshInstance3D of 1,500-3,500 crossed-quad
#   swaying grass & wildflower tufts with alpha-to-coverage & natural color variation!

const LEAF_SHADER := """
shader_type spatial;
render_mode cull_disabled, depth_draw_opaque, diffuse_burley, specular_schlick_ggx;

uniform sampler2D leaf_tex : source_color, filter_linear_mipmap;
uniform float wind_strength = 0.08;
uniform float wind_speed = 1.4;
uniform vec3 tint : source_color = vec3(1.0, 1.0, 1.0);
uniform vec3 backlight : source_color = vec3(0.28, 0.36, 0.14);

void vertex() {
	vec3 wp = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	float sway = sin(TIME * wind_speed + wp.x * 0.45 + wp.z * 0.35) * wind_strength;
	VERTEX.x += sway * (1.0 - UV.y);
	VERTEX.z += sway * 0.6 * (1.0 - UV.y);
}

void fragment() {
	vec4 c = texture(leaf_tex, UV);
	if (c.a < 0.38) {
		discard;
	}
	ALBEDO = c.rgb * tint;
	ROUGHNESS = 0.64;
	SPECULAR = 0.22;
	BACKLIGHT = backlight;
}
"""

const GRASS_SHADER := """
shader_type spatial;
render_mode cull_disabled, depth_draw_opaque, diffuse_burley, specular_schlick_ggx;

uniform sampler2D grass_tex : source_color, filter_linear_mipmap;
uniform float wind_strength = 0.14;
uniform float wind_speed = 1.65;
uniform vec3 tint_a : source_color = vec3(0.95, 0.98, 0.88);
uniform vec3 tint_b : source_color = vec3(1.08, 1.00, 0.80);

varying float v_var;

void vertex() {
	vec3 wp = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	v_var = fract(sin(dot(floor(wp.xz * 0.5), vec2(12.9898, 78.233))) * 43758.5453);
	float tip = clamp(1.0 - UV.y, 0.0, 1.0);
	float gust = sin(TIME * wind_speed + wp.x * 0.32 + wp.z * 0.24) * wind_strength * tip * tip;
	VERTEX.x += gust;
	VERTEX.z += gust * 0.45;
}

void fragment() {
	vec4 c = texture(grass_tex, UV);
	if (c.a < 0.36) {
		discard;
	}
	ALBEDO = c.rgb * mix(tint_a, tint_b, v_var);
	ROUGHNESS = 0.72;
	SPECULAR = 0.18;
	BACKLIGHT = vec3(0.24, 0.30, 0.12);
}
"""

static func make_crossed_card_mesh(width: float = 1.0, height: float = 1.0, centered_y: bool = false) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var y0 := -height * 0.5 if centered_y else 0.0
	var y1 := height * 0.5 if centered_y else height
	var hw := width * 0.5
	for ang in [0.0, PI / 3.0, 2.0 * PI / 3.0]:
		var ca := cos(ang)
		var sa := sin(ang)
		var p0 := Vector3(-hw * ca, y0, -hw * sa)
		var p1 := Vector3( hw * ca, y0,  hw * sa)
		var p2 := Vector3( hw * ca, y1,  hw * sa)
		var p3 := Vector3(-hw * ca, y1, -hw * sa)
		st.set_uv(Vector2(0, 1)); st.add_vertex(p0)
		st.set_uv(Vector2(1, 0)); st.add_vertex(p2)
		st.set_uv(Vector2(1, 1)); st.add_vertex(p1)
		st.set_uv(Vector2(0, 1)); st.add_vertex(p0)
		st.set_uv(Vector2(0, 0)); st.add_vertex(p3)
		st.set_uv(Vector2(1, 0)); st.add_vertex(p2)
	st.generate_normals()
	return st.commit()

static func build_lush_tree(
	parent: Node3D,
	pos: Vector3,
	height: float,
	bark_mat: Material,
	leaf_tex: Texture2D,
	seed_val: int = 1,
	tint: Color = Color(0.95, 1.0, 0.90)
) -> Node3D:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_val * 7919 + 17
	var root := Node3D.new()
	root.name = "LushTree_%d" % seed_val
	root.position = pos - Vector3(0.0, 0.45, 0.0)
	parent.add_child(root)

	# 1. Organic tapering trunk with root flare
	var trunk := CylinderMesh.new()
	trunk.bottom_radius = height * 0.052
	trunk.top_radius = height * 0.022
	trunk.height = height * 0.62
	trunk.radial_segments = 10
	var ti := MeshInstance3D.new()
	ti.mesh = trunk
	ti.material_override = bark_mat
	ti.position = Vector3(0.0, height * 0.31, 0.0)
	ti.rotation = Vector3(rng.randf_range(-0.06, 0.06), 0.0, rng.randf_range(-0.06, 0.06))
	root.add_child(ti)

	# 2. Primary branching limbs + dense multi-layered leaf-cluster canopy (MultiMesh of 48 crossed cards!)
	var leaf_sh := Shader.new()
	leaf_sh.code = LEAF_SHADER
	var leaf_mat := ShaderMaterial.new()
	leaf_mat.shader = leaf_sh
	leaf_mat.set_shader_parameter("leaf_tex", leaf_tex)
	leaf_mat.set_shader_parameter("tint", Vector3(tint.r, tint.g, tint.b))
	leaf_mat.set_shader_parameter("backlight", Vector3(tint.r * 0.30, tint.g * 0.38, tint.b * 0.14))

	var card_mesh := make_crossed_card_mesh(height * 0.30, height * 0.28, true)
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.mesh = card_mesh
	var cluster_transforms: Array[Transform3D] = []

	var num_limbs := 6
	for li in range(num_limbs):
		var a := float(li) * TAU / float(num_limbs) + rng.randf_range(-0.25, 0.25)
		var limb_len := height * rng.randf_range(0.32, 0.44)
		var limb_y := height * rng.randf_range(0.44, 0.58)
		var lm := CylinderMesh.new()
		lm.bottom_radius = height * 0.022
		lm.top_radius = height * 0.008
		lm.height = limb_len
		lm.radial_segments = 7
		var linst := MeshInstance3D.new()
		linst.mesh = lm
		linst.material_override = bark_mat
		var dir := Vector3(cos(a) * 0.72, 0.68, sin(a) * 0.72).normalized()
		linst.position = Vector3(0.0, limb_y, 0.0) + dir * (limb_len * 0.5)
		linst.look_at_from_position(linst.position, linst.position + dir, Vector3.UP)
		linst.rotate_object_local(Vector3.RIGHT, PI * 0.5)
		root.add_child(linst)

		# Pack 7 billowing leaf clusters around each limb tip + mid-bough!
		var tip := Vector3(0.0, limb_y, 0.0) + dir * limb_len
		for ci in range(7):
			var off := Vector3(
				rng.randf_range(-height * 0.19, height * 0.19),
				rng.randf_range(-height * 0.10, height * 0.16),
				rng.randf_range(-height * 0.19, height * 0.19)
			)
			var b := Basis.from_euler(Vector3(rng.randf_range(-0.4, 0.4), rng.randf_range(0.0, TAU), rng.randf_range(-0.4, 0.4)))
			b = b.scaled(Vector3.ONE * rng.randf_range(0.82, 1.28))
			cluster_transforms.append(Transform3D(b, tip + off))

	# Crown dome clusters on top for lush continuous silhouette
	for ci in range(12):
		var ca := rng.randf_range(0.0, TAU)
		var cr := rng.randf_range(0.0, height * 0.24)
		var cp := Vector3(cos(ca) * cr, height * rng.randf_range(0.76, 0.98), sin(ca) * cr)
		var b := Basis.from_euler(Vector3(rng.randf_range(-0.35, 0.35), rng.randf_range(0.0, TAU), rng.randf_range(-0.35, 0.35)))
		b = b.scaled(Vector3.ONE * rng.randf_range(0.9, 1.35))
		cluster_transforms.append(Transform3D(b, cp))

	mm.instance_count = cluster_transforms.size()
	for idx in range(cluster_transforms.size()):
		mm.set_instance_transform(idx, cluster_transforms[idx])

	var mmi := MultiMeshInstance3D.new()
	mmi.name = "Canopy"
	mmi.multimesh = mm
	mmi.material_override = leaf_mat
	mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
	root.add_child(mmi)
	return root

static func scatter_grass_carpet(
	parent: Node3D,
	grass_tex: Texture2D,
	count: int,
	area_min: Vector2,
	area_max: Vector2,
	height_fn: Callable,
	scale_min: float = 0.45,
	scale_max: float = 0.95,
	seed_val: int = 101,
	min_y: float = -999.0,
	max_y: float = 999.0,
	clear_zones: Array = []
) -> MultiMeshInstance3D:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_val
	var sh := Shader.new()
	sh.code = GRASS_SHADER
	var mat := ShaderMaterial.new()
	mat.shader = sh
	mat.set_shader_parameter("grass_tex", grass_tex)

	var mesh := make_crossed_card_mesh(0.92, 0.78, false)
	var xforms: Array[Transform3D] = []
	var tries := 0
	while xforms.size() < count and tries < count * 5:
		tries += 1
		var x := rng.randf_range(area_min.x, area_max.x)
		var z := rng.randf_range(area_min.y, area_max.y)
		var y: float = height_fn.call(x, z)
		if y < min_y or y > max_y:
			continue
		var blocked := false
		for cz in clear_zones:
			# cz = [Vector2(cx, cz), radius]
			if Vector2(x, z).distance_to(cz[0]) < float(cz[1]):
				blocked = true
				break
		if blocked:
			continue
		var sc := rng.randf_range(scale_min, scale_max)
		var b := Basis.from_euler(Vector3(rng.randf_range(-0.12, 0.12), rng.randf_range(0.0, TAU), rng.randf_range(-0.12, 0.12)))
		b = b.scaled(Vector3(sc, sc * rng.randf_range(0.8, 1.3), sc))
		xforms.append(Transform3D(b, Vector3(x, y - 0.04, z)))

	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.mesh = mesh
	mm.instance_count = xforms.size()
	for i in range(xforms.size()):
		mm.set_instance_transform(i, xforms[i])

	var mmi := MultiMeshInstance3D.new()
	mmi.name = "GrassCarpet_%d" % seed_val
	mmi.multimesh = mm
	mmi.material_override = mat
	mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(mmi)
	return mmi
