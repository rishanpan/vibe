class_name VibeHorrorCreature
extends CharacterBody3D

## Gaunt, unnaturally tall rigged horror creature ("The Hollow Stalker")
## with 20-bone procedural skeleton animation, subsurface wet skin,
## light-reactive recessed eye glints, wall/ceiling crawling, and senses.

signal player_spotted(player: Node3D)
signal noise_heard(world_pos: Vector3, loudness: float)
signal state_changed(old_state: int, new_state: int)
signal caught_player(player: Node3D)
signal footstep_landed(world_pos: Vector3, weight: float)

enum AnimState {
	IDLE_TWITCH,
	STALK_PEEK,
	WALK_STUTTER,
	SPRINT_ALL_FOURS,
	WALL_CRAWL,
	FROZEN_WATCHED,
	JUMPSCARE_LUNGE,
	RECOIL_RETREAT,
	FOG_LURK,
	FOG_PEEK_TREE,
	FOG_CROSSING,
	FOG_RETREAT,
	FOG_SPLIT_REVEAL,
	FOG_LOW_CRAWL,
	FOG_HUNCH_LUNGE,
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
@export var presence_mode: String = "standard" # "standard" | "hidden_in_fog"
@export var visibility_radius: float = 11.0
@export var eye_glint_intensity: float = 1.65
@export var silhouette_darkness: float = 0.16
@export var fog_retreat_speed: float = 4.6
@export var footstep_surface: String = "leaves"

var _eye_shader_mat: ShaderMaterial = null
var _skin_shader_mat: ShaderMaterial = null
var force_eye_glint: float = -1.0 # >= 0 overrides dynamic tapetum_glow for staging/cinematics
var _cur_eye_glow: float = 0.12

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
var _eye_mat: StandardMaterial3D = null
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
	apply_presence_style()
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


func _kit_file(rel: String) -> String:
	var candidates := [
		"res://vibe_kit/horror/" + rel,
		"res://" + rel,
		"/workspace/vibe-horror/sidecars/vibe_kit/horror/" + rel,
		"/workspace/vibe/sidecars/vibe_kit/horror/" + rel,
	]
	for c in candidates:
		var abs_p: String = ProjectSettings.globalize_path(c) if c.begins_with("res://") else c
		if FileAccess.file_exists(abs_p):
			return abs_p
	return ""


func _load_png(rel: String) -> Texture2D:
	var p := _kit_file(rel)
	if p.is_empty():
		return null
	var img := Image.load_from_file(p)
	if img == null or img.is_empty():
		return null
	img.generate_mipmaps()
	return ImageTexture.create_from_image(img)


func _enhance_materials() -> void:
	if not body_mesh or not body_mesh.mesh:
		return
	var mesh := body_mesh.mesh
	# Surface 0: matte, dry, dead skin via triplanar detail shader (no UV seams, works in Compatibility)
	if mesh.get_surface_count() > 0:
		var shader_path := _kit_file("shaders/dead_skin.gdshader")
		if not shader_path.is_empty():
			var sh := Shader.new()
			sh.code = FileAccess.get_file_as_string(shader_path)
			var sm := ShaderMaterial.new()
			sm.shader = sh
			var ta := _load_png("assets/skin_detail_albedo.png")
			var tn := _load_png("assets/skin_detail_normal.png")
			var tr := _load_png("assets/skin_detail_rough.png")
			if ta: sm.set_shader_parameter("detail_albedo", ta)
			if tn: sm.set_shader_parameter("detail_normal", tn)
			if tr: sm.set_shader_parameter("detail_rough", tr)
			_skin_shader_mat = sm
			body_mesh.set_surface_override_material(0, sm)
		else:
			var sm := StandardMaterial3D.new()
			sm.vertex_color_use_as_albedo = true
			sm.albedo_color = Color(0.62, 0.60, 0.58, 1.0)
			sm.roughness = 0.82
			sm.specular_mode = BaseMaterial3D.SPECULAR_SCHLICK_GGX
			body_mesh.set_surface_override_material(0, sm)

	# Surface 1: dull, milky dead eyes; only the faintest glint when lit
	if mesh.get_surface_count() > 1:
		var eye_shader := _kit_file("shaders/dead_eye.gdshader")
		if not eye_shader.is_empty():
			var esh := Shader.new()
			esh.code = FileAccess.get_file_as_string(eye_shader)
			var esm := ShaderMaterial.new()
			esm.shader = esh
			_eye_shader_mat = esm
			body_mesh.set_surface_override_material(1, esm)
		var em := StandardMaterial3D.new()
		em.albedo_color = Color(0.012, 0.010, 0.010, 1.0)
		em.metallic = 0.0
		em.roughness = 0.72
		em.emission_enabled = true
		em.emission = Color(0.05, 0.05, 0.05)
		em.emission_energy_multiplier = 0.0
		if not (body_mesh.get_surface_override_material(1) is ShaderMaterial):
			body_mesh.set_surface_override_material(1, em)
		_eye_mat = em

