extends Node3D

## Vibe Horror Kit — Dark Facility Demo & Automated Playtest Harness.
## Demonstrates:
##  - Multi-room dark facility with blind corners, recessed doorways, ceiling vents, and hiding closet
##  - Covert stalking (doorway peek, ceiling cling — never idling in the open flashlight)
##  - Fake-outs (footsteps behind, door creak, whisper, flashlight flicker)
##  - Full-reveal jumpscare with jaw unhinge, claws, stinger audio, FOV punch, chromatic aberration & radial blur
##  - Closet hiding mechanic with slat vignette & heartbeat

var player: CharacterBody3D
var camera: Camera3D
var flashlight: SpotLight3D
var creature: VibeHorrorCreature
var director: VibeScareDirector
var hiding_spot: VibeHidingSpot
var hud_label: Label
var _hide_hud: bool = false
var _js_lock: bool = true
var _js_cam_basis: Basis = Basis.IDENTITY
var _js_hold: bool = false
var _js_aimed: bool = false

var _auto_playtest: bool = false
var _clip_mode: bool = false
var _clip_time: float = 0.0
var _clip_stage: int = 0
var _clip_lunge_start: Vector3 = Vector3.ZERO
var _shot_dir: String = "/workspace/vibe-horror/docs/horror-kit"
var _pt_step: int = 0
var _pt_timer: float = 0.0
var _yaw: float = 0.0
var _pitch: float = 0.0
var _concrete_mat: StandardMaterial3D
var _rust_mat: StandardMaterial3D
var _floor_mat: StandardMaterial3D
var _metal_mat: StandardMaterial3D
var _ceiling_mat: StandardMaterial3D


func _ready() -> void:
	for arg in OS.get_cmdline_user_args():
		if arg == "--playtest":
			_auto_playtest = true
		elif arg.begins_with("--shot-dir="):
			_shot_dir = arg.substr(11)
		elif arg == "--clip":
			_clip_mode = true

	_setup_environment()
	_build_materials()
	_build_facility()
	_setup_player()
	_setup_horror_kit()
	_setup_hud()

	if _clip_mode:
		_hide_hud = true
		if hud_label:
			hud_label.get_parent().visible = false
		_setup_shot_1_doorway_peek()
		creature.set_physics_process(true)
		process_priority = 20 # run after the presence FX so the clip's camera sway is kept
		director.set_physics_process(false)
		director.set_process(false)
		director.trigger_fakeout("footsteps_behind")
		print("[CLIP] stalk start")

	if _auto_playtest:
		DirAccess.make_dir_recursive_absolute(_shot_dir)
		_hide_hud = true
		if hud_label:
			hud_label.get_parent().visible = false
		print("[PLAYTEST] Starting scripted horror demo capture -> ", _shot_dir)
		# Begin with doorway stalk shot
		_setup_shot_1_doorway_peek()


func _setup_environment() -> void:
	var we := WorldEnvironment.new()
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color(0.012, 0.015, 0.022)
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.09, 0.105, 0.13)
	env.ambient_light_energy = 0.20
	env.tonemap_mode = Environment.TONE_MAPPER_ACES
	env.tonemap_exposure = 1.0
	env.fog_enabled = true
	env.fog_light_color = Color(0.03, 0.036, 0.046)
	env.fog_density = 0.03
	# Forward+ atmosphere: volumetric fog that catches the flashlight beam, SSAO in
	# corners and contact points, SDFGI bounce, TAA. Ignored by Compatibility.
	env.volumetric_fog_enabled = true
	env.volumetric_fog_density = 0.018
	env.volumetric_fog_albedo = Color(0.62, 0.66, 0.72)
	env.volumetric_fog_emission = Color(0.004, 0.005, 0.007)
	env.volumetric_fog_anisotropy = 0.55
	env.volumetric_fog_length = 32.0
	env.ssao_enabled = true
	env.ssao_radius = 1.1
	env.ssao_intensity = 3.0
	env.ssao_power = 1.6
	env.sdfgi_enabled = true
	env.sdfgi_cascades = 4
	env.sdfgi_energy = 0.8
	env.sdfgi_bounce_feedback = 0.4
	get_viewport().use_taa = true
	env.glow_enabled = true
	env.glow_intensity = 0.35
	env.glow_bloom = 0.12
	we.environment = env
	add_child(we)


