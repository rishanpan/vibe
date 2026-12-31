extends SceneTree
func _init() -> void:
	call_deferred("_run")
func sk_reset(c) -> void:
	var sk: Skeleton3D = c.skeleton
	var names := OS.get_environment("RESETBONES").split(",") if OS.has_environment("RESETBONES") else PackedStringArray(["Jaw"])
	if OS.has_environment("POSESET"):
		for kv in OS.get_environment("POSESET").split(";"):
			var parts := kv.split("=")
			var e := parts[1].split(",")
			c._set_bone_euler(parts[0], Vector3(float(e[0]), float(e[1]), float(e[2])))
	if OS.has_environment("HEADX"):
		c._set_bone_euler("Head", Vector3(float(OS.get_environment("HEADX")), 0, 0))
	if OS.has_environment("NECKX"):
		c._set_bone_euler("Neck", Vector3(float(OS.get_environment("NECKX")), 0, 0))
	for bn in names:
		var j := sk.find_bone(bn)
		if j >= 0:
			sk.reset_bone_pose(j)

func _run() -> void:
	var root3 := Node3D.new()
	root.add_child(root3)
	var env := WorldEnvironment.new()
	var e := Environment.new()
	e.background_mode = Environment.BG_COLOR
	e.background_color = Color(0.02, 0.02, 0.025)
	e.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	e.ambient_light_color = Color(0.3, 0.32, 0.36)
	e.ambient_light_energy = 0.25
	e.tonemap_mode = Environment.TONE_MAPPER_ACES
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
	light.spot_angle = 35.0
	light.light_energy = 4.0
	await process_frame
	await process_frame
	var st := int(OS.get_environment("STATE")) if OS.has_environment("STATE") else 6
	c.set_anim_state(st)
	for i in 40:
		await process_frame
	if OS.has_environment("RESETJAW"):
		c.set_physics_process(false)
		sk_reset(c)
		for i in 3:
			await process_frame
	if OS.has_environment("HIDE"):
		for mi in c.find_children("*", "MeshInstance3D", true, false):
			for si in OS.get_environment("HIDE").split(","):
				var k := int(si)
				if k < mi.mesh.get_surface_count():
					var hm := StandardMaterial3D.new()
					hm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
					hm.albedo_color = Color(0,0,0,0)
					mi.set_surface_override_material(k, hm)
	if OS.has_environment("DUMPW"):
		var arr: Array = c.body_mesh.mesh.surface_get_arrays(0)
		var vs: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
		var bs = arr[Mesh.ARRAY_BONES]
		var ws: PackedFloat32Array = arr[Mesh.ARRAY_WEIGHTS]
		var f := FileAccess.open("/workspace/horror-kit-src/face/godot_weights.txt", FileAccess.WRITE)
		var nb: int = bs.size() / vs.size()
		f.store_line("nb %d binds %d" % [nb, c.body_mesh.skin.get_bind_count() if c.body_mesh.skin else -1])
		for bi in c.body_mesh.skin.get_bind_count():
			f.store_line("bind %d bone %d name %s" % [bi, c.body_mesh.skin.get_bind_bone(bi), c.body_mesh.skin.get_bind_name(bi)])
		for vi in vs.size():
			var line := "%.4f %.4f %.4f" % [vs[vi].x, vs[vi].y, vs[vi].z]
			for k in nb:
				line += " %d %.3f" % [bs[vi*nb+k], ws[vi*nb+k]]
			f.store_line(line)
		f.close()
	var sk: Skeleton3D = c.skeleton
	for b in sk.get_bone_count():
		var gp := sk.get_bone_global_pose(b)
		print("bone ", sk.get_bone_name(b), " scale ", gp.basis.get_scale(), " pos ", gp.origin, " posepos ", sk.get_bone_pose_position(b), " rest ", sk.get_bone_rest(b).origin)
	for b in sk.get_bone_count():
		print("rot ", sk.get_bone_name(b), " ", sk.get_bone_pose_rotation(b), " rest ", sk.get_bone_rest(b).basis.get_rotation_quaternion(), " pscale ", sk.get_bone_pose_scale(b))
	print("model scale ", c.model_root.global_transform.basis.get_scale())
	var hp: Vector3 = c.get_head_world_position()
	print("head ", hp, " state ", c.anim_state)
	if OS.has_environment("SIDE"):
		cam.fov = 40
		cam.global_position = Vector3(hp.x + 2.4, hp.y - 0.1, hp.z)
		cam.look_at(hp + Vector3(0,-0.1,0))
	else:
		cam.fov = 50
	if OS.has_environment("FULLBODY"):
		cam.fov = 45
		cam.global_position = Vector3(0.6, 1.5, 4.2)
		cam.look_at(Vector3(0, 1.3, 0))
	elif not OS.has_environment("SIDE"):
		cam.global_position = Vector3(hp.x, hp.y, hp.z + 2.2)
		cam.look_at(hp)
	for i in 4:
		await process_frame
	var tag := OS.get_environment("TAG")
	root.get_texture().get_image().save_png("/workspace/horror-kit-src/studio/%s.png" % tag)
	quit()
