extends RefCounted
## Outdoor set for the motion demo: scanned ground, a country road, scanned
## trees and shrubs, grass clumps and a dog crossing the meadow.
## Private Megascans files under res://megascans are optional and gitignored;
## when they are missing the CC0 Poly Haven and ambientCG textures are used.

const TREES := "res://sidecars/vibe_kit/assets/trees"
const Trees = preload("res://kit/vibe_trees.gd")
const MEGA := "res://megascans/"

static var _cache := {}

static func load_gltf(path: String) -> Node3D:
	if _cache.has(path):
		return (_cache[path] as Node3D).duplicate() as Node3D
	var scene: Node3D = null
	if path.begins_with("res://") and ResourceLoader.exists(path):
		var packed := load(path) as PackedScene
		if packed:
			scene = packed.instantiate() as Node3D
	if scene == null and FileAccess.file_exists(path):
		var doc := GLTFDocument.new()
		var state := GLTFState.new()
		if doc.append_from_file(path, state) == OK:
			scene = doc.generate_scene(state) as Node3D
	if scene:
		_cache[path] = scene
		return scene.duplicate() as Node3D
	return null

static func load_image_texture(path: String) -> Texture2D:
	if not FileAccess.file_exists(path):
		return null
	if path.begins_with("res://") and ResourceLoader.exists(path):
		var t := load(path) as Texture2D
		if t:
			return t
	var img := Image.new()
	if img.load(path) != OK:
		return null
	img.generate_mipmaps()
	return ImageTexture.create_from_image(img)

const GROUND_SHADER := "
shader_type spatial;
uniform sampler2D grass_a : source_color, repeat_enable, filter_linear_mipmap_anisotropic;
uniform sampler2D grass_b : source_color, repeat_enable, filter_linear_mipmap_anisotropic;
uniform sampler2D grass_n : hint_normal, repeat_enable, filter_linear_mipmap_anisotropic;
uniform sampler2D dirt : source_color, repeat_enable, filter_linear_mipmap_anisotropic;
uniform sampler2D dirt_n : hint_normal, repeat_enable, filter_linear_mipmap_anisotropic;
uniform sampler2D road : source_color, repeat_enable, filter_linear_mipmap_anisotropic;
varying vec3 wp;
void vertex() { wp = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz; }
float hash(vec2 p) { return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453); }
float noise(vec2 p) {
	vec2 i = floor(p); vec2 f = fract(p); f = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash(i), hash(i + vec2(1, 0)), f.x), mix(hash(i + vec2(0, 1)), hash(i + vec2(1, 1)), f.x), f.y);
}
void fragment() {
	// Two rotated, differently scaled samples blended by low-frequency noise hide tiling.
	vec2 uv1 = wp.xz * 0.23;
	mat2 rot = mat2(vec2(0.8, -0.6), vec2(0.6, 0.8));
	vec2 uv2 = (rot * wp.xz) * 0.071 + vec2(0.37, 0.11);
	float m = smoothstep(0.35, 0.65, noise(wp.xz * 0.045) * 0.7 + noise(wp.xz * 0.17) * 0.3);
	vec3 a = texture(grass_a, uv1).rgb;
	vec3 b = texture(grass_b, uv2).rgb;
	vec3 col = mix(a, b, m);
	col *= 0.86 + 0.28 * noise(wp.xz * 0.012);
	vec3 n = texture(grass_n, uv1).rgb;
	// Dirt and worn grass along the road shoulders.
	float shoulder = smoothstep(6.6, 9.2, wp.x) * (1.0 - smoothstep(24.0, 27.5, wp.x));
	shoulder *= 0.55 + 0.45 * noise(wp.xz * 0.6);
	vec3 d = texture(dirt, wp.xz * 0.3).rgb;
	col = mix(col, d, shoulder * 0.8);
	n = mix(n, texture(dirt_n, wp.xz * 0.3).rgb, shoulder * 0.8);
	// Asphalt road strip from x 10 to 24, with soft gravel edges.
	float edge = noise(vec2(wp.z * 0.35, 0.5)) * 0.5 + noise(vec2(wp.z * 1.3, 3.0)) * 0.2;
	float on_road = smoothstep(9.6 + edge * 0.6, 10.4 + edge * 0.6, wp.x) * (1.0 - smoothstep(23.6 - edge * 0.6, 24.4 - edge * 0.6, wp.x));
	vec3 asp = texture(road, vec2(wp.x, wp.z) * 0.16).rgb;
	asp *= 0.9 + 0.2 * noise(wp.xz * 0.08);
	col = mix(col, asp, on_road);
	// Faded centre line.
	float line = (1.0 - smoothstep(0.06, 0.11, abs(wp.x - 17.0))) * step(0.5, fract(wp.z / 6.0)) * on_road;
	col = mix(col, vec3(0.62, 0.60, 0.52), line * 0.55);
	ALBEDO = col;
	NORMAL_MAP = n;
	ROUGHNESS = mix(0.95, 0.82, on_road);
	SPECULAR = 0.25;
}
"

