extends SceneTree

const Motion = preload("res://sidecars/vibe_kit/vibe_mocap_retarget.gd")
const Body = preload("res://sidecars/vibe_kit/vibe_locomotion.gd")
const Helper = preload("res://sidecars/vibe_kit/vibe_physics.gd")
var failures := 0
var passed := 0
var landed_count := 0
var impacts := 0
var states: Array = []
var pose_calls := 0
var sampled_foot := Vector3.ZERO
var sampled_head := Basis.IDENTITY
var sampled_hips := Vector3.ZERO


func sample_pose(sk: Skeleton3D) -> void:
	pose_calls += 1
	sampled_foot = sk.to_global(sk.get_bone_global_pose(sk.find_bone("LeftFoot")).origin)
	sampled_hips = sk.get_bone_global_pose(sk.find_bone("Hips")).origin
	sampled_head = sk.get_bone_global_pose(sk.find_bone("Head")).basis


func _initialize() -> void:
	create_timer(90.0).timeout.connect(func(): quit(2))
	run.call_deferred()


func check(condition: bool, label: String) -> void:
	if condition:
		passed += 1
		print("PASS ", label)
	else:
		failures += 1
		printerr("FAIL ", label)


func wait_ticks(n: int) -> void:
	for i in n:
		await physics_frame


func box(body: PhysicsBody3D, size: Vector3, pos: Vector3) -> void:
	var cs := CollisionShape3D.new()
	var shape := BoxShape3D.new()
	shape.size = size
	cs.shape = shape
	body.position = pos
	body.add_child(cs)
	root.add_child(body)


func bvh() -> String:
	var text := """HIERARCHY
ROOT Hips
{
 OFFSET 0 100 0
 CHANNELS 6 Xposition Yposition Zposition Zrotation Xrotation Yrotation
 JOINT Spine {
 OFFSET 0 10 0
 CHANNELS 3 Yrotation Zrotation Xrotation
 End Site { OFFSET 0 10 0 }
 }
 JOINT LeftUpLeg {
 OFFSET 10 0 0
 CHANNELS 3 Xrotation Zrotation Yrotation
 JOINT LeftLeg {
 OFFSET 0 -40 0
 CHANNELS 3 Zrotation Xrotation Yrotation
 JOINT LeftFoot {
 OFFSET 0 -40 0
 CHANNELS 3 Zrotation Xrotation Yrotation
 End Site { OFFSET 0 0 10 }
 }
 }
 }
}
MOTION
Frames: 13
Frame Time: 0.033333333
"""
	for i in 13:
		text += "%s 0 0 0 0 0 %s %s 0 0 0 0 0 0 0 0 0 0\n" % [i, 45 if i == 6 else 0, 30 if i == 6 else 0]
	return text


