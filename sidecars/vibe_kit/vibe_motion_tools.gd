extends RefCounted
## Editor-side implementation of the motion and physics agent tools.
## Called by the editor tool bridge. Edits packed scenes on disk and
## saves retargeted Animation resources. Every failure leaves files untouched.

const LOCOMOTION := "res://vibe_kit/vibe_locomotion.gd"
const PHYSICS := "res://vibe_kit/vibe_physics.gd"
const RETARGET := "res://vibe_kit/vibe_mocap_retarget.gd"

const TOOLS := ["add_character_controller", "import_mocap", "enable_ragdoll", "add_vehicle", "set_physics_material"]


static func handles(tool: String) -> bool:
	return tool in TOOLS


static func _fail(message: String) -> Dictionary:
	return {"ok": false, "error": message}


static func _safe_rel(path: String) -> bool:
	if path.is_empty() or path.begins_with("/") or ":" in path:
		return false
	for part in path.split("/"):
		if part == "..":
			return false
	return true


static func _scenes(root: String) -> Array[String]:
	var out: Array[String] = []
	var main := ""
	var cfg := ConfigFile.new()
	if cfg.load(root.path_join("project.godot")) == OK:
		main = str(cfg.get_value("application", "run/main_scene", ""))
	if main.begins_with("res://"):
		out.append(main)
	var stack: Array[String] = [root]
	var found: Array[String] = []
	while not stack.is_empty():
		var dir: String = stack.pop_back()
		var da := DirAccess.open(dir)
		if da == null:
			continue
		for d in da.get_directories():
			if d.begins_with("."):
				continue
			stack.append(dir.path_join(d))
		for f in da.get_files():
			if f.ends_with(".tscn"):
				found.append("res://" + dir.path_join(f).trim_prefix(root).trim_prefix("/"))
	found.sort()
	for f in found:
		if f not in out:
			out.append(f)
	return out


class SceneRef:
	extends RefCounted
	var path := ""
	var root: Node
	var error := ""


## Find the scene that contains the node at p_node_path. An explicit scene wins.
static func _open_scene(project_root: String, args: Dictionary, node_path: String) -> SceneRef:
	var ref := SceneRef.new()
	var candidates: Array[String] = []
	if args.has("scene"):
		var s := str(args["scene"])
		if not s.begins_with("res://") or ".." in s:
			ref.error = "scene must be a res:// path inside the project"
			return ref
		candidates.append(s)
	else:
		candidates = _scenes(project_root)
	var matches: Array[String] = []
	var loaded := {}
	for c in candidates:
		if not ResourceLoader.exists(c, "PackedScene"):
			continue
		var packed := ResourceLoader.load(c, "PackedScene", ResourceLoader.CACHE_MODE_IGNORE) as PackedScene
		if packed == null:
			continue
		var inst := packed.instantiate()
		var hit := inst if node_path == "." or node_path.is_empty() else inst.get_node_or_null(NodePath(node_path))
		if hit:
			matches.append(c)
			loaded[c] = inst
		else:
			inst.free()
	if matches.is_empty():
		ref.error = "Node not found in any scene: " + node_path
		return ref
	if matches.size() > 1 and not args.has("scene"):
		ref.error = "Node %s exists in several scenes (%s); pass \"scene\"" % [node_path, ", ".join(matches)]
		for m in matches:
			loaded[m].free()
		return ref
	ref.path = matches[0]
	ref.root = loaded[matches[0]]
	for m in matches.slice(1):
		loaded[m].free()
	return ref


static func _save_scene(ref: SceneRef) -> String:
	var packed := PackedScene.new()
	var err := packed.pack(ref.root)
	if err == OK:
		err = ResourceSaver.save(packed, ref.path)
	return "" if err == OK else "Could not save %s: %s" % [ref.path, error_string(err)]


static func _rel(root: Node, node: Node) -> String:
	return "." if node == root else str(root.get_path_to(node))


static func _child_ref(body: Node, rel: String, kind: String) -> Array:
	if not _safe_rel(rel):
		return [null, "Invalid node path: " + rel]
	var n := body.get_node_or_null(NodePath(rel))
	if n == null:
		return [null, "Node not found: " + rel]
	if not n.is_class(kind):
		return [null, "%s is a %s, expected %s" % [rel, n.get_class(), kind]]
	return [n, ""]