	# Surface 2: yellowed teeth
	if mesh.get_surface_count() > 2:
		var tm := StandardMaterial3D.new()
		tm.albedo_color = Color(0.50, 0.45, 0.34, 1.0)
		tm.roughness = 0.5
		body_mesh.set_surface_override_material(2, tm)

	# Surface 3: stringy dark hair
	if mesh.get_surface_count() > 3:
		var hm := StandardMaterial3D.new()
		hm.albedo_color = Color(0.035, 0.030, 0.028, 1.0)
		hm.roughness = 0.78
		hm.cull_mode = BaseMaterial3D.CULL_DISABLED
		body_mesh.set_surface_override_material(3, hm)

	# Surface 4: torn filthy cloth
	if mesh.get_surface_count() > 4:
		var cm := StandardMaterial3D.new()
		cm.albedo_color = Color(0.13, 0.12, 0.105, 1.0)
		cm.roughness = 0.94
		cm.cull_mode = BaseMaterial3D.CULL_DISABLED
		body_mesh.set_surface_override_material(4, cm)

	# Surface 5: black throat behind the screaming mouth
	if mesh.get_surface_count() > 5:
		var km := StandardMaterial3D.new()
		km.albedo_color = Color(0.006, 0.002, 0.002, 1.0)
		km.roughness = 1.0
		km.specular_mode = BaseMaterial3D.SPECULAR_DISABLED
		km.cull_mode = BaseMaterial3D.CULL_DISABLED
		body_mesh.set_surface_override_material(5, km)


func apply_presence_style() -> void:
	if presence_mode == "hidden_in_fog":
		# Tall, dark, ominous silhouette in dense mist; never stands cleanly lit
		if model_root:
			model_root.scale = Vector3(1.14, 1.18, 1.14)
		if _skin_shader_mat:
			var d := clampf(silhouette_darkness, 0.06, 0.55)
			_skin_shader_mat.set_shader_parameter("skin_tint", Color(d * 0.92, d * 0.95, d * 1.02, 1.0))
			_skin_shader_mat.set_shader_parameter("roughness_base", 0.92)
			_skin_shader_mat.set_shader_parameter("specular_level", 0.12)
			_skin_shader_mat.set_shader_parameter("sss_strength", 0.08)
			_skin_shader_mat.set_shader_parameter("rim_strength", 0.05)
		if _eye_shader_mat:
			_eye_shader_mat.set_shader_parameter("glint_color", Color(0.80, 0.89, 0.98, 1.0))
			_eye_shader_mat.set_shader_parameter("tapetum_glow", 0.12)
	else:
		if model_root:
			model_root.scale = Vector3.ONE
		if _skin_shader_mat:
			_skin_shader_mat.set_shader_parameter("skin_tint", Color(0.56, 0.535, 0.50, 1.0))
			_skin_shader_mat.set_shader_parameter("roughness_base", 0.80)
			_skin_shader_mat.set_shader_parameter("specular_level", 0.28)
			_skin_shader_mat.set_shader_parameter("sss_strength", 0.55)
			_skin_shader_mat.set_shader_parameter("rim_strength", 0.10)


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
	if _has_move_goal and anim_state in [AnimState.WALK_STUTTER, AnimState.SPRINT_ALL_FOURS, AnimState.RECOIL_RETREAT, AnimState.FOG_CROSSING, AnimState.FOG_RETREAT]:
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
			elif anim_state == AnimState.FOG_RETREAT:
				spd = fog_retreat_speed
			elif anim_state == AnimState.FOG_CROSSING:
				spd = walk_speed * 0.92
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

