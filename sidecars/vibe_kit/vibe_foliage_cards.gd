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
uniform float wind_strength = 0.06;
uniform float wind_speed = 1.35;
uniform vec3 tint : source_color = vec3(0.84, 0.86, 0.76);
uniform vec3 backlight : source_color = vec3(0.18, 0.22, 0.09);

varying float v_var;
varying float v_ao;

void vertex() {
	vec3 wp = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	v_var = fract(sin(dot(floor(wp.xz * 0.35), vec2(12.9898, 78.233))) * 43758.5453);
	// Realistic canopy self-shadowing: lower/inner leaf cards darker, upper sunlit tips brighter
	v_ao = clamp(0.54 + (1.0 - UV.y) * 0.46, 0.48, 1.0);
	float sway = sin(TIME * wind_speed + wp.x * 0.45 + wp.z * 0.35) * wind_strength;
	VERTEX.x += sway * (1.0 - UV.y);
	VERTEX.z += sway * 0.6 * (1.0 - UV.y);
}

void fragment() {
	vec4 c = texture(leaf_tex, UV);
	if (c.a < 0.42) {
		discard;
	}
	vec3 var_mul = mix(vec3(0.84, 0.88, 0.80), vec3(1.06, 1.00, 0.84), v_var);
	ALBEDO = c.rgb * tint * var_mul * v_ao;
	AO = v_ao;
	AO_LIGHT_AFFECT = 0.65;
	ROUGHNESS = 0.78;
	SPECULAR = 0.14;
	BACKLIGHT = backlight * 0.28;
}
"""

const GRASS_SHADER := """
shader_type spatial;
render_mode cull_disabled, depth_draw_opaque, diffuse_burley, specular_schlick_ggx;

uniform sampler2D grass_tex : source_color, filter_linear_mipmap;
uniform float wind_strength = 0.14;
uniform float wind_speed = 1.65;
uniform vec3 tint_a : source_color = vec3(0.56, 0.62, 0.42);
uniform vec3 tint_b : source_color = vec3(0.76, 0.68, 0.44);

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
	float base_ao = mix(0.52, 1.0, clamp(1.0 - UV.y, 0.0, 1.0));
	ALBEDO = c.rgb * mix(tint_a, tint_b, v_var) * base_ao;
	AO = base_ao;
	ROUGHNESS = 0.80;
	SPECULAR = 0.12;
	BACKLIGHT = vec3(0.035, 0.048, 0.015);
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
	leaf_mat.set_shader_parameter("tint", tint)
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

static func scatter_megascan_multimesh(
	parent: Node3D,
	megascan_id: String,
	count: int,
	area_min: Vector2,
	area_max: Vector2,
	height_fn: Callable,
	scale_min: float = 0.75,
	scale_max: float = 1.35,
	seed_val: int = 303,
	min_y: float = -999.0,
	max_y: float = 999.0,
	clear_zones: Array = [],
	y_offset: float = -0.04,
	cast_shadows: bool = false,
	target_root: String = "res://assets/megascans"
) -> Array:
	var VibeMegascansRef = preload("res://vibe_kit/vibe_megascans.gd")
	var data: Dictionary = VibeMegascansRef.extract_meshes(megascan_id, target_root)
	var meshes: Array = data.get("meshes", [])
	var mat: Material = data.get("material", null)
	var unit_scale: float = float(data.get("unit_scale", 1.0))
	var rot_x: float = float(data.get("rot_x", 0.0))
	if meshes.is_empty():
		return []

	var rng := RandomNumberGenerator.new()
	rng.seed = seed_val
	var buckets: Array = []
	for _m in range(meshes.size()):
		buckets.append([])

	var placed := 0
	var tries := 0
	while placed < count and tries < count * 6:
		tries += 1
		var x := rng.randf_range(area_min.x, area_max.x)
		var z := rng.randf_range(area_min.y, area_max.y)
		var y: float = height_fn.call(x, z)
		if y < min_y or y > max_y:
			continue
		var blocked := false
		for cz in clear_zones:
			if Vector2(x, z).distance_to(cz[0]) < float(cz[1]):
				blocked = true
				break
		if blocked:
			continue
		var sc := rng.randf_range(scale_min, scale_max) * unit_scale
		var b := Basis.from_euler(Vector3(rng.randf_range(-0.10, 0.10), rng.randf_range(0.0, TAU), rng.randf_range(-0.10, 0.10)))
		if absf(rot_x) > 0.01:
			b = b * Basis(Vector3.RIGHT, rot_x)
		b = b.scaled(Vector3(sc, sc * rng.randf_range(0.85, 1.22), sc))
		var mi_idx := placed % meshes.size()
		(buckets[mi_idx] as Array).append(Transform3D(b, Vector3(x, y + y_offset, z)))
		placed += 1

	var created := []
	for i in range(meshes.size()):
		var xforms: Array = buckets[i]
		if xforms.is_empty():
			continue
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.mesh = meshes[i]
		mm.instance_count = xforms.size()
		for j in range(xforms.size()):
			mm.set_instance_transform(j, xforms[j])
		var mmi := MultiMeshInstance3D.new()
		mmi.name = "MegascanScatter_%s_%d" % [megascan_id, i]
		mmi.multimesh = mm
		if mat != null:
			mmi.material_override = mat
		mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if cast_shadows else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		parent.add_child(mmi)
		created.append(mmi)
	return created

