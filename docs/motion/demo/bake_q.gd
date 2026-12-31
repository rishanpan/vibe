extends SceneTree
func _initialize() -> void:
	var Motion = load("res://kit/vibe_mocap_retarget.gd")
	var c := (load("res://chars/quaternius_male.glb") as PackedScene).instantiate()
	root.add_child(c)
	var sk := c.find_children("*", "Skeleton3D", true, false)[0] as Skeleton3D
	var target := {
		"Hips": "pelvis", "Spine": "spine_01", "Chest": "spine_02", "UpperChest": "spine_03",
		"Neck": "neck_01", "Head": "Head",
		"LeftShoulder": "clavicle_l", "LeftUpperArm": "upperarm_l", "LeftLowerArm": "lowerarm_l", "LeftHand": "hand_l",
		"RightShoulder": "clavicle_r", "RightUpperArm": "upperarm_r", "RightLowerArm": "lowerarm_r", "RightHand": "hand_r",
		"LeftUpperLeg": "thigh_l", "LeftLowerLeg": "calf_l", "LeftFoot": "foot_l", "LeftToes": "ball_l",
		"RightUpperLeg": "thigh_r", "RightLowerLeg": "calf_r", "RightFoot": "foot_r", "RightToes": "ball_r",
	}
	var clips := {"idle": "111_28", "walk": "07_01", "jog": "16_35", "sprint": "09_01", "jump": "16_01", "crouch": "136_09", "crouch_walk": "136_10"}
	for k in clips:
		var loop := "always" if k in ["idle", "walk", "jog", "sprint", "crouch", "crouch_walk"] else "never"
		var res: Dictionary = Motion.import_bvh("res://mocap/%s.bvh" % clips[k], "res://anim/cmu_%s.tres" % k, sk, {"track_path": str(c.get_path_to(sk)), "rest_frame": 0, "overwrite": true, "loop": loop, "target_map": target})
		var a: Animation = res.get("animation")
		print(k, " ok=", res.get("ok"), " err=", res.get("error", ""), " len=", a.length if a else 0, " mapped=", res.get("mapped", {}).size() if res.get("mapped") is Dictionary else res.get("mapped"))
	quit()