			# Heavy, irregular 3D-positional footsteps
			var step_rate := 1.8 if anim_state == AnimState.SPRINT_ALL_FOURS else (1.25 if anim_state == AnimState.FOG_RETREAT else 0.92)
			_step_timer -= delta * step_rate
			if _step_timer <= 0.0:
				# Irregular unsettling stride cadence in mist mode
				_step_timer = _rng.randf_range(0.52, 0.86) if presence_mode == "hidden_in_fog" else 0.58
				var wt := _rng.randf_range(0.85, 1.25)
				emit_signal("footstep_landed", global_position, wt)
				if presence_mode == "hidden_in_fog":
					VibeHorrorAudio.play_forest_footstep_3d(get_parent(), global_position, wt, footstep_surface)
				else:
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
	var exp_lit := get_flashlight_exposure()
	var target_glow := 0.08
	if force_eye_glint >= 0.0:
		target_glow = force_eye_glint
	elif presence_mode == "hidden_in_fog":
		# Faint eerie reflective pinpoints when the flashlight sweeps toward the creature in the fog
		if anim_state == AnimState.FOG_SPLIT_REVEAL:
			target_glow = 2.6 * eye_glint_intensity
		elif exp_lit > 0.02:
			target_glow = clampf(0.35 + exp_lit * 2.8 * eye_glint_intensity, 0.25, 4.5)
		elif anim_state in [AnimState.FOG_LURK, AnimState.FOG_PEEK_TREE]:
			target_glow = 0.55 * eye_glint_intensity
		else:
			target_glow = 0.10
	else:
		if anim_state == AnimState.JUMPSCARE_LUNGE:
			target_glow = 0.65
		elif exp_lit > 0.05:
			target_glow = clampf(exp_lit * 0.45, 0.0, 0.55)
		elif anim_state == AnimState.STALK_PEEK:
			target_glow = 0.18
	_cur_eye_glow = lerpf(_cur_eye_glow, target_glow, clampf(delta * 10.0, 0.0, 1.0))
	if _eye_shader_mat:
		_eye_shader_mat.set_shader_parameter("tapetum_glow", _cur_eye_glow)
	if _eye_mat:
		_eye_mat.emission_energy_multiplier = lerpf(_eye_mat.emission_energy_multiplier, clampf(target_glow * 0.45, 0.0, 1.5), clampf(delta * 10.0, 0.0, 1.0))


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


func _aim_bone_at(bone_name: String, child_name: String, target: Vector3) -> void:
	# Rotate bone so the direction to its child points at target (skeleton space).
	var ci: int = skeleton.find_bone(child_name)
	if ci < 0:
		return
	_aim_bone_dir(bone_name, skeleton.get_bone_rest(ci).origin.normalized(), target)


func _aim_bone_dir(bone_name: String, rest_dir: Vector3, target: Vector3) -> void:
	var bi: int = skeleton.find_bone(bone_name)
	if bi < 0:
		return
	var pi := skeleton.get_bone_parent(bi)
	var parent_basis := Basis.IDENTITY
	if pi >= 0:
		parent_basis = skeleton.get_bone_global_pose(pi).basis.orthonormalized()
	var origin := skeleton.get_bone_global_pose(bi).origin
	var desired := target - origin
	if desired.length() < 1e-5:
		return
	var desired_parent := (parent_basis.inverse() * desired.normalized()).normalized()
	var q := Quaternion(rest_dir, desired_parent)
	if absf(hand_roll) > 0.001:
		q = Quaternion(desired_parent, hand_roll) * q
	skeleton.set_bone_pose_rotation(bi, skeleton.get_bone_rest(bi).basis.get_rotation_quaternion() * q)
	skeleton.force_update_all_bone_transforms()


func _solve_two_bone(upper: String, fore: String, hand: String, target: Vector3, pole: Vector3) -> void:
	var ui := skeleton.find_bone(upper)
	var fi := skeleton.find_bone(fore)
	var hi := skeleton.find_bone(hand)
	if ui < 0 or fi < 0 or hi < 0:
		return
	var s := skeleton.get_bone_global_pose(ui).origin
	var e := skeleton.get_bone_global_pose(fi).origin
	var w := skeleton.get_bone_global_pose(hi).origin
	var l1 := s.distance_to(e)
	var l2 := e.distance_to(w)
	var to_t := target - s
	var d := clampf(to_t.length(), absf(l1 - l2) + 0.002, (l1 + l2) * 0.985)
	var dir := to_t.normalized()
	var a := (l1 * l1 - l2 * l2 + d * d) / (2.0 * d)
	var h := sqrt(maxf(l1 * l1 - a * a, 0.0))
	var pv := pole - s
	var bend := pv - dir * pv.dot(dir)
	if bend.length() < 1e-4:
		bend = Vector3.DOWN
	bend = bend.normalized()
	var elbow := s + dir * a + bend * h
	_aim_bone_at(upper, fore, elbow)
	_aim_bone_at(fore, hand, target)


func _reach_arms_to_camera() -> void:
	if not skeleton or not is_inside_tree():
		return
	var cam := get_viewport().get_camera_3d()
	if cam == null:
		return
	var inv := skeleton.global_transform.affine_inverse()
	var cb := cam.global_transform.basis
	# Hands come in from the lower corners of the frame, just in front of the lens
	# Wrists sit ~0.5m in front of the lens so the 0.27m fingers reach into the frame
	var tl := cam.global_position + cb.z * -0.52 + cb.x * -0.24 + cb.y * -0.14
	var tr := cam.global_position + cb.z * -0.52 + cb.x * 0.24 + cb.y * -0.14
	var head := skeleton.to_global(skeleton.get_bone_global_pose(skeleton.find_bone("Head")).origin)
	# Creature's left is +X in model space; decide which arm is on the camera's left
	var left_world := skeleton.to_global(skeleton.get_bone_global_pose(skeleton.find_bone("UpperArm_L")).origin)
	var right_world := skeleton.to_global(skeleton.get_bone_global_pose(skeleton.find_bone("UpperArm_R")).origin)
	var l_is_cam_left := (left_world - cam.global_position).dot(cb.x) < (right_world - cam.global_position).dot(cb.x)
	var tgt_l := inv * (tl if l_is_cam_left else tr)
	var tgt_r := inv * (tr if l_is_cam_left else tl)
	# Elbows drop down and out, so the forearms rise toward the lens
	var pole_l := inv * (left_world + cb.x * (-0.6 if l_is_cam_left else 0.6) + Vector3(0, -1.0, 0))
	var pole_r := inv * (right_world + cb.x * (0.6 if l_is_cam_left else -0.6) + Vector3(0, -1.0, 0))
	_solve_two_bone("UpperArm_L", "Forearm_L", "Hand_L", tgt_l, pole_l)
	_solve_two_bone("UpperArm_R", "Forearm_R", "Hand_R", tgt_r, pole_r)
	# Point the fingers (and claws) at the lens
	# Aim the fingers past the lens and up toward the middle of the frame, so the
	# claws are seen from the side instead of end-on and read as reaching hands.
	# Screen-right claw already reaches in. The screen-left claw was pointing
	# outward, so aim that hand further across the lens toward the face.
	# Keep the screen-right claw on its working aim. Turn the screen-left claw
	# inward so its fingers reach toward the lens instead of out of frame.
	var aim_l := inv * (cam.global_position + cb.z * 0.35 + cb.y * 0.30 + cb.x * (0.10 if l_is_cam_left else -0.10))
	var aim_r := inv * (cam.global_position + cb.z * 0.28 + cb.y * 0.26 + cb.x * (-0.32 if l_is_cam_left else 0.32))
	if l_is_cam_left:
		aim_l = inv * (cam.global_position + cb.z * 0.28 + cb.y * 0.26 + cb.x * 0.32)
		aim_r = inv * (cam.global_position + cb.z * 0.35 + cb.y * 0.30 + cb.x * -0.10)
	# Roll the screen-left hand so the open claws face the lens instead of the knuckles.
	# No extra roll on either hand: the -1.7 rad roll that used to be applied to the
	# screen-left hand twisted its wrist and tangled the claws. With the roll at 0
	# both palms face the lens and the four claws stay separated.
	hand_roll = 0.0
	_aim_bone_dir("Hand_L", Vector3(0.043, -0.204, 0.177).normalized(), aim_l)
	_aim_bone_dir("Hand_R", Vector3(-0.043, -0.204, 0.177).normalized(), aim_r)

var reach_to_camera: bool = true
var hand_roll: float = 0.0
## 0 = jaw shut, 1 = full pose opening. Used to animate the jaw opening during a lunge.
var jaw_scale: float = 1.0
## 0 = arms in the pose, 1 = arms fully reached to the camera. Lets the claws sweep in.
var reach_blend: float = 1.0
## 0..1 lurch progress for FOG_HUNCH_LUNGE (set by staged mist scenes).
var mist_lurch: float = 0.0

func _update_skeleton_pose(delta: float) -> void:
	if not skeleton:
		return

