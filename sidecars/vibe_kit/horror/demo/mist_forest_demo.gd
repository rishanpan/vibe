extends Node3D

## Silent Hill-style mist/fog horror forest demo for Vibe Horror Kit.
## Built with CC0 Poly Haven nature & ruin assets + Godot 4 Forward+ volumetric fog +
## layered animated FogVolumes + VibeHorrorCreature (presence: hidden_in_fog) + VibeScareDirector.
##
## Modes:
##   Interactive FPS:  --scene res://demo/mist_forest.tscn
##   5 Stills (1080p): -- --mist-shots /path/to/out
##   24s Clip (24fps): -- --mist-clip --write-movie /path/to/clip.avi --fixed-fps 24 --quit-after 580

const PACK_NATURE := "/workspace/vibe-packs/nature/polyhaven"
const PACK_CASTLE := "/workspace/vibe-packs/castle/polyhaven"

var fog_atmo: VibeFogAtmosphere = null
var player: CharacterBody3D = null
var camera: Camera3D = null
var flashlight: SpotLight3D = null
var flashlight_spill: SpotLight3D = null
var creature: VibeHorrorCreature = null
var director: VibeScareDirector = null

var _shot_mode: bool = false
var _shot_out_dir: String = ""
var _shot_index: int = 0
var _shot_wait: int = 0

var _clip_mode: bool = false
var _clip_t: float = 0.0
var _seg_dir: String = ""
var _seg_start_frame: int = 0
var _seg_end_frame: int = 480
var _seg_frame: int = 0
var _seg_saved: int = 0
var _seg_warm: bool = false
var _seg_warm_left: int = SEG_WARMUP_FRAMES
var _blackout: ColorRect = null
var _clip_fg_trees: Array[Node3D] = []
var _clip_log: Node3D = null
var _clip_prints: Node3D = null
var _clip_branches: Node3D = null
var _clip_eye_l: MeshInstance3D = null
var _clip_eye_r: MeshInstance3D = null
const SEG_WARMUP_FRAMES := 18
const CLIP_SECONDS := 26.0
const CLIP_FPS := 20.0
var _base_cam_pos: Vector3 = Vector3(0.0, 1.65, 0.0)
var _base_fl_energy: float = 9.5

var _rng := RandomNumberGenerator.new()
var _gltf_cache: Dictionary = {}


func _ready() -> void:
	_rng.seed = 20261231
	_parse_args()
	_build_atmosphere()
	_build_forest_terrain()
	_build_forest_props_and_trees()
	_build_player_rig()
	_build_creature_and_director()

	if _clip_mode and director and director.presence_fx:
		var pm := director.presence_fx.get_node_or_null("HorrorPresenceOverlay") as ColorRect
		if pm and pm.material is ShaderMaterial:
			(pm.material as ShaderMaterial).set_shader_parameter("streak_soften_px", 3.2)
	if _clip_mode:
		_build_clip_foreground_trees()
		_blackout = ColorRect.new()
		_blackout.name = "ClipBlackout"
		_blackout.color = Color(0, 0, 0, 1)
		_blackout.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		_blackout.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_blackout.visible = false
		var bl := CanvasLayer.new()
		bl.layer = 90
		bl.add_child(_blackout)
		add_child(bl)

	if _shot_mode:
		if director and director.presence_fx:
			director.presence_fx.dread_level = 0.25
		_shot_index = 0
		_setup_shot(0)
		_shot_wait = 7
	elif _clip_mode:
		_setup_clip_start()
		if not _seg_dir.is_empty():
			DirAccess.make_dir_recursive_absolute(_seg_dir)
			var dt := 1.0 / CLIP_FPS
			# Render the last few frames before the segment without saving them, so
			# volumetric fog and camera effects have settled when saving begins.
			# Simulate up to the segment start without drawing; the first drawn frames then
			# hold that moment on screen so the fog can settle before saving.
			while _seg_frame < _seg_start_frame:
				_step_clip(dt)
				_seg_frame += 1
			print("MISTSEG start frame ", _seg_frame, " t=", _clip_t, " pz=", player.global_position.z)


func _parse_args() -> void:
	var all_args := OS.get_cmdline_args()
	all_args.append_array(OS.get_cmdline_user_args())
	for i in range(all_args.size()):
		if all_args[i] == "--mist-shots":
			_shot_mode = true
			if i + 1 < all_args.size() and not all_args[i + 1].begins_with("--"):
				_shot_out_dir = all_args[i + 1]
		elif all_args[i] == "--mist-clip":
			_clip_mode = true
		elif all_args[i] == "--mist-seg" and i + 3 < all_args.size():
			# --mist-seg START_FRAME END_FRAME OUT_DIR : render clip frames [START, END) as PNGs.
			# Frames before START are simulated without drawing so a segment matches the full clip.
			_clip_mode = true
			_seg_start_frame = int(all_args[i + 1])
			_seg_end_frame = int(all_args[i + 2])
			_seg_dir = all_args[i + 3]
	if _shot_mode and _shot_out_dir.is_empty():
		_shot_out_dir = "/workspace/horror-kit-src/mist_shots"


func _build_atmosphere() -> void:
	fog_atmo = VibeHorrorKit.add_fog_atmosphere(self, {
		"name": "MistForestAtmosphere",
		"visibility_range": 11.0,
		"fog_density": 0.088,
		"fog_color": Color(0.54, 0.62, 0.70),
		"height_fog_density": 0.42,
		"rolling_mist_enabled": true,
		"moonlight_energy": 0.40,
		"flashlight_volumetric_scatter": 2.2,
		"area_size": 74.0,
	})
	if fog_atmo and fog_atmo.env:
		fog_atmo.env.volumetric_fog_anisotropy = 0.72
		fog_atmo.env.volumetric_fog_ambient_inject = 0.20
		fog_atmo.env.volumetric_fog_emission = Color(0.016, 0.022, 0.030)
		fog_atmo.env.fog_density = 0.048
		if fog_atmo.ground_mist and fog_atmo.ground_mist.material is ShaderMaterial:
			(fog_atmo.ground_mist.material as ShaderMaterial).set_shader_parameter("density_scale", 0.22)
		if fog_atmo.mid_mist and fog_atmo.mid_mist.material is ShaderMaterial:
			(fog_atmo.mid_mist.material as ShaderMaterial).set_shader_parameter("density_scale", 0.13)


func _load_tex(abs_path: String) -> Texture2D:
	if not FileAccess.file_exists(abs_path):
		return null
	var img := Image.new()
	if img.load(abs_path) != OK:
		return null
	if img.get_width() > 1024:
		img.resize(1024, 1024, Image.INTERPOLATE_BILINEAR)
	return ImageTexture.create_from_image(img)


