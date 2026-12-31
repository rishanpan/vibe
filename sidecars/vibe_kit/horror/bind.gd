extends SceneTree

func _init() -> void:
	call_deferred("_run")

func _run() -> void:
	var root3 := Node3D.new()
	root.add_child(root3)
	var env := WorldEnvironment.new()
	var e := Environment.new()
	e.background_mode = Environment.BG_COLOR
	e.background_color = Color(0.02, 0.02, 0.025)
	e.tonemap_mode = Environment.TONE_MAPPER_ACES
	e.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	e.ambient_light_color = Color(0.3, 0.32, 0.36)
	e.ambient_light_energy = float(OS.get_environment("AMB")) if OS.has_environment("AMB") else 0.6
	env.environment = e
	root3.add_child(env)
	var Creature = load("res://horror_creature.gd")
	var c = Creature.new()
	root3.add_child(c)
	var cam := Camera3D.new()
	root3.add_child(cam)
	cam.current = true
	var light := SpotLight3D.new()
	cam.add_child(light)
	light.spot_range = 12.0
	light.spot_angle = 30.0
	light.light_energy = float(OS.get_environment("LE")) if OS.has_environment("LE") else 6.0
	await process_frame
	await process_frame
	c.set_physics_process(false)
	var sk: Skeleton3D = c.skeleton
	for b in ["Hips","Spine","Chest","Neck","Head","Jaw"]:
		var i: int = sk.find_bone(b)
		sk.reset_bone_pose(i)
		print(b, " rest rot ", sk.get_bone_rest(i).basis.get_euler() * 57.3, " parent ", sk.get_bone_parent(i))
	var tag := OS.get_environment("TAG") if OS.has_environment("TAG") else "bind"
	if OS.has_environment("NECK_X"):
		var jx := float(OS.get_environment("JAW_X")) if OS.has_environment("JAW_X") else 0.0
		c._set_bone_euler("Jaw", Vector3(jx, 0, 0))
		var nx := float(OS.get_environment("NECK_X"))
		var hx := float(OS.get_environment("HEAD_X"))
		c._set_bone_euler("Neck", Vector3(nx, 0, 0))
		c._set_bone_euler("Head", Vector3(hx, 0, 0))
	var hp: Vector3 = c.get_head_world_position() if c.has_method("get_head_world_position") else Vector3(0, 2.1, 0.2)
	print("head ", hp)
	if OS.has_environment("CLOSE"):
		cam.fov = 32.0
		cam.global_position = hp + Vector3(float(OS.get_environment("CX")) if OS.has_environment("CX") else 0.22, float(OS.get_environment("CY")) if OS.has_environment("CY") else 0.0, 0.62)
		var fc := hp + Vector3(0.012, -0.03, 0.12)
		cam.look_at(fc)
	else:
		cam.global_position = Vector3(0.9, 2.2, 1.6)
		cam.look_at(Vector3(0.05, 2.1, 0.2))
	for i in 6:
		await process_frame
	root.get_texture().get_image().save_png("/workspace/horror-kit-src/studio/%s.png" % tag)
	cam.global_position = Vector3(0.0, 1.6, 3.4)
	cam.look_at(Vector3(0, 1.4, 0))
	for i in 4:
		await process_frame
	root.get_texture().get_image().save_png("/workspace/horror-kit-src/studio/%s_full.png" % tag)
	quit()
