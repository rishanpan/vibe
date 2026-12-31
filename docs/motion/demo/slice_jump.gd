extends SceneTree
func _slice(src: Animation, from: float, to: float, loop: bool) -> Animation:
	var a := Animation.new()
	a.length = to - from
	a.loop_mode = Animation.LOOP_LINEAR if loop else Animation.LOOP_NONE
	for ti in src.get_track_count():
		var type := src.track_get_type(ti)
		var nt := a.add_track(type)
		a.track_set_path(nt, src.track_get_path(ti))
		var steps := int(ceil((to - from) * 60.0))
		for k in steps + 1:
			var time := minf(to, from + float(k) / 60.0)
			var lt := time - from
			match type:
				Animation.TYPE_ROTATION_3D:
					a.rotation_track_insert_key(nt, lt, src.rotation_track_interpolate(ti, time))
				Animation.TYPE_POSITION_3D:
					a.position_track_insert_key(nt, lt, src.position_track_interpolate(ti, time))
	return a
func _init() -> void:
	var src: Animation = load("res://anim_hd/cmu_jump.tres")
	var jump := _slice(src, 0.88, 1.48, false)
	var fall := _slice(src, 1.20, 1.50, false)
	var land := _slice(src, 1.50, 2.05, false)
	print("jump ", ResourceSaver.save(jump, "res://anim/cmu_jump.tres"))
	print("fall ", ResourceSaver.save(fall, "res://anim/ual_fall.tres"))
	print("land ", ResourceSaver.save(land, "res://anim/ual_land.tres"))
	quit()