static func _set_owner_recursive(node: Node, owner: Node) -> void:
	node.owner = owner
	for c in node.get_children():
		_set_owner_recursive(c, owner)


static func _existing_helper(parent: Node, role: int) -> Node:
	var script := load(PHYSICS)
	for c in parent.get_children():
		if c.get_script() == script and int(c.get("role")) == role:
			return c
	return null


static func _ensure_jolt(project_root: String) -> bool:
	var cfg := ConfigFile.new()
	var path := project_root.path_join("project.godot")
	if cfg.load(path) != OK:
		return false
	if str(cfg.get_value("physics", "3d/physics_engine", "")) == "Jolt Physics":
		return false
	cfg.set_value("physics", "3d/physics_engine", "Jolt Physics")
	return cfg.save(path) == OK



static var _schemas: Dictionary = {}


static func _load_schemas() -> Dictionary:
	if not _schemas.is_empty():
		return _schemas
	var path := "res://vibe_kit/motion_tools.json"
	if not FileAccess.file_exists(path):
		return {}
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
	if parsed is Array:
		for t in parsed:
			if t is Dictionary and t.has("name"):
				_schemas[str(t["name"])] = t.get("inputSchema", {})
	return _schemas


static func _type_ok(value: Variant, kind: String) -> bool:
	match kind:
		"string":
			return value is String or value is StringName
		"boolean":
			return value is bool
		"number":
			return (value is float or value is int) and is_finite(float(value))
		"integer":
			return value is int or (value is float and float(value) == floorf(value))
		"array":
			return value is Array
		"object":
			return value is Dictionary
	return true


static func _check_value(value: Variant, schema: Dictionary, where: String) -> String:
	var kind := str(schema.get("type", ""))
	if not kind.is_empty() and not _type_ok(value, kind):
		return "%s must be a %s" % [where, kind]
	if schema.has("enum") and not (value in schema["enum"]):
		return "%s must be one of %s" % [where, str(schema["enum"])]
	if kind in ["number", "integer"]:
		var f := float(value)
		if schema.has("minimum") and f < float(schema["minimum"]):
			return "%s must be at least %s" % [where, str(schema["minimum"])]
		if schema.has("maximum") and f > float(schema["maximum"]):
			return "%s must be at most %s" % [where, str(schema["maximum"])]
	if kind == "string":
		var text := str(value)
		if schema.has("minLength") and text.length() < int(schema["minLength"]):
			return "%s is too short" % where
		if schema.has("pattern"):
			var rx := RegEx.create_from_string(str(schema["pattern"]))
			if rx and rx.search(text) == null:
				return "%s has an invalid value: %s" % [where, text]
	if kind == "array":
		var arr: Array = value
		if schema.has("minItems") and arr.size() < int(schema["minItems"]):
			return "%s needs at least %d items" % [where, int(schema["minItems"])]
		if schema.has("maxItems") and arr.size() > int(schema["maxItems"]):
			return "%s allows at most %d items" % [where, int(schema["maxItems"])]
		if schema.get("uniqueItems", false):
			for i in arr.size():
				if arr.slice(0, i).has(arr[i]):
					return "%s has duplicate items" % where
		if schema.get("items") is Dictionary:
			for i in arr.size():
				var e := _check_value(arr[i], schema["items"], "%s[%d]" % [where, i])
				if not e.is_empty():
					return e
	if kind == "object":
		var d: Dictionary = value
		var extra: Variant = schema.get("additionalProperties", true)
		for k in d:
			if extra is Dictionary:
				var e := _check_value(d[k], extra, "%s.%s" % [where, str(k)])
				if not e.is_empty():
					return e
	return ""