func _build_forest_terrain() -> void:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var grid := 48
	var size := 72.0
	var half := size * 0.5
	var uv_tile := 16.0

	var heights: Array[float] = []
	heights.resize((grid + 1) * (grid + 1))
	for gz in range(grid + 1):
		for gx in range(grid + 1):
			var wx := (float(gx) / float(grid) - 0.5) * size
			var wz := (float(gz) / float(grid) - 0.5) * size
			var trail_x := sin(wz * 0.08) * 1.2
			var d_trail := absf(wx - trail_x)
			var bank := smoothstep(2.0, 5.8, d_trail)
			var h := bank * (0.48 + 0.32 * sin(wx * 0.23) * cos(wz * 0.19) + 0.16 * sin(wx * 0.61 + wz * 0.47))
			h -= (1.0 - bank) * 0.08
			heights[gz * (grid + 1) + gx] = h

	for gz in range(grid):
		for gx in range(grid):
			var x0 := (float(gx) / float(grid)) * size - half
			var x1 := (float(gx + 1) / float(grid)) * size - half
			var z0 := (float(gz) / float(grid)) * size - half
			var z1 := (float(gz + 1) / float(grid)) * size - half
			var y00 := heights[gz * (grid + 1) + gx]
			var y10 := heights[gz * (grid + 1) + gx + 1]
			var y01 := heights[(gz + 1) * (grid + 1) + gx]
			var y11 := heights[(gz + 1) * (grid + 1) + gx + 1]
			var u0 := float(gx) / float(grid) * uv_tile
			var u1 := float(gx + 1) / float(grid) * uv_tile
			var v0 := float(gz) / float(grid) * uv_tile
			var v1 := float(gz + 1) / float(grid) * uv_tile

			var v00 := Vector3(x0, y00, z0)
			var v10 := Vector3(x1, y10, z0)
			var v01 := Vector3(x0, y01, z1)
			var v11 := Vector3(x1, y11, z1)

			st.set_uv(Vector2(u0, v0)); st.add_vertex(v00)
			st.set_uv(Vector2(u1, v0)); st.add_vertex(v10)
			st.set_uv(Vector2(u1, v1)); st.add_vertex(v11)

			st.set_uv(Vector2(u0, v0)); st.add_vertex(v00)
			st.set_uv(Vector2(u1, v1)); st.add_vertex(v11)
			st.set_uv(Vector2(u0, v1)); st.add_vertex(v01)

	st.generate_normals()
	st.generate_tangents()
	var mesh := st.commit()

	var mat := StandardMaterial3D.new()
	var diff := _load_tex(PACK_NATURE + "/forest_floor/forest_floor_diff_2k.jpg")
	if diff == null:
		diff = _load_tex(PACK_NATURE + "/brown_mud_leaves_01/brown_mud_leaves_01_diff_2k.jpg")
	var nor := _load_tex(PACK_NATURE + "/forest_floor/forest_floor_nor_gl_2k.jpg")
	var rgh := _load_tex(PACK_NATURE + "/forest_floor/forest_floor_rough_2k.jpg")
	if diff != null:
		mat.albedo_texture = diff
		mat.albedo_color = Color(0.60, 0.58, 0.54)
	else:
		mat.albedo_color = Color(0.14, 0.13, 0.10)
	if nor != null:
		mat.normal_enabled = true
		mat.normal_texture = nor
		mat.normal_scale = 1.5
	if rgh != null:
		mat.roughness_texture = rgh
		mat.roughness = 0.80
	else:
		mat.roughness = 0.78

	var ground := StaticBody3D.new()
	ground.name = "ForestGround"
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.material_override = mat
	ground.add_child(mi)
	var col := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(size, 0.4, size)
	col.shape = box
	col.position = Vector3(0.0, -0.2, 0.0)
	ground.add_child(col)
	add_child(ground)


func _ground_y(wx: float, wz: float) -> float:
	var trail_x := sin(wz * 0.08) * 1.2
	var d_trail := absf(wx - trail_x)
	var bank := smoothstep(2.0, 5.8, d_trail)
	var h := bank * (0.48 + 0.32 * sin(wx * 0.23) * cos(wz * 0.19) + 0.16 * sin(wx * 0.61 + wz * 0.47))
	return h - (1.0 - bank) * 0.08


func _load_gltf_scene(abs_path: String) -> Node3D:
	if not FileAccess.file_exists(abs_path):
		return null
	if _gltf_cache.has(abs_path):
		var tmpl: Node3D = _gltf_cache[abs_path]
		return tmpl.duplicate() as Node3D
	var doc := GLTFDocument.new()
	var state := GLTFState.new()
	if doc.append_from_file(abs_path, state) != OK:
		return null
	var scene := doc.generate_scene(state) as Node3D
	if scene != null:
		_gltf_cache[abs_path] = scene
		return scene.duplicate() as Node3D
	return null


func _make_bark_material() -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = Color(0.15, 0.13, 0.11)
	m.roughness = 0.94
	var nor := _load_tex(PACK_NATURE + "/forest_floor/forest_floor_nor_gl_2k.jpg")
	if nor != null:
		m.normal_enabled = true
		m.normal_texture = nor
		m.normal_scale = 1.8
		m.uv1_scale = Vector3(2.0, 8.0, 1.0)
	return m


func _spawn_tall_trunk(parent: Node3D, pos: Vector3, height: float, radius: float, bark_mat: Material) -> void:
	# Organic slightly curved tall forest trunk (no low-poly cone umbrellas!)
	var tree := Node3D.new()
	tree.position = pos
	tree.rotation_degrees = Vector3(_rng.randf_range(-2.8, 2.8), _rng.randf_range(0.0, 360.0), _rng.randf_range(-2.8, 2.8))

	var trunk := MeshInstance3D.new()
	var cyl := CylinderMesh.new()
	cyl.top_radius = radius * 0.34
	cyl.bottom_radius = radius
	cyl.height = height
	cyl.radial_segments = 12
	trunk.mesh = cyl
	trunk.position.y = height * 0.5 - 0.15
	trunk.material_override = bark_mat
	tree.add_child(trunk)

	# Flared root buttresses at base
	for ri in range(3):
		var root := MeshInstance3D.new()
		var rc := CylinderMesh.new()
		rc.top_radius = radius * 0.25
		rc.bottom_radius = radius * 0.55
		rc.height = 1.1
		rc.radial_segments = 6
		root.mesh = rc
		root.material_override = bark_mat
		var a := float(ri) * TAU / 3.0 + _rng.randf_range(-0.3, 0.3)
		root.position = Vector3(cos(a) * radius * 0.6, 0.35, sin(a) * radius * 0.6)
		root.rotation = Vector3(sin(a) * 0.4, 0.0, -cos(a) * 0.4)
		tree.add_child(root)

	# Gnarled high branches well above camera eye line (4.2m..height*0.85)
	var branches := _rng.randi_range(4, 6)
	for b in range(branches):
		var br := MeshInstance3D.new()
		var bc := CylinderMesh.new()
		var blen := _rng.randf_range(1.6, 3.2)
		bc.top_radius = 0.018
		bc.bottom_radius = 0.07
		bc.height = blen
		bc.radial_segments = 6
		br.mesh = bc
		br.material_override = bark_mat
		var by := _rng.randf_range(4.2, height * 0.85)
		var yaw := _rng.randf_range(0.0, TAU)
		br.position = Vector3(cos(yaw) * blen * 0.4, by, sin(yaw) * blen * 0.4)
		br.rotation = Vector3(_rng.randf_range(0.85, 1.25), yaw, 0.0)
		tree.add_child(br)

	parent.add_child(tree)