func _make_noise_texture(seed_val: int, base_col: Color, contrast: float, grime: bool = false) -> ImageTexture:
	var n := FastNoiseLite.new()
	n.seed = seed_val
	n.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	n.frequency = 0.045
	n.fractal_octaves = 4
	var sz := 256
	var img := Image.create(sz, sz, false, Image.FORMAT_RGB8)
	for y in range(sz):
		for x in range(sz):
			var v := (n.get_noise_2d(float(x), float(y)) + 1.0) * 0.5
			var streak := 1.0
			if grime:
				# Vertical water/rust drips
				var d := (n.get_noise_2d(float(x) * 3.5, float(y) * 0.25) + 1.0) * 0.5
				streak = lerpf(0.62, 1.08, d)
			var f := clampf(lerpf(1.0 - contrast, 1.0 + contrast, v) * streak, 0.15, 1.35)
			img.set_pixel(x, y, Color(clampf(base_col.r * f, 0, 1), clampf(base_col.g * f, 0, 1), clampf(base_col.b * f, 0, 1)))
	img.generate_mipmaps()
	return ImageTexture.create_from_image(img)


func _env_tex(name: String) -> Texture2D:
	var candidates := [
		"res://assets/env/" + name,
		"res://vibe_kit/horror/assets/env/" + name,
		"/workspace/vibe-horror/sidecars/vibe_kit/horror/assets/env/" + name,
		"res://assets/megascans_local/" + name,
		"/workspace/vibe-horror/sidecars/vibe_kit/horror/assets/megascans_local/" + name,
	]
	for c in candidates:
		var abs_p: String = ProjectSettings.globalize_path(c) if c.begins_with("res://") else c
		if FileAccess.file_exists(abs_p):
			var img := Image.load_from_file(abs_p)
			if img and not img.is_empty():
				img.generate_mipmaps()
				return ImageTexture.create_from_image(img)
	push_warning("Missing env texture " + name)
	return null


func _pbr(prefix: String, tint: Color, uv_scale: float, metallic: float = 0.0, rough_mul: float = 1.0) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_texture = _env_tex(prefix + "_albedo.jpg")
	m.albedo_color = tint
	var n := _env_tex(prefix + "_normal.jpg")
	if n:
		m.normal_enabled = true
		m.normal_texture = n
		m.normal_scale = 1.0
	var r := _env_tex(prefix + "_rough.jpg")
	if r:
		m.roughness_texture = r
	m.roughness = rough_mul
	m.metallic = metallic
	m.uv1_triplanar = true
	m.uv1_world_triplanar = true
	m.uv1_scale = Vector3(uv_scale, uv_scale, uv_scale)
	m.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
	return m


func _build_materials() -> void:
	# Real CC0 PBR sets (ambientCG / Poly Haven), world-triplanar so box faces tile consistently
	# Optional local-only Megascans stone (Fab Standard License, gitignored). Falls back to the CC0 concrete.
	if _env_tex("stone_wall_albedo.jpg") != null:
		_concrete_mat = _pbr("stone_wall", Color(1.25, 1.22, 1.16), 0.30)
	else:
		_concrete_mat = _pbr("concrete_wall", Color(0.78, 0.79, 0.80), 0.42)
	_floor_mat = _pbr("tiles", Color(0.62, 0.64, 0.64), 0.55, 0.0, 0.85)
	_rust_mat = _pbr("rust", Color(0.85, 0.80, 0.76), 0.7, 0.55)
	_metal_mat = _pbr("metal", Color(0.9, 0.92, 0.95), 0.8, 0.7)
	_ceiling_mat = _pbr("concrete_floor", Color(0.62, 0.62, 0.62), 0.38)


func _add_decal(tex_name: String, pos: Vector3, size: Vector2, rot_deg: Vector3, alpha: float = 1.0) -> void:
	var mi := MeshInstance3D.new()
	var q := QuadMesh.new()
	q.size = size
	mi.mesh = q
	var m := StandardMaterial3D.new()
	m.albedo_texture = _env_tex(tex_name)
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.albedo_color = Color(1, 1, 1, alpha)
	m.roughness = 0.55
	m.shading_mode = BaseMaterial3D.SHADING_MODE_PER_PIXEL
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	mi.material_override = m
	mi.position = pos
	mi.rotation_degrees = rot_deg
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mi)


