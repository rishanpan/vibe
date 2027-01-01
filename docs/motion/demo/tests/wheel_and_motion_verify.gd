extends SceneTree
var demo: Node3D
var f := 0
var max_wheel_top := -999.0
var min_wheel_y := 999.0
var max_wheel_y := -999.0
var max_slip := 0.0
var end_car_speed := 0.0
var max_jump_h := 0.0
var walk_knees: Array[float] = []
var idle_knees: Array[float] = []
var max_reach := 0.0
var rock_min_dist := 999.0
var rock_hit_t := -1.0

func _initialize() -> void:
	demo = (load("res://demo.gd") as Script).new() as Node3D
	root.add_child(demo)

func _physics_process(dt: float) -> bool:
	f += 1
	var t: float = demo.get("t")
	var ch: CharacterBody3D = demo.get("character")
	var sk: Skeleton3D = demo.get("skeleton")
	var car: RigidBody3D = demo.get("car")
	var car_model: Node3D = demo.get("car_model")
	var vehicle: Node = demo.get("vehicle")
	var rock: RigidBody3D = demo.get("rock")

	# 1. Walk & idle checks
	if f % 4 == 0:
		var lhip := sk.to_global(sk.get_bone_global_pose(sk.find_bone("LeftUpperLeg")).origin)
		var lknee := sk.to_global(sk.get_bone_global_pose(sk.find_bone("LeftLowerLeg")).origin)
		var lfoot := sk.to_global(sk.get_bone_global_pose(sk.find_bone("LeftFoot")).origin)
		var v1 := (lknee - lhip).normalized()
		var v2 := (lfoot - lknee).normalized()
		var kd := rad_to_deg(acos(clampf(v1.dot(v2), -1.0, 1.0)))
		if t > 0.3 and t < 0.8 or (t > 9.9 and t < 10.5):
			idle_knees.append(kd)
		elif t > 1.2 and t < 4.5:
			walk_knees.append(kd)
		var pose = ch.get("_pose")
		if pose:
			max_reach = maxf(max_reach, float(pose.get("_reach")))
		var g_y: float = demo.call("terrain_height", ch.global_position.x, ch.global_position.z)
		max_jump_h = maxf(max_jump_h, ch.global_position.y - g_y)

	# 2. Rock proximity
	if is_instance_valid(rock) and t < 11.4:
		var chest := sk.to_global(sk.get_bone_global_pose(sk.find_bone("Chest")).origin)
		var d := rock.global_position.distance_to(chest)
		rock_min_dist = minf(rock_min_dist, d)
		if demo.get("hit_done") and rock_hit_t < 0.0:
			rock_hit_t = t

	# 3. Wheel-vs-body clearance across car drive & drift
	if t >= 12.6:
		var visuals: Array = vehicle.get("wheel_visuals")
		var inv_model := car_model.global_transform.affine_inverse()
		for w in visuals:
			var wn := w as Node3D
			var wp := inv_model * wn.global_position
			min_wheel_y = minf(min_wheel_y, wp.y)
			max_wheel_y = maxf(max_wheel_y, wp.y)
			# Check highest point of tire (radius 0.356) in car_model space
			var w_up := (inv_model.basis * wn.global_basis.y).normalized()
			var top_y := wp.y + 0.356 * absf(w_up.y)
			max_wheel_top = maxf(max_wheel_top, top_y)
		var fwd := -car.global_basis.z
		var vel := car.linear_velocity
		if Vector2(vel.x, vel.z).length() > 1.0:
			max_slip = maxf(max_slip, rad_to_deg(absf(fwd.signed_angle_to(Vector3(vel.x, 0, vel.z), Vector3.UP))))
		end_car_speed = vel.length()

	if t >= 20.8:
		# Ragdoll final posture check (read PhysicalBone3D world positions directly)
		var rag: Node = demo.get("ragdoll")
		var parts: Array = rag.get("_parts")
		var pmap := {}
		for p in parts:
			pmap[String(p.name)] = (p as Node3D).global_position
		var hips: Vector3 = pmap.get("Body_Hips", Vector3.ZERO)
		var chest: Vector3 = pmap.get("Body_Chest", Vector3.ZERO)
		var head: Vector3 = pmap.get("Body_Head", Vector3.ZERO)
		var lfoot: Vector3 = pmap.get("Body_LeftFoot", Vector3.ZERO)
		var g_h: float = demo.call("terrain_height", hips.x, hips.z)
		var span := Vector2(head.x - lfoot.x, head.z - lfoot.z).length()
		var avg_idle_k := 0.0
		for v in idle_knees: avg_idle_k += v
		avg_idle_k /= maxf(1.0, float(idle_knees.size()))
		var min_walk_k := 999.0
		for v in walk_knees: min_walk_k = minf(min_walk_k, v)
		print("VERIFY_SUMMARY:")
		print("  idle_knee_avg_deg=", snapped(avg_idle_k, 0.1), " walk_knee_min_deg=", snapped(min_walk_k, 0.1), " max_reach=", snapped(max_reach, 0.001))
		print("  max_jump_h=", snapped(max_jump_h, 0.02))
		print("  rock_hit_t=", snapped(rock_hit_t, 0.02), " rock_min_dist=", snapped(rock_min_dist, 0.02))
		print("  ragdoll_final: hips_h=", snapped(hips.y - g_h, 0.02), " chest_h=", snapped(chest.y - g_h, 0.02), " head_h=", snapped(head.y - g_h, 0.02), " span=", snapped(span, 0.02))
		print("  wheels_in_model_space: y=[", snapped(min_wheel_y, 0.003), ",", snapped(max_wheel_y, 0.003), "] max_tire_top=", snapped(max_wheel_top, 0.003), " (fender_lip=0.711)")
		print("  car_max_slip_deg=", snapped(max_slip, 0.1), " end_speed_mps=", snapped(end_car_speed, 0.1))
		var ok := true
		if max_wheel_top > 0.718:
			print("  FAIL wheel_clearance: max_tire_top=", max_wheel_top)
			ok = false
		if end_car_speed < 4.0:
			print("  FAIL car_stopped_early: end_speed=", end_car_speed)
			ok = false
		if head.y - g_h > 0.45 or span < 0.85:
			print("  WARN ragdoll_posture: head_h=", head.y - g_h, " span=", span)
		print("  RESULT=", "PASS" if ok else "FAIL")
		return true
	return false