func _build_forest_props_and_trees() -> void:
	var env_root := Node3D.new()
	env_root.name = "ForestEnvironment"
	add_child(env_root)

	var bark_mat := _make_bark_material()
	var dead_trunk_path := PACK_NATURE + "/dead_tree_trunk/dead_tree_trunk_2k.gltf"
	var pine_path := PACK_NATURE + "/pine_sapling_small/pine_sapling_small_2k.gltf"

	# Hero framing trees (real Poly Haven scanned trunks + tall forest trunks, clear of creature staging spots!)
	var hero_trunks := [
		Vector3(-3.6, 0.0, -5.2),
		Vector3(3.8, 0.0, -6.2),
		Vector3(-2.6, 0.0, -10.8),   # Left framing tree for Shot 1 & 2 (creature peeks beside it at x=-1.45)
		Vector3(0.95, 0.0, -11.4),   # Center-right background tree for Shot 2 gap!
		Vector3(3.4, 0.0, -10.8),
		Vector3(-4.4, 0.0, -15.2),
		Vector3(4.0, 0.0, -15.6),
		Vector3(-2.6, 0.0, -19.8),
		Vector3(2.8, 0.0, -20.2),
		Vector3(3.1, 0.0, -8.2),     # Right-side cover tree for Shot 4 retreat
		Vector3(-4.0, 0.0, -8.0),
	]
	for tp in hero_trunks:
		var y := _ground_y(tp.x, tp.z)
		_spawn_tall_trunk(env_root, Vector3(tp.x, y, tp.z), _rng.randf_range(13.5, 17.5), _rng.randf_range(0.24, 0.36), bark_mat)

	# Real Poly Haven CC0 pine trees (actual needles & branches!) along both sides of the misty trail
	var pine_spots := [
		Vector3(-4.8, 0.0, -6.8),
		Vector3(4.6, 0.0, -5.4),
		Vector3(-4.2, 0.0, -12.4),
		Vector3(4.4, 0.0, -12.8),
		Vector3(-3.4, 0.0, -16.8),
		Vector3(3.5, 0.0, -17.2),
	]
	for ps in pine_spots:
		var pn := _load_gltf_scene(pine_path)
		if pn != null:
			var s := _rng.randf_range(2.6, 4.0)
			pn.position = Vector3(ps.x, _ground_y(ps.x, ps.z) - 0.05, ps.z)
			pn.rotation_degrees.y = _rng.randf_range(0.0, 360.0)
			pn.scale = Vector3(s * 0.9, s * 1.15, s * 0.9)
			env_root.add_child(pn)

	# Real Poly Haven gnarled dead tree trunks in mid-ground
	for dp in [Vector3(-3.0, 0.0, -7.8), Vector3(4.5, 0.0, -13.6), Vector3(-5.0, 0.0, -16.5), Vector3(2.4, 0.0, -14.8)]:
		var n := _load_gltf_scene(dead_trunk_path)
		if n != null:
			n.position = Vector3(dp.x, _ground_y(dp.x, dp.z) - 0.1, dp.z)
			n.rotation_degrees = Vector3(_rng.randf_range(-5, 5), _rng.randf_range(0, 360), _rng.randf_range(-6, 6))
			n.scale = Vector3.ONE * _rng.randf_range(1.6, 2.3)
			env_root.add_child(n)

	# Background forest depth trunks (70 tall trunks creating layered vertical silhouettes in the volumetric fog)
	for i in range(70):
		var wx := _rng.randf_range(-26.0, 26.0)
		var wz := _rng.randf_range(-32.0, 10.0)
		var trail_x := sin(wz * 0.08) * 1.2
		if absf(wx - trail_x) < 3.8:
			wx += (4.4 if wx >= trail_x else -4.4)
		var y := _ground_y(wx, wz)
		_spawn_tall_trunk(env_root, Vector3(wx, y, wz), _rng.randf_range(12.0, 18.0), _rng.randf_range(0.20, 0.36), bark_mat)

	# Poly Haven CC0 boulders, stumps, dry branches, and ferns
	var boulder_path := PACK_NATURE + "/boulder_01/boulder_01_2k.gltf"
	for bp in [Vector3(-3.0, 0.0, -4.0), Vector3(3.4, 0.0, -9.2), Vector3(-3.6, 0.0, -13.8), Vector3(2.9, 0.0, -17.4)]:
		var n := _load_gltf_scene(boulder_path)
		if n != null:
			n.position = Vector3(bp.x, _ground_y(bp.x, bp.z) - 0.15, bp.z)
			n.rotation_degrees.y = _rng.randf_range(0, 360)
			n.scale = Vector3.ONE * _rng.randf_range(0.75, 1.25)
			env_root.add_child(n)

	var stump_path := PACK_NATURE + "/tree_stump_01/tree_stump_01_2k.gltf"
	for sp in [Vector3(2.4, 0.0, -4.8), Vector3(-3.0, 0.0, -12.6)]:
		var n := _load_gltf_scene(stump_path)
		if n != null:
			n.position = Vector3(sp.x, _ground_y(sp.x, sp.z) - 0.05, sp.z)
			n.rotation_degrees.y = _rng.randf_range(0, 360)
			n.scale = Vector3.ONE * 1.15
			env_root.add_child(n)

	var branch_path := PACK_NATURE + "/dry_branches_medium_01/dry_branches_medium_01_2k.gltf"
	for brp in [Vector3(-0.7, 0.0, -4.6), Vector3(0.9, 0.0, -7.2), Vector3(-0.4, 0.0, -11.0), Vector3(1.1, 0.0, -14.2)]:
		var n := _load_gltf_scene(branch_path)
		if n != null:
			n.position = Vector3(brp.x, _ground_y(brp.x, brp.z) + 0.02, brp.z)
			n.rotation_degrees.y = _rng.randf_range(0, 360)
			n.scale = Vector3.ONE * _rng.randf_range(0.9, 1.35)
			env_root.add_child(n)

	var fern_path := PACK_NATURE + "/fern_02/fern_02_2k.gltf"
	for fi in range(30):
		var fz := _rng.randf_range(-21.0, 2.0)
		var side := -1.0 if (fi % 2 == 0) else 1.0
		var fx := sin(fz * 0.08) * 1.2 + side * _rng.randf_range(1.6, 5.2)
		var n := _load_gltf_scene(fern_path)
		if n != null:
			n.position = Vector3(fx, _ground_y(fx, fz) - 0.02, fz)
			n.rotation_degrees.y = _rng.randf_range(0, 360)
			n.scale = Vector3.ONE * _rng.randf_range(0.95, 1.55)
			env_root.add_child(n)

	# Extra low fern cluster right in front of Shot 1 creature's legs so its lower body is concealed in mist + brush
	for extra_f in [Vector3(-1.4, 0.0, -9.8), Vector3(-1.9, 0.0, -10.0), Vector3(-0.9, 0.0, -9.9)]:
		var fn := _load_gltf_scene(fern_path)
		if fn != null:
			fn.position = Vector3(extra_f.x, _ground_y(extra_f.x, extra_f.z) - 0.02, extra_f.z)
			fn.rotation_degrees.y = _rng.randf_range(0, 360)
			fn.scale = Vector3.ONE * 1.75
			env_root.add_child(fn)

	# Abandoned wooden fence posts along left edge of trail
	var wood_mat := StandardMaterial3D.new()
	wood_mat.albedo_color = Color(0.18, 0.15, 0.12)
	wood_mat.roughness = 0.95
	for pi in range(7):
		var pz := -3.5 - float(pi) * 2.8
		var px := sin(pz * 0.08) * 1.2 - 2.45
		var post := MeshInstance3D.new()
		var pm := BoxMesh.new()
		pm.size = Vector3(0.11, 1.18, 0.11)
		post.mesh = pm
		post.material_override = wood_mat
		post.position = Vector3(px, _ground_y(px, pz) + 0.52, pz)
		post.rotation_degrees = Vector3(_rng.randf_range(-6, 6), _rng.randf_range(-8, 8), _rng.randf_range(-10, 10))
		env_root.add_child(post)
		if pi < 6 and pi != 3:
			var rail := MeshInstance3D.new()
			var rm := BoxMesh.new()
			rm.size = Vector3(0.06, 0.08, 2.85)
			rail.mesh = rm
			rail.material_override = wood_mat
			rail.position = Vector3(px, _ground_y(px, pz) + 0.78, pz - 1.4)
			rail.rotation_degrees.x = _rng.randf_range(-4, 4)
			env_root.add_child(rail)

	# Abandoned rusty iron gate looming deep in the fog (z = -17.8)
	var gate := _load_gltf_scene(PACK_CASTLE + "/large_iron_gate/large_iron_gate_2k.gltf")
	if gate != null:
		gate.position = Vector3(0.3, _ground_y(0.3, -17.8), -17.8)
		gate.scale = Vector3.ONE * 0.85
		gate.rotation_degrees.y = 8.0
		env_root.add_child(gate)

	# Cold moonlit volumetric mist backlight deep behind the clearing to make silhouettes pop ominously
	var back_haze := OmniLight3D.new()
	back_haze.name = "DistantMistGlow"
	back_haze.light_color = Color(0.56, 0.70, 0.86)
	back_haze.light_energy = 0.9
	back_haze.omni_range = 20.0
	back_haze.light_volumetric_fog_energy = 2.1
	back_haze.position = Vector3(-0.2, 3.2, -18.4)
	env_root.add_child(back_haze)


