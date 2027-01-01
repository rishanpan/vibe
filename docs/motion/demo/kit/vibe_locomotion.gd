extends CharacterBody3D
## Y up, -Z forward, origin at soles. Attach to a unit-scale body.
signal landed(speed_mps: float, intensity: float)
signal jumped
signal state_changed(state: StringName)

@export_group("Scene")
@export var skeleton: Skeleton3D
@export var capsule: CollisionShape3D
@export var tree: AnimationTree
@export var player: AnimationPlayer
@export var camera: Camera3D
@export var look_target: Node3D
@export var bone_map: Dictionary = {}
@export_group("Control")
@export var local_input := true
@export var first_person := false
@export var capture_mouse := true
@export var mouse_sensitivity := 0.0025
@export var boom_length := 3.2
@export var eye_height := 1.62
@export var face_view := false
@export var actions := {
	"left": "move_left",
	"right": "move_right",
	"forward": "move_forward",
	"back": "move_back",
	"walk": "walk",
	"sprint": "sprint",
	"jump": "jump",
	"crouch": "crouch",
	"view": "toggle_view"
}
@export_group("Movement")
@export var walk_speed := 1.65
@export var jog_speed := 3.5
@export var sprint_speed := 6.4
@export var crouch_speed := 1.2
@export var crouch_height := 1.15
@export var acceleration := 13.0
@export var deceleration := 18.0
@export var acceleration_curve: Curve
@export var deceleration_curve: Curve
@export var turn_rate := 10.0
@export_range(0, 1) var air_control := 0.24
@export_range(0, 75) var max_slope_degrees := 46.0
@export_range(0, 0.6) var step_height := 0.30
@export var jump_height := 1.12
@export var coyote_time := 0.11
@export var jump_buffer := 0.13
@export var gravity := 21.0
@export_group("Animation")
@export var root_track: NodePath
@export_range(0, 1) var root_weight := 1.0
@export var root_rotation := false
@export var clips := {
	"idle": "idle",
	"move": "jog",
	"walk": "walk",
	"sprint": "sprint",
	"back": "back",
	"left": "left",
	"right": "right",
	"jump": "jump",
	"fall": "fall",
	"land": "land",
	"crouch": "crouch",
	"crouch_move": "crouch_walk"
}
@export var procedural_pose := true
@export_flags_3d_physics var ground_mask := 1
@export var sole_height := 0.095
@export_range(0, 1) var head_weight := 0.7
@export_range(0, 25) var max_lean_degrees := 7.0
@export var stride_match := false

var state: StringName = &"idle"
var crouched := false
var _wish := Vector2.ZERO
var _gait := "jog"
var _duck := false
var _buffer := 0.0
var _coyote := 0.0
var _landing := 0.0
var _impact := 0.0
var _yaw := 0.0
var _pitch := 0.0
var _standing := 1.8
var _bottom := 0.0
var _shape: CapsuleShape3D
var _drive := Vector3.ZERO
var _play: AnimationNodeStateMachinePlayback
var _pose: PosePass
var _eye := 0.0
var _crouch_blend := false
var _generated_tree := false
var _ignore: Array[RID] = []
var _held := {}
var _released_to_ragdoll := false
const FALLBACK_KEYS := {
	"left": KEY_A,
	"right": KEY_D,
	"forward": KEY_W,
	"back": KEY_S,
	"walk": KEY_ALT,
	"sprint": KEY_SHIFT,
	"jump": KEY_SPACE,
	"crouch": KEY_CTRL,
	"view": KEY_V
}


