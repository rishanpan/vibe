extends Node3D
## Motion demo: a CC0 character walks, jogs, sprints, jumps and
## lands on uneven ground with foot IK, is knocked into a ragdoll by a hit,
## and a raycast car drives and drifts nearby.

const Locomotion = preload("res://kit/vibe_locomotion.gd")
const PhysicsKit = preload("res://kit/vibe_physics.gd")
const EnvV3 = preload("res://env_v3.gd")

var character: CharacterBody3D
var skeleton: Skeleton3D
var ragdoll: Node
var car: RigidBody3D
var vehicle: Node
var cam: Camera3D
var cam_on_car := false
var car_model: Node3D
var car_prev_vel := Vector3.ZERO
var body_roll := 0.0
var body_pitch := 0.0
var car_axle_pivot := Vector3.ZERO
var car_model_yaw := PI
var t := 0.0
var dog: Node3D
var hit_done := false
var rock: RigidBody3D
var rock_thrown := false
var log_accum := 0.0
var events: Array[String] = []
var capture_dir := ""
var next_shot := 0
var shot_times := [2.2, 3.4, 5.4, 7.4, 7.7, 7.9, 8.4, 9.0, 11.2, 11.6, 12.2, 12.8, 14.6, 15.2, 16.2]

static func terrain_height(x: float, z: float) -> float:
	# Rolling ground with a few bumps and a shallow dip; flat road strip for the car at x > 9.
	var road := smoothstep(7.0, 10.0, x)
	var h := 0.22 * sin(x * 0.55) * cos(z * 0.41) + 0.14 * sin(z * 0.9 + x * 0.3) + 0.08 * sin(x * 1.7 + z * 1.3)
	h += 0.18 * exp(-((x - 1.0) * (x - 1.0) + (z + 6.0) * (z + 6.0)) / 3.0)
	h -= 0.16 * exp(-((x + 1.5) * (x + 1.5) + (z + 12.0) * (z + 12.0)) / 4.0)
	return h * (1.0 - road)

func _ready() -> void:
	var args := OS.get_cmdline_user_args()
	if args.size() > 0:
		capture_dir = args[0]
		DirAccess.make_dir_recursive_absolute(capture_dir)
	_build_environment()
	_build_terrain()
	EnvV3.build_scenery(self, terrain_height)
	_build_character()
	_build_car()
	dog = EnvV3.add_dog(self, terrain_height)
	cam = Camera3D.new()
	cam.fov = 50
	add_child(cam)
	cam.current = true
	# Segmented capture: MOTION_SKIP=N runs the first N movie frames without
	# drawing, so a later stretch of the timeline can be rendered on its own.
	_skip_frames = int(OS.get_environment("MOTION_SKIP"))
	if _skip_frames > 0:
		RenderingServer.render_loop_enabled = false

func _build_environment() -> void:
	var env := WorldEnvironment.new()
	var e := Environment.new()
	var sky := Sky.new()
	var hdr_path := "res://env/sky_puresky_2k.hdr"
	var hdr_tex := EnvV3.load_image_texture(hdr_path)
	if hdr_tex:
		var pm := PanoramaSkyMaterial.new()
		pm.panorama = hdr_tex
		pm.energy_multiplier = 1.05
		sky.sky_material = pm
	else:
		var sm := ProceduralSkyMaterial.new()
		sm.sky_top_color = Color(0.18, 0.38, 0.74)
		sm.sky_horizon_color = Color(0.70, 0.78, 0.86)
		sm.ground_bottom_color = Color(0.32, 0.36, 0.30)
		sm.ground_horizon_color = Color(0.62, 0.66, 0.62)
		sm.sun_angle_max = 12.0
		sky.sky_material = sm
	e.background_mode = Environment.BG_SKY
	e.sky = sky
	e.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	e.ambient_light_sky_contribution = 1.0
	e.ambient_light_energy = 0.85
	e.reflected_light_source = Environment.REFLECTION_SOURCE_SKY
	e.tonemap_mode = Environment.TONE_MAPPER_ACES
	e.tonemap_exposure = 1.0
	e.ssao_enabled = true
	e.ssao_radius = 1.2
	e.ssao_intensity = 1.8
	# Disable SDFGI and SSIL so multi-segment renders have deterministic,
	# identical lighting across every segment seam with zero warm-up jumps.
	e.ssil_enabled = false
	e.sdfgi_enabled = false
	e.glow_enabled = true
	e.glow_intensity = 0.16
	e.glow_bloom = 0.015
	e.fog_enabled = true
	e.fog_light_color = Color(0.74, 0.80, 0.88)
	e.fog_density = 0.0007
	e.fog_sky_affect = 0.1
	env.environment = e
	add_child(env)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-38, -42, 0)
	sun.light_energy = 1.45
	sun.light_color = Color(1.0, 0.94, 0.84)
	sun.shadow_blur = 1.4
	sun.shadow_enabled = true
	sun.directional_shadow_max_distance = 90.0
	sun.light_angular_distance = 0.6
	add_child(sun)

