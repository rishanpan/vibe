class_name VibeTrees
extends RefCounted

# VibeTrees (Vibe 0.1.9): real photoscanned CC0 trees (Poly Haven) with
# alpha-tested photographic leaf / needle cards.
#
# Poly Haven's glTF downloads ship the leaf diffuse as JPEG, which drops the
# separate opacity map, so the leaf cards used to render as solid dark quads.
# The assets under res://assets/trees are the same CC0 models with the opacity
# map baked into the leaf/twig base-color PNG (alphaMode MASK).
#
# Expected layout: res://assets/trees/<asset>/<asset>_1k.gltf

const TREE_ROOT := "res://vibe_kit/assets/trees"
# Older demo projects keep the models under res://assets/trees.
const TREE_ROOT_FALLBACK := "res://assets/trees"
# The geometry buffers are stored gzip-compressed (<asset>.bin.gz) so each file stays
# well under GitHub's 100 MB limit. They are unpacked once into user:// on first load.
const UNPACK_DIR := "user://vibe_trees"

# Native heights (m) of each scanned model, used to scale to a target height.
const NATIVE_HEIGHT := {
	"island_tree_01": 5.03,
	"island_tree_02": 3.41,
	"island_tree_03": 2.62,
	"jacaranda_tree": 19.47,
	"fir_sapling_medium_a": 8.83,
	"fir_sapling_medium_b": 7.80,
	"fir_sapling_medium_c": 5.91,
}

static var _cache: Dictionary = {}

static func _load_source(asset: String, root: String) -> Node3D:
	var key := root + "/" + asset
	if _cache.has(key) and is_instance_valid(_cache[key]):
		return _cache[key]
	var path := "%s/%s/%s_1k.gltf" % [root, asset, asset]
	var abs_p := ProjectSettings.globalize_path(path)
	if not FileAccess.file_exists(abs_p) and root == TREE_ROOT:
		path = "%s/%s/%s_1k.gltf" % [TREE_ROOT_FALLBACK, asset, asset]
		abs_p = ProjectSettings.globalize_path(path)
	if not FileAccess.file_exists(abs_p):
		return null
	abs_p = _ensure_unpacked(abs_p, asset)
	if abs_p.is_empty():
		return null
	var doc := GLTFDocument.new()
	var state := GLTFState.new()
	if doc.append_from_file(abs_p, state) != OK:
		return null
	var scene := doc.generate_scene(state)
	if scene == null:
		return null
	_prepare_materials(scene)
	_cache[key] = scene
	return scene

## If the model ships with a gzip-compressed buffer, unpack it (plus the glTF and its
## textures) into user:// and return the unpacked .gltf path. Otherwise returns abs_p.
static func _ensure_unpacked(abs_p: String, asset: String) -> String:
	var src_dir := abs_p.get_base_dir()
	var gz := src_dir.path_join(asset + ".bin.gz")
	if FileAccess.file_exists(src_dir.path_join(asset + ".bin")) or not FileAccess.file_exists(gz):
		return abs_p
	var dst := ProjectSettings.globalize_path(UNPACK_DIR.path_join(asset))
	var dst_gltf := dst.path_join(asset + "_1k.gltf")
	var dst_bin := dst.path_join(asset + ".bin")
	if FileAccess.file_exists(dst_gltf) and FileAccess.file_exists(dst_bin) and FileAccess.get_modified_time(dst_bin) >= FileAccess.get_modified_time(gz):
		return dst_gltf
	DirAccess.make_dir_recursive_absolute(dst.path_join("textures"))
	# Plain gzip streams (not Godot's GCPF container), so inflate the whole buffer.
	var gz_bytes := FileAccess.get_file_as_bytes(gz)
	if gz_bytes.size() < 18:
		push_warning("VibeTrees: truncated " + gz)
		return ""
	var raw_size := gz_bytes.decode_u32(gz_bytes.size() - 4) # gzip ISIZE trailer
	var raw := gz_bytes.decompress(raw_size, FileAccess.COMPRESSION_GZIP)
	if raw.size() != raw_size:
		push_warning("VibeTrees: failed to unpack " + gz)
		return ""
	var writer := FileAccess.open(dst_bin, FileAccess.WRITE)
	if writer == null:
		return ""
	writer.store_buffer(raw)
	writer.close()
	DirAccess.copy_absolute(abs_p, dst_gltf)
	var tex_dir := src_dir.path_join("textures")
	if DirAccess.dir_exists_absolute(tex_dir):
		for f in DirAccess.get_files_at(tex_dir):
			DirAccess.copy_absolute(tex_dir.path_join(f), dst.path_join("textures").path_join(f))
	return dst_gltf

