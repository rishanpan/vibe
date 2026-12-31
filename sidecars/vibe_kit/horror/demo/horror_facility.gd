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

var _auto_playtest: bool = false
var _shot_dir: String = "/workspace/vibe-horror/docs/horror-kit"
var _pt_step: int = 0
var _pt_timer: float = 0.0
var _yaw: float = 0.0
var _pitch: float = 0.0
var _concrete_mat: StandardMaterial3D
var _rust_mat: StandardMaterial3D
var _floor_mat: StandardMaterial3D
var _metal_mat: StandardMaterial3D


func _ready() -> void:
	for arg in OS.get_cmdline_user_args():
		if arg == "--playtest":
			_auto_playtest = true
		elif arg.begins_with("--shot-dir="):
			_shot_dir = arg.substr(11)

	_setup_environment()
	_build_materials()
	_build_facility()
	_setup_player()
	_setup_horror_kit()
	_setup_hud()

	if _auto_playtest:
		DirAccess.make_dir_recursive_absolute(_shot_dir)
		print("[PLAYTEST] Starting scripted horror demo capture -> ", _shot_dir)
		# Begin with doorway stalk shot
		_setup_shot_1_doorway_peek()


func _setup_environment() -> void:
	var we := WorldEnvironment.new()
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color(0.012, 0.015, 0.022)
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.11, 0.135, 0.17)
	env.ambient_light_energy = 0.56
	env.tonemap_mode = Environment.TONE_MAPPER_ACES
	env.tonemap_exposure = 1.24
	env.fog_enabled = true
	env.fog_light_color = Color(0.045, 0.056, 0.072)
	env.fog_density = 0.036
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


func _build_materials() -> void:
	_concrete_mat = StandardMaterial3D.new()
	_concrete_mat.albedo_texture = _make_noise_texture(101, Color(0.28, 0.30, 0.31), 0.38, true)
	_concrete_mat.roughness = 0.88
	_concrete_mat.uv1_triplanar = true
	_concrete_mat.uv1_scale = Vector3(0.45, 0.45, 0.45)

	_floor_mat = StandardMaterial3D.new()
	_floor_mat.albedo_texture = _make_noise_texture(202, Color(0.20, 0.21, 0.22), 0.42, false)
	_floor_mat.roughness = 0.48 # Damp concrete floor
	_floor_mat.uv1_triplanar = true
	_floor_mat.uv1_scale = Vector3(0.5, 0.5, 0.5)

	_rust_mat = StandardMaterial3D.new()
	_rust_mat.albedo_texture = _make_noise_texture(303, Color(0.24, 0.13, 0.09), 0.45, true)
	_rust_mat.metallic = 0.35
	_rust_mat.roughness = 0.72
	_rust_mat.uv1_triplanar = true

	_metal_mat = StandardMaterial3D.new()
	_metal_mat.albedo_texture = _make_noise_texture(404, Color(0.14, 0.16, 0.18), 0.28, false)
	_metal_mat.metallic = 0.62
	_metal_mat.roughness = 0.46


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
	_add_box(Vector3(0.0, 3.8, -9.0), Vector3(18.0, 0.4, 28.0), _concrete_mat)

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
	l1.light_energy = 1.35
	l1.omni_range = 10.5
	l1.shadow_enabled = true
	add_child(l1)

	var l2 := OmniLight3D.new()
	l2.position = Vector3(0.0, 3.1, -14.2)
	l2.light_color = Color(0.82, 0.48, 0.35) # Dim failing emergency sodium lamp far down hall
	l2.light_energy = 1.45
	l2.omni_range = 11.0
	l2.shadow_enabled = true
	add_child(l2)

	# Subtle dim backlight inside left side room so creature silhouette pops in doorway!
	var l_room := OmniLight3D.new()
	l_room.position = Vector3(-5.2, 2.4, -7.2)
	l_room.light_color = Color(0.45, 0.58, 0.72)
	l_room.light_energy = 1.55
	l_room.omni_range = 8.5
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
	flashlight.light_energy = 8.2
	flashlight.spot_range = 24.0
	flashlight.spot_angle = 32.0
	flashlight.spot_angle_attenuation = 1.5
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
		"retreat_on_flashlight": not _auto_playtest,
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


# --- Scripted Playtest Shots ---