func _build_player_rig() -> void:
	player = CharacterBody3D.new()
	player.name = "Player"
	player.position = Vector3(0.0, 0.0, 0.0)
	var cs := CollisionShape3D.new()
	var cap := CapsuleShape3D.new()
	cap.radius = 0.35
	cap.height = 1.75
	cs.shape = cap
	cs.position.y = 0.875
	player.add_child(cs)

	camera = Camera3D.new()
	camera.name = "PlayerCamera"
	camera.position = _base_cam_pos
	camera.fov = 60.0
	camera.near = 0.08
	camera.far = 90.0
	camera.current = true
	player.add_child(camera)

	# Focused warm-tungsten flashlight carving a dramatic Forward+ volumetric cone through cold mist
	flashlight = SpotLight3D.new()
	flashlight.name = "Flashlight"
	flashlight.position = Vector3(0.18, -0.14, -0.08)
	flashlight.light_color = Color(1.0, 0.93, 0.78)
	flashlight.light_energy = _base_fl_energy
	flashlight.spot_range = 24.0
	flashlight.spot_angle = 23.0
	flashlight.spot_attenuation = 1.25
	flashlight.spot_angle_attenuation = 1.75
	flashlight.shadow_enabled = true
	flashlight.shadow_bias = 0.03
	camera.add_child(flashlight)
	if fog_atmo:
		fog_atmo.tune_flashlight(flashlight)

	# Soft wide peripheral spill
	flashlight_spill = SpotLight3D.new()
	flashlight_spill.name = "FlashlightSpill"
	flashlight_spill.position = Vector3(0.18, -0.14, -0.08)
	flashlight_spill.light_color = Color(0.86, 0.90, 0.88)
	flashlight_spill.light_energy = 1.3
	flashlight_spill.spot_range = 10.0
	flashlight_spill.spot_angle = 54.0
	flashlight_spill.spot_attenuation = 1.6
	flashlight_spill.light_volumetric_fog_energy = 0.65
	flashlight_spill.shadow_enabled = false
	camera.add_child(flashlight_spill)

	add_child(player)


func _build_creature_and_director() -> void:
	creature = VibeHorrorKit.add_horror_entity(self, {
		"name": "MistStalker",
		"presence": "hidden_in_fog",
		"visibility_radius": 11.0,
		"eye_glint_intensity": 2.4,
		"silhouette_darkness": 0.11,
		"fog_retreat_speed": 4.8,
		"position": Vector3(-1.5, 0.0, -11.4),
	})
	director = VibeHorrorKit.configure_scare_director(self, player, camera, flashlight, creature, {
		"presence": "hidden_in_fog",
		"visibility_range": 11.0,
		"min_keepout_distance": 6.5,
		"aggression": 0.78,
		"retreat_on_flashlight": true,
		"cover_points": [
			{"pos": [-1.8, 0.0, -11.2], "kind": "tree", "peek_side": 1.0},
			{"pos": [2.2, 0.0, -11.2], "kind": "tree", "peek_side": -1.0},
			{"pos": [-3.6, 0.0, -14.8], "kind": "fog_bank", "peek_side": 1.0},
			{"pos": [3.2, 0.0, -15.4], "kind": "fog_bank", "peek_side": -1.0},
		],
	})
	if director and director.presence_fx:
		director.presence_fx.base_fov = camera.fov
		director.presence_fx.base_flashlight_energy = _base_fl_energy


# =============================================================================
# 5 STAGED FIRST-PERSON STILLS (1920x1080, Forward+ Volumetric Fog)
# =============================================================================
const SHOT_FILES := [
	"01_eyes_in_the_fog.png",
	"02_silhouette_between_trees.png",
	"03_footsteps_empty_fog.png",
	"04_flashlight_retreat.png",
	"05_split_second_reveal.png",
]


func _setup_shot(idx: int) -> void:
	director.set_process(false)
	creature.set_physics_process(true)
	creature.clear_move_goal()
	creature.visible = true
	flashlight.visible = true
	flashlight_spill.visible = true
	flashlight_spill.light_energy = 1.3
	camera.fov = 58.0
	camera.position = _base_cam_pos
	director.presence_fx.base_fov = 58.0
	director.presence_fx.jumpscare_punch = 0.0
	director.presence_fx.hiding_blend = 0.0

	match idx:
		0:
			# 01: EYES IN THE FOG — Monster crouched/hidden behind ferns & left trunk at ~11.6m;
			# lower body concealed by mist & brush, ONLY a vague dark shape and TWO unmistakable
			# reflective pale eyes catch the flashlight beam through dense volumetric fog!
			player.global_position = Vector3(0.0, 0.0, -0.4)
			var cpos := Vector3(-1.35, _ground_y(-1.35, -9.2) - 0.42, -9.2)
			creature.global_position = cpos
			creature.set_anim_state(VibeHorrorCreature.AnimState.FOG_LURK)
			creature.face_toward(camera.global_position, 100.0, 1.0)
			creature.force_eye_glint = 13.5
			camera.look_at(Vector3(-0.45, 1.55, -9.2), Vector3.UP)
			flashlight.light_energy = 9.0
			director.presence_fx.base_flashlight_energy = 9.2
			director.presence_fx.dread_level = 0.42

		1:
			# 02: SILHOUETTE BETWEEN TREES — Tall, wrong, hunched silhouette shifting cleanly in the
			# misty gap between the left trunk (x=-2.6) and center-right trunk (x=0.95) at ~10.4m,
			# backlit by cold moonlit mist so it reads as an eerie shadow, never fully lit.
			player.global_position = Vector3(-0.1, 0.0, -2.0)
			var cpos := Vector3(-0.80, _ground_y(-0.80, -9.6), -9.6)
			creature.global_position = cpos
			creature.set_anim_state(VibeHorrorCreature.AnimState.FOG_LURK)
			creature.face_toward(camera.global_position, 100.0, 1.0)
			creature.force_eye_glint = 1.4
			camera.look_at(Vector3(-0.60, 1.50, -9.6), Vector3.UP)
			flashlight.light_energy = 3.4
			flashlight_spill.light_energy = 0.6
			director.presence_fx.base_flashlight_energy = 6.8
			director.presence_fx.dread_level = 0.54

		2:
			# 03: FOOTSTEPS-ONLY MOMENT — Empty eerie forest trail vanishing into thick swirling
			# volumetric fog, iron gate barely discernible in the mist, NO creature visible.
			player.global_position = Vector3(0.0, 0.0, -2.4)
			creature.visible = false
			creature.global_position = Vector3(16.0, 0.0, -6.0)
			camera.look_at(Vector3(0.3, 1.45, -15.5), Vector3.UP)
			flashlight.light_energy = 10.2
			director.presence_fx.base_flashlight_energy = 10.2
			director.presence_fx.dread_level = 0.28

		3:
			# 04: FLASHLIGHT CATCHING IT & RETREATING — Beam swings right (~9.4m), catching the
			# creature cleanly between the trail edge and right tree (x=1.55, z=-9.6) as it hunches
			# and retreats into the thick fog on the right, glancing back over its shoulder.
			player.global_position = Vector3(-0.4, 0.0, -1.2)
			var cpos := Vector3(1.25, _ground_y(1.25, -8.6), -8.6)
			creature.global_position = cpos
			creature.set_anim_state(VibeHorrorCreature.AnimState.FOG_RETREAT)
			creature.rotation_degrees = Vector3(0.0, 66.0, 0.0)
			creature.force_eye_glint = 4.5
			camera.look_at(Vector3(1.15, 1.60, -8.8), Vector3.UP)
			flashlight.light_energy = 10.5
			director.presence_fx.base_flashlight_energy = 10.5
			director.presence_fx.dread_level = 0.66

		4:
			# 05: SPLIT-SECOND SHADOWED REVEAL — Partial close-in reveal (~2.85m) framed upper-body
			# so lower legs stay out of frame in dark fog: tall hunched silhouette, two unmistakable
			# pale reflective eyes, and one long clawed hand slashing out of the shadow!
			player.global_position = Vector3(0.0, 0.0, -2.6)
			var cpos := Vector3(-0.35, _ground_y(-0.35, -5.55) - 0.15, -5.55)
			creature.global_position = cpos
			creature.set_anim_state(VibeHorrorCreature.AnimState.FOG_SPLIT_REVEAL)
			creature.face_toward(camera.global_position, 100.0, 1.0)
			creature.force_eye_glint = 10.5
			camera.fov = 50.0
			director.presence_fx.base_fov = 50.0
			camera.look_at(Vector3(-0.22, 1.98, -5.55), Vector3.UP)
			camera.rotate_object_local(Vector3.FORWARD, deg_to_rad(-5.0))
			flashlight.light_energy = 3.2
			flashlight_spill.light_energy = 0.35
			director.presence_fx.base_flashlight_energy = 3.2
			director.presence_fx.dread_level = 0.88
			director.presence_fx.jumpscare_punch = 0.28


