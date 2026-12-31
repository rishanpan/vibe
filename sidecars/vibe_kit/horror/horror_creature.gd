class_name VibeHorrorCreature
extends CharacterBody3D

## Gaunt, unnaturally tall rigged horror creature ("The Hollow Stalker")
## with 20-bone procedural skeleton animation, subsurface wet skin,
## light-reactive recessed eye glints, wall/ceiling crawling, and senses.

signal player_spotted(player: Node3D)
signal noise_heard(world_pos: Vector3, loudness: float)
signal state_changed(old_state: int, new_state: int)
signal caught_player(player: Node3D)

enum AnimState {
	IDLE_TWITCH,
	STALK_PEEK,
	WALK_STUTTER,
	SPRINT_ALL_FOURS,
	WALL_CRAWL,
	FROZEN_WATCHED,
	JUMPSCARE_LUNGE,
	RECOIL_RETREAT,
}

@export var model_path: String = ""
@export var walk_speed: float = 2.4
@export var sprint_speed: float = 6.2
@export var crawl_speed: float = 3.4
@export var sight_range: float = 20.0
@export var sight_fov_deg: float = 95.0
@export var hearing_range: float = 22.0
@export var freeze_when_watched: bool = false
@export var stutter_movement: bool = true
@export var catch_distance: float = 1.65

var anim_state: AnimState = AnimState.IDLE_TWITCH
var target_player: Node3D = null
var target_camera: Camera3D = null
var target_flashlight: SpotLight3D = null

var skeleton: Skeleton3D = null
var body_mesh: MeshInstance3D = null
var model_root: Node3D = null

var _bones: Dictionary = {}
var _rest_rot: Dictionary = {}
var _rest_pos: Dictionary = {}
var _eye_mat: BaseMaterial3D = null
var _skin_mat: BaseMaterial3D = null

var _time: float = 0.0
var _anim_phase: float = 0.0
var _stutter_hold: float = 0.0
var _head_snap_timer: float = 0.8
var _head_snap_target: Vector3 = Vector3.ZERO
var _head_snap_cur: Vector3 = Vector3.ZERO
var _step_timer: float = 0.0
var _peek_side: float = 1.0 # +1 right, -1 left
var _wall_normal: Vector3 = Vector3.UP
var _rng := RandomNumberGenerator.new()

var _move_goal: Vector3 = Vector3.ZERO
var _has_move_goal: bool = false
var _nav_agent: NavigationAgent3D = null
var _audio_breathing: AudioStreamPlayer3D = null
var _audio_clicking: AudioStreamPlayer3D = null


func _ready() -> void:
	_rng.randomize()
	add_to_group("vibe_horror_entities")

	# Collision capsule for CharacterBody3D
	if not has_node("CollisionShape3D"):
		var cs := CollisionShape3D.new()
		cs.name = "CollisionShape3D"
		var cap := CapsuleShape3D.new()
		cap.radius = 0.36
		cap.height = 2.25
		cs.shape = cap
		cs.position = Vector3(0.0, 1.125, 0.0)
		add_child(cs)

	# Optional NavigationAgent3D (works seamlessly with or without baked NavMesh)
	_nav_agent = NavigationAgent3D.new()
	_nav_agent.name = "NavAgent"
	_nav_agent.path_desired_distance = 0.65
	_nav_agent.target_desired_distance = 0.85
	add_child(_nav_agent)

	_load_creature_model()
	_setup_proximity_audio()


func _resolve_glb_path() -> String:
	var candidates: Array[String] = []
	if not model_path.is_empty():
		candidates.append(model_path)
	candidates.append_array([
		"res://vibe_kit/horror/assets/stalker_creature.glb",
		"res://horror/assets/stalker_creature.glb",
		"/workspace/vibe-horror/sidecars/vibe_kit/horror/assets/stalker_creature.glb",
		"/workspace/vibe/sidecars/vibe_kit/horror/assets/stalker_creature.glb",
	])
	for c in candidates:
		var abs_p: String = ProjectSettings.globalize_path(c) if c.begins_with("res://") else c
		if FileAccess.file_exists(abs_p):
			return abs_p
	return ""