func _add_debris() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 4242
	var rubble := _pbr("concrete_floor", Color(0.55, 0.54, 0.52), 1.6)
	# Broken concrete chunks and litter along the corridor edges
	for i in range(46):
		var mi := MeshInstance3D.new()
		var bm := BoxMesh.new()
		var sc := rng.randf_range(0.05, 0.20)
		bm.size = Vector3(sc * rng.randf_range(0.7, 1.6), sc * rng.randf_range(0.35, 0.8), sc * rng.randf_range(0.7, 1.5))
		mi.mesh = bm
		mi.material_override = rubble
		var side := -1.0 if rng.randf() < 0.5 else 1.0
		var x := side * rng.randf_range(1.25, 2.1) if rng.randf() < 0.8 else rng.randf_range(-1.8, 1.8)
		mi.position = Vector3(x, bm.size.y * 0.5, rng.randf_range(-19.0, 2.0))
		mi.rotation_degrees = Vector3(rng.randf_range(-12, 12), rng.randf_range(0, 360), rng.randf_range(-12, 12))
		add_child(mi)
	# Paper sheets
	for i in range(14):
		var p := MeshInstance3D.new()
		var pm := PlaneMesh.new()
		pm.size = Vector2(rng.randf_range(0.16, 0.24), rng.randf_range(0.22, 0.3))
		p.mesh = pm
		var pmat := StandardMaterial3D.new()
		pmat.albedo_color = Color(0.62, 0.60, 0.54)
		pmat.roughness = 0.9
		p.material_override = pmat
		p.position = Vector3(rng.randf_range(-2.0, 2.0), 0.004, rng.randf_range(-18.0, 1.0))
		p.rotation_degrees = Vector3(0, rng.randf_range(0, 360), 0)
		add_child(p)
	# Grime: floor stains, wall drips under the ceiling line, dark corners
	for g in [
		[Vector3(0.4, 0.006, -3.0), Vector2(1.6, 1.3), 0.9],
		[Vector3(-1.2, 0.006, -8.4), Vector2(1.3, 1.6), 0.85],
		[Vector3(1.1, 0.006, -12.5), Vector2(1.8, 1.4), 0.9],
		[Vector3(-0.3, 0.006, -16.0), Vector2(1.5, 1.8), 0.8],
		[Vector3(-4.8, 0.006, -7.0), Vector2(2.2, 2.0), 0.95],
	]:
		_add_decal("grime_decal.png", g[0], g[1], Vector3(-90, 0, 0), g[2])
	for d in [
		[Vector3(-2.21, 2.3, -3.0), Vector2(1.2, 2.2), Vector3(0, 90, 0)],
		[Vector3(-2.21, 2.1, -12.6), Vector2(1.0, 2.4), Vector3(0, 90, 0)],
		[Vector3(2.21, 2.2, -6.0), Vector2(1.3, 2.3), Vector3(0, -90, 0)],
		[Vector3(2.21, 2.3, -16.5), Vector2(1.1, 2.2), Vector3(0, -90, 0)],
		[Vector3(-2.21, 2.0, -0.2), Vector2(0.9, 2.6), Vector3(0, 90, 0)],
	]:
		_add_decal("drip_decal.png", d[0], d[1], d[2], 0.9)


func _add_box(pos: Vector3, sz: Vector3, mat: Material, with_col: bool = true) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = sz
	mi.mesh = bm
	mi.material_override = mat
	mi.position = pos
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
	add_child(mi)
	if with_col:
		var sb := StaticBody3D.new()
		sb.position = pos
		var cs := CollisionShape3D.new()
		var bs := BoxShape3D.new()
		bs.size = sz
		cs.shape = bs
		sb.add_child(cs)
		add_child(sb)
	return mi


