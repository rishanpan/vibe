extends Node3D
## Motion demo: a CC0 character walks, jogs, sprints, jumps and
## lands on uneven ground with foot IK, is knocked into a ragdoll by a hit,
## and a raycast car drives and drifts nearby.

const Locomotion = preload("res://kit/vibe_locomotion.gd")
const PhysicsKit = preload("res://kit/vibe_physics.gd")

var character: CharacterBody3D
var skeleton: Skeleton3D
var ragdoll: Node
var car: RigidBody3D
var vehicle: Node
var cam: Camera3D
var cam_on_car := false
var t := 0.0
var hit_done := false
var rock: RigidBody3D
var rock_thrown := false
var log_accum := 0.0
var events: Array[String] = []
var capture_dir := ""
var next_shot := 0
var shot_times := [2.4, 3.8, 6.2, 6.8, 8.5, 8.8, 9.2, 12.0, 13.4, 15.6]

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
	_build_scenery()
	_build_character()
	_build_car()
	cam = Camera3D.new()
	cam.fov = 50
	add_child(cam)
	cam.current = true

func _build_environment() -> void:
	var env := WorldEnvironment.new()
	var e := Environment.new()
	var sky := Sky.new()
	var sm := ProceduralSkyMaterial.new()
	sm.sky_top_color = Color(0.28, 0.46, 0.75)
	sm.sky_horizon_color = Color(0.72, 0.78, 0.84)
	sm.ground_bottom_color = Color(0.32, 0.36, 0.30)
	sm.ground_horizon_color = Color(0.62, 0.66, 0.62)
	sky.sky_material = sm
	e.background_mode = Environment.BG_SKY
	e.sky = sky
	e.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	e.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	e.ssao_enabled = false
	env.environment = e
	add_child(env)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-48, -35, 0)
	sun.light_energy = 1.3
	sun.shadow_enabled = true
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
	mi.material_override = _ground_material()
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
	add_child(road)