func _load_creature_model() -> void:
	var abs_p := _resolve_glb_path()
	if abs_p.is_empty():
		push_warning("VibeHorrorCreature: stalker_creature.glb not found!")
		return
	var doc := GLTFDocument.new()
	var state := GLTFState.new()
	var err := doc.append_from_file(abs_p, state)
	if err != OK:
		push_warning("VibeHorrorCreature: failed to load GLB (%d): %s" % [err, abs_p])
		return
	var scene := doc.generate_scene(state)
	if not scene:
		return
	model_root = Node3D.new()
	model_root.name = "CreatureModelRoot"
	model_root.add_child(scene)
	add_child(model_root)

	_find_rig_nodes(scene)
	_enhance_materials()
	_cache_bones()


func _find_rig_nodes(n: Node) -> void:
	if n is Skeleton3D:
		skeleton = n
	elif n is MeshInstance3D:
		body_mesh = n
		n.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
		# Prevent frustum culling from clipping stretched limbs or wall poses
		n.extra_cull_margin = 2.0
	for c in n.get_children():
		_find_rig_nodes(c)


func _enhance_materials() -> void:
	if not body_mesh or not body_mesh.mesh:
		return
	var mesh := body_mesh.mesh
	# Surface 0: Pale/dark wet skin with subsurface scattering & clearcoat wetness
	if mesh.get_surface_count() > 0:
		var m0 := mesh.surface_get_material(0)
		var sm := StandardMaterial3D.new()
		if m0 is StandardMaterial3D:
			sm = m0.duplicate()
		sm.vertex_color_use_as_albedo = true
		sm.albedo_color = Color(0.72, 0.70, 0.66, 1.0)
		sm.metallic = 0.0
		sm.roughness = 0.72
		sm.clearcoat_enabled = true
		sm.clearcoat = 0.08
		sm.clearcoat_roughness = 0.55
		if RenderingServer.get_current_rendering_method() == "forward_plus":
			sm.subsurf_scatter_enabled = true
			sm.subsurf_scatter_strength = 0.38
		sm.rim_enabled = true
		sm.rim = 0.22
		sm.rim_tint = 0.35
		body_mesh.set_surface_override_material(0, sm)
		_skin_mat = sm

	# Surface 1: Recessed eye glints (dim in pitch dark, catchlight when illuminated)
	if mesh.get_surface_count() > 1:
		var em := StandardMaterial3D.new()
		em.albedo_color = Color(0.05, 0.05, 0.06, 1.0)
		em.metallic = 0.15
		em.roughness = 0.04
		em.clearcoat_enabled = true
		em.clearcoat = 1.0
		em.clearcoat_roughness = 0.02
		em.emission_enabled = true
		em.emission = Color(0.76, 0.82, 0.88)
		em.emission_energy_multiplier = 0.08
		body_mesh.set_surface_override_material(1, em)
		_eye_mat = em


func _cache_bones() -> void:
	if not skeleton:
		return
	var names := [
		"Hips", "Spine", "Chest", "Neck", "Head", "Jaw",
		"Shoulder_L", "UpperArm_L", "Forearm_L", "Hand_L",
		"Shoulder_R", "UpperArm_R", "Forearm_R", "Hand_R",
		"Thigh_L", "Shin_L", "Foot_L",
		"Thigh_R", "Shin_R", "Foot_R",
	]
	for bn in names:
		var idx := skeleton.find_bone(bn)
		if idx >= 0:
			_bones[bn] = idx
			_rest_rot[bn] = skeleton.get_bone_rest(idx).basis.get_rotation_quaternion()
			_rest_pos[bn] = skeleton.get_bone_rest(idx).origin