	# Reset model_root transform unless wall crawling
	if model_root and anim_state != AnimState.WALL_CRAWL:
		model_root.quaternion = model_root.quaternion.slerp(Quaternion.IDENTITY, clampf(delta * 8.0, 0.0, 1.0))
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
	# Keep the face readable in the idle reveal: the jitter tilts the head, but
	# never so far that the eyes and mouth roll away into shadow.
	var snap := _head_snap_cur
	if anim_state == AnimState.IDLE_TWITCH:
		snap = snap * Vector3(0.5, 0.5, 0.35)

	# Stuttered animation clock
	if anim_state == AnimState.FROZEN_WATCHED:
		# Micro-twitch only
		var micro := sin(_time * 41.0) * 1.8
		_set_bone_euler("Head", _head_snap_cur * 0.4 + Vector3(0.0, micro, micro * 1.4))
		_set_bone_euler("Jaw", Vector3(12.0 + absf(micro) * 2.0, 0.0, 0.0) * jaw_scale)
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
			_set_bone_euler("Hips", Vector3(2.0, sin(_time * 0.7) * 4.0, 0.0))
			_set_bone_euler("Spine", Vector3(4.0 + breath * 3.0, 0.0, sin(_time * 1.1) * 4.0))
			_set_bone_euler("Chest", Vector3(4.0 + breath * 2.5, 0.0, 0.0))
			_set_bone_euler("Neck", Vector3(0.0, 0.0, _head_snap_cur.z * 0.35))
			_set_bone_euler("Head", Vector3(-8.0, 0.0, 0.0) + snap * Vector3(0.2, 0.5, 0.7))
			_set_bone_euler("Jaw", Vector3(8.0 + absf(sin(_time * 6.5)) * 10.0, 0.0, 0.0) * jaw_scale)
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
			_set_bone_euler("Hips", Vector3(3.0, -s * 14.0, s * 10.0))
			_set_bone_euler("Spine", Vector3(3.0, s * 10.0, s * 22.0))
			_set_bone_euler("Chest", Vector3(3.0, s * 12.0, s * 18.0))
			_set_bone_euler("Neck", Vector3(0.0, s * 14.0, s * 10.0))
			_set_bone_euler("Head", Vector3(-8.0, -s * 10.0, s * 30.0 + sin(_time * 9.0) * 3.0))
			_set_bone_euler("Jaw", Vector3(16.0 + breath * 4.0, 0.0, 0.0) * jaw_scale)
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
			_set_bone_euler("Hips", Vector3(6.0, stride * 12.0, stride * 6.0))
			_set_bone_euler("Spine", Vector3(8.0, -stride * 10.0, sin(t * 0.9) * 8.0))
			_set_bone_euler("Chest", Vector3(6.0, -stride * 8.0, 0.0))
			_set_bone_euler("Neck", Vector3(0.0, 0.0, _head_snap_cur.z * 0.4))
			_set_bone_euler("Head", Vector3(-8.0, 0.0, 0.0) + snap * Vector3(0.2, 0.5, 0.7))
			_set_bone_euler("Jaw", Vector3(18.0 + absf(stride) * 10.0, 0.0, 0.0) * jaw_scale)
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
			_set_bone_euler("Neck", Vector3(0.0, 0.0, 0.0))
			_set_bone_euler("Head", Vector3(-12.0, sin(_time * 16.0) * 8.0, sin(_time * 11.0) * 16.0))
			_set_bone_euler("Jaw", Vector3(44.0 + absf(g) * 10.0, 0.0, 0.0) * jaw_scale)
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
					# Ceiling cling: body turned belly-up under the slab, head craned down toward the player
					model_root.basis = Basis.from_euler(Vector3(-PI * 0.5, 0.0, 0.0))
					model_root.position = Vector3(0.0, -0.30, 0.0)
				else:
					model_root.basis = Basis.from_euler(Vector3(-PI * 0.45, 0.0, 0.0))
					model_root.position = Vector3(0.0, 0.25, 0.0)
			var c := sin(t * 2.1)
			_set_bone_offset("Hips", Vector3(0.0, -0.10, 0.0))
			_set_bone_euler("Hips", Vector3(4.0, 0.0, c * 6.0))
			_set_bone_euler("Spine", Vector3(-6.0, c * 8.0, 0.0))
			_set_bone_euler("Neck", Vector3(0.0, 0.0, 0.0))
			_set_bone_euler("Head", Vector3(-14.0, sin(_time * 8.0) * 10.0, 18.0 + _head_snap_cur.z * 0.4))
			_set_bone_euler("Jaw", Vector3(32.0, 0.0, 0.0) * jaw_scale)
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
			_set_bone_euler("Neck", Vector3(0.0, vib * 3.0, vib2 * 4.0))
			_set_bone_euler("Head", Vector3(-6.0 + vib * 2.5, vib2 * 3.5, 3.0 + vib * 2.0))
			_set_bone_euler("Jaw", Vector3(58.0 + absf(vib) * 8.0, 0.0, 0.0) * jaw_scale)
			# Arms flared out & reaching forward toward camera
			# Arms come up beside the head and reach past the lens, claws spread
			_set_bone_euler("UpperArm_L", Vector3(-96.0 + vib * 4.0, 34.0, -14.0))
			_set_bone_euler("Forearm_L", Vector3(-58.0, 0.0, 22.0))
			_set_bone_euler("Hand_L", Vector3(34.0, 0.0, 0.0))
			_set_bone_euler("UpperArm_R", Vector3(-96.0 - vib * 4.0, -34.0, 14.0))
			_set_bone_euler("Forearm_R", Vector3(-58.0, 0.0, -22.0))
			_set_bone_euler("Hand_R", Vector3(22.0, 0.0, 0.0))
			_set_bone_euler("Thigh_L", Vector3(-22.0, 0.0, 6.0))
			_set_bone_euler("Shin_L", Vector3(32.0, 0.0, 0.0))
			_set_bone_euler("Thigh_R", Vector3(-16.0, 0.0, -6.0))
			_set_bone_euler("Shin_R", Vector3(26.0, 0.0, 0.0))

