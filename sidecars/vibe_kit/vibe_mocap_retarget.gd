@tool
extends EditorScript
## BVH to humanoid Animation. Runs in the editor only. No scene mutation.


class BVH:
	extends RefCounted
	const LIMIT := 12000000
	var names: Array[String] = []
	var parents: Array[int] = []
	var offsets: Array[Vector3] = []
	var channels: Array = []
	var starts: Array[int] = []
	var samples := PackedFloat32Array()
	var stride := 0
	var frames := 0
	var dt := 0.0
	var error := ""
	var _tokens := PackedStringArray()
	var _cursor := 0

	func _fail(message: String) -> void:
		if error.is_empty():
			error = "BVH token %d: %s" % [_cursor, message]

	func _take() -> String:
		if _cursor >= _tokens.size():
			_fail("Unexpected end of hierarchy")
			return ""
		_cursor += 1
		return _tokens[_cursor - 1]

	func _expect(word: String) -> void:
		if _take().trim_suffix(":").to_lower() != word.to_lower():
			_fail("Expected " + word)

	func _number() -> float:
		var s := _take()
		if not s.is_valid_float() or not is_finite(s.to_float()) or absf(s.to_float()) > 1e12:
			_fail("Invalid number " + s)
			return 0.0
		return s.to_float()

	func _joint(parent: int, depth: int) -> void:
		if depth > 96 or names.size() >= 512:
			_fail("Hierarchy too large")
			return
		var i := names.size()
		var joint := _take()
		if joint in names:
			_fail("Duplicate joint " + joint)
			return
		names.append(joint)
		parents.append(parent)
		_expect("{")
		_expect("OFFSET")
		offsets.append(Vector3(_number(), _number(), _number()))
		_expect("CHANNELS")
		var count := _number()
		if count < 0 or count > 6 or count != floorf(count):
			_fail("Invalid channel count")
			return
		starts.append(stride)
		var order: Array[String] = []
		for k in int(count):
			var c := _take().to_lower()
			if (
				c in order
				or c not in ["xposition", "yposition", "zposition", "xrotation", "yrotation", "zrotation"]
			):
				_fail("Invalid channel " + c)
				return
			order.append(c)
			stride += 1
		channels.append(order)
		while error.is_empty():
			match _take().to_lower():
				"joint":
					_joint(i, depth + 1)
				"end":
					_expect("Site")
					_expect("{")
					_expect("OFFSET")
					for k in 3:
						_number()
					_expect("}")
				"}":
					return
				_:
					_fail("Expected JOINT, End Site or }")

	func parse(source: String) -> bool:
		var split := source.rfindn("MOTION")
		if split < 0 or split > 1048576:
			_fail("Missing MOTION or oversized hierarchy")
			return false
		var header := source.left(split).trim_prefix("\ufeff").replace("{", " { ").replace("}", " } ")
		_tokens = header.replace("\r", " ").replace("\n", " ").replace("\t", " ").split(" ", false)
		_expect("HIERARCHY")
		_expect("ROOT")
		_joint(-1, 0)
		if _cursor != _tokens.size() or stride < 1 or not error.is_empty():
			_fail("Malformed hierarchy")
			return false
		var rx := RegEx.new()
		rx.compile("(?i)^MOTION\\s+Frames\\s*:\\s*(\\d+)\\s+Frame\\s+Time\\s*:\\s*([^\\s]+)\\s+")
		var body := source.substr(split)
		var m := rx.search(body)
		if m == null or not m.get_string(2).is_valid_float():
			_fail("Invalid motion header")
			return false
		frames = m.get_string(1).to_int()
		dt = m.get_string(2).to_float()
		if (
			frames < 2
			or frames > 120000
			or frames * stride > LIMIT
			or not is_finite(dt)
			or dt < 0.00001
			or dt > 10.0
		):
			_fail("Unsupported sample count or frame time")
			return false
		samples.resize(frames * stride)
		var n := 0
		for line in body.substr(m.get_end()).split("\n", false):
			for token in line.replace("\t", " ").replace("\r", " ").split(" ", false):
				if n >= samples.size() or not token.is_valid_float():
					_fail("Extra or invalid sample at %d" % n)
					return false
				var value := token.to_float()
				if not is_finite(value) or absf(value) > 1e10:
					_fail("Non-finite or excessive motion value")
					return false
				samples[n] = value
				n += 1
		if n != samples.size():
			_fail("Expected %d samples, got %d" % [samples.size(), n])
		return error.is_empty()

	# Evaluate declared channel order, including non-root translations.
	func globals(frame: int, axes: Basis) -> Array[Transform3D]:
		var out: Array[Transform3D] = []
		for i in names.size():
			var t := Transform3D(Basis.IDENTITY, offsets[i])
			if frame >= 0:
				var j := frame * stride + starts[i]
				for c: String in channels[i]:
					var a := [Vector3.RIGHT, Vector3.UP, Vector3.BACK]["xyz".find(c[0])] as Vector3
					if c.ends_with("rotation"):
						t.basis = t.basis * Basis(a, deg_to_rad(samples[j]))
					else:
						t.origin += t.basis * a * samples[j]
					j += 1
			if parents[i] >= 0:
				t = out[parents[i]] * t
			else:
				t = Transform3D(axes, Vector3.ZERO) * t
			out.append(t)
		return out