func mocap() -> void:
	var text := bvh()
	var r := Motion.convert_bvh(text, null, {"mode": "root_motion", "scale": 0.01, "foot_lock": 0.0})
	check(r.ok, "parse and retarget BVH")
	if not r.ok:
		print(r)
		return
	var a: Animation = r.animation
	check(r.mapped.size() == 5 and r.mapped.LeftUpperLeg == "LeftUpLeg", "aliases and mapped joint count")
	check(
		a.loop_mode == Animation.LOOP_LINEAR and is_equal_approx(a.length, 0.4), "loop detection and duration"
	)
	var track := a.find_track(^"Skeleton3D:Root", Animation.TYPE_POSITION_3D)
	check(track >= 0 and a.track_get_key_value(track, 12).is_equal_approx(Vector3(0.12, 0, 0)), "root travel")
	var spine := a.find_track(^"Skeleton3D:Spine", Animation.TYPE_ROTATION_3D)
	var q := Quaternion(Vector3.UP, PI / 4) * Quaternion(Vector3.BACK, PI / 6)
	check(a.track_get_key_value(spine, 6).angle_to(q) < 0.001, "non-commuting channel order")
	var leg := a.find_track(^"Skeleton3D:LeftUpperLeg", Animation.TYPE_ROTATION_3D)
	var profile := SkeletonProfileHumanoid.new()
	var ref := profile.get_reference_pose(profile.find_bone("LeftUpperLeg"))
	check(
		a.track_get_key_value(leg, 0).angle_to(ref.basis.get_rotation_quaternion()) < 0.001,
		"nonidentity leg rest pose"
	)
	var inplace := Motion.convert_bvh(text, null, {"scale": 0.01, "foot_lock": 0})
	var hip := a.find_track(^"Skeleton3D:Hips", Animation.TYPE_POSITION_3D)
	check(
		(
			inplace.animation.find_track(^"Skeleton3D:Root", Animation.TYPE_POSITION_3D) == -1
			and absf(inplace.animation.track_get_key_value(hip, 12).x) < 0.001
		),
		"in-place extraction"
	)
	var cleaned := Motion.convert_bvh(text, null, {"scale": 0.01, "mode": "hips", "foot_lock": 1.0})
	check(absf(cleaned.animation.track_get_key_value(hip, 6).x) < 0.01, "planted foot drift correction")
	check(
		not Motion.convert_bvh(text + " 1").ok and not Motion.convert_bvh(text.left(-9)).ok,
		"extra and missing samples rejected"
	)
	check(not Motion.convert_bvh(text.replace("Yrotation", "Qrotation")).ok, "invalid channels rejected")
	check(not Motion.convert_bvh(text.replace("0.033333333", "0")).ok, "invalid sample time rejected")
	var cmu := (
		text
		. replace("LeftUpLeg", "lfemur")
		. replace("LeftLeg", "ltibia")
		. replace("LeftFoot", "lfoot")
		. replace("Spine", "lowerback")
	)
	var result := Motion.convert_bvh(cmu)
	check(
		result.ok and result.mapped.size() == 5 and result.scale > 0, "CMU aliases and automatic unit scale"
	)
	var rig := Motion._reference(profile)
	rig.set_bone_name(rig.find_bone("Spine"), "custom_torso")
	var changed := Motion.convert_bvh(
		text, rig, {"target_map": {"Spine": "custom_torso"}, "rest_frame": 6, "track_path": "Actor/Rig"}
	)
	var custom: int = changed.animation.find_track(^"Actor/Rig:custom_torso", Animation.TYPE_ROTATION_3D)
	check(
		(
			custom >= 0
			and changed.animation.track_get_key_value(custom, 6).angle_to(Quaternion.IDENTITY) < 0.001
		),
		"custom target and frame calibration"
	)
	var turn := Motion.convert_bvh(text, null, {"yaw_degrees": 90.0, "mode": "root_motion", "scale": 0.01})
	check(
		turn.animation.track_get_key_value(track, 12).is_equal_approx(Vector3(0, 0, -0.12)),
		"source coordinate rotation"
	)
	rig.set_bone_name(0, "CustomRoot")
	check(not Motion.convert_bvh(text, rig, {"mode": "root_motion"}).ok, "unmapped motion root rejected")
	rig.free()
	check(not cleaned.loop_detected, "travel on Hips prevents a false loop")
	var file := FileAccess.open("user://vibe_test.bvh", FileAccess.WRITE)
	file.store_string(text)
	file.close()
	var path := "res://tests/generated_%s.tres" % Time.get_ticks_usec()
	var saved := Motion.import_bvh("user://vibe_test.bvh", path, null, {"scale": 0.01})
	check(saved.ok and ResourceLoader.load(path) is Animation, "save and reload animation")
	check(not Motion.import_bvh("user://vibe_test.bvh", path).ok, "unrequested overwrite rejected")
	DirAccess.remove_absolute(path)
	DirAccess.remove_absolute("user://vibe_test.bvh")