		AnimState.FOG_LURK:
			# Tall, wrong silhouette standing eerily still at the edge of the mist; head cocked, arms too long
			_set_bone_offset("Hips", Vector3(0.0, 0.04 + breath * 0.012, 0.0))
			_set_bone_euler("Hips", Vector3(3.0, sin(_time * 0.45) * 3.0, 2.0))
			_set_bone_euler("Spine", Vector3(7.0 + breath * 2.0, 0.0, -4.0))
			_set_bone_euler("Chest", Vector3(8.0, 0.0, -3.0))
			_set_bone_euler("Neck", Vector3(6.0, 0.0, 6.0))
			_set_bone_euler("Head", Vector3(-4.0, 0.0, 9.0 + sin(_time * 0.9) * 2.5))
			_set_bone_euler("Jaw", Vector3(14.0 + breath * 4.0, 0.0, 0.0) * jaw_scale)
			# Long distorted arms hanging unnaturally low and slightly forward
			_set_bone_euler("UpperArm_L", Vector3(14.0, 0.0, -18.0 + sin(_time * 1.1) * 2.0))
			_set_bone_euler("Forearm_L", Vector3(16.0, 0.0, 6.0))
			_set_bone_euler("Hand_L", Vector3(14.0, 0.0, 0.0))
			_set_bone_euler("UpperArm_R", Vector3(20.0, 0.0, 16.0 + cos(_time * 0.9) * 2.0))
			_set_bone_euler("Forearm_R", Vector3(22.0, 0.0, -8.0))
			_set_bone_euler("Hand_R", Vector3(18.0, 0.0, 0.0))
			_set_bone_euler("Thigh_L", Vector3(-4.0, 0.0, 2.0))
			_set_bone_euler("Shin_L", Vector3(8.0, 0.0, 0.0))
			_set_bone_euler("Thigh_R", Vector3(-6.0, 0.0, -2.0))
			_set_bone_euler("Shin_R", Vector3(10.0, 0.0, 0.0))