static func _prepare_materials(n: Node) -> void:
	if n is MeshInstance3D:
		var mi := n as MeshInstance3D
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
		if mi.mesh:
			for s in range(mi.mesh.get_surface_count()):
				var m := mi.mesh.surface_get_material(s)
				if m is BaseMaterial3D:
					var bm := m as BaseMaterial3D
					var nm := bm.resource_name.to_lower()
					if bm.transparency != BaseMaterial3D.TRANSPARENCY_DISABLED or "leaves" in nm or "twig" in nm:
						# Alpha-tested leaf cards: crisp individual leaves, proper depth + shadows.
						bm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA_SCISSOR
						bm.alpha_scissor_threshold = 0.42
						bm.cull_mode = BaseMaterial3D.CULL_DISABLED
						bm.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
						# Scanned leaf albedo is already a mid green; strong transmission plus the
						# bright sky ambient lifted sun-facing crowns to pale yellow-green.
						bm.backlight_enabled = true
						bm.backlight = Color(0.035, 0.06, 0.018)
						bm.albedo_color = Color(0.74, 0.84, 0.64)
						bm.roughness = maxf(bm.roughness, 0.78)
						bm.specular_mode = BaseMaterial3D.SPECULAR_DISABLED
					elif "branch" in nm or "trunk" in nm or "bark" in nm:
						bm.roughness = maxf(bm.roughness, 0.85)
	for c in n.get_children():
		_prepare_materials(c)

## Returns a Node3D holding one tree. variant selects a sub-model for assets
## that ship several (fir_sapling_medium a/b/c -> 0/1/2). Returns null if missing.
static func instantiate(asset: String, variant: int = -1, root: String = TREE_ROOT) -> Node3D:
	var src := _load_source(asset, root)
	if src == null:
		return null
	var wrapper := Node3D.new()
	wrapper.name = "Tree_%s" % asset
	var dup := src.duplicate() as Node3D
	wrapper.add_child(dup)
	if variant >= 0:
		var container: Node = dup
		if dup.get_child_count() == 1 and dup.get_child(0).get_child_count() > 1:
			container = dup.get_child(0)
		var kids := container.get_children()
		if kids.size() > 1:
			for i in range(kids.size()):
				var k := kids[i] as Node3D
				if i == variant:
					k.position = Vector3.ZERO
				else:
					container.remove_child(k)
					k.free()
			wrapper.name = "Tree_%s_%d" % [asset, variant]
	return wrapper

static func native_height(asset: String, variant: int = -1) -> float:
	var key := asset
	if variant >= 0 and asset == "fir_sapling_medium":
		key = "fir_sapling_medium_" + ["a", "b", "c"][clampi(variant, 0, 2)]
	return float(NATIVE_HEIGHT.get(key, 6.0))

## Places a tree with its base on the ground. target_height in metres.
static func place(parent: Node3D, asset: String, pos: Vector3, target_height: float, yaw: float = 0.0, variant: int = -1, root: String = TREE_ROOT) -> Node3D:
	var t := instantiate(asset, variant, root)
	if t == null:
		return null
	var sc := target_height / native_height(asset, variant)
	t.scale = Vector3.ONE * sc
	t.position = pos - Vector3(0.0, 0.12 * sc, 0.0)
	t.rotation.y = yaw
	parent.add_child(t)
	return t