func _build_character() -> void:
	character = Locomotion.new()
	character.name = "Character"
	character.local_input = false
	character.procedural_pose = true
	character.walk_speed = 1.25
	character.jog_speed = 2.35
	character.sprint_speed = 3.1
	character.jump_height = 1.55
	character.position = Vector3(0, terrain_height(0, 10) + 0.05, 10)
	var model := (load("res://chars/quaternius_male.glb") as PackedScene).instantiate() as Node3D
	# The base character faces +Z; turn it to the controller forward (-Z).
	model.rotation.y = PI
	character.add_child(model)
	_dress(model)
	skeleton = model.find_children("*", "Skeleton3D", true, false)[0]
	character.skeleton = skeleton
	var bones := {
		"Hips": "pelvis", "Spine": "spine_01", "Chest": "spine_02", "UpperChest": "spine_03",
		"Neck": "neck_01", "Head": "Head",
		"LeftShoulder": "clavicle_l", "LeftUpperArm": "upperarm_l", "LeftLowerArm": "lowerarm_l", "LeftHand": "hand_l",
		"RightShoulder": "clavicle_r", "RightUpperArm": "upperarm_r", "RightLowerArm": "lowerarm_r", "RightHand": "hand_r",
		"LeftUpperLeg": "thigh_l", "LeftLowerLeg": "calf_l", "LeftFoot": "foot_l", "LeftToes": "ball_l",
		"RightUpperLeg": "thigh_r", "RightLowerLeg": "calf_r", "RightFoot": "foot_r", "RightToes": "ball_r",
	}
	character.bone_map = bones
	var ap := AnimationPlayer.new()
	ap.name = "AnimationPlayer"
	model.add_child(ap)
	ap.root_node = ap.get_path_to(model)
	var lib := AnimationLibrary.new()
	for k in ["idle", "walk", "jog", "sprint", "jump", "fall", "land", "crouch", "crouch_walk"]:
		lib.add_animation(k, load("res://anim/cmu_%s.tres" % k) if k in ["idle","walk","jog","sprint","jump","crouch","crouch_walk"] else load("res://anim/ual_%s.tres" % k))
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
	car.mass = 1250
	car.position = Vector3(15, 0.7, 22)
	add_child(car)
	var cs := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(1.6, 0.42, 3.4)
	cs.shape = box
	cs.position = Vector3(0, 0.48, 0)
	car.add_child(cs)
	var model := (load("res://chars/roadster.glb") as PackedScene).instantiate() as Node3D
	model.name = "Model"
	# The roadster faces +X; turn it to face -Z.
	model.rotation.y = PI * 0.5
	model.position.y = -0.53
	car.add_child(model)
	var visuals: Array[Node3D] = []
	var names := ["front_left", "front_right", "rear_left", "rear_right"]
	for wn in names:
		var src := model.find_child(wn, true, false) as Node3D
		var pivot := Node3D.new()
		pivot.name = "Wheel_" + wn
		car.add_child(pivot)
		var center := _wheel_center(src, wn)
		# Wheel meshes are modelled with their axle along Z; the vehicle helper
		# expects the axle along X, so turn each part a quarter turn.
		var turn := Basis(Vector3.UP, PI * 0.5)
		var model_inv := model.global_transform.affine_inverse()
		for child in src.find_children("*", "MeshInstance3D", true, false):
			var mc := child as MeshInstance3D
			if not mc.name.begins_with(wn):
				continue
			var dup := MeshInstance3D.new()
			dup.mesh = mc.mesh
			pivot.add_child(dup)
			var local := model_inv * mc.global_transform
			dup.transform = Transform3D(turn, Vector3.ZERO) * Transform3D(local.basis, local.origin - center)
		for child in src.find_children("*", "MeshInstance3D", true, false):
			var mc := child as MeshInstance3D
			if mc.name.begins_with(wn):
				mc.visible = false
		visuals.append(pivot)
	vehicle = PhysicsKit.new()
	vehicle.name = "Vehicle"
	vehicle.set("role", 2)
	var mounts := PackedVector3Array([Vector3(-0.8, 0.05, -1.27), Vector3(0.8, 0.05, -1.27), Vector3(-0.8, 0.05, 1.28), Vector3(0.8, 0.05, 1.28)])
	vehicle.set("mounts", mounts)
	vehicle.set("wheel_radius", 0.33)
	vehicle.set("anti_roll", 1800.0)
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
		["res://props/CommonTree_1.gltf", Vector3(-10.5, 0, 6.0), 1.15],
		["res://props/CommonTree_3.gltf", Vector3(-11.0, 0, -2.0), 1.35],
		["res://props/CommonTree_1.gltf", Vector3(-9.5, 0, -9.5), 1.05],
						["res://props/CommonTree_3.gltf", Vector3(28.0, 0, 4.0), 1.25],
		["res://props/CommonTree_1.gltf", Vector3(30.0, 0, -14.0), 1.4],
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
	rock.mass = 6.0
	var mesh := MeshInstance3D.new()
	var sphere := SphereMesh.new()
	sphere.radius = 0.28
	sphere.height = 0.32
	mesh.mesh = sphere
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(0.72, 0.32, 0.12)
	mat.roughness = 0.9
	mesh.material_override = mat
	rock.add_child(mesh)
	var cs := CollisionShape3D.new()
	var shape := SphereShape3D.new()
	shape.radius = 0.16
	cs.shape = shape
	rock.add_child(cs)
	var start := character.global_position + Vector3(3.2, 1.35, 0.4)
	rock.position = start
	add_child(rock)
	var aim := character.global_position + Vector3(0, 1.15, 0)
	var flight := 0.42
	var delta := aim - start
	rock.linear_velocity = Vector3(delta.x / flight, delta.y / flight + 0.5 * 21.0 * flight, delta.z / flight)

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
	if t < 1.0:
		character.drive(Vector2.ZERO)
	elif t < 4.5:
		character.drive(Vector2.UP, "walk")
	elif t < 7.5:
		character.drive(Vector2.UP, "jog")
	elif t < 8.3:
		character.drive(Vector2.UP, "sprint")
	elif t < 8.35:
		character.drive(Vector2.UP, "sprint", true)
	elif t < 10.5:
		character.drive(Vector2.UP, "sprint")
	elif t < 11.2:
		character.drive(Vector2.ZERO, "jog")
	if t >= 11.15 and not rock_thrown:
		rock_thrown = true
		_throw_rock()
	if t >= 11.58 and not hit_done:
		hit_done = true
		ragdoll.call("die", Vector3(-2.4, 1.6, 1.2) * 9.0, "Chest")
		events.append("ragdoll hit at %.2f" % t)
	# Car timeline
	if t < 1.0:
		vehicle.call("drive", 0.0, 0.0)
	elif t < 5.0:
		vehicle.call("drive", 0.8, 0.0)
	elif t < 7.2:
		vehicle.call("drive", 0.6, 0.75, 0.0, true)
	elif t < 8.5:
		vehicle.call("drive", 1.0, 0.35)
	elif t < 11.0:
		vehicle.call("drive", 0.2, -0.3)
	else:
		vehicle.call("drive", 0.0, 0.0, 1.0)
	log_accum += dt
	if log_accum >= 0.25:
		log_accum = 0.0
		var lf := skeleton.to_global(skeleton.get_bone_global_pose(skeleton.find_bone("foot_l")).origin)
		var rf := skeleton.to_global(skeleton.get_bone_global_pose(skeleton.find_bone("foot_r")).origin)
		var fwd := -car.global_basis.z
		var vel := car.linear_velocity
		var slip := rad_to_deg(absf(fwd.signed_angle_to(Vector3(vel.x, 0, vel.z), Vector3.UP))) if Vector2(vel.x, vel.z).length() > 1.0 else 0.0
		print("t=%.2f state=%s pos=%s vy=%.2f LF=(%.2f,%.2f,%.2f) RF=(%.2f,%.2f,%.2f) car=%s speed=%.1f slip=%.0f wheels=%d" % [
			t, character.state, str(character.global_position.snapped(Vector3.ONE * 0.01)), character.velocity.y,
			lf.x, lf.y - terrain_height(lf.x, lf.z), lf.z, rf.x, rf.y - terrain_height(rf.x, rf.z), rf.z,
			str(car.global_position.snapped(Vector3.ONE * 0.1)), vel.length(), slip, vehicle.get("grounded_wheels")])