func _ground_material() -> Material:
	var m := StandardMaterial3D.new()
	var base := "res://ground/"
	var diff := _load_tex(base, "diff")
	if diff:
		m.albedo_texture = diff
		m.uv1_scale = Vector3(14, 14, 14)
	else:
		m.albedo_color = Color(0.36, 0.33, 0.24)
	var n := _load_tex(base, "nor_gl")
	if n:
		m.normal_enabled = true
		m.normal_texture = n
	m.roughness = 0.95
	return m

func _load_tex(dir: String, key: String) -> Texture2D:
	var path := dir + "grass_" + key + ".jpg"
	if not ResourceLoader.exists(path) and not FileAccess.file_exists(path):
		return null
	var tex := load(path) as Texture2D if ResourceLoader.exists(path) else null
	if tex:
		return tex
	var img := Image.load_from_file(path)
	if img:
		img.generate_mipmaps()
		return ImageTexture.create_from_image(img)
	return null

func _build_terrain() -> void:
	var size := 240.0
	var step := 0.5
	var n := int(size / step)
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var faces := PackedVector3Array()
	for iz in n:
		for ix in n:
			var x0 := -size * 0.5 + ix * step
			var z0 := -size * 0.5 + iz * step
			var p := [Vector3(x0, 0, z0), Vector3(x0 + step, 0, z0), Vector3(x0 + step, 0, z0 + step), Vector3(x0, 0, z0 + step)]
			for i in 4:
				p[i].y = terrain_height(p[i].x, p[i].z)
			for idx in [0, 1, 2, 0, 2, 3]:
				var v: Vector3 = p[idx]
				st.set_uv(Vector2(v.x, v.z) * 0.045)
				st.add_vertex(v)
				faces.append(v)
	# Smooth analytic normals from the height function.
	var verts := st.commit_to_arrays()
	var positions: PackedVector3Array = verts[Mesh.ARRAY_VERTEX]
	var uvs: PackedVector2Array = verts[Mesh.ARRAY_TEX_UV]
	st = SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for i in positions.size():
		var p := positions[i]
		var e := 0.25
		var dx := terrain_height(p.x + e, p.z) - terrain_height(p.x - e, p.z)
		var dz := terrain_height(p.x, p.z + e) - terrain_height(p.x, p.z - e)
		st.set_normal(Vector3(-dx, 2.0 * e, -dz).normalized())
		st.set_uv(uvs[i])
		st.add_vertex(p)
	var mi := MeshInstance3D.new()
	var gm := _ground_material() as StandardMaterial3D
	var mesh := st.commit()
	mi.mesh = mesh
	var aerial := load("res://ground/aerial_grass_rock_diff.jpg") as Texture2D
	mi.material_override = EnvV3.ground_material(aerial if aerial else (_ground_material() as StandardMaterial3D).albedo_texture, load("res://ground/aerial_grass_rock_nor_gl.jpg") as Texture2D, load("res://ground/asphalt_diff.jpg") as Texture2D)
	add_child(mi)
	var body := StaticBody3D.new()
	var cs := CollisionShape3D.new()
	var shape := HeightMapShape3D.new()
	var hn := int(size / step) + 1
	var data := PackedFloat32Array()
	data.resize(hn * hn)
	for iz in hn:
		for ix in hn:
			var x := -size * 0.5 + ix * step
			var z := -size * 0.5 + iz * step
			data[iz * hn + ix] = terrain_height(x, z)
	shape.map_width = hn
	shape.map_depth = hn
	shape.map_data = data
	cs.shape = shape
	cs.scale = Vector3(step, 1, step)
	body.add_child(cs)
	add_child(body)
	# Road strip
	var road := MeshInstance3D.new()
	var pm := PlaneMesh.new()
	pm.size = Vector2(14, 240)
	road.mesh = pm
	road.position = Vector3(17, 0.01, 0)
	var rm := StandardMaterial3D.new()
	var asphalt := load("res://ground/asphalt_diff.jpg") as Texture2D
	if asphalt == null:
		var img := Image.load_from_file("res://ground/asphalt_diff.jpg")
		if img:
			img.generate_mipmaps()
			asphalt = ImageTexture.create_from_image(img)
	if asphalt:
		rm.albedo_texture = asphalt
		rm.uv1_scale = Vector3(3.5, 28, 1)
	else:
		rm.albedo_color = Color(0.16, 0.16, 0.17)
	rm.roughness = 0.85
	road.material_override = rm
	road.visible = false
	add_child(road)