# =============================================================================
# 26-SECOND MIST CLIP v2: varied first-person beats through the foggy forest
# =============================================================================
# Timeline (seconds):
#   0.0-3.4   walk the trail, glancing left and right; trunks slide past close to the lens
#   3.4-6.2   twig snap on the left -> turn: a long hand curls around a near trunk, lit by the beam
#   6.2-8.6   hand withdraws; walk on; heavy footsteps match the player's steps, then stop
#   8.6-11.2  look down the trail: pale eyes low to the ground in the fog ahead-right
#   11.2-13.2 something crosses fast between trunks, left to right
#  13.2-17.4  look back over the shoulder: tall still shape right behind; look forward; look back: gone
#  17.4-20.2  walk on in near darkness, only the flashlight cone; distant glow off to the left
#  20.2-22.4  dead silence, flashlight flickers, beam sweeps the empty fog
#  22.4-24.9  hunched figure with craned neck and tilted head, arms hanging too long, one lurch closer
#  24.9-26.0  hard cut to black on the stinger
const CLIP_CUT_T := 24.75

# Player steps (seconds) used for the synced-footstep beat.
const CLIP_PLAYER_STEPS := [0.45, 1.05, 1.65, 2.25, 2.85, 6.55, 7.15, 7.75, 8.35, 17.75, 18.4, 19.05, 19.7]


func _build_clip_foreground_trees() -> void:
	var env_root := get_node_or_null("ForestEnvironment")
	if env_root == null:
		return
	var bark := _make_bark_material()
	# Close trunks beside the trail so walking and turning makes them sweep past the lens.
	var spots := [
		[Vector3(-2.05, 0.0, 0.4), 0.30],
		[Vector3(2.15, 0.0, -1.3), 0.27],
		[Vector3(-1.62, 0.0, -2.55), 0.33],   # hand trunk
		[Vector3(2.35, 0.0, -4.3), 0.28],
		[Vector3(-2.45, 0.0, -5.6), 0.26],
		[Vector3(1.95, 0.0, 2.6), 0.30],      # behind the player, seen when looking back
		[Vector3(-2.3, 0.0, 3.1), 0.28],
		[Vector3(-0.95, 0.0, 1.3), 0.36],     # look-back trunk: hides most of the shape behind the player
		[Vector3(0.95, 0.0, -8.9), 0.34],     # reveal trunk: cuts off part of the final glimpse
	]
	for sp in spots:
		var pos: Vector3 = sp[0]
		var before := env_root.get_child_count()
		_spawn_tall_trunk(env_root, Vector3(pos.x, _ground_y(pos.x, pos.z), pos.z), 15.0, float(sp[1]), bark)
		if env_root.get_child_count() > before:
			_clip_fg_trees.append(env_root.get_child(before) as Node3D)

	# Two trunks that frame the side-glance crossing, so a shape slips through the gap.
	for gap in [[Vector3(-1.55, 0.0, -9.4), 0.28], [Vector3(1.35, 0.0, -9.6), 0.30]]:
		var gp: Vector3 = gap[0]
		_spawn_tall_trunk(env_root, Vector3(gp.x, _ground_y(gp.x, gp.z), gp.z), 14.0, float(gap[1]), bark)

	_build_clip_v3_props(env_root, bark)