static func scatter_distant_forest(
	parent: Node3D,
	leaf_tex: Texture2D,
	count: int,
	area_min: Vector2,
	area_max: Vector2,
	height_fn: Callable,
	scale_min: float = 4.2,
	scale_max: float = 8.8,
	seed_val: int = 707,
	min_y: float = 0.0,
	max_y: float = 999.0,
	clear_zones: Array = [],
	tint: Color = Color(0.56, 0.68, 0.46)
) -> MultiMeshInstance3D:
	# Populates distant mountain & hill slopes with lush multi-card forest canopies in 1 draw call!
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_val
	var sh := Shader.new()
	sh.code = LEAF_SHADER
	var mat := ShaderMaterial.new()
	mat.shader = sh
	mat.set_shader_parameter("leaf_tex", leaf_tex)
	mat.set_shader_parameter("tint", tint)
	mat.set_shader_parameter("wind_strength", 0.03)
	mat.set_shader_parameter("backlight", Color(0.14, 0.18, 0.07))

	var mesh := make_crossed_card_mesh(1.35, 1.45, false)
	var xforms: Array[Transform3D] = []
	var tries := 0
	while xforms.size() < count and tries < count * 8:
		tries += 1
		var x := rng.randf_range(area_min.x, area_max.x)
		var z := rng.randf_range(area_min.y, area_max.y)
		var y: float = height_fn.call(x, z)
		if y < min_y or y > max_y:
			continue
		var blocked := false
		for cz in clear_zones:
			if Vector2(x, z).distance_to(cz[0]) < float(cz[1]):
				blocked = true
				break
		if blocked:
			continue
		var sc := rng.randf_range(scale_min, scale_max)
		# Place 2 overlapping crown cards per tree for volumetric silhouette on distant ridges
		for k in range(2):
			var off := Vector3(rng.randf_range(-sc * 0.25, sc * 0.25), sc * (0.0 if k == 0 else 0.35), rng.randf_range(-sc * 0.25, sc * 0.25))
			var b := Basis.from_euler(Vector3(rng.randf_range(-0.15, 0.15), rng.randf_range(0.0, TAU), rng.randf_range(-0.15, 0.15)))
			var s2 := sc * (1.0 if k == 0 else 0.78)
			b = b.scaled(Vector3(s2, s2 * rng.randf_range(0.85, 1.25), s2))
			xforms.append(Transform3D(b, Vector3(x, y - 0.6, z) + off))

	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.mesh = mesh
	mm.instance_count = xforms.size()
	for i in range(xforms.size()):
		mm.set_instance_transform(i, xforms[i])

	var mmi := MultiMeshInstance3D.new()
	mmi.name = "DistantForest_%d" % seed_val
	mmi.multimesh = mm
	mmi.material_override = mat
	mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(mmi)
	return mmi