func _build_facility() -> void:
	# Floor & Ceiling (main corridor z = +4 to -22, plus T-junction & side rooms)
	_add_box(Vector3(0.0, -0.2, -9.0), Vector3(18.0, 0.4, 28.0), _floor_mat)
	_add_box(Vector3(0.0, 3.8, -9.0), Vector3(18.0, 0.4, 28.0), _ceiling_mat)
	_add_debris()

	# Back wall behind player
	_add_box(Vector3(0.0, 1.8, 3.5), Vector3(5.4, 3.8, 0.4), _concrete_mat)
	# Far T-junction back wall
	_add_box(Vector3(0.0, 1.8, -21.5), Vector3(16.0, 3.8, 0.4), _concrete_mat)

	# Left corridor wall WITH recessed doorway openings at z=-6..-8.2 and z=-14..-16.2
	_add_box(Vector3(-2.4, 1.8, -1.2), Vector3(0.35, 3.8, 9.6), _concrete_mat)
	_add_box(Vector3(-2.4, 1.8, -11.1), Vector3(0.35, 3.8, 5.8), _concrete_mat)
	_add_box(Vector3(-2.4, 3.25, -7.1), Vector3(0.45, 0.9, 2.2), _rust_mat) # Door header 1
	_add_box(Vector3(-2.4, 3.25, -15.1), Vector3(0.45, 0.9, 2.2), _rust_mat) # Door header 2
	# Dark side room 1 (left, z=-5..-9.5, x=-2.4..-7.5)
	_add_box(Vector3(-7.5, 1.8, -7.2), Vector3(0.4, 3.8, 5.2), _concrete_mat)
	_add_box(Vector3(-5.0, 1.8, -4.8), Vector3(5.2, 3.8, 0.35), _concrete_mat)
	_add_box(Vector3(-5.0, 1.8, -9.6), Vector3(5.2, 3.8, 0.35), _concrete_mat)
	# Heavy rusted doorframe jambs (provides crisp silhouette cover for doorway peek!)
	_add_box(Vector3(-2.22, 1.4, -6.0), Vector3(0.24, 2.8, 0.22), _rust_mat)
	_add_box(Vector3(-2.22, 1.4, -8.2), Vector3(0.24, 2.8, 0.22), _rust_mat)

	# Right corridor wall WITH recessed doorway at z=-10..-12.2
	_add_box(Vector3(2.4, 1.8, -3.2), Vector3(0.35, 3.8, 13.6), _concrete_mat)
	_add_box(Vector3(2.4, 1.8, -15.2), Vector3(0.35, 3.8, 6.0), _concrete_mat)
	_add_box(Vector3(2.4, 3.25, -11.1), Vector3(0.45, 0.9, 2.2), _rust_mat)
	# Dark side room 2 (right)
	_add_box(Vector3(7.5, 1.8, -11.1), Vector3(0.4, 3.8, 5.0), _concrete_mat)
	_add_box(Vector3(5.0, 1.8, -8.8), Vector3(5.2, 3.8, 0.35), _concrete_mat)
	_add_box(Vector3(5.0, 1.8, -13.4), Vector3(5.2, 3.8, 0.35), _concrete_mat)

	# Structural concrete ceiling beams / rafters & vent pipes (cover for ceiling crawl!)
	for z_rib in [-1.5, -5.0, -9.0, -13.0, -17.0]:
		_add_box(Vector3(0.0, 3.35, z_rib), Vector3(4.8, 0.38, 0.42), _rust_mat, false)
		_add_box(Vector3(-2.15, 1.8, z_rib), Vector3(0.28, 3.4, 0.38), _rust_mat, false)
		_add_box(Vector3(2.15, 1.8, z_rib), Vector3(0.28, 3.4, 0.38), _rust_mat, false)
	# Overhead vent duct running down ceiling center-right
	_add_box(Vector3(0.95, 3.48, -9.0), Vector3(0.75, 0.38, 22.0), _metal_mat, false)

	# Industrial props (crates & metal locker hiding spot)
	_add_box(Vector3(1.55, 0.55, -7.2), Vector3(0.95, 1.1, 0.95), _rust_mat)
	_add_box(Vector3(-1.65, 0.45, -11.8), Vector3(0.85, 0.9, 1.2), _metal_mat)

	# Hiding locker alcove on right wall at z = -3.4
	_add_box(Vector3(1.85, 1.2, -2.75), Vector3(0.9, 2.4, 0.12), _metal_mat)
	_add_box(Vector3(1.85, 1.2, -4.05), Vector3(0.9, 2.4, 0.12), _metal_mat)
	_add_box(Vector3(1.85, 2.4, -3.4), Vector3(0.9, 0.12, 1.4), _metal_mat)

	# Dim cold practical ceiling lights (weak pools of light, lots of shadow)
	var l1 := OmniLight3D.new()
	l1.position = Vector3(0.0, 3.1, -4.2)
	l1.light_color = Color(0.68, 0.78, 0.86)
	l1.light_energy = 0.55
	l1.omni_range = 7.5
	l1.shadow_enabled = true
	add_child(l1)

	var l2 := OmniLight3D.new()
	l2.position = Vector3(0.0, 3.1, -14.2)
	l2.light_color = Color(0.82, 0.48, 0.35) # Dim failing emergency sodium lamp far down hall
	l2.light_energy = 0.7
	l2.omni_range = 8.0
	l2.shadow_enabled = true
	add_child(l2)

	# Subtle dim backlight inside left side room so creature silhouette pops in doorway!
	var l_room := OmniLight3D.new()
	l_room.position = Vector3(-5.2, 2.4, -7.2)
	l_room.light_color = Color(0.45, 0.58, 0.72)
	l_room.light_energy = 0.45
	l_room.omni_range = 5.5
	add_child(l_room)


func _setup_player() -> void:
	player = CharacterBody3D.new()
	player.name = "Player"
	player.position = Vector3(0.25, 0.0, 0.5)
	var cs := CollisionShape3D.new()
	var cap := CapsuleShape3D.new()
	cap.radius = 0.35
	cap.height = 1.75
	cs.shape = cap
	cs.position = Vector3(0.0, 0.875, 0.0)
	player.add_child(cs)

	camera = Camera3D.new()
	camera.name = "PlayerCamera"
	camera.position = Vector3(0.0, 1.62, 0.0)
	camera.fov = 74.0
	camera.near = 0.08
	player.add_child(camera)

	flashlight = SpotLight3D.new()
	flashlight.name = "Flashlight"
	flashlight.position = Vector3(0.16, -0.10, -0.08)
	flashlight.light_color = Color(0.95, 0.94, 0.88)
	flashlight.light_energy = 5.0
	flashlight.spot_range = 24.0
	flashlight.spot_angle = 19.0
	flashlight.spot_angle_attenuation = 1.1
	flashlight.shadow_enabled = true
	camera.add_child(flashlight)

	add_child(player)