func _setup_proximity_audio() -> void:
	_audio_breathing = VibeHorrorAudio.attach_creature_breathing(self)
	_audio_clicking = VibeHorrorAudio.attach_creature_clicking(self)


func _load_audio_cls():
	var paths := [
		"res://vibe_kit/horror/horror_audio.gd",
		"res://horror/horror_audio.gd",
	]
	for p in paths:
		if ResourceLoader.exists(p):
			return load(p)
	return null


func set_anim_state(new_state: AnimState) -> void:
	if anim_state == new_state:
		return
	var old := anim_state
	anim_state = new_state
	emit_signal("state_changed", old, new_state)


func set_peek_side(side: float) -> void:
	_peek_side = 1.0 if side >= 0.0 else -1.0


func set_wall_surface(normal: Vector3, world_point: Vector3) -> void:
	_wall_normal = normal.normalized()
	global_position = world_point
	set_anim_state(AnimState.WALL_CRAWL)


func clear_wall_surface() -> void:
	_wall_normal = Vector3.UP
	if model_root:
		model_root.basis = Basis.IDENTITY
		model_root.position = Vector3.ZERO


func set_move_goal(world_pos: Vector3) -> void:
	_move_goal = world_pos
	_has_move_goal = true
	if _nav_agent:
		_nav_agent.target_position = world_pos


func clear_move_goal() -> void:
	_has_move_goal = false
	velocity = Vector3.ZERO


func hear_noise(world_pos: Vector3, loudness: float = 1.0) -> bool:
	var dist := global_position.distance_to(world_pos)
	if dist <= hearing_range * clampf(loudness, 0.25, 2.0):
		emit_signal("noise_heard", world_pos, loudness)
		return true
	return false


func get_head_world_position() -> Vector3:
	if skeleton and _bones.has("Head"):
		return skeleton.global_transform * skeleton.get_bone_global_pose(_bones["Head"]).origin
	return global_position + Vector3(0.0, 2.15, 0.0)


func is_player_hidden() -> bool:
	return target_player != null and bool(target_player.get_meta("vibe_hidden", false))


func can_see_player() -> bool:
	if not target_player or not is_instance_valid(target_player) or is_player_hidden():
		return false
	var eye_pos := get_head_world_position()
	var player_eye := target_player.global_position + Vector3(0.0, 1.55, 0.0)
	var to_p := player_eye - eye_pos
	var dist := to_p.length()
	if dist > sight_range:
		return false
	var fwd := global_transform.basis.z.normalized() # GLB faces +Z
	var angle := rad_to_deg(fwd.angle_to(to_p.normalized()))
	if angle > sight_fov_deg * 0.5:
		return false
	return _has_clear_los(eye_pos, player_eye)


func is_watched_by_player(fov_deg: float = 55.0) -> bool:
	if not target_camera or not is_instance_valid(target_camera):
		return false
	var cam_pos := target_camera.global_position
	var cam_fwd := -target_camera.global_transform.basis.z.normalized()
	var head_pos := get_head_world_position()
	var to_c := head_pos - cam_pos
	var dist := to_c.length()
	if dist > 26.0:
		return false
	var angle := rad_to_deg(cam_fwd.angle_to(to_c.normalized()))
	if angle > fov_deg * 0.5:
		return false
	return _has_clear_los(cam_pos, head_pos)


func get_flashlight_exposure() -> float:
	if not target_flashlight or not is_instance_valid(target_flashlight) or not target_flashlight.visible:
		return 0.0
	var fl_pos := target_flashlight.global_position
	var fl_fwd := -target_flashlight.global_transform.basis.z.normalized()
	var head_pos := get_head_world_position()
	var to_c := head_pos - fl_pos
	var dist := to_c.length()
	if dist > target_flashlight.spot_range:
		return 0.0
	var angle := rad_to_deg(fl_fwd.angle_to(to_c.normalized()))
	if angle > target_flashlight.spot_angle * 1.15:
		return 0.0
	if not _has_clear_los(fl_pos, head_pos):
		return 0.0
	var angular := clampf(1.0 - angle / maxf(target_flashlight.spot_angle, 1.0), 0.0, 1.0)
	var dist_f := clampf(1.0 - dist / maxf(target_flashlight.spot_range, 1.0), 0.0, 1.0)
	return clampf(angular * (0.4 + 0.6 * dist_f) * (target_flashlight.light_energy / 3.5), 0.0, 1.5)