func _build_character() -> void:
	character = Locomotion.new()
	character.name = "Character"
	character.local_input = false
	character.procedural_pose = true
	character.root_track = NodePath("Bip01/Skeleton3D:Root")
	# Consume root tracks without letting them override the requested speed.
	# Animation cadence follows the measured stance-foot speed.
	character.root_weight = 0.0
	character.stride_match = true
	character.walk_speed = 1.32
	character.jog_speed = 2.45
	character.sprint_speed = 3.25
	character.jump_height = 0.92
	character.position = Vector3(0, terrain_height(0, 10), 10)
	var model := (load("res://chars/character_hd_male_casual.glb") as PackedScene).instantiate() as Node3D
	# Rocketbox Bip01 is already turned to face -Z.
	character.add_child(model)
	skeleton = model.find_children("*", "Skeleton3D", true, false)[0]
	_prepare_hd_skeleton(skeleton)
	character.skeleton = skeleton
	var bones := {
		"Hips": "Hips", "Spine": "Spine", "Chest": "Chest", "UpperChest": "UpperChest",
		"Neck": "Neck", "Head": "Head",
		"LeftShoulder": "LeftShoulder", "LeftUpperArm": "LeftUpperArm", "LeftLowerArm": "LeftLowerArm", "LeftHand": "LeftHand",
		"RightShoulder": "RightShoulder", "RightUpperArm": "RightUpperArm", "RightLowerArm": "RightLowerArm", "RightHand": "RightHand",
		"LeftUpperLeg": "LeftUpperLeg", "LeftLowerLeg": "LeftLowerLeg", "LeftFoot": "LeftFoot", "LeftToes": "LeftToes",
		"RightUpperLeg": "RightUpperLeg", "RightLowerLeg": "RightLowerLeg", "RightFoot": "RightFoot", "RightToes": "RightToes",
	}
	character.bone_map = bones
	var ap := AnimationPlayer.new()
	ap.name = "AnimationPlayer"
	model.add_child(ap)
	ap.root_node = ap.get_path_to(model)
	var lib := AnimationLibrary.new()
	for k in ["idle", "walk", "jog", "sprint", "jump", "fall", "land", "crouch", "crouch_walk"]:
		var anim: Animation = load("res://anim/cmu_%s.tres" % k) if k in ["idle","walk","jog","sprint","jump","crouch","crouch_walk"] else load("res://anim/ual_%s.tres" % k)
		if k == "idle":
			anim = _shift_hips_y(anim, 0.075)
		elif k == "jog":
			anim = _shift_hips_y(anim, 0.060)
		lib.add_animation(k, anim)
	ap.add_animation_library("", lib)
	character.player = ap
	add_child(character)
	character.clips = {"idle": "idle", "move": "jog", "walk": "walk", "sprint": "sprint", "back": "walk",
		"left": "walk", "right": "walk", "jump": "jump", "fall": "fall", "land": "land", "crouch": "crouch", "crouch_move": "crouch_walk"}
	ragdoll = PhysicsKit.new()
	ragdoll.name = "Ragdoll"
	ragdoll.set("role", 1)
	ragdoll.set("bone_map", bones)
	skeleton.add_child(ragdoll)
	ragdoll.set("character", ragdoll.get_path_to(character))

