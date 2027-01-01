extends SceneTree
func _initialize() -> void:
	var Motion = load("res://kit/vibe_mocap_retarget.gd")
	var c := (load("res://chars/character_hd_male_casual.glb") as PackedScene).instantiate()
	root.add_child(c)
	var sk := c.find_children("*", "Skeleton3D", true, false)[0] as Skeleton3D
	var idx := sk.add_bone("Root")
	sk.set_bone_rest(idx, Transform3D.IDENTITY)
	sk.set_bone_parent(sk.find_bone("Hips"), idx)
	var hips := sk.find_bone("Hips")
	for leg_name in ["LeftUpperLeg", "RightUpperLeg", "LeftShoulder", "RightShoulder"]:
		var leg := sk.find_bone(leg_name)
		var global_rest := sk.get_bone_global_rest(leg)
		var attach := hips if leg_name.ends_with("UpperLeg") else sk.find_bone("UpperChest")
		sk.set_bone_parent(leg, attach)
		var parent_global := sk.get_bone_global_rest(attach)
		sk.set_bone_rest(leg, parent_global.affine_inverse() * global_rest)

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
		print(side, " arm rest ", sk.get_bone_global_rest(ua).origin)
	var target := {
		"Root": "Root", "Hips": "Hips", "Spine": "Spine", "Chest": "Chest", "UpperChest": "UpperChest",
		"Neck": "Neck", "Head": "Head",
		"LeftShoulder": "LeftShoulder", "LeftUpperArm": "LeftUpperArm", "LeftLowerArm": "LeftLowerArm", "LeftHand": "LeftHand",
		"RightShoulder": "RightShoulder", "RightUpperArm": "RightUpperArm", "RightLowerArm": "RightLowerArm", "RightHand": "RightHand",
		"LeftUpperLeg": "LeftUpperLeg", "LeftLowerLeg": "LeftLowerLeg", "LeftFoot": "LeftFoot", "LeftToes": "LeftToes",
		"RightUpperLeg": "RightUpperLeg", "RightLowerLeg": "RightLowerLeg", "RightFoot": "RightFoot", "RightToes": "RightToes",
	}
	var clips := {"idle": "111_28", "walk": "07_01", "jog": "16_35", "sprint": "09_01", "jump": "16_01", "crouch": "136_09", "crouch_walk": "136_10"}
	for k in clips:
		var loop := "always" if k in ["idle", "walk", "jog", "sprint", "crouch", "crouch_walk"] else "never"
		var options := {"track_path": str(c.get_path_to(sk)), "rest_frame": 0, "overwrite": true, "loop": loop, "target_map": target, "mode": "root_motion"}
		if k in ["jog", "sprint"]:
			options["upright_torso"] = 0.35
		var res: Dictionary = Motion.import_bvh("res://mocap/%s.bvh" % clips[k], "res://anim_hd/cmu_%s.tres" % k, sk, options)
		var a: Animation = res.get("animation")
		print(k, " ok=", res.get("ok"), " err=", res.get("error", ""), " len=", a.length if a else 0)
		if a:
			for ti in a.get_track_count():
				if a.track_get_type(ti) == Animation.TYPE_POSITION_3D:
					var n := a.track_get_key_count(ti)
					var p0: Vector3 = a.track_get_key_value(ti, 0)
					var p1: Vector3 = a.track_get_key_value(ti, n - 1)
					print("  ", a.track_get_path(ti), " ", p0, " -> ", p1)
	quit()
