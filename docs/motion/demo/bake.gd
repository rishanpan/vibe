extends SceneTree
func _initialize() -> void:
	var Motion = load("res://kit/vibe_mocap_retarget.gd")
	var c := (load("res://chars/human_male_rigged.glb") as PackedScene).instantiate()
	root.add_child(c)
	var sk := c.find_children("*", "Skeleton3D", true, false)[0] as Skeleton3D
	var clips := {"idle": "111_28", "walk": "07_01", "jog": "16_35", "sprint": "09_01", "jump": "16_01", "crouch": "136_09", "crouch_walk": "136_10"}
	for k in clips:
		var loop := "always" if k in ["idle", "walk", "jog", "sprint", "crouch", "crouch_walk"] else "never"
		var res: Dictionary = Motion.import_bvh("res://mocap/%s.bvh" % clips[k], "res://anim/%s.tres" % k, sk, {"track_path": str(c.get_path_to(sk)), "rest_frame": 0, "overwrite": true, "loop": loop})
		var a: Animation = res.get("animation")
		print(k, " ok=", res.ok, " len=", a.length if a else 0, " loop_mode=", a.loop_mode if a else -1, " seam=", res.get("seam_rms_rad"))
	quit()