		AnimState.FOG_PEEK_TREE:
			# Body mostly concealed behind a tree trunk; one long clawed hand grips the bark while the head leans out
			var s := _peek_side
			_set_bone_offset("Hips", Vector3(-s * 0.16, -0.06, 0.0))
			_set_bone_euler("Hips", Vector3(4.0, -s * 18.0, s * 10.0))
			_set_bone_euler("Spine", Vector3(6.0, s * 12.0, s * 24.0))
			_set_bone_euler("Chest", Vector3(6.0, s * 14.0, s * 20.0))
			_set_bone_euler("Neck", Vector3(4.0, s * 12.0, s * 14.0))
			_set_bone_euler("Head", Vector3(-6.0, -s * 14.0, s * 26.0 + sin(_time * 1.4) * 3.0))
			_set_bone_euler("Jaw", Vector3(10.0, 0.0, 0.0) * jaw_scale)
			if s > 0.0:
				# Right arm reaches around trunk to grip bark
				_set_bone_euler("UpperArm_R", Vector3(62.0, -22.0, 28.0))
				_set_bone_euler("Forearm_R", Vector3(38.0, 0.0, -18.0))
				_set_bone_euler("Hand_R", Vector3(24.0, 0.0, -12.0))
				_set_bone_euler("UpperArm_L", Vector3(12.0, 0.0, -14.0))
				_set_bone_euler("Forearm_L", Vector3(18.0, 0.0, 6.0))
			else:
				_set_bone_euler("UpperArm_L", Vector3(62.0, 22.0, -28.0))
				_set_bone_euler("Forearm_L", Vector3(38.0, 0.0, 18.0))
				_set_bone_euler("Hand_L", Vector3(24.0, 0.0, 12.0))
				_set_bone_euler("UpperArm_R", Vector3(12.0, 0.0, 14.0))
				_set_bone_euler("Forearm_R", Vector3(18.0, 0.0, -6.0))
			_set_bone_euler("Thigh_L", Vector3(-12.0, 0.0, 4.0))
			_set_bone_euler("Shin_L", Vector3(18.0, 0.0, 0.0))
			_set_bone_euler("Thigh_R", Vector3(-14.0, 0.0, -4.0))
			_set_bone_euler("Shin_R", Vector3(20.0, 0.0, 0.0))