func _build_clip_v3_props(env_root: Node3D, bark: Material) -> void:
	# Fallen log the player crouches behind.
	_clip_log = Node3D.new()
	_clip_log.name = "ClipLog"
	var log_mesh := MeshInstance3D.new()
	var cyl := CylinderMesh.new()
	cyl.top_radius = 0.36
	cyl.bottom_radius = 0.42
	cyl.height = 3.8
	cyl.radial_segments = 14
	log_mesh.mesh = cyl
	log_mesh.material_override = bark
	log_mesh.rotation_degrees = Vector3(0.0, 0.0, 90.0)
	_clip_log.add_child(log_mesh)
	var lx := 0.15
	var lz := -5.55
	_clip_log.position = Vector3(lx, _ground_y(lx, lz) + 0.38, lz)
	_clip_log.rotation_degrees.y = 8.0
	_clip_log.visible = false
	env_root.add_child(_clip_log)

	# Footprints in the mud that are not the player's: a short trail of long, narrow barefoot prints with claw nicks.
	_clip_prints = Node3D.new()
	_clip_prints.name = "ClipPrints"
	var mud := StandardMaterial3D.new()
	mud.albedo_color = Color(0.010, 0.008, 0.006)
	mud.roughness = 0.55
	var rim := StandardMaterial3D.new()
	rim.albedo_color = Color(0.46, 0.36, 0.24)
	rim.roughness = 0.85
	for i in range(6):
		var side := -1.0 if i % 2 == 0 else 1.0
		var fx := side * 0.16 - 0.22
		var fz := 1.15 - float(i) * 0.34
		var rim_mesh := MeshInstance3D.new()
		var rs := SphereMesh.new()
		rs.radius = 0.11
		rs.height = 0.03
		rim_mesh.mesh = rs
		rim_mesh.material_override = rim
		rim_mesh.scale = Vector3(0.85, 0.10, 2.15)
		rim_mesh.position = Vector3(fx, 0.004, fz)
		rim_mesh.rotation_degrees.y = side * 10.0
		_clip_prints.add_child(rim_mesh)
		var print_mesh := MeshInstance3D.new()
		var sph := SphereMesh.new()
		sph.radius = 0.085
		sph.height = 0.03
		print_mesh.mesh = sph
		print_mesh.material_override = mud
		print_mesh.scale = Vector3(0.78, 0.16, 2.05)
		print_mesh.position = Vector3(fx, 0.012, fz)
		print_mesh.rotation_degrees.y = side * 10.0
		_clip_prints.add_child(print_mesh)
		# heel, slightly narrower and set back
		var heel := MeshInstance3D.new()
		var hs := SphereMesh.new()
		hs.radius = 0.042
		hs.height = 0.024
		heel.mesh = hs
		heel.material_override = mud
		heel.scale = Vector3(0.8, 0.16, 1.15)
		heel.position = Vector3(fx - side * 0.01, 0.013, fz + 0.13)
		_clip_prints.add_child(heel)
		for c in range(3):
			var claw := MeshInstance3D.new()
			var cs := SphereMesh.new()
			cs.radius = 0.016
			cs.height = 0.012
			claw.mesh = cs
			claw.material_override = mud
			claw.scale = Vector3(0.6, 0.2, 1.8)
			claw.position = Vector3(fx + (float(c) - 1.0) * 0.032, 0.013, fz - 0.16)
			_clip_prints.add_child(claw)
	_clip_prints.visible = false
	env_root.add_child(_clip_prints)

	# Low branches overhead for the look-up shot.
	_clip_branches = Node3D.new()
	_clip_branches.name = "ClipBranches"
	for bi in range(5):
		var br := MeshInstance3D.new()
		var bc := CylinderMesh.new()
		bc.top_radius = 0.035
		bc.bottom_radius = 0.07
		bc.height = 3.4 + float(bi % 2) * 0.6
		bc.radial_segments = 7
		br.mesh = bc
		br.material_override = bark
		br.rotation_degrees = Vector3(0.0, 0.0, 78.0 + float(bi) * 6.0)
		br.position = Vector3(-0.3 + float(bi % 2) * 0.4, 3.15 + float(bi) * 0.28, -1.1 - float(bi) * 0.35)
		_clip_branches.add_child(br)
	_clip_branches.visible = false
	env_root.add_child(_clip_branches)

	# Slightly larger eye glints that catch the flashlight during the low-eyes beat.
	var eye_mat := StandardMaterial3D.new()
	eye_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	eye_mat.albedo_color = Color(0.86, 0.92, 1.0)
	eye_mat.emission_enabled = true
	eye_mat.emission = Color(0.75, 0.86, 1.0)
	eye_mat.emission_energy_multiplier = 11.0
	for which in range(2):
		var em := MeshInstance3D.new()
		var es := SphereMesh.new()
		es.radius = 0.115
		es.height = 0.230
		em.mesh = es
		em.material_override = eye_mat
		em.visible = false
		add_child(em)
		if which == 0:
			_clip_eye_l = em
		else:
			_clip_eye_r = em


func _clip_place_eyes(on: bool) -> void:
	if _clip_eye_l == null:
		return
	_clip_eye_l.visible = on
	_clip_eye_r.visible = on
	if not on or creature == null:
		return
	var head := creature.get_head_world_position()
	var fwd := creature.global_transform.basis.z
	fwd.y = 0.0
	if fwd.length() < 0.01:
		fwd = Vector3(0, 0, 1)
	fwd = fwd.normalized()
	var right := Vector3(-fwd.z, 0.0, fwd.x)
	# Anchor to the crawler's body, not the head bone: the crawl pose drops the head
	# under the ground after ~10 s, which buried the glints.
	var body := creature.global_position
	var ez := body.z + 2.6
	var ex := body.x + 0.12
	var base := Vector3(ex, _ground_y(ex, ez) + 0.46, ez)
	_clip_eye_l.global_position = base - Vector3(0.17, 0.0, 0.0)
	_clip_eye_r.global_position = base + Vector3(0.17, 0.0, 0.0)

func _clip_walk_z(t: float) -> float:
	# Integrates the walking speed schedule (piecewise constant) from z = 1.6.
	var keys := [
		[0.0, 3.4, 0.95],
		[3.4, 6.2, 0.18],
		[6.2, 8.6, 0.85],
		[8.6, 11.2, 0.30],
		[11.2, 13.2, 0.20],
		[13.2, 17.4, 0.0],
		[17.4, 20.2, 0.80],
		[20.2, 26.0, 0.0],
	]
	var z := 1.6
	for k in keys:
		var a: float = k[0]
		var b: float = k[1]
		if t <= a:
			break
		z -= float(k[2]) * (minf(t, b) - a)
	return z


func _clip_walk_speed(t: float) -> float:
	return (_clip_walk_z(t - 0.05) - _clip_walk_z(t + 0.05)) / 0.1


func _setup_clip_start() -> void:
	director.set_process(false)
	creature.set_physics_process(true)
	creature.clear_move_goal()
	player.global_position = Vector3(0.0, 0.0, 1.6)
	camera.position = _base_cam_pos
	camera.fov = 62.0
	director.presence_fx.base_fov = 62.0
	flashlight.light_energy = 9.5
	director.presence_fx.base_flashlight_energy = 9.5
	creature.visible = false
	_clip_t = 0.0