func run() -> void:
	print(Engine.get_version_info().string, " ", ProjectSettings.get_setting("physics/3d/physics_engine"))
	mocap()
	var floor_node := StaticBody3D.new()
	box(floor_node, Vector3(160, 0.5, 400), Vector3(0, -0.25, 0))
	var prop := RigidBody3D.new()
	box(prop, Vector3(0.2, 0.2, 0.2), Vector3(6, 2, 0))
	for m in Helper.MATERIALS:
		check(
			Helper.set_physics_material(prop, m) and absf(prop.mass - 0.008 * Helper.MATERIALS[m][0]) < 0.001,
			"density " + m
		)
	var sound := Helper.new()
	sound.impact.connect(func(_m, _s, _e, _n): impacts += 1)
	prop.add_child(sound)
	var c := Body.new()
	c.local_input = false
	c.position = Vector3(0, 0.06, 0)
	c.landed.connect(func(_speed, _impact): landed_count += 1)
	c.state_changed.connect(func(value): states.append(value))
	var sk := Motion._reference(SkeletonProfileHumanoid.new())
	sk.name = "Skeleton3D"
	sk.reset_bone_poses()
	c.add_child(sk)
	var ap := AnimationPlayer.new()
	var lib := AnimationLibrary.new()
	for clip in c.clips.values():
		var a := Animation.new()
		a.length = 1.0
		a.loop_mode = Animation.LOOP_LINEAR
		var idx := a.add_track(Animation.TYPE_POSITION_3D)
		a.track_set_path(idx, ^"Skeleton3D:Root")
		a.position_track_insert_key(idx, 0, Vector3.ZERO)
		a.position_track_insert_key(
			idx, 1, Vector3.FORWARD * 2.0 if clip in ["walk", "jog", "sprint"] else Vector3.ZERO
		)
		lib.add_animation(clip, a)
	ap.add_animation_library(&"", lib)
	c.add_child(ap)
	c.root_track = ^"Skeleton3D:Root"
	var rag := Helper.new()
	rag.role = Helper.Role.RAGDOLL
	sk.add_child(rag)
	root.add_child(c)
	c._pose.modification_processed.connect(sample_pose.bind(sk))
	await wait_ticks(45)
	check(c.is_on_floor() and c.state == &"idle", "floor and idle")
	check(
		c.tree != null and c._play != null and c.tree.tree_root.get_node("move") is AnimationNodeBlendSpace2D,
		"animation graph"
	)
	check(pose_calls > 0 and c._pose.legs.size() == 2, "humanoid modifier evaluated")
	check(impacts >= 1, "impact signal")
	var baseline := sampled_foot
	print("baseline ", baseline, " ", sampled_hips)
	var foot_block := StaticBody3D.new()
	foot_block.collision_layer = 8
	c.ground_mask = 9
	box(foot_block, Vector3(0.11, 0.11, 0.25), Vector3(baseline.x, 0.055, baseline.z))
	c.look(Vector2(0.75, 0.3))
	await wait_ticks(25)
	print("elevated ", sampled_foot, " ", sampled_head)
	check(sampled_foot.y > baseline.y + 0.06, "two-bone solver raises the ankle over a block")
	check(sampled_head.get_rotation_quaternion().angle_to(Quaternion.IDENTITY) > 0.2, "head aim")
	foot_block.free()
	c.look(Vector2(-0.75, -0.3))
	c.drive(Vector2.UP)
	await wait_ticks(65)
	print("root motion pos ", c.position, " vel ", c.velocity)
	check(c.state == &"move" and absf(c.velocity.z + 2) < 0.15, "root motion controls horizontal speed")
	c.drive(Vector2.ZERO, "jog", false, true)
	await wait_ticks(18)
	check(c.crouched and c.state == &"crouch" and c.capsule.shape.height < 1.2, "crouch")
	var ceiling := StaticBody3D.new()
	box(ceiling, Vector3(3, 0.2, 3), c.position + Vector3.UP * 1.5)
	c.drive(Vector2.ZERO)
	await wait_ticks(5)
	check(c.crouched, "blocked uncrouch")
	ceiling.free()
	await wait_ticks(5)
	check(not c.crouched, "headroom restored")
	c.drive(Vector2.ZERO, "jog", true)
	await wait_ticks(12)
	check(c.position.y > 0.5 and not c.is_on_floor(), "jump")
	await wait_ticks(60)
	check(
		(
			c.is_on_floor()
			and &"jump" in states
			and &"fall" in states
			and &"land" in states
			and landed_count >= 1
		),
		"fall and landing"
	)
	await wait_ticks(4)
	print("parts ", rag._parts.size())
	check(rag._parts.size() >= 14, "physical bone generation")
	check(rag.hit(Vector3.RIGHT * 1.5, &"Head"), "hit accepted")
	await wait_ticks(9)
	check(rag.simulator.influence > 0.5 and rag.simulator.is_simulating_physics(), "hit blend")
	await wait_ticks(55)
	check(not rag.simulator.is_simulating_physics() and rag.simulator.influence == 0, "hit recovery")
	rag.die(Vector3(0, 0, -18), &"Chest")
	var first_pos := rag._parts[0].global_position
	await wait_ticks(15)
	check(rag.dead and is_equal_approx(rag.simulator.influence, 1) and c.collision_layer == 0, "death blend")
	await wait_ticks(105)
	print("hips ", first_pos, " -> ", rag._parts[0].global_position)
	check(rag._parts[0].global_position.y < first_pos.y - 0.04, "Jolt moves the released pelvis")
	rag.recover()
	await wait_ticks(40)
	check(not rag.dead and c.collision_layer == 1 and c.is_physics_processing(), "collision restoration")
	c.free()
	await terrain()
	var car := RigidBody3D.new()
	car.mass = 1300
	box(car, Vector3(1.7, 0.4, 3.6), Vector3(-8, 0.8, 0))
	var wheels := Helper.new()
	wheels.role = Helper.Role.VEHICLE
	car.add_child(wheels)
	await wait_ticks(120)
	print("rest ", car.position)
	check(wheels.grounded_wheels == 4 and absf(car.position.y - 0.596) < 0.05, "static spring equilibrium")
	wheels.drive(1, 0)
	await wait_ticks(240)
	print("drive ", car.position, " ", car.linear_velocity, " ", wheels.gear, " ", wheels.rpm)
	check(car.linear_velocity.z < -5 and wheels.gear >= 2, "drive and automatic shift")
	check(not wheels.shift_to(-1), "reject reverse at speed")
	wheels.drive(0, 0.45, 0.3, true)
	await wait_ticks(12)
	check(
		wheels._omega[2] == 0 and wheels._omega[3] == 0 and car.global_transform.is_finite(),
		"rear wheel lock"
	)
	wheels.drive(0, 0, 1)
	await wait_ticks(240)
	check(car.linear_velocity.length() < 1, "braking")
	check(wheels.shift_to(-1), "reverse selectable at rest")
	wheels.drive(0.5, 0.0)
	await wait_ticks(80)
	check(car.linear_velocity.dot(car.global_basis.z) > 1.0, "reverse acceleration")
	print(passed, " passed, ", failures, " failed")
	quit(1 if failures else 0)