func _has_clear_los(from_pos: Vector3, to_pos: Vector3) -> bool:
	var space := get_world_3d().direct_space_state
	if not space:
		return true
	var q := PhysicsRayQueryParameters3D.create(from_pos, to_pos)
	var exclude: Array[RID] = [get_rid()]
	if target_player is CollisionObject3D:
		exclude.append(target_player.get_rid())
	q.exclude = exclude
	var hit := space.intersect_ray(q)
	return hit.is_empty()


func face_toward(world_pos: Vector3, turn_speed: float = 8.0, delta: float = 0.016) -> void:
	var dir := world_pos - global_position
	dir.y = 0.0
	if dir.length_squared() < 0.0001:
		return
	# Model faces +Z in local space
	var target_yaw := atan2(dir.x, dir.z)
	rotation.y = lerp_angle(rotation.y, target_yaw, clampf(delta * turn_speed, 0.0, 1.0))


func _physics_process(delta: float) -> void:
	_time += delta

	# Optional Weeping-Angel freeze when watched
	var watched := is_watched_by_player(50.0)
	if freeze_when_watched and watched and anim_state != AnimState.JUMPSCARE_LUNGE:
		set_anim_state(AnimState.FROZEN_WATCHED)
		velocity = Vector3.ZERO
		_update_eye_glint(delta)
		_update_skeleton_pose(delta)
		return

	# Movement along goal when active
	if _has_move_goal and anim_state in [AnimState.WALK_STUTTER, AnimState.SPRINT_ALL_FOURS, AnimState.RECOIL_RETREAT]:
		var next_pt := _move_goal
		if _nav_agent and not _nav_agent.is_navigation_finished():
			var np := _nav_agent.get_next_path_position()
			if np.distance_to(global_position) > 0.05:
				next_pt = np
		var diff := next_pt - global_position
		diff.y = 0.0
		if diff.length() < 0.55:
			_has_move_goal = false
			velocity = Vector3.ZERO
		else:
			var spd := walk_speed
			if anim_state == AnimState.SPRINT_ALL_FOURS:
				spd = sprint_speed
			elif anim_state == AnimState.RECOIL_RETREAT:
				spd = sprint_speed * 0.92
			elif stutter_movement:
				# Stop-motion lurching stutter cadence
				var pulse := sin(_time * 7.5)
				spd *= (0.18 if pulse < -0.55 else 1.28)
			var dir := diff.normalized()
			velocity.x = dir.x * spd
			velocity.z = dir.z * spd
			if not is_on_floor():
				velocity.y -= 9.8 * delta
			else:
				velocity.y = 0.0
			face_toward(global_position + dir, 9.0, delta)
			move_and_slide()

			# Wet footsteps
			_step_timer -= delta * (1.8 if anim_state == AnimState.SPRINT_ALL_FOURS else 1.0)
			if _step_timer <= 0.0:
				_step_timer = 0.58
				VibeHorrorAudio.play_wet_step_3d(get_parent(), global_position, -5.0)
	elif anim_state == AnimState.WALL_CRAWL:
		# Crawl along surface
		pass
	else:
		velocity = Vector3.ZERO

	# Catch check during active chase/lunge
	if target_player and is_instance_valid(target_player) and not is_player_hidden():
		if anim_state in [AnimState.SPRINT_ALL_FOURS, AnimState.JUMPSCARE_LUNGE]:
			var d := global_position.distance_to(target_player.global_position)
			if d <= catch_distance and anim_state == AnimState.SPRINT_ALL_FOURS:
				emit_signal("caught_player", target_player)

	_update_eye_glint(delta)
	_update_skeleton_pose(delta)