static func ground_material(fallback_grass: Texture2D, fallback_normal: Texture2D, asphalt: Texture2D) -> Material:
	var sh := Shader.new()
	sh.code = GROUND_SHADER
	var m := ShaderMaterial.new()
	m.shader = sh
	var grass_a := load_image_texture(MEGA + "meadow_grass_surface/Textures/T_sfknaeoa_2K_B.png")
	var grass_n := load_image_texture(MEGA + "meadow_grass_surface/Textures/T_sfknaeoa_2K_N.png")
	var dirt := load_image_texture(MEGA + "forest_dirt/Textures/T_sfjmafua_2K_B.png")
	var dirt_n := load_image_texture(MEGA + "forest_dirt/Textures/T_sfjmafua_2K_N.png")
	if grass_a == null:
		grass_a = fallback_grass
	if grass_n == null:
		grass_n = fallback_normal
	if dirt == null:
		dirt = fallback_grass
	if dirt_n == null:
		dirt_n = grass_n
	m.set_shader_parameter("grass_a", grass_a)
	m.set_shader_parameter("grass_b", fallback_grass if fallback_grass else grass_a)
	m.set_shader_parameter("grass_n", grass_n)
	m.set_shader_parameter("dirt", dirt)
	m.set_shader_parameter("dirt_n", dirt_n)
	m.set_shader_parameter("road", asphalt)
	return m

static func _fix_foliage_materials(node: Node) -> void:
	for mi in node.find_children("*", "MeshInstance3D", true, false):
		var mesh := (mi as MeshInstance3D).mesh
		if mesh == null:
			continue
		for s in mesh.get_surface_count():
			var mat := (mi as MeshInstance3D).get_active_material(s)
			if mat is BaseMaterial3D:
				var bm := mat as BaseMaterial3D
				var label := (String(bm.resource_name) + " " + String((mi as MeshInstance3D).name)).to_lower()
				if bm.transparency != BaseMaterial3D.TRANSPARENCY_DISABLED or "leaf" in label or "leaves" in label or "grass" in label or "twig" in label:
					bm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA_SCISSOR
					bm.alpha_scissor_threshold = 0.4
					bm.cull_mode = BaseMaterial3D.CULL_DISABLED
					bm.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC

static func place_tree(parent: Node, asset: String, pos: Vector3, scale: float, yaw: float) -> Node3D:
	var variant := -1
	if asset == "fir_sapling_medium":
		variant = int(absf(yaw) * 10.0) % 3
	var n := Trees.instantiate(asset, variant, TREES)
	if n == null:
		return null
	n.position = pos - Vector3(0, 0.06, 0)
	n.rotation.y = yaw
	n.scale = Vector3.ONE * scale
	parent.add_child(n)
	return n

static func place(parent: Node, path: String, pos: Vector3, scale: float, yaw: float, sink := 0.05) -> Node3D:
	var n := load_gltf(path)
	if n == null:
		return null
	_fix_foliage_materials(n)
	n.position = pos - Vector3(0, sink, 0)
	n.rotation.y = yaw
	n.scale = Vector3.ONE * scale
	parent.add_child(n)
	return n