func _process(_dt: float) -> void:
	if capture_dir != "" and next_shot < shot_times.size() and t >= shot_times[next_shot]:
		get_viewport().get_texture().get_image().save_png("%s/shot_%04.1f.png" % [capture_dir, shot_times[next_shot]])
		next_shot += 1
	# Hard cuts between the character and the car. Blending the look target
	# used to pass almost straight under the camera and fill the frame with road.
	var drift_w := smoothstep(4.6, 5.2, t) * (1.0 - smoothstep(7.3, 7.9, t))
	var car_w := maxf(drift_w, smoothstep(14.2, 14.8, t))
	var on_car := car_w > 0.5
	var target := car.global_position if on_car else character.global_position
	# Side view on the character so foot plants, the jump and the landing read.
	# Rear three-quarter, slightly high, on the car so the drift angle reads.
	var offset := Vector3(-4.8, 3.2, 6.2) if on_car else Vector3(4.2, 1.35, 0.6)
	var desired := target + offset
	if cam.global_position == Vector3.ZERO or on_car != cam_on_car or cam.global_position.distance_to(desired) > 12.0:
		cam.global_position = desired
	else:
		cam.global_position = cam.global_position.lerp(desired, 0.08)
	cam_on_car = on_car
	var floor_y := terrain_height(cam.global_position.x, cam.global_position.z) + 1.1
	if cam.global_position.y < floor_y:
		cam.global_position.y = floor_y
	cam.look_at(target + Vector3.UP * (0.55 if on_car else 0.95))