func _ready() -> void:
	up_direction = Vector3.UP
	floor_max_angle = deg_to_rad(max_slope_degrees)
	floor_snap_length = maxf(0.1, step_height + 0.02)
	floor_stop_on_slope = true
	floor_constant_speed = true
	floor_block_on_wall = true
	_yaw = global_rotation.y
	_eye = eye_height
	_ignore.append(get_rid())
	for node in find_children("*", "PhysicalBone3D", true, false):
		_ignore.append((node as PhysicalBone3D).get_rid())
	if capsule == null:
		for node in get_children():
			if node is CollisionShape3D and node.shape is CapsuleShape3D:
				capsule = node
				break
	if capsule == null and find_children("*", "CollisionShape3D", false, false).is_empty():
		capsule = CollisionShape3D.new()
		capsule.shape = CapsuleShape3D.new()
		capsule.shape.radius = 0.32
		capsule.shape.height = 1.8
		capsule.position.y = 0.9
		add_child(capsule)
	if capsule and capsule.shape is CapsuleShape3D:
		_shape = capsule.shape.duplicate() as CapsuleShape3D
		capsule.shape = _shape
		_standing = _shape.height
		_bottom = capsule.position.y - _standing * 0.5
	else:
		push_warning("Use an upright CapsuleShape3D for crouch clearance")
	if local_input and camera == null:
		camera = Camera3D.new()
		add_child(camera)
		camera.make_current()
	if local_input and capture_mouse:
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	if skeleton == null:
		skeleton = _first("Skeleton3D") as Skeleton3D
	if player == null:
		player = _first("AnimationPlayer") as AnimationPlayer
	if tree == null:
		tree = _first("AnimationTree") as AnimationTree
	_setup_animation()
	if skeleton and procedural_pose:
		skeleton.modifier_callback_mode_process = Skeleton3D.MODIFIER_CALLBACK_MODE_PROCESS_PHYSICS
		_pose = PosePass.new()
		_pose.name = "VibePose"
		skeleton.add_child(_pose)
		skeleton.move_child(_pose, 0)
		_pose.setup(skeleton, bone_map)
	_camera_tick(0.0)


func release_to_ragdoll() -> void:
	_released_to_ragdoll = true
	if tree:
		tree.active = false
	if player:
		player.pause()
	for modifier in skeleton.get_children() if skeleton else []:
		if modifier is SkeletonModifier3D and not modifier is PhysicalBoneSimulator3D:
			(modifier as SkeletonModifier3D).influence = 0.0
			(modifier as SkeletonModifier3D).active = false
	if _pose:
		_pose.hold_feet = false
		for leg in _pose.legs:
			leg.locked = false
			leg.offset = Vector3.ZERO
			leg.blocked = false
			leg.has_prev = false
			leg.w = 0.0
		_pose.active = false
		_pose.influence = 0.0


func resume_from_ragdoll() -> void:
	_released_to_ragdoll = false
	if tree:
		tree.active = true
	if _pose:
		_pose.hold_feet = not crouched
		_pose.influence = 1.0
		_pose.active = true


func _first(kind: String) -> Node:
	var found := find_children("*", kind, true, false)
	return found[0] if not found.is_empty() else null


func _exit_tree() -> void:
	if local_input and capture_mouse and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE


func _unhandled_input(event: InputEvent) -> void:
	if not local_input:
		return
	if event is InputEventMouseMotion and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		look(-event.screen_relative * mouse_sensitivity)
	if (
		event is InputEventKey
		and event.pressed
		and not event.echo
		and event.keycode == KEY_ESCAPE
		and capture_mouse
	):
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	if (
		event is InputEventMouseButton
		and event.pressed
		and event.button_index == MOUSE_BUTTON_LEFT
		and capture_mouse
	):
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED


func look(radians: Vector2) -> void:
	_yaw = wrapf(_yaw + radians.x, -PI, PI)
	_pitch = clampf(_pitch + radians.y, -1.42, 1.42)


## Positive X right, negative Y forward. Jump is an edge, crouch a held input.
func drive(axis: Vector2, gait := "jog", jump_pressed := false, duck := false) -> void:
	_wish = axis.limit_length()
	_gait = gait
	_duck = duck
	if jump_pressed:
		_buffer = maxf(jump_buffer, 0.001)


func _strength(key: String) -> float:
	var action := StringName(actions.get(key, key))
	if InputMap.has_action(action):
		return Input.get_action_strength(action)
	return 1.0 if Input.is_physical_key_pressed(FALLBACK_KEYS[key]) else 0.0


