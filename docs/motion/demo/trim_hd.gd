extends SceneTree
func _slice(src: Animation, from: float, to: float, loop: bool) -> Animation:
	var a := Animation.new()
	a.length = to - from
	a.loop_mode = Animation.LOOP_LINEAR if loop else Animation.LOOP_NONE
	for ti in src.get_track_count():
		var type := src.track_get_type(ti)
		var nt := a.add_track(type)
		a.track_set_path(nt, src.track_get_path(ti))
		a.track_set_interpolation_type(nt, src.track_get_interpolation_type(ti))
		a.track_set_interpolation_loop_wrap(nt, true)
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
	var jobs := {
		"cmu_walk": [1.117, 2.183, true],
		"cmu_jog": [0.317, 1.117, true],
		"cmu_sprint": [0.317, 1.067, true],
		"cmu_idle": [0.20, -0.20, true],
		"cmu_crouch": [0.40, -0.40, true],
		"cmu_crouch_walk": [0.40, -0.40, true],
		"cmu_jump": [0.0, 2.683, false],
	}
	for name in jobs:
		var src: Animation = load("res://anim_hd/%s.tres" % name)
		var spec: Array = jobs[name]
		var from: float = spec[0]
		var to: float = src.length + spec[1] if spec[1] < 0.0 else spec[1]
		var cut := _slice(src, from, to, spec[2])
		print(name, " ", ResourceSaver.save(cut, "res://anim/%s.tres" % name), " len ", cut.length)
	quit()