func _update_eye_glint(delta: float) -> void:
	if not _eye_mat:
		return
	var exp_lit := get_flashlight_exposure()
	var target_e := 0.04 # Nearly invisible in darkness
	if anim_state == AnimState.JUMPSCARE_LUNGE:
		target_e = 1.65
	elif exp_lit > 0.05:
		# Tapetum-lucidum-style cold pale glint ONLY when illuminated
		target_e = clampf(0.15 + exp_lit * 1.45, 0.15, 1.55)
	elif anim_state == AnimState.STALK_PEEK:
		target_e = 0.22 # Faintest wet catchlight in doorway shadow
	_eye_mat.emission_energy_multiplier = lerpf(_eye_mat.emission_energy_multiplier, target_e, clampf(delta * 10.0, 0.0, 1.0))


func _set_bone_euler(bone_name: String, euler_deg: Vector3) -> void:
	if not skeleton or not _bones.has(bone_name):
		return
	var idx: int = _bones[bone_name]
	var q := Quaternion.from_euler(Vector3(deg_to_rad(euler_deg.x), deg_to_rad(euler_deg.y), deg_to_rad(euler_deg.z)))
	skeleton.set_bone_pose_rotation(idx, _rest_rot[bone_name] * q)


func _set_bone_offset(bone_name: String, offset: Vector3) -> void:
	if not skeleton or not _bones.has(bone_name):
		return
	var idx: int = _bones[bone_name]
	skeleton.set_bone_pose_position(idx, _rest_pos[bone_name] + offset)