		AnimState.FOG_CROSSING:
			# Slow, lanky, slightly hunched predatory stride crossing between distant trees
			var sw := sin(t * 1.15)
			_set_bone_offset("Hips", Vector3(0.0, -0.08 + absf(sw) * 0.05, 0.0))
			_set_bone_euler("Hips", Vector3(12.0, sw * 9.0, sw * 4.0))
			_set_bone_euler("Spine", Vector3(16.0, -sw * 6.0, 0.0))
			_set_bone_euler("Chest", Vector3(14.0, -sw * 8.0, 0.0))
			_set_bone_euler("Neck", Vector3(-6.0, sw * 6.0, 8.0))
			_set_bone_euler("Head", Vector3(-14.0, -sw * 8.0, 12.0))
			_set_bone_euler("Jaw", Vector3(16.0, 0.0, 0.0) * jaw_scale)
			_set_bone_euler("UpperArm_L", Vector3(24.0 - sw * 28.0, 0.0, -14.0))
			_set_bone_euler("Forearm_L", Vector3(26.0, 0.0, 6.0))
			_set_bone_euler("UpperArm_R", Vector3(24.0 + sw * 28.0, 0.0, 14.0))
			_set_bone_euler("Forearm_R", Vector3(26.0, 0.0, -6.0))
			_set_bone_euler("Thigh_L", Vector3(sw * 32.0 - 8.0, 0.0, 2.0))
			_set_bone_euler("Shin_L", Vector3(maxf(0.0, -sw * 42.0) + 10.0, 0.0, 0.0))
			_set_bone_euler("Thigh_R", Vector3(-sw * 32.0 - 8.0, 0.0, -2.0))
			_set_bone_euler("Shin_R", Vector3(maxf(0.0, sw * 42.0) + 10.0, 0.0, 0.0))

		AnimState.FOG_RETREAT:
			# Recoils from the flashlight, hunched and turning away while glancing back over shoulder into the fog
			var sw := sin(t * 2.2)
			_set_bone_offset("Hips", Vector3(0.0, -0.18 + absf(sw) * 0.06, 0.0))
			_set_bone_euler("Hips", Vector3(24.0, sw * 10.0, 0.0))
			_set_bone_euler("Spine", Vector3(22.0, -14.0, 6.0))
			_set_bone_euler("Chest", Vector3(18.0, -18.0, 4.0))
			_set_bone_euler("Neck", Vector3(-8.0, -28.0, -8.0))
			_set_bone_euler("Head", Vector3(-12.0, -34.0, -14.0))
			_set_bone_euler("Jaw", Vector3(18.0, 0.0, 0.0) * jaw_scale)
			_set_bone_euler("UpperArm_L", Vector3(48.0 - sw * 24.0, 0.0, -24.0))
			_set_bone_euler("Forearm_L", Vector3(36.0, 0.0, 12.0))
			_set_bone_euler("UpperArm_R", Vector3(48.0 + sw * 24.0, 0.0, 24.0))
			_set_bone_euler("Forearm_R", Vector3(36.0, 0.0, -12.0))
			_set_bone_euler("Thigh_L", Vector3(sw * 38.0 - 16.0, 0.0, 3.0))
			_set_bone_euler("Shin_L", Vector3(maxf(0.0, -sw * 52.0) + 18.0, 0.0, 0.0))
			_set_bone_euler("Thigh_R", Vector3(-sw * 38.0 - 16.0, 0.0, -3.0))
			_set_bone_euler("Shin_R", Vector3(maxf(0.0, sw * 52.0) + 18.0, 0.0, 0.0))

		AnimState.FOG_LOW_CRAWL:
			# Down on all fours, belly near the ground, head lifted just enough for the eyes to catch the beam
			_set_bone_offset("Hips", Vector3(0.0, -0.62, 0.0))
			_set_bone_euler("Hips", Vector3(72.0, 0.0, 0.0))
			_set_bone_euler("Spine", Vector3(-14.0, 0.0, 0.0))
			_set_bone_euler("Chest", Vector3(-16.0, 0.0, 0.0))
			_set_bone_euler("Neck", Vector3(-34.0, 0.0, 6.0))
			_set_bone_euler("Head", Vector3(-30.0, 0.0, 10.0 + sin(_time * 1.3) * 2.0))
			_set_bone_euler("Jaw", Vector3(12.0, 0.0, 0.0) * jaw_scale)
			_set_bone_euler("UpperArm_L", Vector3(-62.0, 0.0, -22.0))
			_set_bone_euler("Forearm_L", Vector3(-18.0, 0.0, 6.0))
			_set_bone_euler("UpperArm_R", Vector3(-62.0, 0.0, 22.0))
			_set_bone_euler("Forearm_R", Vector3(-18.0, 0.0, -6.0))
			_set_bone_euler("Thigh_L", Vector3(-78.0, 0.0, 14.0))
			_set_bone_euler("Shin_L", Vector3(96.0, 0.0, 0.0))
			_set_bone_euler("Thigh_R", Vector3(-78.0, 0.0, -14.0))
			_set_bone_euler("Shin_R", Vector3(96.0, 0.0, 0.0))