static func _key(s: String) -> String:
	return (
		s
		. get_slice(":", s.get_slice_count(":") - 1)
		. to_lower()
		. replace("_", "")
		. replace("-", "")
		. replace(".", "")
		. trim_prefix("mixamorig")
	)


static func _aliases() -> Dictionary:
	var a := {
		"Hips": ["pelvis", "hip", "root"],
		"Spine": ["lowerback", "abdomen"],
		"Chest": ["spine1", "upperback", "thorax"],
		"UpperChest": ["spine2", "chest2"],
		"Neck": ["lowerneck", "neck1"],
		"Head": ["head1"]
	}
	for side in ["Left", "Right"]:
		var prefix: String = side.to_lower()
		var p := prefix.left(1)
		a[side + "UpperLeg"] = [prefix + "upleg", p + "femur", "thigh" + p, prefix + "thigh"]
		a[side + "LowerLeg"] = [prefix + "leg", p + "tibia", "shin" + p, prefix + "shin"]
		a[side + "Foot"] = [p + "foot", "foot" + p, prefix + "ankle"]
		a[side + "Toes"] = [prefix + "toebase", p + "toes", "toe" + p]
		a[side + "Shoulder"] = [p + "clavicle", "clavicle" + p, prefix + "collar"]
		a[side + "UpperArm"] = [prefix + "arm", p + "humerus", "upperarm" + p]
		a[side + "LowerArm"] = [prefix + "forearm", p + "radius", "forearm" + p]
		a[side + "Hand"] = [p + "hand", "hand" + p, prefix + "wrist"]
	return a


static func _reference(profile: SkeletonProfileHumanoid) -> Skeleton3D:
	var rig := Skeleton3D.new()
	for i in profile.bone_size:
		rig.add_bone(profile.get_bone_name(i))
	for i in profile.bone_size:
		var parent := profile.get_bone_parent(i)
		if not parent.is_empty():
			rig.set_bone_parent(i, rig.find_bone(parent))
		rig.set_bone_rest(i, profile.get_reference_pose(i))
	return rig


static func _order(rig: Skeleton3D) -> Array[int]:
	var ids: Array[int] = []
	for i in rig.get_parentless_bones():
		ids.append(i)
	var k := 0
	while k < ids.size():
		for child in rig.get_bone_children(ids[k]):
			ids.append(child)
		k += 1
	return ids


static func _ancestor(rig: Skeleton3D, child: int, parent: int) -> bool:
	while child >= 0:
		if child == parent:
			return true
		child = rig.get_bone_parent(child)
	return false