func _update_skeleton_pose(delta: float) -> void:
	if not skeleton:
		return

	# Reset model_root transform unless wall crawling
	if model_root and anim_state != AnimState.WALL_CRAWL:
		model_root.basis = model_root.basis.slerp(Basis.IDENTITY, clampf(delta * 8.0, 0.0, 1.0))
		model_root.position = model_root.position.lerp(Vector3.ZERO, clampf(delta * 8.0, 0.0, 1.0))

	# Spasmodic head-tilt jitter timer
	_head_snap_timer -= delta
	if _head_snap_timer <= 0.0:
		_head_snap_timer = _rng.randf_range(0.18, 1.15)
		if _rng.randf() < 0.65:
			_head_snap_target = Vector3(
				_rng.randf_range(-14.0, 18.0),
				_rng.randf_range(-20.0, 20.0),
				_rng.randf_range(-52.0, 52.0)
			)
		else:
			_head_snap_target = Vector3(6.0, 0.0, _rng.randf_range(-18.0, 18.0))
	_head_snap_cur = _head_snap_cur.lerp(_head_snap_target, clampf(delta * 18.0, 0.0, 1.0))

	# Stuttered animation clock
	if anim_state == AnimState.FROZEN_WATCHED:
		# Micro-twitch only
		var micro := sin(_time * 41.0) * 1.8
		_set_bone_euler("Head", _head_snap_cur * 0.4 + Vector3(0.0, micro, micro * 1.4))
		_set_bone_euler("Jaw", Vector3(12.0 + absf(micro) * 2.0, 0.0, 0.0))
		return

	if stutter_movement and anim_state == AnimState.WALK_STUTTER:
		_stutter_hold -= delta
		if _stutter_hold <= 0.0:
			_stutter_hold = _rng.randf_range(0.06, 0.14)
			_anim_phase += delta * 5.2
	else:
		_anim_phase += delta * 3.8

	var t := _anim_phase
	var breath := sin(_time * 2.1)

	match anim_state:
		AnimState.IDLE_TWITCH:
			_set_bone_offset("Hips", Vector3(0.0, -0.05 + breath * 0.015, 0.0))
			_set_bone_euler("Hips", Vector3(6.0, sin(_time * 0.7) * 4.0, 0.0))
			_set_bone_euler("Spine", Vector3(14.0 + breath * 3.0, 0.0, sin(_time * 1.1) * 4.0))
			_set_bone_euler("Chest", Vector3(16.0 + breath * 2.5, 0.0, 0.0))
			_set_bone_euler("Neck", Vector3(12.0, 0.0, _head_snap_cur.z * 0.35))
			_set_bone_euler("Head", _head_snap_cur)
			_set_bone_euler("Jaw", Vector3(8.0 + absf(sin(_time * 6.5)) * 10.0, 0.0, 0.0))
			# Long arms hanging forward, twitching asymmetrically
			var tw_l := sin(_time * 13.0) * 3.5
			var tw_r := cos(_time * 17.0) * 4.0
			_set_bone_euler("UpperArm_L", Vector3(18.0 + tw_l, 0.0, -14.0))
			_set_bone_euler("Forearm_L", Vector3(22.0, 0.0, 8.0))
			_set_bone_euler("Hand_L", Vector3(18.0 + tw_l * 2.0, 0.0, 0.0))
			_set_bone_euler("UpperArm_R", Vector3(24.0 + tw_r, 0.0, 16.0))
			_set_bone_euler("Forearm_R", Vector3(28.0, 0.0, -10.0))
			_set_bone_euler("Hand_R", Vector3(22.0 + tw_r * 2.0, 0.0, 0.0))
			_set_bone_euler("Thigh_L", Vector3(-6.0, 0.0, 3.0))
			_set_bone_euler("Shin_L", Vector3(10.0, 0.0, 0.0))
			_set_bone_euler("Thigh_R", Vector3(-8.0, 0.0, -3.0))
			_set_bone_euler("Shin_R", Vector3(12.0, 0.0, 0.0))

		AnimState.STALK_PEEK:
			# Leans upper body, neck and claw hand out from behind a doorframe/corner
			var s := _peek_side
			_set_bone_offset("Hips", Vector3(0.0, -0.14, 0.0))
			_set_bone_euler("Hips", Vector3(8.0, -s * 14.0, s * 10.0))
			_set_bone_euler("Spine", Vector3(14.0, s * 10.0, s * 22.0))
			_set_bone_euler("Chest", Vector3(16.0, s * 12.0, s * 18.0))
			_set_bone_euler("Neck", Vector3(8.0, s * 14.0, s * 16.0))
			_set_bone_euler("Head", Vector3(6.0, -s * 10.0, s * 28.0 + sin(_time * 9.0) * 3.0))
			_set_bone_euler("Jaw", Vector3(16.0 + breath * 4.0, 0.0, 0.0))
			# One hand gripping the doorframe edge
			_set_bone_euler("UpperArm_L", Vector3(-52.0 if s > 0 else 18.0, 0.0, -28.0 if s > 0 else -10.0))
			_set_bone_euler("Forearm_L", Vector3(-35.0 if s > 0 else 25.0, 0.0, 0.0))
			_set_bone_euler("UpperArm_R", Vector3(-52.0 if s < 0 else 18.0, 0.0, 28.0 if s < 0 else 10.0))
			_set_bone_euler("Forearm_R", Vector3(-35.0 if s < 0 else 25.0, 0.0, 0.0))
			_set_bone_euler("Thigh_L", Vector3(-18.0, 0.0, 4.0))
			_set_bone_euler("Shin_L", Vector3(28.0, 0.0, 0.0))
			_set_bone_euler("Thigh_R", Vector3(-14.0, 0.0, -4.0))
			_set_bone_euler("Shin_R", Vector3(24.0, 0.0, 0.0))

		AnimState.WALK_STUTTER, AnimState.RECOIL_RETREAT:
			var stride := sin(t * 1.65)
			var opp := -stride
			_set_bone_offset("Hips", Vector3(0.0, -0.10 + absf(stride) * 0.05, 0.0))
			_set_bone_euler("Hips", Vector3(12.0, stride * 12.0, stride * 6.0))
			_set_bone_euler("Spine", Vector3(22.0, -stride * 10.0, sin(t * 0.9) * 8.0))
			_set_bone_euler("Chest", Vector3(20.0, -stride * 8.0, 0.0))
			_set_bone_euler("Neck", Vector3(10.0, 0.0, _head_snap_cur.z * 0.4))
			_set_bone_euler("Head", _head_snap_cur)
			_set_bone_euler("Jaw", Vector3(18.0 + absf(stride) * 10.0, 0.0, 0.0))
			_set_bone_euler("Thigh_L", Vector3(stride * 34.0 - 10.0, 0.0, 3.0))
			_set_bone_euler("Shin_L", Vector3(maxf(0.0, -stride * 42.0) + 12.0, 0.0, 0.0))
			_set_bone_euler("Thigh_R", Vector3(opp * 34.0 - 10.0, 0.0, -3.0))
			_set_bone_euler("Shin_R", Vector3(maxf(0.0, -opp * 42.0) + 12.0, 0.0, 0.0))
			_set_bone_euler("UpperArm_L", Vector3(opp * 28.0 + 24.0, 0.0, -16.0))
			_set_bone_euler("Forearm_L", Vector3(32.0 + opp * 14.0, 0.0, 0.0))
			_set_bone_euler("UpperArm_R", Vector3(stride * 28.0 + 24.0, 0.0, 16.0))
			_set_bone_euler("Forearm_R", Vector3(32.0 + stride * 14.0, 0.0, 0.0))

		AnimState.SPRINT_ALL_FOURS:
			# Terrifying quadrupedal spider-like gallop
			var g := sin(t * 3.4)
			var g2 := cos(t * 3.4)
			_set_bone_offset("Hips", Vector3(0.0, -0.78 + absf(g) * 0.09, 0.0))
			_set_bone_euler("Hips", Vector3(72.0 + g * 8.0, 0.0, g2 * 6.0))
			_set_bone_euler("Spine", Vector3(14.0 - g * 10.0, 0.0, 0.0))
			_set_bone_euler("Chest", Vector3(-12.0, 0.0, 0.0))
			_set_bone_euler("Neck", Vector3(-48.0, 0.0, 0.0))
			_set_bone_euler("Head", Vector3(-28.0, sin(_time * 16.0) * 8.0, sin(_time * 11.0) * 16.0))
			_set_bone_euler("Jaw", Vector3(44.0 + absf(g) * 10.0, 0.0, 0.0))
			# Arms reaching far forward like front legs
			_set_bone_euler("UpperArm_L", Vector3(-88.0 + g * 38.0, 0.0, -18.0))
			_set_bone_euler("Forearm_L", Vector3(-25.0 + maxf(0.0, -g * 30.0), 0.0, 0.0))
			_set_bone_euler("UpperArm_R", Vector3(-88.0 - g * 38.0, 0.0, 18.0))
			_set_bone_euler("Forearm_R", Vector3(-25.0 + maxf(0.0, g * 30.0), 0.0, 0.0))
			# Legs driving behind
			_set_bone_euler("Thigh_L", Vector3(-65.0 - g * 35.0, 0.0, 8.0))
			_set_bone_euler("Shin_L", Vector3(75.0 + g * 25.0, 0.0, 0.0))
			_set_bone_euler("Thigh_R", Vector3(-65.0 + g * 35.0, 0.0, -8.0))
			_set_bone_euler("Shin_R", Vector3(75.0 - g * 25.0, 0.0, 0.0))

		AnimState.WALL_CRAWL:
			# Clinging upside-down on ceiling or splayed on a wall
			if model_root:
				if _wall_normal.y < -0.5:
					# Ceiling cling: back pressed against ceiling underside, limbs & head hanging below rafters
					model_root.basis = Basis.from_euler(Vector3(PI * 0.52, 0.0, 0.0))
					model_root.position = Vector3(0.0, -0.32, 0.0)
				else:
					model_root.basis = Basis.from_euler(Vector3(-PI * 0.45, 0.0, 0.0))
					model_root.position = Vector3(0.0, 0.25, 0.0)
			var c := sin(t * 2.1)
			_set_bone_offset("Hips", Vector3(0.0, -0.55, 0.0))
			_set_bone_euler("Hips", Vector3(55.0, 0.0, c * 8.0))
			_set_bone_euler("Spine", Vector3(12.0, c * 10.0, 0.0))
			_set_bone_euler("Neck", Vector3(-42.0, 0.0, 0.0))
			_set_bone_euler("Head", Vector3(-35.0, sin(_time * 8.0) * 14.0, _head_snap_cur.z * 0.6))
			_set_bone_euler("Jaw", Vector3(32.0, 0.0, 0.0))
			_set_bone_euler("UpperArm_L", Vector3(-75.0 + c * 32.0, 0.0, -42.0))
			_set_bone_euler("Forearm_L", Vector3(-35.0, 0.0, 18.0))
			_set_bone_euler("UpperArm_R", Vector3(-75.0 - c * 32.0, 0.0, 42.0))
			_set_bone_euler("Forearm_R", Vector3(-35.0, 0.0, -18.0))
			_set_bone_euler("Thigh_L", Vector3(-55.0 - c * 28.0, 0.0, 26.0))
			_set_bone_euler("Shin_L", Vector3(72.0, 0.0, 0.0))
			_set_bone_euler("Thigh_R", Vector3(-55.0 + c * 28.0, 0.0, -26.0))
			_set_bone_euler("Shin_R", Vector3(72.0, 0.0, 0.0))

		AnimState.JUMPSCARE_LUNGE:
			# Full terrifying eye-level reveal: face & sunken glinting eyes dead center, jaw unhinged, claws framing lens!
			var vib := sin(_time * 48.0)
			var vib2 := cos(_time * 37.0)
			_set_bone_offset("Hips", Vector3(0.0, -0.44, 0.05))
			_set_bone_euler("Hips", Vector3(4.0, vib * 2.0, 0.0))
			_set_bone_euler("Spine", Vector3(6.0, 0.0, vib2 * 2.0))
			_set_bone_euler("Chest", Vector3(4.0, 0.0, 0.0))
			_set_bone_euler("Neck", Vector3(-10.0, vib * 3.0, vib2 * 4.0))
			_set_bone_euler("Head", Vector3(-10.0 + vib * 2.5, vib2 * 3.5, vib * 8.0))
			_set_bone_euler("Jaw", Vector3(58.0 + absf(vib) * 8.0, 0.0, 0.0))
			# Arms flared out & reaching forward toward camera
			_set_bone_euler("UpperArm_L", Vector3(-72.0 + vib * 4.0, 26.0, -32.0))
			_set_bone_euler("Forearm_L", Vector3(-24.0, 0.0, 16.0))
			_set_bone_euler("Hand_L", Vector3(22.0, 0.0, 0.0))
			_set_bone_euler("UpperArm_R", Vector3(-72.0 - vib * 4.0, -26.0, 32.0))
			_set_bone_euler("Forearm_R", Vector3(-24.0, 0.0, -16.0))
			_set_bone_euler("Hand_R", Vector3(22.0, 0.0, 0.0))
			_set_bone_euler("Thigh_L", Vector3(-22.0, 0.0, 6.0))
			_set_bone_euler("Shin_L", Vector3(32.0, 0.0, 0.0))
			_set_bone_euler("Thigh_R", Vector3(-16.0, 0.0, -6.0))
			_set_bone_euler("Shin_R", Vector3(26.0, 0.0, 0.0))