## Extracts the mesh surfaces of one tree variant as [{mesh, transform}] for MultiMesh use.
static func extract_surfaces(asset: String, variant: int = -1, root: String = TREE_ROOT) -> Array:
	var t := instantiate(asset, variant, root)
	var out: Array = []
	if t == null:
		return out
	var stack: Array = [[t, Transform3D.IDENTITY]]
	while not stack.is_empty():
		var item: Array = stack.pop_back()
		var n: Node = item[0]
		var xf: Transform3D = item[1]
		if n is Node3D:
			xf = xf * (n as Node3D).transform
		if n is MeshInstance3D and (n as MeshInstance3D).mesh != null:
			out.append({"mesh": (n as MeshInstance3D).mesh, "transform": xf})
		for c in n.get_children():
			stack.append([c, xf])
	t.free()
	return out

## Scatters many copies of real scanned trees with MultiMesh (one draw call per surface).
## entries: Array of [asset, variant]. Each instance picks one entry at random.
static func scatter(parent: Node3D, entries: Array, count: int, area_min: Vector2, area_max: Vector2, height_fn: Callable, height_min: float, height_max: float, seed_val: int, min_y: float = -999.0, max_y: float = 999.0, clear_zones: Array = [], max_slope: float = 0.62) -> Array:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_val
	var buckets: Array = []
	var sources: Array = []
	for e in entries:
		sources.append(extract_surfaces(e[0], int(e[1])))
		buckets.append([])
	var tries := 0
	var placed := 0
	while placed < count and tries < count * 12:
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
		var ei := rng.randi_range(0, entries.size() - 1)
		var e: Array = entries[ei]
		var h := rng.randf_range(height_min, height_max)
		var sc := h / native_height(e[0], int(e[1]))
		var b := Basis(Vector3.UP, rng.randf_range(0.0, TAU)).scaled(Vector3(sc, sc * rng.randf_range(0.92, 1.1), sc))
		buckets[ei].append(Transform3D(b, Vector3(x, y - 0.12 * sc, z)))
		placed += 1
	var created: Array = []
	for ei in range(entries.size()):
		var xfs: Array = buckets[ei]
		if xfs.is_empty():
			continue
		for surf in sources[ei]:
			var mm := MultiMesh.new()
			mm.transform_format = MultiMesh.TRANSFORM_3D
			mm.mesh = surf["mesh"]
			mm.instance_count = xfs.size()
			var local: Transform3D = surf["transform"]
			for i in range(xfs.size()):
				mm.set_instance_transform(i, (xfs[i] as Transform3D) * local)
			var mmi := MultiMeshInstance3D.new()
			mmi.name = "ScannedTrees_%s_%d_%d" % [entries[ei][0], int(entries[ei][1]), seed_val]
			mmi.multimesh = mm
			mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
			parent.add_child(mmi)
			created.append(mmi)
	return created


## Distant photographic impostors: billboards rendered from the scanned trees above
## (transparent background, orthographic). Used for far woodland where full meshes are too heavy.
const IMPOSTORS := {
	"island_tree_01": {"tex": "res://vibe_kit/assets/trees/island_tree_01_impostor.png", "ortho": 5.3291},
	"island_tree_02": {"tex": "res://vibe_kit/assets/trees/island_tree_02_impostor.png", "ortho": 4.4602},
	"jacaranda_tree": {"tex": "res://vibe_kit/assets/trees/jacaranda_tree_impostor.png", "ortho": 25.8821},
	"fir_sapling_medium_a": {"tex": "res://vibe_kit/assets/trees/fir_sapling_medium_a_impostor.png", "ortho": 9.3559},
	"fir_sapling_medium_b": {"tex": "res://vibe_kit/assets/trees/fir_sapling_medium_b_impostor.png", "ortho": 8.2630},
	"fir_sapling_medium_c": {"tex": "res://vibe_kit/assets/trees/fir_sapling_medium_c_impostor.png", "ortho": 6.2612},
}