static func _track(anim: Animation, kind: Animation.TrackType, path: String, bone: String) -> int:
	var index := anim.add_track(kind)
	anim.track_set_path(index, NodePath(path + ":" + bone))
	anim.track_set_interpolation_loop_wrap(index, false)
	return index


static func _error(message: String) -> Dictionary:
	return {"ok": false, "error": message}


## The caller owns the returned Animation. No writes until import_bvh succeeds.
static func convert_bvh(text: String, rig: Skeleton3D = null, options: Dictionary = {}) -> Dictionary:
	var src := BVH.new()
	if not src.parse(text):
		return _error(src.error)
	var profile := SkeletonProfileHumanoid.new()
	var temporary := rig == null
	if temporary:
		rig = _reference(profile)
	var result := _bake(src, rig, profile, options)
	if result.ok and options.has("upright_torso"):
		result.animation = straighten_upper_body(
			result.animation, rig, float(options["upright_torso"]), options.get("target_map", {})
		)
	if temporary:
		rig.free()
	return result


static func _bake(b: BVH, rig: Skeleton3D, profile: SkeletonProfileHumanoid, o: Dictionary) -> Dictionary:
	var mode := str(o.get("mode", "in_place"))
	var loop := str(o.get("loop", "auto"))
	var path := str(o.get("track_path", "Skeleton3D"))
	var calibration := int(o.get("rest_frame", -1))
	if mode not in ["in_place", "root_motion", "hips"] or loop not in ["auto", "always", "never"]:
		return _error("Invalid mode or loop")
	if path.is_empty() or ":" in path or calibration < -1 or calibration >= b.frames:
		return _error("Invalid track_path or rest_frame")
	var aliases := _aliases()
	var source_map: Dictionary = o.get("source_map", {})
	var target_map: Dictionary = o.get("target_map", {})
	var lookup := {}
	for i in b.names.size():
		lookup[_key(b.names[i])] = i
	var links := {}
	var ids := {}
	var seen := {}
	var source_names := {}
	for j in profile.bone_size:
		var canonical := String(profile.get_bone_name(j))
		var idx := rig.find_bone(str(target_map.get(canonical, canonical)))
		if idx < 0:
			if target_map.has(canonical):
				return _error("Target bone missing for " + canonical)
			continue
		ids[canonical] = idx
		if canonical == "Root":
			continue
		var keys: Array = [_key(canonical)]
		keys.append_array(aliases.get(canonical, []))
		if source_map.has(canonical):
			keys = [_key(str(source_map[canonical]))]
		for key in keys:
			if lookup.has(key) and not seen.has(lookup[key]):
				links[idx] = lookup[key]
				source_names[canonical] = b.names[lookup[key]]
				seen[lookup[key]] = true
				break
		if source_map.has(canonical) and not links.has(idx):
			return _error("Missing or duplicate source mapping for " + canonical)
	var hips := int(ids.get("Hips", -1))
	var root := int(ids.get("Root", -1))
	if not links.has(hips) or links.size() < 2:
		return _error("Map Hips and at least one other humanoid joint")
	if root == hips or (root >= 0 and (rig.get_bone_parent(root) >= 0 or not _ancestor(rig, hips, root))):
		return _error("Root must be a top-level ancestor of Hips")
	if root < 0 and mode == "root_motion":
		return _error("Root motion requires a separate Root bone")
	var axes := Basis(Vector3.UP, deg_to_rad(float(o.get("yaw_degrees", 0.0))))
	if o.get("z_up", false):
		axes = axes * Basis(Vector3.RIGHT, -PI / 2)
	var ref := b.globals(calibration, axes)
	var order := _order(rig)
	var rest: Array[Transform3D] = []
	rest.resize(rig.get_bone_count())
	var parents := {}
	var align := {}
	var feet: Array[int] = []
	var distances: Array[float] = []
	for i in order:
		rest[i] = rig.get_bone_global_rest(i)
		if not links.has(i):
			continue
		var up := rig.get_bone_parent(i)
		while up >= 0 and not links.has(up):
			up = rig.get_bone_parent(up)
		parents[i] = up
		var joint: int = links[i]
		var ancestor := joint
		while ancestor >= 0 and up >= 0 and ancestor != links[up]:
			ancestor = b.parents[ancestor]
		if ancestor < 0:
			return _error("Incompatible hierarchy at " + b.names[joint])
		if i == ids.get("LeftFoot", -1) or i == ids.get("RightFoot", -1):
			feet.append(i)
		if up >= 0:
			var span := ref[joint].origin.distance_to(ref[links[up]].origin)
			var length := rest[i].origin.distance_to(rest[up].origin)
			if span > 0.00001 and length > 0.01:
				distances.append(length / span)
	for i: int in links:
		align[i] = Basis.IDENTITY
		# Conjugate local motion in anatomical axes, retaining rig bone roll.
		var longest := 0.00001
		for child: int in links:
			if parents[child] != i:
				continue
			var a := ref[links[child]].origin - ref[links[i]].origin
			var d := rest[child].origin - rest[i].origin
			if d.length() > longest and a.length_squared() > 1e-10:
				longest = d.length()
				align[i] = Basis(Quaternion(a.normalized(), d.normalized()))
		if i == hips or i in [ids.get("Chest", -1), ids.get("UpperChest", -1)]:
			align[i] = Basis.IDENTITY
	distances.sort()
	var scale := float(o.get("scale", 0.0))
	if scale == 0.0 and not distances.is_empty():
		scale = distances[distances.size() >> 1]
	if scale <= 0.0 or not is_finite(scale) or rig.motion_scale <= 0.00001:
		return _error("Supply a positive metres-per-source-unit scale and skeleton motion_scale")
	var anim := Animation.new()
	anim.length = (b.frames - 1) * b.dt
	anim.step = b.dt
	var tracks := {}
	for i: int in links:
		tracks[i] = _track(anim, Animation.TYPE_ROTATION_3D, path, rig.get_bone_name(i))
	var hip_track := _track(anim, Animation.TYPE_POSITION_3D, path, rig.get_bone_name(hips))
	var root_track := -1
	if mode == "root_motion":
		root_track = _track(anim, Animation.TYPE_POSITION_3D, path, rig.get_bone_name(root))
	var base := b.globals(0, axes)[links[hips]].origin
	var parent := rig.get_bone_parent(hips)
	var hip_inv := Basis.IDENTITY if parent < 0 else rest[parent].basis.inverse()
	var first := {}
	var last := {}
	var contact := {}
	var travel := PackedVector3Array()
	var pose: Array[Transform3D] = []
	pose.resize(rest.size())
	for foot in feet:
		contact[foot] = PackedVector3Array()
	for f in b.frames:
		var source := b.globals(f, axes)
		var shift := (source[links[hips]].origin - base) * scale
		travel.append(shift)
		for i in order:
			var local := rig.get_bone_rest(i)
			if links.has(i):
				var j: int = links[i]
				var delta := source[j].basis * ref[j].basis.inverse()
				var p: int = parents[i]
				if p >= 0:
					var pj: int = links[p]
					delta = ref[pj].basis * source[pj].basis.inverse() * delta
				var corr: Basis = align[i]
				var world := rest[i].basis.orthonormalized()
				var change := world.inverse() * corr * delta * corr.inverse() * world
				local.basis = local.basis * change
				var q := local.basis.orthonormalized().get_rotation_quaternion().normalized()
				if f == 0:
					first[i] = q
				elif q.dot(last[i]) < 0:
					q = -q
				last[i] = q
				anim.rotation_track_insert_key(tracks[i], f * b.dt, q)
			if i == hips:
				local.origin += hip_inv * shift
			var par := rig.get_bone_parent(i)
			pose[i] = local if par < 0 else pose[par] * local
		for foot in feet:
			contact[foot].append(pose[foot].origin)
	var fixes := _lock(contact, b.frames, b.dt, float(o.get("foot_lock", 1.0)))
	for f in b.frames:
		var horizontal := travel[f] * Vector3(1, 0, 1)
		var offset := travel[f] + fixes[f]
		if mode != "hips":
			offset -= horizontal
		var pos := rig.get_bone_rest(hips).origin + hip_inv * offset
		anim.position_track_insert_key(hip_track, f * b.dt, pos / rig.motion_scale)
		if root_track >= 0:
			anim.position_track_insert_key(
				root_track, f * b.dt, (rest[root].origin + horizontal) / rig.motion_scale
			)
	var sum := 0.0
	var peak := 0.0
	for i in first:
		var angle: float = first[i].angle_to(last[i])
		sum += angle * angle
		peak = maxf(peak, angle)
	var rms := sqrt(sum / float(links.size()))
	var seam := travel[-1].y + fixes[-1].y - fixes[0].y
	var detected := anim.length >= 0.3 and rms < 0.20 and peak < 0.45 and absf(seam) < 0.07
	if mode == "hips" and travel[-1].length() > 0.08:
		detected = false
	if loop == "always" or (loop == "auto" and detected):
		anim.loop_mode = Animation.LOOP_LINEAR
	return {
		"ok": true,
		"animation": anim,
		"mapped": source_names,
		"scale": scale,
		"frames": b.frames,
		"loop_detected": detected,
		"seam_rms_rad": rms,
		"root_track": str(anim.track_get_path(root_track)) if root_track >= 0 else ""
	}