func _setup_horror_kit() -> void:
	# Spawn creature out of sight inside dark side room 1
	creature = VibeHorrorKit.add_horror_entity(self, {
		"name": "HollowStalker",
		"position": Vector3(-3.2, 0.0, -7.1),
		"stutter_movement": true,
		"freeze_when_watched": false,
	})

	# Configure AI Scare Director with cover points (doorways, corners, ceiling, shadows)
	director = VibeHorrorKit.configure_scare_director(self, player, camera, flashlight, creature, {
		"aggression": 0.78,
		"jumpscare_cooldown": 20.0,
		"fakeout_cooldown": 8.0,
		"retreat_on_flashlight": not (_auto_playtest or _clip_mode),
		"cover_points": [
			{"pos": Vector3(-2.35, 0.0, -6.45), "kind": "doorway", "peek_side": 1.0},
			{"pos": Vector3(2.35, 0.0, -10.55), "kind": "doorway", "peek_side": -1.0},
			{"pos": Vector3(-0.35, 3.15, -8.2), "kind": "ceiling", "normal": Vector3(0.0, -1.0, 0.0)},
			{"pos": Vector3(-2.6, 0.0, -17.5), "kind": "corner", "peek_side": 1.0},
			{"pos": Vector3(3.4, 0.0, -11.5), "kind": "shadow"},
		],
	})

	hiding_spot = VibeHorrorKit.add_hiding_spot(
		self,
		Transform3D(Basis.IDENTITY, Vector3(1.85, 0.0, -3.4)),
		"closet"
	)


func _setup_hud() -> void:
	var cl := CanvasLayer.new()
	cl.layer = 60
	hud_label = Label.new()
	hud_label.position = Vector2(18, 16)
	hud_label.add_theme_font_size_override("font_size", 15)
	hud_label.add_theme_color_override("font_color", Color(0.78, 0.82, 0.85, 0.72))
	cl.add_child(hud_label)
	add_child(cl)
	if _hide_hud:
		cl.visible = false


# --- Scripted Playtest Shots ---

func _setup_shot_1_doorway_peek() -> void:
	creature.set_physics_process(true)
	player.global_position = Vector3(0.05, 0.0, -4.1)
	camera.rotation_degrees = Vector3(-1.0, 24.0, 0.0) # Sweeping flashlight edge across left dark doorway
	flashlight.visible = true
	flashlight.light_energy = 6.0
	director.presence_fx.dread_level = 0.38
	director.trigger_stalk("doorway")
	# Half-concealed behind the left doorframe jamb at z=-6.0, leaning head & claws out into doorway shadow
	creature.global_position = Vector3(-2.22, 0.0, -6.45)
	creature.face_toward(player.global_position, 100.0, 1.0)
	creature.set_peek_side(-1.0)
	creature.set_anim_state(VibeHorrorCreature.AnimState.STALK_PEEK)
	camera.look_at(creature.get_head_world_position() + Vector3(-0.25, -0.35, 0.0), Vector3.UP)
	director.presence_fx.base_flashlight_energy = flashlight.light_energy
	hud_label.text = "SECTOR 09 LAB  |  PHASE: BUILD_UP (DOORWAY STALK)  |  TENSION: 44%"


func _setup_shot_2_ceiling_lurk() -> void:
	creature.set_physics_process(true)
	director._set_phase(VibeScareDirector.Phase.BUILD_UP)
	player.global_position = Vector3(0.15, 0.0, -3.2)
	camera.rotation_degrees = Vector3(20.0, 4.0, 0.0) # Glancing up at overhead ceiling rafters/vent after fake-out
	flashlight.visible = true
	flashlight.light_energy = 5.2
	director.trigger_fakeout("light_flicker")
	director.trigger_fakeout("footsteps_behind")
	director.presence_fx.dread_level = 0.52
	creature.set_wall_surface(Vector3.DOWN, Vector3(-0.25, 2.95, -7.6))
	creature.rotation_degrees = Vector3(0.0, 186.0, 0.0)
	camera.look_at(Vector3(-0.3, 2.9, -6.4), Vector3.UP)
	director.presence_fx.base_flashlight_energy = flashlight.light_energy
	# Cold rim from behind and above so the ceiling shape reads as a creature
	if not has_node("CeilingRim"):
		var rim := SpotLight3D.new()
		rim.name = "CeilingRim"
		add_child(rim)
		rim.global_position = Vector3(-0.9, 3.45, -8.9)
		rim.light_color = Color(0.62, 0.74, 1.0)
		rim.light_energy = 22.0
		rim.spot_range = 4.5
		rim.spot_angle = 38.0
		rim.shadow_enabled = true
		rim.look_at(Vector3(-0.25, 2.85, -7.5), Vector3.UP)
	hud_label.text = "SECTOR 09 LAB  |  PHASE: BUILD_UP (CEILING LURK + FAKE-OUT)  |  TENSION: 68%"