func _edge(key: String) -> bool:
	var action := StringName(actions.get(key, key))
	if InputMap.has_action(action):
		return Input.is_action_just_pressed(action)
	var down := _strength(key) > 0
	var pressed := down and not bool(_held.get(key, false))
	_held[key] = down
	return pressed


func _poll() -> void:
	if _edge("view"):
		first_person = not first_person
	var axis := Vector2(_strength("right") - _strength("left"), _strength("back") - _strength("forward"))
	var gait := "walk" if _strength("walk") > 0 else ("sprint" if _strength("sprint") > 0 else "jog")
	drive(axis, gait, _edge("jump"), _strength("crouch") > 0)


func _resize() -> void:
	if _duck == crouched:
		return
	if _shape:
		var h := clampf(crouch_height, 2 * _shape.radius, _standing) if _duck else _standing
		if not _duck:
			# Sweep the existing capsule up to cover the added headroom.
			if test_move(global_transform, Vector3.UP * (h - _shape.height)):
				return
		_shape.height = h
		capsule.position.y = _bottom + h * 0.5
	crouched = _duck


func _speed() -> float:
	if crouched:
		return crouch_speed
	if _gait == "walk":
		return walk_speed
	return sprint_speed if _gait == "sprint" else jog_speed



func _authored_speed() -> float:
	# Stance-foot speed measured from the retargeted clips.
	if crouched:
		return crouch_speed
	if stride_match and skeleton:
		var speed := _drive.length()
		if speed <= walk_speed:
			return 1.30 * clampf(speed / maxf(walk_speed, 0.01), 0.35, 1.0)
		if speed <= jog_speed:
			return lerpf(1.30, 2.20, clampf((speed - walk_speed) / maxf(jog_speed - walk_speed, 0.01), 0.0, 1.0))
		return lerpf(2.20, 2.80, clampf((speed - jog_speed) / maxf(sprint_speed - jog_speed, 0.01), 0.0, 1.0))
	if _gait == "walk":
		return 1.36
	if _gait == "sprint":
		return 3.20
	return 2.39