func terrain() -> void:
	var c := Body.new()
	c.local_input = false
	c.camera = Camera3D.new()
	c.add_child(c.camera)
	c.position = Vector3(20, 0.02, 0)
	root.add_child(c)
	var step := StaticBody3D.new()
	box(step, Vector3(5, 0.21, 4), Vector3(20, 0.105, -3.2))
	await wait_ticks(10)
	check(c.camera.global_position.z > 2.5, "third person boom")
	c.first_person = true
	await wait_ticks(2)
	check(absf(c.camera.global_position.z) < 0.01, "first person at eyes")
	c.drive(Vector2.UP)
	await wait_ticks(50)
	print("step ", c.position)
	check(c.position.z < -1.5 and c.position.y > 0.18 and c.is_on_floor(), "21 cm step-up")
	step.free()
	c.position = Vector3(25, 1.02, 0)
	c.drive(Vector2.ZERO)
	var ledge := StaticBody3D.new()
	box(ledge, Vector3(4, 1, 4), Vector3(25, 0.5, 0))
	await wait_ticks(28)
	ledge.free()
	await wait_ticks(4)
	check(not c.is_on_floor(), "left ledge")
	c.drive(Vector2.ZERO, "jog", true)
	await wait_ticks(3)
	check(c.velocity.y > 4, "coyote jump within grace")
	await wait_ticks(75)
	c.position = Vector3(27, 2, 0)
	await wait_ticks(12)
	c.drive(Vector2.ZERO, "jog", true)
	await wait_ticks(2)
	check(c.velocity.y < 0, "late airborne jump denied")
	await wait_ticks(50)
	var ramp := StaticBody3D.new()
	box(ramp, Vector3(4, 0.2, 6), Vector3(30, 0.91, -3))
	ramp.rotation.x = deg_to_rad(20)
	c.position = Vector3(30, 0.05, 0.5)
	c.drive(Vector2.UP)
	await wait_ticks(70)
	print("slope ", c.position, " ", c.get_floor_normal())
	check(c.is_on_floor() and c.position.y > 0.7 and c.get_floor_normal().y < 0.97, "walkable incline")
	c.free()
	ramp.free()