func _setup_shot_3_creature_flashlight() -> void:
	creature.set_physics_process(true)
	# Close inspection in recessed doorway so gaunt sculpt, elongated fingers, ribcage & sunken eyes read clearly
	player.global_position = Vector3(0.10, 0.0, -5.3)
	camera.rotation_degrees = Vector3(7.0, 27.0, 0.0)
	flashlight.visible = true
	flashlight.light_energy = 7.0
	director.presence_fx.dread_level = 0.40
	creature.clear_wall_surface()
	creature.global_position = Vector3(-1.75, 0.0, -7.0)
	creature.face_toward(player.global_position, 100.0, 1.0)
	creature.set_anim_state(VibeHorrorCreature.AnimState.IDLE_TWITCH)
	camera.look_at(creature.get_head_world_position() + Vector3(0.0, -0.12, 0.0), Vector3.UP)
	camera.fov = 46.0
	director.presence_fx.base_fov = 46.0
	flashlight.light_energy = 9.0
	director.presence_fx.base_flashlight_energy = flashlight.light_energy
	hud_label.text = "HOLLOW STALKER  |  FLASHLIGHT REVEAL  |  20-BONE RIGGED ANATOMY"


func _setup_shot_4_jumpscare() -> void:
	creature.set_physics_process(true)
	player.global_position = Vector3(0.0, 0.0, -10.2)
	camera.rotation_degrees = Vector3(0.0, 0.0, 0.0)
	flashlight.visible = true
	flashlight.light_energy = 3.2
	director.presence_fx.base_flashlight_energy = 3.2
	director.trigger_jumpscare(true)
	_js_hold = true
	# Face-to-face: the head sits ~1.9m up in the lunge, so put it just under a metre
	# from the lens and aim straight at it. The face has to fill the frame.
	creature.global_position = Vector3(0.0, 0.0, -11.35)
	creature.face_toward(camera.global_position, 100.0, 1.0)
	var hp: Vector3 = creature.get_head_world_position()
	camera.position = Vector3(camera.position.x, 1.88, camera.position.z)
	director.presence_fx._base_cam_pos = camera.position
	camera.look_at(hp + Vector3(0.0, -0.05, 0.0), Vector3.UP)
	camera.rotate_object_local(Vector3.FORWARD, deg_to_rad(-6.0))
	_js_cam_basis = camera.global_transform.basis
	# Hard under-light so the sockets and mouth fall into black holes
	if not camera.has_node("ScareFaceLight"):
		var sl := SpotLight3D.new()
		sl.name = "ScareFaceLight"
		camera.add_child(sl)
		sl.position = Vector3(0.50, -0.22, -0.10)
		sl.light_color = Color(0.80, 0.86, 1.0)
		sl.light_energy = 5.0
		sl.spot_range = 4.0
		sl.spot_angle = 32.0
		sl.shadow_enabled = true
		sl.look_at(hp)
	# Fill from the camera's left so the other reaching hand reads instead of falling black
	if not camera.has_node("ScareHandFill"):
		var fl := OmniLight3D.new()
		fl.name = "ScareHandFill"
		camera.add_child(fl)
		fl.position = Vector3(-0.45, -0.15, -0.25)
		fl.light_color = Color(0.78, 0.84, 1.0)
		fl.light_energy = 1.6
		fl.omni_range = 2.2
		fl.shadow_enabled = false
	director.presence_fx.jumpscare_punch = 0.58
	director.presence_fx.dread_level = 0.88
	hud_label.text = "PHASE: PEAK (JUMPSCARE LUNGE)  |  TENSION: 100%"