# Fit one bounded pelvis translation to planted ankle anchors. Retain the
# correction on Hips so it survives horizontal extraction. Ease both ends.
static func _lock(points: Dictionary, count: int, dt: float, strength: float) -> PackedVector3Array:
	var result := PackedVector3Array()
	result.resize(count)
	if strength <= 0 or points.is_empty():
		return result
	var floor_y := INF
	for track: PackedVector3Array in points.values():
		for v in track:
			floor_y = minf(floor_y, v.y)
	var weights := PackedFloat32Array()
	weights.resize(count)
	for track: PackedVector3Array in points.values():
		var start := -1
		for f in count + 1:
			var planted := false
			if f < count:
				var a := maxi(0, f - 1)
				var z := mini(count - 1, f + 1)
				var speed := track[z].distance_to(track[a]) / ((z - a) * dt)
				planted = speed < 0.36 and track[f].y < floor_y + 0.065
			if planted and start < 0:
				start = f
			if not planted and start >= 0:
				if (f - start) * dt >= 0.06:
					for k in range(start, f):
						var w := smoothstep(0.0, 0.045, mini(k - start + 1, f - k) * dt)
						var drift := (track[start] - track[k]).limit_length(0.12)
						result[k] += drift * w
						weights[k] += w
				start = -1
	for f in count:
		result[f] *= clampf(strength, 0, 1) / maxf(1.0, weights[f])
	return result


