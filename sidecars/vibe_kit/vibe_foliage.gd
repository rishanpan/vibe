class_name VibeFoliage
extends RefCounted

static func _collect_meshes(node: Node, out: Array[MeshInstance3D]) -> void:
	if node is MeshInstance3D and node.mesh:
		out.append(node)
	for c in node.get_children():
		_collect_meshes(c, out)

static func scatter_glb_multimesh(
	parent: Node,
	glb_res_path: String,
	count: int,
	area_min: Vector2,
	area_max: Vector2,
	height_fn: Callable,
	scale_min: float = 0.85,
	scale_max: float = 1.25,
	seed_val: int = 101,
	exclude_center: Vector2 = Vector2(99999, 99999),
	exclude_radius: float = 0.0,
	y_offset: float = 0.0
) -> MultiMeshInstance3D:
	var glb_cls = load("res://vibe_kit/vibe_glb.gd")
	var proto: Node3D = glb_cls.load_glb(glb_res_path)
	if not proto:
		return null
	var meshes: Array[MeshInstance3D] = []
	_collect_meshes(proto, meshes)
	if meshes.is_empty():
		proto.queue_free()
		return null

	var rng := RandomNumberGenerator.new()
	rng.seed = seed_val
	var transforms: Array[Transform3D] = []
	var attempts := 0
	while transforms.size() < count and attempts < count * 8:
		attempts += 1
		var x := rng.randf_range(area_min.x, area_max.x)
		var z := rng.randf_range(area_min.y, area_max.y)
		if exclude_radius > 0.0 and Vector2(x, z).distance_to(exclude_center) < exclude_radius:
			continue
		var y := float(height_fn.call(x, z)) + y_offset
		var s := rng.randf_range(scale_min, scale_max)
		var b := Basis(Vector3.UP, rng.randf_range(0.0, TAU)) * Basis.from_scale(Vector3(s, s, s))
		transforms.append(Transform3D(b, Vector3(x, y, z)))

	var first_mmi: MultiMeshInstance3D = null
	for idx in range(meshes.size()):
		var mi := meshes[idx]
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.mesh = mi.mesh
		mm.instance_count = transforms.size()
		for i in range(transforms.size()):
			mm.set_instance_transform(i, transforms[i] * mi.transform)
		var mmi := MultiMeshInstance3D.new()
		mmi.name = "FoliageMM_" + glb_res_path.get_file().get_basename() + "_" + str(idx)
		mmi.multimesh = mm
		if mi.material_override:
			mmi.material_override = mi.material_override
		mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
		parent.add_child(mmi)
		if first_mmi == null:
			first_mmi = mmi
	proto.queue_free()
	return first_mmi

static func scatter_grass_tufts(
	parent: Node,
	count: int,
	area_min: Vector2,
	area_max: Vector2,
	height_fn: Callable,
	min_y: float = -100.0,
	max_y: float = 100.0,
	tint: Color = Color(0.24, 0.42, 0.16),
	seed_val: int = 303,
	exclude_center: Vector2 = Vector2(99999, 99999),
	exclude_radius: float = 0.0
) -> MultiMeshInstance3D:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for a in range(3):
		var ang := float(a) * PI / 3.0
		var dx := cos(ang) * 0.28
		var dz := sin(ang) * 0.28
		var v0 := Vector3(-dx, 0.0, -dz)
		var v1 := Vector3(dx, 0.0, dz)
		var v2 := Vector3(dx * 0.35, 0.65, dz * 0.35)
		var v3 := Vector3(-dx * 0.35, 0.65, -dz * 0.35)
		st.set_color(tint.darkened(0.35)); st.add_vertex(v0)
		st.set_color(tint.darkened(0.35)); st.add_vertex(v1)
		st.set_color(tint.lightened(0.18)); st.add_vertex(v2)
		st.set_color(tint.darkened(0.35)); st.add_vertex(v0)
		st.set_color(tint.lightened(0.18)); st.add_vertex(v2)
		st.set_color(tint.lightened(0.18)); st.add_vertex(v3)
	st.generate_normals()
	var tuft_mesh := st.commit()

	var mat := StandardMaterial3D.new()
	mat.vertex_color_use_as_albedo = true
	mat.roughness = 0.85
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED

	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.mesh = tuft_mesh
	mm.instance_count = count

	var rng := RandomNumberGenerator.new()
	rng.seed = seed_val
	var placed := 0
	var attempts := 0
	while placed < count and attempts < count * 6:
		attempts += 1
		var x := rng.randf_range(area_min.x, area_max.x)
		var z := rng.randf_range(area_min.y, area_max.y)
		if exclude_radius > 0.0 and Vector2(x, z).distance_to(exclude_center) < exclude_radius:
			continue
		var y := float(height_fn.call(x, z))
		if y < min_y or y > max_y:
			continue
		var s := rng.randf_range(0.7, 1.55)
		var b := Basis(Vector3.UP, rng.randf_range(0.0, TAU)) * Basis.from_scale(Vector3(s, s * rng.randf_range(0.8, 1.3), s))
		mm.set_instance_transform(placed, Transform3D(b, Vector3(x, y - 0.03, z)))
		placed += 1
	mm.visible_instance_count = placed

	var mmi := MultiMeshInstance3D.new()
	mmi.name = "GrassTuftsMM"
	mmi.multimesh = mm
	mmi.material_override = mat
	mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(mmi)
	return mmi