func _setup_shot_5_hiding_closet() -> void:
	_js_hold = false
	camera.position = Vector3(0.0, 1.62, 0.0)
	director.presence_fx._base_cam_pos = camera.position
	hiding_spot.enter_hide(player)
	camera.rotation_degrees = Vector3(-2.0, 62.0, 0.0) # Peeking out from right-wall closet into dim corridor
	flashlight.visible = false
	director.presence_fx.jumpscare_punch = 0.0
	director.presence_fx.dread_level = 0.50
	director.presence_fx.hiding_blend = 0.82
	creature.clear_wall_surface()
	creature.global_position = Vector3(-1.10, 0.0, -5.0)
	creature.rotation_degrees = Vector3(0.0, 145.0, 0.0)
	creature.set_anim_state(VibeHorrorCreature.AnimState.STALK_PEEK)
	creature.set_physics_process(false)
	creature.set_process(false)
	director.set_process(false)
	director.set_physics_process(false)
	# Faint cold spill so the shape reads without lighting it up
	if not has_node("HideSpill"):
		var sp := OmniLight3D.new()
		sp.name = "HideSpill"
		add_child(sp)
		sp.global_position = Vector3(-0.2, 2.2, -4.2)
		sp.light_color = Color(0.55, 0.65, 0.85)
		sp.light_energy = 0.9
		sp.omni_range = 5.0
		sp.shadow_enabled = true
	hud_label.text = "HIDING (CLOSET)  |  CONCEALED FROM LOS  |  TENSION: 62%"


func _save_shot(filename: String) -> void:
	if _hide_hud and hud_label:
		hud_label.get_parent().visible = false
	var img := get_viewport().get_texture().get_image()
	var full := _shot_dir.path_join(filename)
	img.save_png(full)
	print("[PLAYTEST] Captured ", full)


func _process(delta: float) -> void:
	if _clip_mode:
		_clip_time += delta
		_update_clip(delta)
		return
	if _js_hold:
		camera.global_transform.basis = _js_cam_basis
	if _auto_playtest:
		_pt_timer += delta
		if _pt_timer < 0.75:
			return
		_pt_timer = 0.0
		match _pt_step:
			0:
				_save_shot("01_stalk_doorway_peek.png")
				_setup_shot_2_ceiling_lurk()
			1:
				_save_shot("02_ceiling_lurk_fakeout.png")
				_setup_shot_3_creature_flashlight()
			2:
				_save_shot("03_creature_flashlight_closeup.png")
				_setup_shot_4_jumpscare()
			3:
				if not _js_aimed:
					_js_aimed = true
					var hpa: Vector3 = creature.get_head_world_position() + Vector3(0.0, -0.10, 0.0)
					camera.look_at(hpa, Vector3.UP)
					camera.rotate_object_local(Vector3.FORWARD, deg_to_rad(-6.0))
					_js_cam_basis = camera.global_transform.basis
					_pt_timer = 0.55
					return
				_save_shot("04_jumpscare_lunge.png")
				_setup_shot_5_hiding_closet()
			4:
				_save_shot("05_hiding_closet_peek.png")
				print("[PLAYTEST] All 5 screenshots captured cleanly.")
				get_tree().quit(0)
		_pt_step += 1
		return

	# Interactive controls when played manually
	var dir := Vector3.ZERO
	if not bool(player.get_meta("vibe_hidden", false)):
		if Input.is_key_pressed(KEY_W): dir -= camera.global_transform.basis.z
		if Input.is_key_pressed(KEY_S): dir += camera.global_transform.basis.z
		if Input.is_key_pressed(KEY_A): dir -= camera.global_transform.basis.x
		if Input.is_key_pressed(KEY_D): dir += camera.global_transform.basis.x
		dir.y = 0.0
		if dir.length_squared() > 0.001:
			var spd := 5.2 if Input.is_key_pressed(KEY_SHIFT) else 2.8
			player.velocity = dir.normalized() * spd
			player.move_and_slide()
			if Input.is_key_pressed(KEY_SHIFT):
				director.report_player_noise(player.global_position, 1.4)
	hud_label.text = "PHASE: %s  |  TENSION: %d%%  |  [E] Hide  [F] Flashlight  [J] Test Jumpscare" % [
		director.get_phase_name(), int(director.tension * 100.0)
	]



func _smooth(a: float, b: float, t: float) -> float:
	var u := clampf((t - a) / maxf(b - a, 0.0001), 0.0, 1.0)
	return u * u * (3.0 - 2.0 * u)