## Reduce forward bending in a retargeted locomotion clip. Legs and root
## motion keep their original animation; only the upper body is straightened.
static func straighten_upper_body(
	anim: Animation, rig: Skeleton3D, retain := 0.35, names: Dictionary = {}
) -> Animation:
	var spine := rig.find_bone(str(names.get("Spine", "Spine")))
	var neck := rig.find_bone(str(names.get("Neck", "Neck")))
	var left := rig.find_bone(str(names.get("LeftUpperLeg", "LeftUpperLeg")))
	var right := rig.find_bone(str(names.get("RightUpperLeg", "RightUpperLeg")))
	if mini(mini(spine, neck), mini(left, right)) < 0:
		return anim
	var lateral := rig.get_bone_global_rest(left).origin - rig.get_bone_global_rest(right).origin
	lateral.y = 0.0
	if lateral.length_squared() < 0.000001:
		return anim
	var forward := lateral.normalized().cross(Vector3.UP).normalized()
	var axis := forward.cross(Vector3.UP).normalized()
	var result := anim.duplicate(true) as Animation
	var spine_track := -1
	for ti in result.get_track_count():
		var path := result.track_get_path(ti)
		if result.track_get_type(ti) == Animation.TYPE_ROTATION_3D and path.get_subname_count() > 0:
			if rig.find_bone(path.get_subname(0)) == spine:
				spine_track = ti
	if spine_track < 0:
		return anim
	var saved: Array[Transform3D] = []
	for b in rig.get_bone_count():
		saved.append(Transform3D(Basis(rig.get_bone_pose_rotation(b)), rig.get_bone_pose_position(b)))
	for k in result.track_get_key_count(spine_track):
		var time := result.track_get_key_time(spine_track, k)
		for b in rig.get_bone_count():
			rig.reset_bone_pose(b)
		for ti in anim.get_track_count():
			var path := anim.track_get_path(ti)
			if path.get_subname_count() == 0:
				continue
			var b := rig.find_bone(path.get_subname(0))
			if b < 0:
				continue
			if anim.track_get_type(ti) == Animation.TYPE_ROTATION_3D:
				rig.set_bone_pose_rotation(b, anim.rotation_track_interpolate(ti, time))
			elif anim.track_get_type(ti) == Animation.TYPE_POSITION_3D:
				rig.set_bone_pose_position(b, anim.position_track_interpolate(ti, time))
		var pose := rig.get_bone_global_pose(spine)
		var v := rig.get_bone_global_pose(neck).origin - pose.origin
		var angle := atan2(v.dot(forward), v.y)
		if angle > 0.0:
			var desired := minf(angle * clampf(retain, 0.0, 1.0), deg_to_rad(6.0))
			pose.basis = Basis(axis, angle - desired) * pose.basis
			rig.set_bone_global_pose(spine, pose)
			var previous: Quaternion = result.track_get_key_value(spine_track, k)
			var q := rig.get_bone_pose_rotation(spine).normalized()
			if previous.dot(q) < 0.0:
				q = -q
			result.track_set_key_value(spine_track, k, q)
	for b in rig.get_bone_count():
		rig.set_bone_pose_rotation(b, saved[b].basis.get_rotation_quaternion())
		rig.set_bone_pose_position(b, saved[b].origin)
	return result