func _step_clip(delta: float) -> void:
	_clip_t += delta
	var t := _clip_t

	var pz := _clip_walk_z(t)
	player.global_position.z = pz
	var spd := _clip_walk_speed(t)
	var gait := clampf(spd / 0.8, 0.0, 1.0)
	var bob_y := sin(t * 8.6) * 0.030 * gait
	var sway_x := cos(t * 4.3) * 0.022 * gait
	camera.position = _base_cam_pos + Vector3(sway_x, bob_y, 0.0)
	director.presence_fx._base_cam_pos = camera.position
	var cam_drop := 0.0

	var yaw := 0.0      # degrees, + = left
	var pitch := -4.0   # degrees, - = down
	var fl_e := 9.5
	var spill := 1.3
	var dread := 0.25
	creature.visible = false
	creature.mist_lurch = 0.0

	if t < 3.4:
		# Walking in: slow glances left and right, beam sweeping across near trunks
		var u := t / 3.4
		yaw = sin(t * 1.25) * 24.0
		pitch = -7.0 + sin(t * 0.9) * 2.5
		fl_e = 10.5
		dread = lerpf(0.15, 0.34, u)

	elif t < 6.2:
		# Twig snap left at 3.4 -> turn to the near left trunk: a long-fingered hand curls around it
		var u := (t - 3.4) / 2.8
		var turn := smoothstep(0.0, 0.28, u)
		var back := smoothstep(0.86, 1.0, u)
		yaw = lerpf(lerpf(sin(3.4 * 1.25) * 24.0, 50.0, turn), 8.0, back)
		pitch = lerpf(-6.0, -1.0, turn)
		var trunk := Vector3(-1.62, 0.0, -2.55)
		# Hand creeps out from behind the trunk, curls, then pulls back before the player turns away
		var out := smoothstep(0.22, 0.55, u) * (1.0 - smoothstep(0.74, 0.92, u))
		creature.visible = out > 0.01
		# Body and head stay hidden straight behind the trunk (as seen from the camera);
		# only one long arm reaches around the trunk's right edge toward the lens.
		var cam_xz := Vector3(camera.global_position.x, 0.0, camera.global_position.z)
		var away := (trunk - cam_xz).normalized()
		var side := Vector3(-away.z, 0.0, away.x)   # camera's right, perpendicular to the view line
		var cpos := trunk + away * 0.62
		creature.global_position = Vector3(cpos.x, _ground_y(cpos.x, cpos.z) - 0.28, cpos.z)
		creature.set_anim_state(VibeHorrorCreature.AnimState.FOG_LURK)
		creature.face_toward(camera.global_position, 100.0, delta)
		creature.force_eye_glint = 0.0
		if creature.skeleton:
			var curl := 0.05 * sin(t * 5.0)
			# Put the wrist on the camera-facing side of the trunk, just past its right edge.
			var reach := trunk + side * lerpf(0.10, 0.46, out) - away * lerpf(0.05, 0.40, out)
			reach.y = 1.30 + curl
			var inv := creature.skeleton.global_transform.affine_inverse()
			var pole := trunk + side * 0.9 - away * 0.3 + Vector3(0.0, 0.6, 0.0)
			creature._solve_two_bone("UpperArm_R", "Forearm_R", "Hand_R", inv * reach, inv * pole)
			creature._set_bone_euler("Hand_R", Vector3(lerpf(-10.0, 55.0, out), 0.0, 0.0))
			# other arm tucked behind the trunk
			creature._set_bone_euler("UpperArm_L", Vector3(4.0, 0.0, -4.0))
			creature._set_bone_euler("Forearm_L", Vector3(10.0, 0.0, 0.0))
		fl_e = 11.0
		dread = lerpf(0.36, 0.58, u)

	elif t < 7.7:
		# Walking POV: flashlight sweeps across the trunks beside the trail
		var u := (t - 6.2) / 1.5
		yaw = lerpf(8.0, 0.0, smoothstep(0.0, 0.25, u)) + sin((t - 6.2) * 2.4) * 38.0
		pitch = -3.0 + sin((t - 6.2) * 1.6) * 3.0
		fl_e = 10.0
		dread = lerpf(0.55, 0.60, u)

	elif t < 8.6:
		# Crouch behind a fallen log, beam just clearing its top
		var u := (t - 7.7) / 0.9
		var drop := smoothstep(0.0, 0.45, u)
		yaw = lerpf(sin((7.7 - 6.2) * 2.4) * 38.0, 4.0, drop)
		pitch = lerpf(-6.0, -22.0, drop)
		cam_drop = 0.78 * drop
		if _clip_log:
			_clip_log.visible = true
		fl_e = 8.0
		dread = lerpf(0.60, 0.64, u)

	elif t < 11.2:
		# Eyes low to the ground, ahead-right, body flat in the mist
		var u := (t - 8.6) / 2.6
		var cx := -0.35   # left of the reveal trunk, which otherwise hides the low eyes
		var cz := pz - 8.4   # deeper in the fog so only the eyes read
		creature.visible = true
		creature.global_position = Vector3(cx, _ground_y(cx, cz) - 1.85, cz)
		creature.set_anim_state(VibeHorrorCreature.AnimState.FOG_LOW_CRAWL)
		creature.face_toward(camera.global_position, 100.0, delta)
		creature.force_eye_glint = lerpf(3.0, 16.0, smoothstep(0.1, 0.45, u))
		# Stay low, as if still crouched, so this reads differently from the walking shots.
		var rise := smoothstep(0.0, 0.35, u)
		cam_drop = lerpf(0.72, 0.42, rise)
		if _clip_log:
			_clip_log.visible = u < 0.18
		yaw = lerpf(4.0, -8.0, smoothstep(0.0, 0.5, u))
		pitch = lerpf(-8.0, -14.0, smoothstep(0.0, 0.45, u))
		fl_e = 7.2
		creature.force_eye_glint = lerpf(6.0, 22.0, smoothstep(0.1, 0.45, u))
		dread = lerpf(0.6, 0.72, u)

	elif t < 13.2:
		# Something crosses fast between the trunks, left to right
		var u := (t - 11.2) / 2.0
		var run := smoothstep(0.18, 0.62, u)
		creature.visible = u > 0.14 and u < 0.68
		var cx := lerpf(-3.4, 3.2, run)
		var cz := pz - 4.3
		creature.global_position = Vector3(cx, _ground_y(cx, cz), cz)
		creature.set_anim_state(VibeHorrorCreature.AnimState.FOG_CROSSING)
		creature.rotation.y = -PI * 0.5
		creature.force_eye_glint = 1.2
		# Side glance: the beam is aimed at the gap between two trunks.
		yaw = lerpf(-8.0, 22.0, smoothstep(0.0, 0.28, u)) + lerpf(0.0, -16.0, smoothstep(0.40, 0.85, u))
		pitch = lerpf(-12.0, 2.0, smoothstep(0.0, 0.35, u))
		cam_drop = 0.18
		if _clip_log:
			_clip_log.visible = false
		fl_e = 9.5
		creature.force_eye_glint = 0.4
		dread = lerpf(0.72, 0.80, u)

	elif t < 17.4:
		# Look back over the shoulder: a tall shape stands perfectly still right behind the player.
		# Look forward, then back again: it is gone.
		var u := (t - 13.2) / 4.2
		var to_back := smoothstep(0.04, 0.26, u)
		var to_front := smoothstep(0.52, 0.68, u)
		var back_again := smoothstep(0.76, 0.94, u)
		var back_amt := clampf(to_back - to_front + back_again, 0.0, 1.0)
		yaw = lerpf(4.0, 168.0, back_amt)
		pitch = lerpf(-4.0, 1.0, back_amt)
		var present := u < 0.60
		creature.visible = present
		# Stand just behind the look-back trunk so only a shoulder edge, part of the head and the eyes show.
		var bx := -1.12
		var bz := pz + 7.6
		creature.global_position = Vector3(bx, _ground_y(bx, bz), bz)
		creature.set_anim_state(VibeHorrorCreature.AnimState.FOG_LURK)
		creature.face_toward(camera.global_position, 100.0, delta)
		creature.force_eye_glint = 9.0
		fl_e = 1.1
		spill = 0.2
		dread = lerpf(0.78, 0.88, u)

	elif t < 19.1:
		# Turn back to the front, then look up into the branches
		var u := (t - 17.4) / 1.7
		yaw = lerpf(168.0, 360.0, smoothstep(0.0, 0.28, u))
		if yaw > 180.0:
			yaw -= 360.0
		yaw += lerpf(0.0, -10.0, smoothstep(0.3, 1.0, u))
		pitch = lerpf(-6.0, 48.0, smoothstep(0.22, 0.85, u))
		if _clip_branches:
			_clip_branches.visible = true
			_clip_branches.global_position = Vector3(player.global_position.x, 0.0, pz)
		fl_e = 8.5
		spill = 0.7
		dread = 0.84

	elif t < 20.6:
		# Close shot of footprints in the mud that are not the player's
		var u := (t - 19.1) / 1.5
		var down := smoothstep(0.0, 0.38, u)
		yaw = lerpf(-10.0, 6.0, down)
		pitch = lerpf(48.0, -62.0, down)
		cam_drop = 0.35 * down
		if _clip_branches:
			_clip_branches.visible = u < 0.25
		if _clip_prints:
			_clip_prints.visible = true
			_clip_prints.global_position = Vector3(player.global_position.x, _ground_y(player.global_position.x, pz - 0.6), pz - 0.55)
		fl_e = 9.0
		spill = 0.8
		dread = 0.88

	elif t < 22.4:
		# Dead silence: flashlight flicker, beam held on a trunk to the side
		var u := (t - 20.6) / 1.8
		var up := smoothstep(0.0, 0.35, u)
		yaw = lerpf(6.0, 42.0, up)
		pitch = lerpf(-62.0, -2.0, up)
		cam_drop = 0.35 * (1.0 - up)
		if _clip_prints:
			_clip_prints.visible = u < 0.22
		var flick := 0.18 if (sin(t * 31.0) > 0.35 or sin(t * 17.0) > 0.82) else 1.0
		# Hold the beam almost out around 22 s so that second is a dropout, not the same lit trunk as 21 s.
		if t >= 21.82 and t < 22.28:
			flick = 0.04
		fl_e = 8.0 * flick
		spill = 0.45 * flick
		dread = lerpf(0.88, 0.94, u)

	else:
		# Final glimpse: tall hunched figure, elongated neck, head tilted wrong, arms hanging too long,
		# one lurch toward the camera, then a hard cut to black.
		var u := clampf((t - 22.4) / (CLIP_CUT_T - 22.4), 0.0, 1.0)
		var lurch := smoothstep(0.42, 0.86, u)
		# Split-second glimpse only: it appears late and the hard cut follows almost immediately.
		creature.visible = t >= 23.75 and t < CLIP_CUT_T
		var cz := pz - lerpf(5.6, 4.9, lurch)
		var cx := -0.05   # mostly beside the reveal trunk, still partly cut by it
		creature.global_position = Vector3(cx, _ground_y(cx, cz), cz)
		creature.set_anim_state(VibeHorrorCreature.AnimState.FOG_HUNCH_LUNGE)
		creature.mist_lurch = lurch
		creature.face_toward(camera.global_position, 100.0, delta)
		creature.force_eye_glint = 9.0
		yaw = -4.0 + sin(t * 41.0) * 0.8 * lurch
		pitch = 6.0
		# Before the figure appears, look up into the branches so 23 s is not the same fog view as 22 s.
		var look_up := 1.0 - smoothstep(23.45, 23.72, t)
		if t < 23.72:
			yaw = lerpf(yaw, -28.0, look_up)
			pitch = lerpf(pitch, 46.0, look_up)
			if _clip_branches:
				_clip_branches.visible = true
				_clip_branches.global_position = Vector3(player.global_position.x, 0.0, pz)
		fl_e = 6.2 if (sin(t * 48.0) > -0.3) else 2.2
		creature.scale = Vector3(0.52, 1.28, 0.62)
		spill = 0.2
		director.presence_fx.jumpscare_punch = 0.22 * lurch
		dread = 0.96

	if t < 7.7 or t >= 11.2:
		if _clip_log:
			_clip_log.visible = false
	if (t < 17.4 or t >= 19.4) and not (t >= 22.4 and t < 23.72):
		if _clip_branches:
			_clip_branches.visible = false
	if t < 19.1 or t >= 20.9:
		if _clip_prints:
			_clip_prints.visible = false
	if t < 22.4:
		creature.scale = Vector3.ONE
	_clip_place_eyes(t >= 8.6 and t < 11.2 and creature.visible)

	camera.position.y -= cam_drop
	director.presence_fx._base_cam_pos = camera.position
	camera.rotation = Vector3(deg_to_rad(pitch + bob_y * 20.0), deg_to_rad(yaw), 0.0)
	if OS.get_cmdline_user_args().has("--mist-debug"):
		var hp := Vector3.ZERO
		if creature.skeleton and creature.skeleton.find_bone("Head") >= 0:
			hp = creature.skeleton.global_transform * creature.skeleton.get_bone_global_pose(creature.skeleton.find_bone("Head")).origin
		var sp := camera.unproject_position(hp) if not camera.is_position_behind(hp) else Vector2(-1, -1)
		for bn in ["Hand_R", "Hand_L", "Forearm_R"]:
			var bi := creature.skeleton.find_bone(bn)
			var wp: Vector3 = creature.skeleton.global_transform * creature.skeleton.get_bone_global_pose(bi).origin
			sp = camera.unproject_position(wp) if not camera.is_position_behind(wp) else Vector2(-1, -1)
			print("DBG   ", bn, " ", wp, " screen=", sp)
		print("DBG t=%.2f vis=%s cpos=%s head=%s screen=%s cam=%s yaw=%.1f" % [t, creature.visible, creature.global_position, hp, sp, camera.global_position, yaw])
	flashlight.light_energy = fl_e
	flashlight_spill.light_energy = spill
	director.presence_fx.base_flashlight_energy = fl_e
	director.presence_fx.dread_level = dread
	if _blackout:
		_blackout.visible = t >= CLIP_CUT_T