static func build_scenery(parent: Node3D, height: Callable) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 2027
	var root := Node3D.new()
	root.name = "Scenery"
	parent.add_child(root)
	var fir := "fir_sapling_medium"
	var jac := "jacaranda_tree"
	var t1 := "island_tree_01"
	var t2 := "island_tree_02"
	var t3 := "island_tree_03"
	# Hand-placed trees around the runner's lane (x near 0) and across the road.
	var trees := [
		[fir, -9.0, 6.0, 1.25], [t1, -13.5, 12.0, 2.2], [jac, -24.0, -2.0, 1.0],
		[fir, -8.0, -9.0, 1.45], [t2, -15.0, -6.0, 1.6], [fir, -11.0, -20.0, 1.3],
		[jac, -30.0, -24.0, 1.1], [t1, -19.0, -16.0, 2.4], [fir, -6.5, -30.0, 1.5],
		[t3, -14.0, 20.0, 1.8], [fir, -20.0, 14.0, 1.2], [jac, -36.0, 18.0, 1.0],
		[fir, 28.5, 12.0, 1.35], [t1, 33.0, 2.0, 2.3], [jac, 42.0, -8.0, 1.05],
		[fir, 27.5, -14.0, 1.5], [t2, 36.0, -22.0, 1.7], [fir, 31.0, -32.0, 1.25],
		[jac, 30.0, 26.0, 1.0], [fir, 46.0, 10.0, 1.4], [t1, 40.0, -36.0, 2.0],
		[fir, -9.5, 24.0, 1.35], [t2, 29.0, 34.0, 1.6], [fir, -16.0, 32.0, 1.5],
	]
	for item in trees:
		var x: float = item[1]
		var z: float = item[2]
		place_tree(root, item[0], Vector3(x, height.call(x, z), z), item[3], rng.randf() * TAU)
	# Distant tree line so the horizon is not empty.
	for i in 70:
		var ang := rng.randf() * TAU
		var rad := rng.randf_range(55.0, 105.0)
		var x := 8.0 + cos(ang) * rad
		var z := -5.0 + sin(ang) * rad
		var pick: String = [fir, t1, t2, jac, fir][rng.randi() % 5]
		var s := rng.randf_range(1.2, 1.8) if pick != jac else rng.randf_range(0.9, 1.2)
		if pick == t1:
			s *= 1.5
		place_tree(root, pick, Vector3(x, height.call(x, z), z), s, rng.randf() * TAU)
	# Shrubs, ferns and rocks.
	var shrubs := ["res://env/shrub_02/shrub_02_2k.gltf", "res://env/shrub_03/shrub_03_2k.gltf"]
	for i in 26:
		var x := rng.randf_range(-22.0, 40.0)
		var z := rng.randf_range(-40.0, 30.0)
		if x > 6.0 and x < 27.0:
			x += 22.0 if x > 16.0 else -16.0
		if absf(x) < 3.5:
			x += 4.0
		var src: String = shrubs[i % 2]
		var variants := ["_a", "_b", "_c", "_d"]
		var n := place(root, src, Vector3(x, height.call(x, z), z), rng.randf_range(0.8, 1.3), rng.randf() * TAU, 0.05)
		if n:
			_keep_variant(n, variants[rng.randi() % 4])
	for i in 40:
		var x := rng.randf_range(-14.0, 34.0)
		var z := rng.randf_range(-36.0, 26.0)
		if x > 8.5 and x < 25.5:
			continue
		if absf(x) < 2.5:
			continue
		var n := place(root, "res://env/fern_02/fern_02_2k.gltf", Vector3(x, height.call(x, z), z), rng.randf_range(0.9, 1.5), rng.randf() * TAU, 0.02)
		if n:
			_keep_variant(n, ["_a", "_b", "_c", "_d"][rng.randi() % 4])
	var rocks := [
		["res://props/rock_07/rock_07_2k.gltf", -5.5, 3.5, 1.4],
		["res://props/boulder_01/boulder_01_2k.gltf", -6.8, -5.0, 1.1],
		["res://props/rock_07/rock_07_2k.gltf", 8.2, -2.0, 0.9],
		["res://props/boulder_01/boulder_01_2k.gltf", 26.5, 2.0, 1.3],
		["res://props/rock_07/rock_07_2k.gltf", -4.0, -14.0, 1.6],
		["res://props/boulder_01/boulder_01_2k.gltf", 27.0, -20.0, 1.5],
		["res://props/rock_07/rock_07_2k.gltf", 6.0, 14.0, 1.1],
	]
	var mossy := MEGA + "boulder_mossy/Mossy_Boulder_ulldfii_Mid.gltf"
	for i in rocks.size():
		var r: Array = rocks[i]
		var path: String = r[0]
		if i % 2 == 1 and FileAccess.file_exists(mossy):
			path = mossy
		var x: float = r[1]
		var z: float = r[2]
		place(root, path, Vector3(x, height.call(x, z), z), r[3], rng.randf() * TAU, 0.15)
	_scatter_grass(root, height, rng)