func _shift_hips_y(src: Animation, dy: float) -> Animation:
	var a := src.duplicate(true) as Animation
	for ti in a.get_track_count():
		if a.track_get_type(ti) == Animation.TYPE_POSITION_3D and String(a.track_get_path(ti)).ends_with(":Hips"):
			for k in a.track_get_key_count(ti):
				var v: Vector3 = a.track_get_key_value(ti, k)
				v.y += dy
				a.track_set_key_value(ti, k, v)
	return a

func _slice(src: Animation, from: float, to: float, loop: bool) -> Animation:
	var a := Animation.new()
	a.length = to - from
	a.loop_mode = Animation.LOOP_LINEAR if loop else Animation.LOOP_NONE
	for ti in src.get_track_count():
		var type := src.track_get_type(ti)
		var nt := a.add_track(type)
		a.track_set_path(nt, src.track_get_path(ti))
		var steps := int((to - from) * 60.0)
		for k in steps + 1:
			var time := minf(to, from + k / 60.0)
			var lt := time - from
			match type:
				Animation.TYPE_ROTATION_3D:
					a.rotation_track_insert_key(nt, lt, src.rotation_track_interpolate(ti, time))
				Animation.TYPE_POSITION_3D:
					a.position_track_insert_key(nt, lt, src.position_track_interpolate(ti, time))
	return a

func _build_car() -> void:
	car = RigidBody3D.new()
	car.name = "Car"
	car.mass = 1350
	car.position = Vector3(15, 0.7, 22)
	add_child(car)
	var cs := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(1.8, 0.46, 4.2)
	cs.shape = box
	cs.position = Vector3(0, 0.42, 0)
	car.add_child(cs)
	var model := (load("res://chars/car_sports_coupe.glb") as PackedScene).instantiate() as Node3D
	model.name = "Model"
	# Sports coupe faces +Z; turn it to face -Z.
	model.rotation.y = PI
	car.add_child(model)
	var visuals: Array[Node3D] = []
	var names := ["Wheel_FL", "Wheel_FR", "Wheel_RL", "Wheel_RR"]
	for wn in names:
		var src := model.find_child(wn, true, false) as Node3D
		var pivot := Node3D.new()
		pivot.name = "Spin_" + wn
		car.add_child(pivot)
		var center := car.to_local(src.global_position)
		pivot.position = center
		var keep := src.global_transform
		src.get_parent().remove_child(src)
		pivot.add_child(src)
		src.global_transform = keep
		visuals.append(pivot)
	vehicle = PhysicsKit.new()
	vehicle.name = "Vehicle"
	vehicle.set("role", 2)
	var mounts := PackedVector3Array([
		car.to_local((visuals[0] as Node3D).global_position),
		car.to_local((visuals[1] as Node3D).global_position),
		car.to_local((visuals[2] as Node3D).global_position),
		car.to_local((visuals[3] as Node3D).global_position),
	])
	# Calibrate suspension mounts to the coupe's wheel arches (wheel center y=0.356).
	# With mass=1350 kg and spring_rate=42000 N/m, static compression is ~0.079 m.
	# Placing mount.y = wheel_y - 0.015 + (rest_length - comp_eq) seats the tires
	# cleanly inside the wheel arches with ~1.5 cm fender clearance and zero clipping.
	var rest_len := 0.26
	var spring_k := 42000.0
	var comp_eq := (car.mass * 9.8 * 0.25) / spring_k
	for i in mounts.size():
		mounts[i].y = mounts[i].y - 0.044 + (rest_len - comp_eq)
	vehicle.set("mounts", mounts)
	vehicle.set("wheel_radius", 0.356)
	vehicle.set("rest_length", rest_len)
	vehicle.set("travel", 0.11)
	vehicle.set("wheel_visual_max_compression", 0.088)
	vehicle.set("max_steer", 20.0)
	vehicle.set("anti_roll", 3800.0)
	vehicle.set("spring_rate", spring_k)
	vehicle.set("damper", 4200.0)
	vehicle.set("center_of_mass", Vector3(0, 0.22, 0))
	var axle_height := 0.0
	for w in visuals:
		axle_height += w.position.y
	car_axle_pivot = Vector3(0.0, axle_height / visuals.size(), 0.0)
	car_model_yaw = model.rotation.y
	car_model = model
	vehicle.set("wheel_visuals", visuals)
	car.add_child(vehicle)