static func build_megaplant_tree(
	parent: Node3D,
	megascan_id: String,
	pos: Vector3,
	target_height: float,
	bark_mat: Material,
	leaf_tex: Texture2D,
	seed_val: int = 1,
	tint: Color = Color(0.86, 0.94, 0.78),
	is_pine: bool = false,
	target_root: String = "res://assets/megascans"
) -> Node3D:
	var VibeMegascansRef = preload("res://vibe_kit/vibe_megascans.gd")
	var trunk_inst: Node3D = VibeMegascansRef.instantiate_3d(megascan_id, target_root)
	if trunk_inst == null:
		return build_lush_tree(parent, pos, target_height, bark_mat, leaf_tex, seed_val, tint)

	var rng := RandomNumberGenerator.new()
	rng.seed = seed_val * 6271 + 29
	var root := Node3D.new()
	root.name = "MegaplantTree_%s_%d" % [megascan_id, seed_val]
	root.position = pos - Vector3(0.0, 0.35, 0.0)
	root.rotation.y = rng.randf_range(0.0, TAU)
	parent.add_child(root)

	# Normalize Megaplants USD->GLB trunk height (Beech C is ~8.06m, Pine D is ~18.06m)
	var native_h := 18.06 if is_pine else 8.06
	var sc := target_height / native_h
	trunk_inst.scale = Vector3.ONE * sc
	var stack: Array = [trunk_inst]
	while not stack.is_empty():
		var n: Node = stack.pop_back()
		if n is MeshInstance3D:
			(n as MeshInstance3D).material_override = bark_mat
			(n as MeshInstance3D).cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
		for ch in n.get_children():
			stack.append(ch)
	root.add_child(trunk_inst)

	# Clothe the sculpted Megaplants branches with dense backlit leaf/needle clusters!
	var sh := Shader.new()
	sh.code = LEAF_SHADER
	var leaf_mat := ShaderMaterial.new()
	leaf_mat.shader = sh
	leaf_mat.set_shader_parameter("leaf_tex", leaf_tex)
	leaf_mat.set_shader_parameter("tint", tint)
	leaf_mat.set_shader_parameter("wind_strength", 0.05)
	leaf_mat.set_shader_parameter("backlight", Color(0.16, 0.20, 0.08))

	var card_mesh := make_crossed_card_mesh(target_height * (0.28 if is_pine else 0.36), target_height * (0.24 if is_pine else 0.34), true)
	var xforms: Array[Transform3D] = []
	var cluster_count := 48 if not is_pine else 40
	for i in range(cluster_count):
		var t := float(i) / float(cluster_count)
		var y_frac := lerpf(0.42, 0.98, t) if is_pine else lerpf(0.46, 0.96, t)
		var max_r := target_height * (lerpf(0.24, 0.06, t) if is_pine else (0.34 * sin(clampf((y_frac - 0.35) / 0.65, 0.05, 1.0) * PI)))
		var ang := rng.randf_range(0.0, TAU)
		var r := rng.randf_range(max_r * 0.25, max_r)
		var cp := Vector3(cos(ang) * r, target_height * y_frac, sin(ang) * r)
		var b := Basis.from_euler(Vector3(rng.randf_range(-0.42, 0.42), rng.randf_range(0.0, TAU), rng.randf_range(-0.42, 0.42)))
		b = b.scaled(Vector3.ONE * rng.randf_range(0.76, 1.24))
		xforms.append(Transform3D(b, cp))

	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.mesh = card_mesh
	mm.instance_count = xforms.size()
	for idx in range(xforms.size()):
		mm.set_instance_transform(idx, xforms[idx])
	var mmi := MultiMeshInstance3D.new()
	mmi.name = "MegaplantCanopy"
	mmi.multimesh = mm
	mmi.material_override = leaf_mat
	mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
	root.add_child(mmi)
	return root