## Validate against the published JSON schema. "scene" is an optional editor
## extension naming the .tscn to edit when a node path is ambiguous.
static func validate(tool: String, args: Dictionary) -> String:
	var schemas := _load_schemas()
	if not schemas.has(tool):
		return ""
	var schema: Dictionary = schemas[tool]
	var props: Dictionary = schema.get("properties", {})
	for req in schema.get("required", []):
		if not args.has(req):
			return "Missing required argument: " + str(req)
	for key in args:
		if key == "scene":
			if not (args[key] is String):
				return "scene must be a string"
			continue
		if not props.has(key):
			if schema.get("additionalProperties", true) == false:
				return "Unknown argument: " + str(key)
			continue
		var e := _check_value(args[key], props[key], str(key))
		if not e.is_empty():
			return e
	return ""

static func execute(tool: String, args: Dictionary, project_root: String) -> Dictionary:
	if project_root.is_empty():
		return _fail("Project root is not set.")
	var invalid := validate(tool, args)
	if not invalid.is_empty():
		return _fail(invalid)
	var result: Dictionary
	match tool:
		"add_character_controller":
			result = _add_character_controller(args, project_root)
		"import_mocap":
			result = _import_mocap(args, project_root)
		"enable_ragdoll":
			result = _enable_ragdoll(args, project_root)
		"add_vehicle":
			result = _add_vehicle(args, project_root)
		"set_physics_material":
			result = _set_physics_material(args, project_root)
		_:
			return _fail("Unknown motion tool: " + tool)
	if result.get("ok", false):
		result["jolt_enabled"] = _ensure_jolt(project_root) or str(_engine(project_root)) == "Jolt Physics"
	return result


static func _engine(project_root: String) -> String:
	var cfg := ConfigFile.new()
	if cfg.load(project_root.path_join("project.godot")) == OK:
		return str(cfg.get_value("physics", "3d/physics_engine", "DEFAULT"))
	return ""


static func _add_character_controller(args: Dictionary, project_root: String) -> Dictionary:
	var body_path := str(args.get("body", ""))
	if not _safe_rel(body_path):
		return _fail("Invalid body path")
	var ref := _open_scene(project_root, args, body_path)
	if not ref.error.is_empty():
		return _fail(ref.error)
	var body := ref.root if body_path == "." else ref.root.get_node(NodePath(body_path))
	if not body is CharacterBody3D:
		ref.root.free()
		return _fail("%s is a %s, expected CharacterBody3D" % [body_path, body.get_class()])
	var loco := load(LOCOMOTION)
	var current: Script = body.get_script()
	if current != null and current != loco:
		ref.root.free()
		return _fail("%s already has another script (%s); keep it and add locomotion separately" % [body_path, current.resource_path])
	var walk := float(args.get("walk_speed", 1.65))
	var jog := float(args.get("jog_speed", 3.5))
	var sprint := float(args.get("sprint_speed", 6.4))
	if not (walk < jog and jog < sprint):
		ref.root.free()
		return _fail("Speeds must satisfy walk_speed < jog_speed < sprint_speed")
	var props := {}
	for key in ["skeleton", "player", "tree", "camera", "capsule"]:
		if args.has(key):
			var kinds := {"skeleton": "Skeleton3D", "player": "AnimationPlayer", "tree": "AnimationTree", "camera": "Camera3D", "capsule": "CollisionShape3D"}
			var got := _child_ref(body, str(args[key]), kinds[key])
			if got[0] == null:
				ref.root.free()
				return _fail(got[1])
			props[key] = body.get_path_to(got[0])
	body.set_script(loco)
	for key in props:
		body.set(key, props[key])
	for key in ["local_input", "first_person", "face_view", "capture_mouse", "walk_speed", "jog_speed",
			"sprint_speed", "crouch_speed", "step_height", "max_slope_degrees", "jump_height", "coyote_time",
			"root_weight", "procedural_pose", "bone_map", "clips", "actions"]:
		if args.has(key):
			body.set(key, args[key])
	if args.has("root_track"):
		body.set("root_track", NodePath(str(args["root_track"])))
	var err := _save_scene(ref)
	var out := {"ok": err.is_empty(), "scene": ref.path, "node": _rel(ref.root, body), "script": LOCOMOTION}
	if not err.is_empty():
		out["error"] = err
	ref.root.free()
	return out