static func import_bvh(
	input: String, output: String, rig: Skeleton3D = null, options: Dictionary = {}
) -> Dictionary:
	if (
		input.get_extension().to_lower() != "bvh"
		or output.get_extension() not in ["tres", "res"]
		or not output.begins_with("res://")
		or ".." in output.split("/")
	):
		return _error("Use a .bvh input and a project .tres or .res output")
	if FileAccess.file_exists(output) and not options.get("overwrite", false):
		return _error("Output exists")
	var file := FileAccess.open(input, FileAccess.READ)
	if file == null or file.get_length() > 134217728:
		return _error("Cannot read input or BVH exceeds 128 MiB")
	var result := convert_bvh(file.get_as_text(), rig, options)
	if result.ok:
		var code := ResourceSaver.save(result.animation, output)
		if code != OK:
			return _error(error_string(code))
		result["output"] = output
	return result


func _run() -> void:
	var selected := get_editor_interface().get_selection().get_selected_nodes()
	if selected.size() != 1 or not selected[0] is Skeleton3D:
		push_error("Select one Skeleton3D and set its vibe_bvh metadata to a source path")
		return
	var rig := selected[0] as Skeleton3D
	var input := str(rig.get_meta("vibe_bvh", ""))
	var output := str(rig.get_meta("vibe_output", "res://" + input.get_file().get_basename() + ".tres"))
	var result := import_bvh(input, output, rig, rig.get_meta("vibe_options", {"track_path": str(rig.name)}))
	if result.ok:
		print("Saved ", output, " with ", result.mapped.size(), " mapped bones")
	else:
		push_error(result.error)