func _dress(model: Node3D) -> void:
	var tex := load("res://chars/quaternius_male_clothed.png") as Texture2D
	if tex == null:
		var img := Image.load_from_file("res://chars/quaternius_male_clothed.png")
		if img:
			tex = ImageTexture.create_from_image(img)
	if tex == null:
		return
	for node in model.find_children("*", "MeshInstance3D", true, false):
		var mi := node as MeshInstance3D
		if not String(mi.name).contains("Body"):
			continue
		var mat := mi.get_active_material(0)
		var copy := mat.duplicate() as StandardMaterial3D if mat else StandardMaterial3D.new()
		copy.albedo_texture = tex
		mi.set_surface_override_material(0, copy)

func _build_scenery() -> void:
	var placements := [
		["res://props/CommonTree_1.gltf", Vector3(-8.5, 0, 8.0), 1.15],
		["res://props/CommonTree_3.gltf", Vector3(-12.0, 0, 1.0), 1.45],
		["res://props/CommonTree_1.gltf", Vector3(-9.0, 0, -8.0), 1.2],
		["res://props/island_tree_01/island_tree_01_2k.gltf", Vector3(-16.0, 0, 4.0), 1.0],
		["res://props/island_tree_01/island_tree_01_2k.gltf", Vector3(-18.0, 0, -12.0), 1.15],
		["res://props/CommonTree_3.gltf", Vector3(-22.0, 0, -4.0), 1.6],
		["res://props/CommonTree_1.gltf", Vector3(27.0, 0, 8.0), 1.3],
		["res://props/island_tree_01/island_tree_01_2k.gltf", Vector3(32.0, 0, -6.0), 1.1],
		["res://props/CommonTree_3.gltf", Vector3(29.0, 0, -18.0), 1.5],
		["res://props/rock_07/rock_07_2k.gltf", Vector3(-5.5, 0, 3.5), 1.4],
		["res://props/boulder_01/boulder_01_2k.gltf", Vector3(-6.8, 0, -5.0), 1.1],
		["res://props/rock_07/rock_07_2k.gltf", Vector3(8.2, 0, -2.0), 0.9],
		["res://props/boulder_01/boulder_01_2k.gltf", Vector3(24.5, 0, 2.0), 1.3],
		["res://props/rock_07/rock_07_2k.gltf", Vector3(-4.0, 0, -14.0), 1.6],
		]
	for item in placements:
		var packed := load(item[0]) as PackedScene
		if packed == null:
			continue
		var node := packed.instantiate() as Node3D
		var pos: Vector3 = item[1]
		pos.y = terrain_height(pos.x, pos.z)
		node.position = pos
		node.scale = Vector3.ONE * float(item[2])
		add_child(node)