static func _import_mocap(args: Dictionary, project_root: String) -> Dictionary:
	var input := str(args.get("input", ""))
	var output := str(args.get("output", ""))
	for p in [input, output]:
		if not p.begins_with("res://") or ".." in p or ":" in p.substr(6):
			return _fail("Paths must be inside res://: " + p)
	var rig: Skeleton3D = null
	var holder: Node = null
	if args.has("skeleton"):
		var sp := str(args["skeleton"])
		if not _safe_rel(sp):
			return _fail("Invalid skeleton path")
		var ref := _open_scene(project_root, args, sp)
		if not ref.error.is_empty():
			return _fail(ref.error)
		var n := ref.root if sp == "." else ref.root.get_node(NodePath(sp))
		if not n is Skeleton3D:
			ref.root.free()
			return _fail("%s is not a Skeleton3D" % sp)
		holder = ref.root
		rig = n
	var options := {}
	for key in ["track_path", "source_map", "target_map", "scale", "rest_frame", "mode", "foot_lock",
			"loop", "yaw_degrees", "z_up", "overwrite"]:
		if args.has(key):
			options[key] = args[key]
	var abs_out := ProjectSettings.globalize_path(output)
	if not DirAccess.dir_exists_absolute(abs_out.get_base_dir()):
		if holder:
			holder.free()
		return _fail("Output directory does not exist: " + output.get_base_dir())
	var motion := load(RETARGET)
	var result: Dictionary = motion.import_bvh(input, output, rig, options)
	if holder:
		holder.free()
	result.erase("animation")
	if result.get("ok", false):
		result["output"] = output
	return result


static func _enable_ragdoll(args: Dictionary, project_root: String) -> Dictionary:
	var skel_path := str(args.get("skeleton", ""))
	if not _safe_rel(skel_path):
		return _fail("Invalid skeleton path")
	var ref := _open_scene(project_root, args, skel_path)
	if not ref.error.is_empty():
		return _fail(ref.error)
	var skel := ref.root if skel_path == "." else ref.root.get_node(NodePath(skel_path))
	if not skel is Skeleton3D:
		ref.root.free()
		return _fail("%s is a %s, expected Skeleton3D" % [skel_path, skel.get_class()])
	var helper := _existing_helper(skel, 1)
	if helper == null:
		helper = Node.new()
		helper.name = "VibeRagdoll"
		helper.set_script(load(PHYSICS))
		skel.add_child(helper)
		helper.owner = ref.root
	helper.set("role", 1)
	if args.has("character"):
		var cp := str(args["character"])
		if not _safe_rel(cp):
			ref.root.free()
			return _fail("Invalid character path")
		var c := ref.root if cp == "." else ref.root.get_node_or_null(NodePath(cp))
		if not c is CharacterBody3D:
			ref.root.free()
			return _fail("character must be a CharacterBody3D: " + cp)
		helper.set("character", helper.get_path_to(c))
	if args.has("simulator"):
		var got := _child_ref(skel, str(args["simulator"]), "PhysicalBoneSimulator3D")
		if got[0] == null:
			ref.root.free()
			return _fail(got[1])
		helper.set("simulator", helper.get_path_to(got[0]))
	for key in ["auto_build", "bone_map", "body_mass", "hit_weight", "recovery_seconds", "muscle_frequency",
			"ragdoll_layer", "ragdoll_mask"]:
		if args.has(key):
			helper.set(key, args[key])
	var err := _save_scene(ref)
	var out := {"ok": err.is_empty(), "scene": ref.path, "node": _rel(ref.root, helper)}
	if not err.is_empty():
		out["error"] = err
	ref.root.free()
	return out


static func _rigid_body(args: Dictionary, project_root: String) -> Array:
	var bp := str(args.get("body", ""))
	if not _safe_rel(bp):
		return [null, null, "Invalid body path"]
	var ref := _open_scene(project_root, args, bp)
	if not ref.error.is_empty():
		return [null, null, ref.error]
	var body := ref.root if bp == "." else ref.root.get_node(NodePath(bp))
	if not body is RigidBody3D:
		ref.root.free()
		return [null, null, "%s is a %s, expected RigidBody3D" % [bp, body.get_class()]]
	return [ref, body, ""]


static func _vec3(v: Variant) -> Vector3:
	var a: Array = v
	return Vector3(float(a[0]), float(a[1]), float(a[2]))