func _process(delta: float) -> void:
	if _shot_mode:
		_shot_wait -= 1
		if _shot_wait == 0:
			DirAccess.make_dir_recursive_absolute(_shot_out_dir)
			var img := get_viewport().get_texture().get_image()
			var out_path := _shot_out_dir.path_join(SHOT_FILES[_shot_index])
			img.save_png(out_path)
			print("SAVED_MIST_SHOT: ", out_path)
			_shot_index += 1
			if _shot_index >= SHOT_FILES.size():
				get_tree().quit()
			else:
				_setup_shot(_shot_index)
				_shot_wait = 6
		return

	if _clip_mode:
		if not _seg_dir.is_empty():
			_segment_frame()
			return
		_step_clip(delta)
		return

	_handle_interactive_fps(delta)


func _segment_frame() -> void:
	# One drawn frame per call. Pre-roll already applied the steps before the segment, and
	# every saved frame applies one more step first, same as a continuous run.
	if not _seg_warm:
		# The first drawn callback happens before the viewport has rendered; skip it.
		_seg_warm = true
		return
	if _seg_frame >= _seg_end_frame:
		print("MISTSEG done ", _seg_saved, " frames")
		get_tree().quit()
		return
	if _seg_warm_left > 0:
		# Hold the first frame of the segment on screen for several drawn frames without
		# advancing time, so the volumetric fog has fully settled before anything is saved.
		if _seg_warm_left == SEG_WARMUP_FRAMES:
			_step_clip(1.0 / CLIP_FPS)
		_seg_warm_left -= 1
		return
	if _seg_frame > _seg_start_frame or _seg_saved > 0:
		_step_clip(1.0 / CLIP_FPS)
	var img := get_viewport().get_texture().get_image()
	img.save_png(_seg_dir.path_join("f_%04d.png" % _seg_frame))
	_seg_saved += 1
	_seg_frame += 1
	if _seg_saved % 10 == 0:
		print("MISTSEG saved ", _seg_saved, " last frame ", _seg_frame - 1)


func _handle_interactive_fps(delta: float) -> void:
	var dir := Vector3.ZERO
	if Input.is_key_pressed(KEY_W): dir -= camera.global_transform.basis.z
	if Input.is_key_pressed(KEY_S): dir += camera.global_transform.basis.z
	if Input.is_key_pressed(KEY_A): dir -= camera.global_transform.basis.x
	if Input.is_key_pressed(KEY_D): dir += camera.global_transform.basis.x
	dir.y = 0.0
	if dir.length() > 0.01:
		player.velocity = dir.normalized() * 3.0
		player.move_and_slide()
		player.global_position.y = _ground_y(player.global_position.x, player.global_position.z)
	if Input.is_key_pressed(KEY_LEFT):
		camera.rotation.y += 1.6 * delta
	if Input.is_key_pressed(KEY_RIGHT):
		camera.rotation.y -= 1.6 * delta