const IMPOSTOR_SHADER := """
shader_type spatial;
render_mode cull_disabled, depth_draw_opaque, specular_disabled, unshaded;

uniform sampler2D tree_tex : source_color, filter_linear_mipmap_anisotropic;
uniform vec4 tint : source_color = vec4(1.0);
uniform float alpha_cut = 0.38;

void vertex() {
	// Cylindrical billboard that keeps the vertical axis upright.
	MODELVIEW_MATRIX = VIEW_MATRIX * mat4(
		// mat4() takes columns: column 0 is the quad's local X, so the width scale goes here.
		// Using the bare (unit) camera-right vector collapsed every impostor to 1 m wide streaks.
		vec4(INV_VIEW_MATRIX[0].xyz * length(MODEL_MATRIX[0].xyz), 0.0),
		MODEL_MATRIX[1],
		vec4(normalize(cross(INV_VIEW_MATRIX[0].xyz, MODEL_MATRIX[1].xyz)), 0.0),
		MODEL_MATRIX[3]);
	MODELVIEW_NORMAL_MATRIX = mat3(MODELVIEW_MATRIX);
}

void fragment() {
	vec4 t = texture(tree_tex, UV);
	if (t.a < alpha_cut) {
		discard;
	}
	// The impostor renders came out pale yellow-green. Grade them in linear space toward
	// the deeper, slightly olive green of the scanned leaf textures, with more contrast so
	// the crowns keep their shading, and darken a little to sit with the lit meshes.
	vec3 lin = t.rgb * vec3(0.52, 0.72, 0.46);
	float lum = dot(lin, vec3(0.2126, 0.7152, 0.0722));
	lin = lum + (lin - lum) * 1.06;
	// Gentle contrast around the crown's mid tones so shaded interiors stay darker.
	lin = (lin - 0.10) * 1.08 + 0.10;
	ALBEDO = max(lin, vec3(0.0)) * tint.rgb;
	ROUGHNESS = 1.0;
}
"""

static func _impostor_material(key: String, tint: Color) -> ShaderMaterial:
	var img := Image.load_from_file(ProjectSettings.globalize_path(IMPOSTORS[key]["tex"]))
	var sh := Shader.new()
	sh.code = IMPOSTOR_SHADER
	var m := ShaderMaterial.new()
	m.shader = sh
	if img != null and not img.is_empty():
		img.generate_mipmaps()
		m.set_shader_parameter("tree_tex", ImageTexture.create_from_image(img))
	m.set_shader_parameter("tint", tint)
	return m

## Scatters distant tree impostors. keys: Array of IMPOSTORS keys.
static func scatter_impostors(parent: Node3D, keys: Array, count: int, area_min: Vector2, area_max: Vector2, height_fn: Callable, height_min: float, height_max: float, seed_val: int, min_y: float = -999.0, max_y: float = 999.0, clear_zones: Array = [], tint: Color = Color(0.92, 0.94, 0.88)) -> Array:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_val
	var buckets := {}
	for k in keys:
		buckets[k] = []
	var placed := 0
	var tries := 0
	while placed < count and tries < count * 12:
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
		var k: String = keys[rng.randi_range(0, keys.size() - 1)]
		var h := rng.randf_range(height_min, height_max)
		var native := native_height_key(k)
		var sc := h / native
		var ortho: float = float(IMPOSTORS[k]["ortho"]) * sc
		var b := Basis.IDENTITY.scaled(Vector3(ortho, ortho, ortho))
		if rng.randf() < 0.5:
			b = b.scaled(Vector3(-1.0, 1.0, 1.0))
		# The render is centred on the tree bounding box, whose base sits slightly below y=0.
		buckets[k].append(Transform3D(b, Vector3(x, y + ortho * 0.5 - 0.2 * sc, z)))
		placed += 1
	var created: Array = []
	for k in keys:
		var xfs: Array = buckets[k]
		if xfs.is_empty():
			continue
		var quad := QuadMesh.new()
		quad.size = Vector2.ONE
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.mesh = quad
		mm.instance_count = xfs.size()
		for i in range(xfs.size()):
			mm.set_instance_transform(i, xfs[i])
		var mmi := MultiMeshInstance3D.new()
		mmi.name = "TreeImpostors_%s_%d" % [k, seed_val]
		mmi.multimesh = mm
		mmi.material_override = _impostor_material(k, tint)
		mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		parent.add_child(mmi)
		created.append(mmi)
	return created

static func native_height_key(k: String) -> float:
	match k:
		"fir_sapling_medium_a":
			return 8.83
		"fir_sapling_medium_b":
			return 7.80
		"fir_sapling_medium_c":
			return 5.91
		"jacaranda_tree":
			return 19.47
	return float(NATIVE_HEIGHT.get(k, 5.0))