static func _keep_variant(n: Node3D, suffix: String) -> void:
	var meshes := n.find_children("*", "MeshInstance3D", true, false)
	var found := false
	for mi in meshes:
		if String(mi.name).ends_with(suffix):
			found = true
	if not found:
		return
	for mi in meshes:
		(mi as MeshInstance3D).visible = String(mi.name).ends_with(suffix)

static func _collect_meshes(node: Node, out: Array, prefix_skip_lod := true) -> void:
	for mi in node.find_children("*", "MeshInstance3D", true, false):
		var nm := String(mi.name)
		if prefix_skip_lod and "LOD" in nm:
			continue
		out.append(mi)

static func _scatter_grass(root: Node3D, height: Callable, rng: RandomNumberGenerator) -> void:
	var sources: Array = []
	var mega := MEGA + "meadow_grass_3d/vlkhcbxia_tier_2.gltf"
	var flowers := MEGA + "wildflowers/vmcobd0ja_tier_2.gltf"
	if FileAccess.file_exists(mega):
		var g := load_gltf(mega)
		if g:
			_collect_meshes(g, sources)
	if sources.is_empty():
		var g := load_gltf("res://env/grass_medium_01/grass_medium_01_2k.gltf")
		if g:
			for mi in g.find_children("*", "MeshInstance3D", true, false):
				if "large" in String(mi.name) or "tall" in String(mi.name):
					sources.append(mi)
	var flower_sources: Array = []
	if FileAccess.file_exists(flowers):
		var f := load_gltf(flowers)
		if f:
			_collect_meshes(f, flower_sources)
	if sources.is_empty():
		return
	var count := 5200
	var buckets := []
	for i in sources.size():
		buckets.append([])
	var fbuckets := []
	for i in flower_sources.size():
		fbuckets.append([])
	for i in count:
		var x := rng.randf_range(-16.0, 36.0)
		var z := rng.randf_range(-42.0, 30.0)
		# Keep the road and its shoulders clear.
		if x > 8.8 and x < 25.2:
			continue
		var y: float = height.call(x, z)
		var s := rng.randf_range(0.85, 1.35)
		var basis := Basis(Vector3.UP, rng.randf() * TAU).scaled(Vector3.ONE * s)
		var xf := Transform3D(basis, Vector3(x, y - 0.01, z))
		if not fbuckets.is_empty() and rng.randf() < 0.08:
			fbuckets[rng.randi() % fbuckets.size()].append(xf)
		else:
			buckets[rng.randi() % buckets.size()].append(xf)
	for i in sources.size():
		_make_multimesh(root, sources[i], buckets[i])
	for i in flower_sources.size():
		_make_multimesh(root, flower_sources[i], fbuckets[i])

static func _make_multimesh(root: Node3D, src: MeshInstance3D, xforms: Array) -> void:
	if xforms.is_empty():
		return
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.mesh = src.mesh
	mm.instance_count = xforms.size()
	# Mesh instances inside the glTF carry the node transform (unit scale / axis fix).
	var local: Transform3D = src.transform
	var p := src.get_parent()
	while p is Node3D and not (p == src.owner and p.get_parent() == null):
		local = (p as Node3D).transform * local
		if p.get_parent() == null:
			break
		p = p.get_parent()
	for i in xforms.size():
		mm.set_instance_transform(i, (xforms[i] as Transform3D) * local)
	var mmi := MultiMeshInstance3D.new()
	mmi.multimesh = mm
	var mat := src.get_active_material(0)
	if mat is BaseMaterial3D:
		var bm := (mat as BaseMaterial3D).duplicate() as BaseMaterial3D
		bm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA_SCISSOR
		bm.alpha_scissor_threshold = 0.35
		bm.cull_mode = BaseMaterial3D.CULL_DISABLED
		mmi.material_override = bm
	mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	root.add_child(mmi)

## Golden retriever trotting across the meadow behind the runner.
static func add_dog(parent: Node3D, height: Callable) -> Node3D:
	var dog := load_gltf("res://env/animal_golden_retriever_lod1.glb")
	if dog == null:
		return null
	dog.name = "Dog"
	dog.scale = Vector3.ONE * 1.0
	parent.add_child(dog)
	var players := dog.find_children("*", "AnimationPlayer", true, false)
	if not players.is_empty():
		var ap := players[0] as AnimationPlayer
		var clip := ""
		for n in ap.get_animation_list():
			if String(n).to_lower().ends_with("run"):
				clip = n
		if clip != "":
			ap.get_animation(clip).loop_mode = Animation.LOOP_LINEAR
			ap.play(clip)
			ap.speed_scale = 1.1
	return dog