static func _add_vehicle(args: Dictionary, project_root: String) -> Dictionary:
	var got := _rigid_body(args, project_root)
	if got[2] != "":
		return _fail(got[2])
	var ref: SceneRef = got[0]
	var body: RigidBody3D = got[1]
	var mounts: Array = args.get("mounts", [])
	if mounts.size() != 4:
		ref.root.free()
		return _fail("mounts needs four [x, y, z] points: FL, FR, RL, RR")
	if _existing_helper(body, 0) != null:
		ref.root.free()
		return _fail("This body has a physics-material prop helper, which would override the chassis mass")
	var helper := _existing_helper(body, 2)
	if helper == null:
		helper = Node.new()
		helper.name = "VibeVehicle"
		helper.set_script(load(PHYSICS))
		body.add_child(helper)
		helper.owner = ref.root
	helper.set("role", 2)
	var pts := PackedVector3Array()
	for m in mounts:
		if not (m is Array) or m.size() != 3:
			ref.root.free()
			return _fail("Each mount must be [x, y, z]")
		pts.append(_vec3(m))
	helper.set("mounts", pts)
	body.mass = float(args.get("mass_kg", body.mass))
	if args.has("center_of_mass"):
		helper.set("center_of_mass", _vec3(args["center_of_mass"]))
	if args.has("ratios"):
		helper.set("ratios", PackedFloat32Array(args["ratios"]))
	if args.has("wheel_visuals"):
		var visuals: Array[Node3D] = []
		for w in args["wheel_visuals"]:
			var wr := _child_ref(body, str(w), "Node3D")
			if wr[0] == null:
				ref.root.free()
				return _fail(wr[1])
			visuals.append(wr[0])
		helper.set("wheel_visuals", visuals)
	for key in ["wheel_radius", "rest_length", "travel", "spring_rate", "damper", "anti_roll", "tire_mu",
			"front_drive", "peak_torque", "automatic", "traction_control", "road_mask"]:
		if args.has(key):
			helper.set(key, args[key])
	var err := _save_scene(ref)
	var out := {"ok": err.is_empty(), "scene": ref.path, "node": _rel(ref.root, helper), "mass_kg": body.mass}
	if not err.is_empty():
		out["error"] = err
	ref.root.free()
	return out


static func _set_physics_material(args: Dictionary, project_root: String) -> Dictionary:
	var got := _rigid_body(args, project_root)
	if got[2] != "":
		return _fail(got[2])
	var ref: SceneRef = got[0]
	var body: RigidBody3D = got[1]
	if _existing_helper(body, 2) != null:
		ref.root.free()
		return _fail("This body is a vehicle; a prop helper would change the chassis mass")
	var preset := str(args.get("preset", "wood"))
	var helper := _existing_helper(body, 0)
	if helper == null:
		helper = Node.new()
		helper.name = "VibePhysicsMaterial"
		helper.set_script(load(PHYSICS))
		body.add_child(helper)
		helper.owner = ref.root
	helper.set("role", 0)
	helper.set("preset", preset)
	for key in ["volume_m3", "mass_override_kg", "impact_threshold"]:
		if args.has(key):
			helper.set(key, float(args[key]))
	if args.has("impact_streams"):
		var streams: Array[AudioStream] = []
		for s in args["impact_streams"]:
			var sp := str(s)
			if not sp.begins_with("res://") or ".." in sp or not ResourceLoader.exists(sp):
				ref.root.free()
				return _fail("Impact sound not found: " + sp)
			streams.append(load(sp))
		helper.set("impact_streams", streams)
	var physics := load(PHYSICS)
	var volume := float(args.get("volume_m3", 0.0))
	var kg := float(args.get("mass_override_kg", 0.0))
	if not physics.set_physics_material(body, preset, volume, kg):
		ref.root.free()
		return _fail("Could not apply preset %s; give volume_m3 or mass_override_kg for complex shapes" % preset)
	var err := _save_scene(ref)
	var out := {"ok": err.is_empty(), "scene": ref.path, "node": _rel(ref.root, helper), "mass_kg": body.mass, "preset": preset}
	if not err.is_empty():
		out["error"] = err
	ref.root.free()
	return out