func _throw_rock() -> void:
	rock = RigidBody3D.new()
	rock.name = "Rock"
	rock.mass = 12.0
	# Collide with both ground (layer 1) and ragdoll physical bones (layer 4).
	rock.collision_layer = 1
	rock.collision_mask = 1 | 4
	rock.continuous_cd = true
	var mesh := MeshInstance3D.new()
	var sphere := SphereMesh.new()
	sphere.radius = 0.22
	sphere.height = 0.34
	mesh.mesh = sphere
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(0.56, 0.44, 0.34)
	mat.roughness = 0.92
	mesh.material_override = mat
	rock.add_child(mesh)
	var cs := CollisionShape3D.new()
	var shape := SphereShape3D.new()
	shape.radius = 0.20
	cs.shape = shape
	rock.add_child(cs)
	var start := character.global_position + Vector3(2.8, 1.38, 0.05)
	rock.position = start
	add_child(rock)
	var aim := character.global_position + Vector3(0.0, 1.20, 0.0)
	var flight := 0.32
	var delta := aim - start
	rock.linear_velocity = Vector3(delta.x / flight, delta.y / flight + 0.5 * 9.8 * flight, delta.z / flight)

func _wheel_center(node: Node3D, prefix: String) -> Vector3:
	var aabb := AABB()
	var first := true
	for child in node.find_children("*", "MeshInstance3D", true, false):
		var m := child as MeshInstance3D
		if not m.name.begins_with(prefix):
			continue
		var b := m.global_transform * m.get_aabb() if m.is_inside_tree() else m.get_aabb()
		aabb = b if first else aabb.merge(b)
		first = false
	return node.to_local(aabb.get_center()) if node.is_inside_tree() else aabb.get_center()

func _physics_process(dt: float) -> void:
	t += dt
	# Character timeline
	if t < 0.8:
		character.drive(Vector2.ZERO)
	elif t < 4.6:
		character.drive(Vector2.UP, "walk")
	elif t < 6.25:
		character.drive(Vector2.UP, "jog")
	elif t < 6.65:
		character.drive(Vector2.UP, "sprint")
	elif t < 6.95:
		# Brief athletic pre-jump dip (0.30 s) before takeoff.
		character.drive(Vector2.ZERO, "jog", false, true)
	elif t < 7.03:
		character.drive(Vector2.UP, "sprint", true)
	elif t < 9.55:
		character.drive(Vector2.UP, "sprint")
	elif t < 10.6:
		character.drive(Vector2.ZERO, "jog")
	if t >= 10.60 and not rock_thrown:
		rock_thrown = true
		_throw_rock()
	if rock_thrown and not hit_done and is_instance_valid(rock):
		var chest_pos := character.global_position + Vector3(0.0, 1.22, 0.0)
		if rock.global_position.distance_to(chest_pos) <= 0.55 or t >= 10.90:
			hit_done = true
			var rock_dir := Vector3(-1.0, 0.0, -0.05).normalized()
			ragdoll.call("die", rock_dir * 95.0 + Vector3.UP * 12.0, &"Chest")
			ragdoll.call("hit", rock_dir * 65.0 + Vector3.UP * 6.0, &"Hips", 0.2, false)
			ragdoll.call("hit", rock_dir * 25.0, &"Head", 0.2, false)
			events.append("ragdoll hit at %.2f" % t)
	# Kick the yaw during the handbrake so the rear steps out into a visible drift.
	if t >= 14.4 and t < 15.25:
		car.apply_torque(Vector3.UP * 8200.0)
	# Car timeline: accelerate, initiate drift, recover and keep cruising through the end.
	if t < 12.6:
		vehicle.call("drive", 0.0, 0.0, 1.0)
	elif t < 14.4:
		vehicle.call("drive", 1.0, 0.0)
	elif t < 15.35:
		vehicle.call("drive", 1.0, 1.0, 0.0, true)
	else:
		# Catch the drift, then steer smoothly back along the road and keep driving.
		var road_error := car.global_position.x - 16.5
		var desired_yaw := clampf(0.20 * road_error + 0.10 * car.linear_velocity.x, -0.50, 0.50)
		var direction := -car.global_basis.z
		var heading := atan2(-direction.x, -direction.z)
		var error := wrapf(heading - desired_yaw, -PI, PI)
		var steer := clampf(2.4 * error + 0.30 * car.angular_velocity.y, -1.0, 1.0)
		var throttle := 0.85 if t < 17.5 else 0.68
		vehicle.call("drive", throttle, steer, 0.0, false)
	log_accum += dt
	if log_accum >= 0.25:
		log_accum = 0.0
		var lf := skeleton.to_global(skeleton.get_bone_global_pose(skeleton.find_bone("LeftFoot")).origin)
		var rf := skeleton.to_global(skeleton.get_bone_global_pose(skeleton.find_bone("RightFoot")).origin)
		var fwd := -car.global_basis.z
		var vel := car.linear_velocity
		var slip := rad_to_deg(absf(fwd.signed_angle_to(Vector3(vel.x, 0, vel.z), Vector3.UP))) if Vector2(vel.x, vel.z).length() > 1.0 else 0.0
		print("t=%.2f state=%s pos=%s vy=%.2f LF=(%.2f,%.2f,%.2f) RF=(%.2f,%.2f,%.2f) car=%s speed=%.1f slip=%.0f wheels=%d" % [
			t, character.state, str(character.global_position.snapped(Vector3.ONE * 0.01)), character.velocity.y,
			lf.x, lf.y - terrain_height(lf.x, lf.z), lf.z, rf.x, rf.y - terrain_height(rf.x, rf.z), rf.z,
			str(car.global_position.snapped(Vector3.ONE * 0.1)), vel.length(), slip, vehicle.get("grounded_wheels")])