func _physics_process(dt: float) -> void:
	if dt <= 0.0 or _released_to_ragdoll:
		return
	if local_input:
		_poll()
	_resize()
	var floor_before := is_on_floor()
	_coyote = maxf(dt, coyote_time) if floor_before else maxf(0, _coyote - dt)
	_landing = maxf(0, _landing - dt)
	_impact *= exp(-12 * dt)
	var launch := _coyote > 0 and _buffer > 0 and not crouched
	_buffer = maxf(0, _buffer - dt)
	if launch:
		velocity.y = sqrt(2.0 * maxf(0.0, gravity * jump_height))
		_coyote = 0
		_buffer = 0
		_landing = 0
		jumped.emit()
	elif not floor_before:
		velocity.y = maxf(-60, velocity.y - gravity * dt)
	else:
		velocity.y = 0
	var wish := Basis(Vector3.UP, _yaw) * Vector3(_wish.x, 0, _wish.y) * _speed()
	var brake := wish.length_squared() < _drive.length_squared() or wish.dot(_drive) < 0
	var curve := deceleration_curve if brake else acceleration_curve
	var ratio := clampf(_drive.length() / maxf(0.01, _speed()), 0, 1)
	var factor := (0.55 + 0.75 * ratio) if brake else (1.25 - 0.6 * ratio * ratio)
	if curve:
		factor = maxf(0.02, curve.sample_baked(ratio))
	var rate := deceleration if brake else acceleration
	_drive = _drive.move_toward(wish, rate * factor * dt * (1.0 if floor_before else air_control))
	var old_yaw := global_rotation.y
	var heading := old_yaw
	if first_person or face_view:
		heading = _yaw
	elif wish.length_squared() > 0.001:
		heading = atan2(-wish.x, -wish.z)
	global_rotation.y = heading if first_person else rotate_toward(old_yaw, heading, turn_rate * dt)
	var local := global_basis.inverse() * _drive
	var blend := Vector2(local.x, -local.z) / maxf(0.01, crouch_speed if crouched else sprint_speed)
	var next: StringName = &"idle"
	if launch or not floor_before:
		next = &"jump" if velocity.y > 0.01 else &"fall"
	elif crouched:
		next = &"crouch"
	elif _landing > 0:
		next = &"land"
	elif _drive.length_squared() > 0.0025:
		next = &"move"
	_set_state(next)
	var planar := _drive
	if _play:
		tree.set("parameters/move/blend_position", blend.limit_length())
		if _crouch_blend:
			tree.set("parameters/crouch/blend_position", blend.limit_length())
		# Match clip cadence to ground speed so planted feet do not skate.
		var authored := _authored_speed()
		var planar_speed := Vector2(_drive.x, _drive.z).length()
		var anim_dt := dt
		if state in [&"move", &"crouch"] and authored > 0.05 and planar_speed > 0.05:
			anim_dt = dt * clampf(planar_speed / authored, 0.2 if stride_match else 0.55, 1.85)
		tree.advance(anim_dt)
		if not stride_match and not tree.root_motion_track.is_empty() and floor_before and not launch:
			var basis := skeleton.global_basis if skeleton else global_basis
			var delta := basis.orthonormalized() * tree.get_root_motion_position()
			delta.y = 0
			if root_rotation:
				rotate_y(tree.get_root_motion_rotation().get_euler().y * root_weight)
			if delta.length_squared() > 1e-12 and state in [&"move", &"crouch"]:
				# A missing strafe clip may reuse a forward clip. Keep
				# its stride length while steering it along the input.
				if (
					_generated_tree
					and _drive.length_squared() > 0.001
					and delta.normalized().dot(_drive.normalized()) < 0.7
				):
					delta = _drive.normalized() * delta.length()
				planar = _drive.lerp((delta / maxf(anim_dt, 0.0001)).limit_length(sprint_speed * 1.6), root_weight)
	velocity.x = planar.x
	velocity.z = planar.z
	var down_speed := -velocity.y
	if floor_before and not launch and step_height > 0:
		_step(planar * dt)
	move_and_slide()
	if is_on_floor() and not floor_before and down_speed > 0.7:
		_impact = smoothstep(1.0, 10.0, down_speed)
		_landing = lerpf(0.28, 0.55, _impact)
		if stride_match and _drive.length() > 1.0:
			# Return to the run cycle quickly instead of sliding in a standing landing pose.
			_landing = minf(_landing, 0.10)
		_set_state(&"land")
		landed.emit(down_speed, _impact)
	_camera_tick(dt)
	if _pose:
		var yaw_speed := angle_difference(old_yaw, global_rotation.y) / dt
		var lean_limit := deg_to_rad(clampf(max_lean_degrees, 0.0, 7.0))
		_pose.bank = clampf(clampf(yaw_speed * planar.length() * 0.022, -1, 1) * lean_limit, -lean_limit, lean_limit)
		_pose.impact = _impact
		# Standing crouch keeps the animated feet. Holding the sprint stride
		# plants the feet apart and turns the anticipation into a lunge.
		_pose.hold_feet = not crouched
		var view := Basis.from_euler(Vector3(_pitch, _yaw, 0))
		var aim := global_position + Vector3.UP * _eye - view.z * 10
		if is_instance_valid(look_target):
			aim = look_target.global_position
		_pose.aim = aim
		_pose.gaze = head_weight
		_pose.stride = stride_match
		_pose.probe(self, sole_height, ground_mask, _ignore, dt)


# Test the entire capsule up, ahead and down. Only lift here. move_and_slide
# owns horizontal displacement, floor bookkeeping and platform velocity.
func _step(motion: Vector3) -> void:
	if motion.length_squared() < 1e-9:
		return
	var wall := KinematicCollision3D.new()
	if not test_move(global_transform, motion, wall) or wall.get_normal().y >= cos(floor_max_angle):
		return
	var lifted := global_transform
	var rise := Vector3.UP * (step_height + 0.015)
	if test_move(lifted, rise):
		return
	lifted.origin += rise
	var ahead := motion + motion.normalized() * 0.04
	if test_move(lifted, ahead):
		return
	lifted.origin += ahead
	var ground := KinematicCollision3D.new()
	if not test_move(lifted, -rise, ground) or ground.get_normal().y < cos(floor_max_angle):
		return
	var height := rise.y + ground.get_travel().y
	if height > 0.005 and height <= step_height + 0.002:
		global_position.y += height + 0.002