## Scripted 10 s clip. The creature keeps its own physics/pose updates running, so
## the peek, breathing and lunge are real animation rather than held frames.
##  0.0-2.6  creature leans out around the doorway jamb
##  2.6-4.4  it holds the peek (whisper at 2.4)
##  4.4-6.0  it pulls back behind the jamb (creak at 4.6)
##  0.0-6.6  slow camera creep toward the doorway, handheld sway, light flicker
##  6.6-10   creature lunges out of the dark, jaw opens, claws sweep in, camera shakes
func _update_clip(_delta: float) -> void:
	var t := _clip_time
	if _clip_stage == 0 and t >= 2.4:
		_clip_stage = 1
		director.trigger_fakeout("whisper")
		print("[CLIP] whisper at ", t)
	elif _clip_stage == 1 and t >= 4.6:
		_clip_stage = 2
		director.trigger_fakeout("door_creak")
		director.presence_fx.trigger_flashlight_flicker(1.4)
		print("[CLIP] creak at ", t)
	elif _clip_stage == 2 and t >= 6.6:
		_clip_stage = 3
		_setup_shot_4_jumpscare()
		director.set_physics_process(false)
		director.set_process(false)
		director._jumpscare_active_timer = 8.0
		_clip_lunge_start = creature.global_position + Vector3(0.0, 0.0, -1.9)
		creature.global_position = _clip_lunge_start
		creature.jaw_scale = 0.12
		creature.reach_blend = 0.45
		director.presence_fx.shake_trauma = 1.0
		print("[CLIP] jumpscare at ", t, " stinger ", director.get_node_or_null("JumpscareStinger") != null)
	elif _clip_stage == 3 and t >= 10.0:
		_clip_stage = 4
		print("[CLIP] done")
		get_tree().quit(0)

	if _clip_stage < 3:
		# Peek out around the jamb (toward +X, into the corridor) and withdraw again.
		var out := _smooth(0.3, 2.6, t) * (1.0 - _smooth(4.4, 6.0, t))
		var hidden := Vector3(-3.75, 0.0, -6.75)
		var peeking := Vector3(-2.02, 0.0, -6.38)
		creature.global_position = hidden.lerp(peeking, out)
		creature.face_toward(player.global_position, 100.0, 1.0)
		# Slow creep forward with a walking bob, plus handheld sway on top of the FX sway.
		var creep := _smooth(0.0, 6.4, t)
		var bob := sin(t * 5.2) * 0.018 * (0.4 + 0.6 * creep)
		player.global_position = Vector3(0.05, 0.0, -4.1).lerp(Vector3(-0.35, 0.0, -5.35), creep)
		var sway := Vector3(sin(t * 1.3) * 0.012 + sin(t * 3.7) * 0.005, bob + sin(t * 2.1) * 0.008, 0.0)
		camera.position = Vector3(0.0, 1.62, 0.0) + sway
		camera.rotation.z = sin(t * 0.9) * 0.018 + sin(t * 2.6) * 0.006
		var look := creature.get_head_world_position() + Vector3(-0.25 + 0.1 * creep, -0.35, 0.0)
		var want := camera.global_transform.looking_at(look, Vector3.UP).basis
		camera.global_transform.basis = camera.global_transform.basis.slerp(want, 0.08)
		camera.rotate_object_local(Vector3.FORWARD, sin(t * 0.9) * 0.018 + sin(t * 2.6) * 0.006)
		# Light flicker: occasional dips, stronger after the creak.
		var flick := 1.0
		var n := sin(t * 31.0) * sin(t * 13.7) + sin(t * 7.3) * 0.4
		if n > (0.95 if t < 4.6 else 0.55):
			flick = 0.35
		flashlight.light_energy = 6.0 * flick
		director.presence_fx.base_flashlight_energy = 6.0 * flick
	else:
		var lt := t - 6.6
		var lunge := 1.0 - pow(1.0 - clampf(lt / 0.55, 0.0, 1.0), 3.0)
		creature.global_position = _clip_lunge_start.lerp(Vector3(0.0, 0.0, -11.35), lunge)
		creature.jaw_scale = lerpf(0.12, 1.0, _smooth(0.05, 0.5, lt))
		creature.reach_blend = lerpf(0.45, 1.0, _smooth(0.05, 0.6, lt))
		var decay := exp(-maxf(lt - 0.45, 0.0) * 1.6)
		director.presence_fx.shake_trauma = maxf(director.presence_fx.shake_trauma, 0.9 * decay)
		var hpc: Vector3 = creature.get_head_world_position() + Vector3(0.0, -0.10, 0.0)
		camera.look_at(hpc, Vector3.UP)
		camera.rotate_object_local(Vector3.FORWARD, deg_to_rad(-6.0))
		_js_cam_basis = camera.global_transform.basis


func _unhandled_input(event: InputEvent) -> void:
	if _auto_playtest:
		return
	if event is InputEventKey and event.pressed and not event.echo:
		if event.keycode == KEY_F:
			flashlight.visible = not flashlight.visible
		elif event.keycode == KEY_E:
			if hiding_spot.is_occupied or player.global_position.distance_to(hiding_spot.global_position) < 2.6:
				hiding_spot.toggle_hide(player)
		elif event.keycode == KEY_J:
			director.trigger_jumpscare(true)
		elif event.keycode == KEY_K:
			director.trigger_fakeout("footsteps_behind")