func _visual_body(dt: float) -> void:
	if car_model == null or car == null or dt <= 0.0:
		return
	var vel := car.linear_velocity
	var accel := (vel - car_prev_vel) / dt
	car_prev_vel = vel
	var local := car.global_basis.inverse() * accel
	# Positive local x is the car's right. Lean the body out of the turn.
	var roll_limit := deg_to_rad(1.0)
	var pitch_limit := deg_to_rad(0.6)
	var roll_goal := clampf(-local.x * 0.035, -roll_limit, roll_limit)
	var pitch_goal := clampf(local.z * 0.015, -pitch_limit, pitch_limit)
	body_roll = clampf(lerpf(body_roll, roll_goal, 1.0 - exp(-6.0 * dt)), -roll_limit, roll_limit)
	body_pitch = clampf(lerpf(body_pitch, pitch_goal, 1.0 - exp(-5.0 * dt)), -pitch_limit, pitch_limit)
	var lean := Basis.from_euler(Vector3(body_pitch, 0.0, body_roll))
	# Pure rotation about the axle centre. No lift and no extra offset;
	# the origin changes only as required to keep that pivot fixed.
	var base_origin := Vector3.ZERO
	car_model.transform = Transform3D(
		lean * Basis(Vector3.UP, car_model_yaw),
		car_axle_pivot + lean * (base_origin - car_axle_pivot)
	)

var _skip_frames := 0
var _frames_seen := 0

func _update_dog() -> void:
	if dog == null:
		return
	# Trots from the far meadow toward the road, passing behind the runner
	# between the walk and the jog, then carries on out of frame.
	var u := clampf((t - 1.2) / 5.2, 0.0, 1.0)
	var x := lerpf(-9.0, -4.5, u)
	var z := lerpf(13.5, 1.0, u)
	dog.visible = t > 0.9 and t < 6.8
	dog.position = Vector3(x, terrain_height(x, z), z)
	# Model faces -Z by default; turn it along the path.
	dog.rotation.y = atan2(-4.5, 12.5)