		AnimState.FOG_HUNCH_LUNGE:
			# Final glimpse: tall hunched figure, neck craned forward, head rolled to a wrong angle,
			# both arms hanging far too long. mist_lurch (0..1) drives one heavy step toward the camera.
			var L := clampf(mist_lurch, 0.0, 1.0)
			var sway := sin(_time * 1.7) * 1.5
			_set_bone_offset("Hips", Vector3(0.0, -0.10 - 0.06 * L, 0.0))
			_set_bone_euler("Hips", Vector3(10.0 + 8.0 * L, 4.0, 0.0))
			_set_bone_euler("Spine", Vector3(20.0 + 10.0 * L, -6.0, 5.0))
			_set_bone_euler("Chest", Vector3(18.0 + 8.0 * L, -4.0, 4.0))
			_set_bone_euler("Neck", Vector3(-26.0 - 8.0 * L, 10.0, 14.0))
			_set_bone_euler("Head", Vector3(-18.0, 16.0, 46.0 + sway))
			_set_bone_euler("Jaw", Vector3(26.0 + 10.0 * L, 0.0, 0.0) * jaw_scale)
			_set_bone_euler("UpperArm_L", Vector3(6.0 + 22.0 * L, 0.0, -9.0))
			_set_bone_euler("Forearm_L", Vector3(8.0, 0.0, 3.0))
			_set_bone_euler("Hand_L", Vector3(10.0 + sin(_time * 5.0) * 4.0, 0.0, 0.0))
			_set_bone_euler("UpperArm_R", Vector3(4.0 + 26.0 * L, 0.0, 9.0))
			_set_bone_euler("Forearm_R", Vector3(10.0, 0.0, -3.0))
			_set_bone_euler("Hand_R", Vector3(12.0 + cos(_time * 4.3) * 4.0, 0.0, 0.0))
			_set_bone_euler("Thigh_L", Vector3(-10.0 + 34.0 * L, 0.0, 3.0))
			_set_bone_euler("Shin_L", Vector3(16.0 + 10.0 * L, 0.0, 0.0))
			_set_bone_euler("Thigh_R", Vector3(-8.0 - 12.0 * L, 0.0, -3.0))
			_set_bone_euler("Shin_R", Vector3(14.0 + 18.0 * L, 0.0, 0.0))

		AnimState.FOG_SPLIT_REVEAL:
			# Split-second partial lunge out of shadow: hunched forward, one long claw slashing out of the mist
			_set_bone_offset("Hips", Vector3(0.0, -0.14, 0.0))
			_set_bone_euler("Hips", Vector3(18.0, -8.0, 0.0))
			_set_bone_euler("Spine", Vector3(22.0, 6.0, -4.0))
			_set_bone_euler("Chest", Vector3(18.0, 8.0, -4.0))
			_set_bone_euler("Neck", Vector3(-10.0, 0.0, 4.0))
			_set_bone_euler("Head", Vector3(-10.0, 0.0, 5.0))
			_set_bone_euler("Jaw", Vector3(38.0, 0.0, 0.0) * jaw_scale)
			_set_bone_euler("UpperArm_R", Vector3(95.0, -18.0, 18.0))
			_set_bone_euler("Forearm_R", Vector3(18.0, 0.0, -8.0))
			_set_bone_euler("Hand_R", Vector3(24.0, 0.0, 0.0))
			_set_bone_euler("UpperArm_L", Vector3(44.0, 14.0, -28.0))
			_set_bone_euler("Forearm_L", Vector3(34.0, 0.0, 10.0))
			_set_bone_euler("Thigh_L", Vector3(-22.0, 0.0, 4.0))
			_set_bone_euler("Shin_L", Vector3(26.0, 0.0, 0.0))
			_set_bone_euler("Thigh_R", Vector3(-14.0, 0.0, -4.0))
			_set_bone_euler("Shin_R", Vector3(20.0, 0.0, 0.0))


	if anim_state == AnimState.JUMPSCARE_LUNGE and reach_to_camera:
		if reach_blend >= 0.999:
			_reach_arms_to_camera()
		elif reach_blend > 0.001:
			var arm_names := ["UpperArm_L", "Forearm_L", "Hand_L", "UpperArm_R", "Forearm_R", "Hand_R"]
			var before: Array[Quaternion] = []
			for an in arm_names:
				before.append(skeleton.get_bone_pose_rotation(skeleton.find_bone(an)))
			_reach_arms_to_camera()
			for k in arm_names.size():
				var bi := skeleton.find_bone(arm_names[k])
				skeleton.set_bone_pose_rotation(bi, before[k].slerp(skeleton.get_bone_pose_rotation(bi), reach_blend))
			skeleton.force_update_all_bone_transforms()