func _setup_shot_1_doorway_peek() -> void:
	player.global_position = Vector3(0.55, 0.0, -1.6)
	camera.rotation_degrees = Vector3(-1.0, 22.0, 0.0) # Sweeping flashlight edge across left dark doorway
	flashlight.visible = true
	flashlight.light_energy = 7.8
	director.presence_fx.dread_level = 0.38
	director.trigger_stalk("doorway")
	# Half-concealed behind the left doorframe jamb at z=-6.0, leaning head & claws out into doorway shadow
	creature.global_position = Vector3(-2.38, 0.0, -6.55)
	creature.face_toward(player.global_position, 100.0, 1.0)
	creature.set_peek_side(-1.0)
	creature.set_anim_state(VibeHorrorCreature.AnimState.STALK_PEEK)
	hud_label.text = "SECTOR 09 LAB  |  PHASE: BUILD_UP (DOORWAY STALK)  |  TENSION: 44%"


func _setup_shot_2_ceiling_lurk() -> void:
	director._set_phase(VibeScareDirector.Phase.BUILD_UP)
	player.global_position = Vector3(0.15, 0.0, -3.2)
	camera.rotation_degrees = Vector3(20.0, 4.0, 0.0) # Glancing up at overhead ceiling rafters/vent after fake-out
	flashlight.visible = true
	flashlight.light_energy = 9.2
	director.trigger_fakeout("light_flicker")
	director.trigger_fakeout("footsteps_behind")
	director.presence_fx.dread_level = 0.52
	creature.set_wall_surface(Vector3.DOWN, Vector3(-0.25, 3.15, -7.8))
	creature.rotation_degrees = Vector3(0.0, 8.0, 0.0)
	hud_label.text = "SECTOR 09 LAB  |  PHASE: BUILD_UP (CEILING LURK + FAKE-OUT)  |  TENSION: 68%"


func _setup_shot_3_creature_flashlight() -> void:
	# Close inspection in recessed doorway so gaunt sculpt, elongated fingers, ribcage & sunken eyes read clearly
	player.global_position = Vector3(-0.15, 0.0, -4.6)
	camera.rotation_degrees = Vector3(3.0, 32.0, 0.0)
	flashlight.visible = true
	flashlight.light_energy = 9.0
	director.presence_fx.dread_level = 0.40
	creature.clear_wall_surface()
	creature.global_position = Vector3(-1.95, 0.0, -6.95)
	creature.face_toward(player.global_position, 100.0, 1.0)
	creature.set_anim_state(VibeHorrorCreature.AnimState.IDLE_TWITCH)
	hud_label.text = "HOLLOW STALKER  |  FLASHLIGHT REVEAL  |  20-BONE RIGGED ANATOMY"


func _setup_shot_4_jumpscare() -> void:
	player.global_position = Vector3(0.0, 0.0, -8.5)
	camera.rotation_degrees = Vector3(2.0, 0.0, 0.0)
	flashlight.visible = true
	flashlight.light_energy = 9.5
	director.trigger_jumpscare(true)
	# Position at 1.45m in front of camera so full gaunt torso, unhinged jaw, sunken eyes & reaching claws fill frame
	creature.global_position = Vector3(0.0, 0.0, -9.95)
	creature.face_toward(camera.global_position, 100.0, 1.0)
	director.presence_fx.jumpscare_punch = 0.58
	director.presence_fx.dread_level = 0.88
	hud_label.text = "PHASE: PEAK (JUMPSCARE LUNGE)  |  TENSION: 100%"


func _setup_shot_5_hiding_closet() -> void:
	hiding_spot.enter_hide(player)
	camera.rotation_degrees = Vector3(-2.0, 62.0, 0.0) # Peeking out from right-wall closet into dim corridor
	flashlight.visible = false
	director.presence_fx.jumpscare_punch = 0.0
	director.presence_fx.dread_level = 0.50
	director.presence_fx.hiding_blend = 0.82
	creature.clear_wall_surface()
	creature.global_position = Vector3(-1.10, 0.0, -5.0)
	creature.rotation_degrees = Vector3(0.0, 145.0, 0.0)
	creature.set_anim_state(VibeHorrorCreature.AnimState.WALK_STUTTER)
	hud_label.text = "HIDING (CLOSET)  |  CONCEALED FROM LOS  |  TENSION: 62%"


func _save_shot(filename: String) -> void:
	var img := get_viewport().get_texture().get_image()
	var full := _shot_dir.path_join(filename)
	img.save_png(full)
	print("[PLAYTEST] Captured ", full)


func _process(delta: float) -> void:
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