func _process(dt: float) -> void:
	_update_dog()
	_frames_seen += 1
	if _skip_frames > 0 and _frames_seen >= _skip_frames and not RenderingServer.render_loop_enabled:
		RenderingServer.render_loop_enabled = true
	_visual_body(dt)
	if capture_dir != "" and next_shot < shot_times.size() and t >= shot_times[next_shot]:
		get_viewport().get_texture().get_image().save_png("%s/shot_%04.1f.png" % [capture_dir, shot_times[next_shot]])
		next_shot += 1
	# Hard cuts between the character and the car. Blending the look target
	# used to pass almost straight under the camera and fill the frame with road.
	# Stay on the character through walk, anticipation, jump, landing and ragdoll.
	# Cut to the car only after the ragdoll has settled.
	var on_car := t >= 13.4
	var target := car.global_position if on_car else character.global_position
	if not on_car:
		var g_y := terrain_height(target.x, target.z)
		target.y = g_y + minf(maxf(0.0, target.y - g_y) * 0.35, 0.45)
	# Side / three-quarter on the character so planted feet stay readable.
	# Low rear three-quarter on the car so drift angle and body roll read.
	var offset := (car.global_basis * Vector3(4.6, 1.5, 4.2)) if on_car else Vector3(3.1, 1.05, 0.35)
	var desired := target + offset
	# Snap to the offset. A slow lerp trails behind the walk and turns the
	# side view into a rear view, which hides the planted feet.
	if cam.global_position == Vector3.ZERO or on_car != cam_on_car or cam.global_position.distance_to(desired) > 12.0:
		cam.global_position = desired
	elif on_car:
		cam.global_position = cam.global_position.lerp(desired, 1.0 - exp(-3.2 * dt))
	else:
		# Ease sideways and vertically, but stay exactly beside the runner along
		# the direction of travel so the shot stays side-on and the feet read.
		var eased := cam.global_position.lerp(desired, 1.0 - exp(-5.0 * dt))
		eased.z = desired.z
		cam.global_position = eased
	cam_on_car = on_car
	var floor_y := terrain_height(cam.global_position.x, cam.global_position.z) + 1.1
	if cam.global_position.y < floor_y:
		cam.global_position.y = floor_y
	cam.look_at(target + Vector3.UP * (0.55 if on_car else 0.95))

func _prepare_hd_skeleton(sk: Skeleton3D) -> void:
	if sk.find_bone("Root") < 0:
		var idx := sk.add_bone("Root")
		sk.set_bone_rest(idx, Transform3D.IDENTITY)
		sk.set_bone_parent(sk.find_bone("Hips"), idx)
	var hips := sk.find_bone("Hips")
	for leg_name in ["LeftUpperLeg", "RightUpperLeg", "LeftShoulder", "RightShoulder"]:
		var leg := sk.find_bone(leg_name)
		var want := hips if leg_name.ends_with("UpperLeg") else sk.find_bone("UpperChest")
		if sk.get_bone_parent(leg) == want:
			continue
		var global_rest := sk.get_bone_global_rest(leg)
		sk.set_bone_parent(leg, want)
		sk.set_bone_rest(leg, sk.get_bone_global_rest(want).affine_inverse() * global_rest)

	# T-pose arm rest. The HD A-pose rest makes the CMU arm retarget fold the arms behind the back.
	for side in ["Left", "Right"]:
		var ua := sk.find_bone(side + "UpperArm")
		var la := sk.find_bone(side + "LowerArm")
		var dir := (sk.get_bone_global_rest(la).origin - sk.get_bone_global_rest(ua).origin).normalized()
		var want := Vector3(1, 0, 0) if side == "Left" else Vector3(-1, 0, 0)
		var swing := Basis(Quaternion(dir, want))
		var g := sk.get_bone_global_rest(ua)
		var parent := sk.get_bone_parent(ua)
		sk.set_bone_rest(ua, sk.get_bone_global_rest(parent).affine_inverse() * Transform3D(swing * g.basis, g.origin))