func _camera_tick(dt: float) -> void:
	var drop := _standing - _shape.height if _shape else (0.55 if crouched else 0.0)
	_eye = lerpf(_eye, eye_height - drop, 1.0 - exp(-15 * dt))
	if camera == null:
		return
	var pivot := global_position + Vector3.UP * (_eye - _impact * 0.12)
	var view := Basis.from_euler(Vector3(_pitch, _yaw, 0))
	var pos := pivot
	if not first_person:
		pos += view.z * boom_length
		if dt > 0:
			var ray := PhysicsRayQueryParameters3D.create(pivot, pos, collision_mask, _ignore)
			var hit := get_world_3d().direct_space_state.intersect_ray(ray)
			if not hit.is_empty():
				pos = hit.position + hit.normal * 0.12
	camera.global_transform = Transform3D(view, pos)


func _set_state(value: StringName) -> void:
	if state == value:
		return
	state = value
	if _play:
		_play.travel(value)
	state_changed.emit(value)


func _clip(key: String, fallback: String) -> AnimationNodeAnimation:
	var n := AnimationNodeAnimation.new()
	var clip := StringName(clips.get(key, key))
	n.animation = clip if player.has_animation(clip) else StringName(clips.get(fallback, fallback))
	return n


func _space(low: bool) -> AnimationNodeBlendSpace2D:
	var space := AnimationNodeBlendSpace2D.new()
	space.sync = true
	var base := "crouch" if low else "idle"
	var run := "crouch_move" if low else "move"
	if low and not player.has_animation(clips.get(run, run)):
		run = base
	space.add_blend_point(_clip(base, base), Vector2.ZERO, -1, &"center")
	for direction in ["left", "right", "back"]:
		var v: Vector2 = {"left": Vector2.LEFT, "right": Vector2.RIGHT, "back": Vector2.UP}[direction]
		space.add_blend_point(_clip(run if low else direction, run), v, -1, direction)
	if not low:
		var w := clampf(walk_speed / maxf(0.01, sprint_speed), 0.05, 0.8)
		var j := clampf(jog_speed / maxf(0.01, sprint_speed), w + 0.05, 0.95)
		space.add_blend_point(_clip("walk", run), Vector2(0, w), -1, &"walk")
		space.add_blend_point(_clip(run, run), Vector2(0, j), -1, &"jog")
	space.add_blend_point(_clip(run if low else "sprint", run), Vector2(0, 1), -1, &"forward")
	return space


func _setup_animation() -> void:
	var states := ["idle", "move", "jump", "fall", "land", "crouch"]
	if tree == null or tree.tree_root == null:
		if player == null:
			return
		for key in states:
			if not player.has_animation(clips.get(key, key)):
				push_warning("Missing clip for " + key + "; locomotion remains physics-driven")
				return
		if not tree:
			tree = AnimationTree.new()
			add_child(tree)
		tree.active = false
		tree.anim_player = tree.get_path_to(player)
		tree.root_node = tree.get_path_to(player.get_node(player.root_node))
		var machine := AnimationNodeStateMachine.new()
		for key in states:
			var node: AnimationRootNode
			if key in ["move", "crouch"]:
				node = _space(key == "crouch")
			else:
				node = _clip(key, key)
			machine.add_node(key, node, Vector2(220 * states.find(key), 80))
		for a in states:
			for b in states:
				if a != b:
					var transition := AnimationNodeStateMachineTransition.new()
					transition.xfade_time = 0.07 if b in ["jump", "land"] else 0.14
					machine.add_transition(a, b, transition)
		tree.tree_root = machine
		_generated_tree = true
	var graph := tree.tree_root as AnimationNodeStateMachine
	if not graph:
		push_warning("Expected AnimationNodeStateMachine at tree root")
		return
	for key in states:
		if not graph.has_node(key):
			push_warning("Missing animation state " + key)
			return
	if not graph.get_node("move") is AnimationNodeBlendSpace2D:
		push_warning("move requires AnimationNodeBlendSpace2D")
		return
	_crouch_blend = graph.get_node("crouch") is AnimationNodeBlendSpace2D
	if not root_track.is_empty():
		tree.root_motion_track = root_track
	tree.callback_mode_process = AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_MANUAL
	tree.active = true
	_play = tree.get("parameters/playback")
	_play.start(state)
	tree.advance(0.0)


# Physics queries run in the body tick. This modifier consumes the cached
# surfaces on the animated skeleton, before the physical bone simulator.
class PosePass:
	extends SkeletonModifier3D
	var legs: Array[Dictionary] = []
	var pelvis := -1
	var spine := -1
	var head := -1
	var bank := 0.0
	var hold_feet := true
	var impact := 0.0
	var aim := Vector3.ZERO
	var gaze := 0.0
	var _lean := 0.0
	var _drop := 0.0
	var _look := Quaternion.IDENTITY
	var _forward := Vector3.FORWARD
	var _up := Vector3.UP
	var _body_mode := -1
	var stride := false
	var _reach := 0.0

	func setup(s: Skeleton3D, names: Dictionary) -> void:
		pelvis = s.find_bone(names.get("Hips", "Hips"))
		spine = s.find_bone(names.get("Spine", "Spine"))
		head = s.find_bone(names.get("Head", "Head"))
		for side in ["Left", "Right"]:
			var a := s.find_bone(names.get(side + "UpperLeg", side + "UpperLeg"))
			var b := s.find_bone(names.get(side + "LowerLeg", side + "LowerLeg"))
			var c := s.find_bone(names.get(side + "Foot", side + "Foot"))
			if mini(a, mini(b, c)) >= 0:
				legs.append({"a": a, "b": b, "c": c, "dy": 0.0, "normal": Vector3.UP, "w": 0.0, "locked": false, "lock": Vector3.ZERO, "prev": Vector3.ZERO, "has_prev": false, "stance": false, "blocked": false, "offset": Vector3.ZERO})

	func probe(body: CharacterBody3D, sole: float, mask: int, ignore: Array[RID], dt: float) -> void:
		var s := get_skeleton()
		var mode := 0 if body.state in [&"idle", &"crouch"] else 1
		if _body_mode != -1 and mode != _body_mode:
			# Release the previous stride when stopping or starting again.
			for leg in legs:
				leg.locked = false
				leg.blocked = mode == 0 and (leg.offset as Vector3).length() > 0.02
		_body_mode = mode
		var inv := s.global_basis.inverse()
		_forward = (inv * -body.global_basis.z).normalized()
		_up = (inv * Vector3.UP).normalized()
		var response := 1.0 - exp(-22 * dt)
		var desired := 0.0
		for leg in legs:
			var ankle := s.to_global(s.get_bone_global_pose(leg.c).origin)
			var ray := PhysicsRayQueryParameters3D.create(
				ankle + Vector3.UP * 0.43, ankle - Vector3.UP * 0.66, mask, ignore
			)
			var hit := body.get_world_3d().direct_space_state.intersect_ray(ray)
			var weight := 0.0
			var dy := 0.0
			var n := _up
			if body.is_on_floor() and not hit.is_empty() and hit.normal.y >= cos(body.floor_max_angle):
				var lift := ankle.y - body.global_position.y - sole
				dy = clampf(hit.position.y + sole - ankle.y, -0.33, 0.34)
				weight = 1.0 - smoothstep(0.035, 0.21, lift)
				if dy > 0:
					weight = 1.0
				n = (inv * Vector3(hit.normal)).normalized()
			var relative := body.global_transform.affine_inverse() * ankle
			var forward_speed := 0.0
			var rise_speed := 0.0
			if leg.has_prev and dt > 0.0:
				var movement: Vector3 = relative - (leg.prev as Vector3)
				forward_speed = -movement.z / dt
				rise_speed = movement.y / dt
			leg.prev = relative
			leg.has_prev = true
			var moving: bool = body.state not in [&"idle", &"crouch"]
			var lift_now := ankle.y - body.global_position.y - sole
			leg.stance = (
				body.is_on_floor() and not hit.is_empty()
				and body.state not in [&"jump", &"fall", &"crouch"]
				and lift_now < (0.16 if leg.locked else 0.12)
			)
			if moving:
				leg.stance = leg.stance and forward_speed < 0.2 and (rise_speed < 0.65 or leg.locked)
			leg.w = lerpf(leg.w, weight, response)
			leg.dy = lerpf(leg.dy, dy, response)
			leg.normal = leg.normal.lerp(n, response).normalized()
			desired = minf(desired, leg.dy * leg.w)
		_drop = lerpf(_drop, clampf(desired - impact * 0.11, -0.26, 0), response)

	func _process_modification_with_delta(delta: float) -> void:
		var s := get_skeleton()
		if not s:
			return
		var alpha := 1.0 - exp(-12.0 * maxf(0, delta))
		var lean_limit := deg_to_rad(7.0)
		_lean = clampf(lerpf(_lean, bank, alpha), -lean_limit, lean_limit)
		var shift := _up * _drop / maxf(0.0001, (s.global_basis * _up).length())
		if pelvis >= 0:
			var hips := s.get_bone_global_pose(pelvis)
			hips.origin += shift
			s.set_bone_global_pose(pelvis, hips)
		else:
			shift = Vector3.ZERO
		# Lower the pelvis when a locked stance foot is further from the hip than
		# the leg can reach, so the planted foot stays put through late stance
		# instead of being dragged along once the lock exceeds its stretch limit.
		var reach_drop := 0.0
		if stride and hold_feet:
			var up_world := (s.global_basis * _up).normalized()
			for leg in legs:
				if not leg.locked or leg.w < 0.55:
					continue
				var hip_w := s.to_global(s.get_bone_global_pose(leg.a).origin)
				var knee_w := s.to_global(s.get_bone_global_pose(leg.b).origin)
				var ankle_w := s.to_global(s.get_bone_global_pose(leg.c).origin)
				var leg_len := hip_w.distance_to(knee_w) + knee_w.distance_to(ankle_w)
				var goal: Vector3 = leg.lock
				var rel := hip_w - goal
				var vert := rel.dot(up_world)
				var horiz := (rel - up_world * vert).length()
				var limit := leg_len * 0.985
				if horiz < limit and vert > 0.0:
					var want := vert - sqrt(limit * limit - horiz * horiz)
					reach_drop = maxf(reach_drop, want)
		if delta > 0.0:
			_reach = lerpf(_reach, clampf(reach_drop, 0.0, 0.24), 1.0 - exp(-14.0 * delta))
		shift += _up * (-_reach) / maxf(0.0001, (s.global_basis * _up).length())
		if pelvis >= 0 and _reach > 0.0001:
			var hips2 := s.get_bone_global_pose(pelvis)
			hips2.origin += _up * (-_reach) / maxf(0.0001, (s.global_basis * _up).length())
			s.set_bone_global_pose(pelvis, hips2)
		for leg in legs:
			if leg.w <= 0.001:
				leg.locked = false
				leg.blocked = false
				leg.offset = Vector3.ZERO
			if leg.w > 0.001:
				var ankle := s.get_bone_global_pose(leg.c)
				var dy: float = leg.dy / maxf(0.0001, (s.global_basis * _up).length())
				var target: Vector3 = ankle.origin + (_up * dy - shift) * leg.w
				var world_ankle := s.to_global(ankle.origin)
				# Hold only the stance phase. Old locks must not drag the feet
				# behind the body, which makes the whole character look tilted.
				var offset: Vector3 = leg.offset
				if not hold_feet:
					leg.locked = false
					leg.blocked = false
					offset = Vector3.ZERO
				else:
					var stance: bool = leg.stance
					if leg.locked:
						var difference: Vector3 = (leg.lock as Vector3) - world_ankle
						difference.y = 0.0
						if not stance or difference.length() > 0.15:
							leg.locked = false
							leg.blocked = stance
					if leg.blocked and not stance:
						leg.blocked = false
					if leg.blocked and offset.length() < 0.01 and _body_mode == 0:
						leg.blocked = false
					if not leg.locked and stance and not leg.blocked and leg.w > 0.55:
						leg.locked = true
						leg.lock = world_ankle + offset
					if leg.locked:
						offset = (leg.lock as Vector3) - world_ankle
						offset.y = 0.0
					else:
						offset *= exp(-16.0 * maxf(delta, 0.0))
				leg.offset = offset
				target += s.global_basis.inverse() * offset
				if stride:
					var swinging: bool = _body_mode == 1 and hold_feet and not bool(leg.stance)
					var swing: float = float(leg.get("swing", 0.0))
					swing = move_toward(swing, 1.0 if swinging else 0.0, maxf(delta, 0.0) / 0.06)
					leg["swing"] = swing
					if swing > 0.0:
						var scale := maxf(0.0001, (s.global_basis * _up).length())
						# Keep a swinging foot from scraping along the grass.
						var clearance := maxf(0.0, 0.10 + float(leg.dy)) / scale
						var free_target := ankle.origin - shift + _up * clearance + s.global_basis.inverse() * offset
						target = target.lerp(free_target, swing)
				var tilt := Quaternion.IDENTITY.slerp(Quaternion(_up, leg.normal), leg.w)
				_solve(s, leg.a, leg.b, leg.c, target, Basis(tilt) * ankle.basis)
		if spine >= 0:
			var back := s.get_bone_global_pose(spine)
			back.basis = Basis(-_forward, _lean) * back.basis
			s.set_bone_global_pose(spine, back)
		if head >= 0 and gaze > 0:
			var skull := s.get_bone_global_pose(head)
			var dir := (s.to_local(aim) - skull.origin).normalized()
			if dir.length_squared() < 0.9:
				return
			var right := _forward.cross(_up).normalized()
			var yaw := clampf(atan2(-dir.dot(right), dir.dot(_forward)), -1.23, 1.23)
			var pitch := clampf(asin(clampf(dir.dot(_up), -1, 1)), -0.75, 0.7)
			var target := Quaternion(_up, yaw) * Quaternion(right, pitch)
			_look = _look.slerp(Quaternion.IDENTITY.slerp(target, gaze), alpha)
			skull.basis = Basis(_look) * skull.basis
			s.set_bone_global_pose(head, skull)

	# Analytic two-link IK. Project the animated knee onto the bend plane,
	# falling back to character forward when the source leg is straight.
	func _solve(s: Skeleton3D, a: int, b: int, c: int, goal: Vector3, rotation_basis: Basis) -> void:
		var thigh := s.get_bone_global_pose(a)
		var knee := s.get_bone_global_pose(b)
		var foot := s.get_bone_global_pose(c)
		var ab := knee.origin - thigh.origin
		var bc := foot.origin - knee.origin
		var line := goal - thigh.origin
		var u := ab.length()
		var v := bc.length()
		if minf(u, minf(v, line.length())) < 0.0001:
			return
		var axis := line.normalized()
		var distance := clampf(line.length(), absf(u - v) + 0.00001, u + v - 0.00001)
		var x := (u * u - v * v + distance * distance) / (2 * distance)
		var pole := ab.slide(axis)
		if pole.length_squared() < 0.0001 or pole.dot(_forward) < 0:
			pole = _forward.slide(axis)
		if pole.length_squared() < 1e-8:
			pole = _up.slide(axis)
		var bend := axis * x + pole.normalized() * sqrt(maxf(0, u * u - x * x))
		thigh.basis = Basis(Quaternion(ab.normalized(), bend.normalized())) * thigh.basis
		s.set_bone_global_pose(a, thigh)
		knee = s.get_bone_global_pose(b)
		foot = s.get_bone_global_pose(c)
		var actual := (foot.origin - knee.origin).normalized()
		var need := (axis * distance - bend).normalized()
		knee.basis = Basis(Quaternion(actual, need)) * knee.basis
		s.set_bone_global_pose(b, knee)
		foot = s.get_bone_global_pose(c)
		foot.basis = rotation_basis
		s.set_bone_global_pose(c, foot)
