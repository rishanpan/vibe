class_name VibeScareDirector
extends Node

## AI Scare Director for Vibe Horror Kit.
## Manages player tension, pacing curve (CALM -> BUILD_UP -> PEAK -> RELIEF),
## covert stalking (doorways, corners, ceiling perches, peripheral shadows),
## fake-outs (footsteps behind, door creaks, whispers, light flickers),
## and cooldown-gated jumpscares.
##
## Core design invariant: the creature NEVER idles out in the open in the player's
## flashlight. When illuminated during stalking, it recoils/darts behind cover;
## full frontal reveals happen ONLY during a jumpscare or close-range ambush.

signal tension_changed(tension: float)
signal phase_changed(phase_name: String)
signal stalk_started(cover_kind: String, world_pos: Vector3)
signal fakeout_triggered(kind: String)
signal jumpscare_triggered(world_pos: Vector3)
signal player_caught()
signal mist_behavior_changed(behavior_name: String)
signal silence_cue_started(duration: float)

enum Phase {
	CALM,
	BUILD_UP,
	PEAK,
	RELIEF,
}

enum MistBehavior {
	CIRCLE_OUTSIDE,
	APPROACH_UNSEEN,
	FREEZE_OBSERVED,
	RETREAT_LIT,
	PRE_MOVE_SILENCE,
	RARE_LUNGE,
}

@export var aggression: float = 0.72
@export var jumpscare_cooldown: float = 22.0
@export var fakeout_cooldown: float = 9.0
@export var relief_duration: float = 12.0
@export var presence_radius: float = 16.0
@export var retreat_on_flashlight: bool = true
@export var presence_mode: String = "standard" # "standard" | "hidden_in_fog"
@export var visibility_range: float = 11.5
@export var min_keepout_distance: float = 6.5

var mist_behavior: MistBehavior = MistBehavior.CIRCLE_OUTSIDE
var _wind_player: AudioStreamPlayer = null
var _silence_timer: float = 0.0
var _circle_angle: float = 0.8
var _circle_dir: float = 1.0
var _mist_step_timer: float = 1.1
var _twig_timer: float = 5.5

var phase: Phase = Phase.CALM
var tension: float = 0.12
var time_since_last_scare: float = 15.0

var player: Node3D = null
var camera: Camera3D = null
var flashlight: SpotLight3D = null
var creature: VibeHorrorCreature = null
var presence_fx: VibeHorrorPresenceFX = null

# Cover/lurking anchors: Array of { "pos": Vector3, "kind": "doorway"|"corner"|"ceiling"|"shadow", "normal": Vector3, "peek_side": float }
var cover_points: Array[Dictionary] = []

var _jumpscare_cd_timer: float = 0.0
var _fakeout_cd_timer: float = 0.0
var _phase_timer: float = 0.0
var _heartbeat_timer: float = 0.0
var _jumpscare_active_timer: float = 0.0
var _drone_player: AudioStreamPlayer = null
var _rng := RandomNumberGenerator.new()


func _ready() -> void:
	_rng.randomize()
	_drone_player = VibeHorrorAudio.create_sub_drone_player(self)


func _load_audio_cls():
	for p in ["res://vibe_kit/horror/horror_audio.gd", "res://horror/horror_audio.gd"]:
		if ResourceLoader.exists(p):
			return load(p)
	return null


func bind_actors(
	p_player: Node3D,
	p_camera: Camera3D,
	p_flashlight: SpotLight3D,
	p_creature: VibeHorrorCreature,
	p_fx: VibeHorrorPresenceFX = null
) -> void:
	player = p_player
	camera = p_camera
	flashlight = p_flashlight
	creature = p_creature
	presence_fx = p_fx
	if creature:
		creature.target_player = player
		creature.target_camera = camera
		creature.target_flashlight = flashlight
		if not creature.caught_player.is_connected(_on_creature_caught_player):
			creature.caught_player.connect(_on_creature_caught_player)
	if presence_fx:
		presence_fx.bind_rig(camera, flashlight)


func register_cover_point(pos: Vector3, kind: String = "corner", normal: Vector3 = Vector3.UP, peek_side: float = 1.0) -> void:
	cover_points.append({
		"pos": pos,
		"kind": kind,
		"normal": normal.normalized(),
		"peek_side": peek_side,
	})


func configure(cfg: Dictionary) -> void:
	if cfg.has("aggression"):
		aggression = clampf(float(cfg["aggression"]), 0.1, 1.0)
	if cfg.has("jumpscare_cooldown"):
		jumpscare_cooldown = maxf(4.0, float(cfg["jumpscare_cooldown"]))
	if cfg.has("fakeout_cooldown"):
		fakeout_cooldown = maxf(2.0, float(cfg["fakeout_cooldown"]))
	if cfg.has("relief_duration"):
		relief_duration = maxf(3.0, float(cfg["relief_duration"]))
	if cfg.has("presence_radius"):
		presence_radius = maxf(5.0, float(cfg["presence_radius"]))
	if cfg.has("retreat_on_flashlight"):
		retreat_on_flashlight = bool(cfg["retreat_on_flashlight"])
	if cfg.has("presence"):
		presence_mode = String(cfg["presence"])
	if cfg.has("visibility_range"):
		visibility_range = clampf(float(cfg["visibility_range"]), 6.0, 24.0)
	if cfg.has("min_keepout_distance"):
		min_keepout_distance = clampf(float(cfg["min_keepout_distance"]), 3.5, 14.0)
	if presence_mode == "hidden_in_fog":
		if _wind_player == null and is_inside_tree():
			_wind_player = VibeHorrorAudio.create_forest_wind_player(self)
		if creature and is_instance_valid(creature):
			creature.presence_mode = "hidden_in_fog"
			creature.visibility_radius = visibility_range
			creature.apply_presence_style()
	if cfg.has("freeze_when_watched") and creature:
		creature.freeze_when_watched = bool(cfg["freeze_when_watched"])


func report_player_noise(world_pos: Vector3, loudness: float = 1.0) -> void:
	tension = clampf(tension + 0.08 * loudness, 0.0, 1.0)
	if creature:
		creature.hear_noise(world_pos, loudness)


func _on_creature_caught_player(_p: Node3D) -> void:
	emit_signal("player_caught")


func get_phase_name() -> String:
	match phase:
		Phase.CALM: return "CALM"
		Phase.BUILD_UP: return "BUILD_UP"
		Phase.PEAK: return "PEAK"
		Phase.RELIEF: return "RELIEF"
	return "CALM"


func _set_phase(new_phase: Phase) -> void:
	if phase == new_phase:
		return
	phase = new_phase
	_phase_timer = 0.0
	emit_signal("phase_changed", get_phase_name())


func _process(delta: float) -> void:
	if not player or not creature or not is_instance_valid(player) or not is_instance_valid(creature):
		return

	_phase_timer += delta
	time_since_last_scare += delta
	_jumpscare_cd_timer = maxf(0.0, _jumpscare_cd_timer - delta)
	_fakeout_cd_timer = maxf(0.0, _fakeout_cd_timer - delta)

	if _jumpscare_active_timer > 0.0:
		_jumpscare_active_timer -= delta
		if _jumpscare_active_timer <= 0.0:
			_enter_relief_after_scare()
		return

	var dist := player.global_position.distance_to(creature.global_position)
	var prox := clampf(1.0 - dist / presence_radius, 0.0, 1.0)
	var dark_bonus := 0.06 if (flashlight == null or not flashlight.visible) else 0.0
	var hidden := bool(player.get_meta("vibe_hidden", false))

	# Update tension meter
	var rate := 0.0
	match phase:
		Phase.CALM:
			rate = (0.025 + prox * 0.04 + dark_bonus) * aggression
		Phase.BUILD_UP:
			rate = (0.045 + prox * 0.10 + dark_bonus) * aggression
		Phase.PEAK:
			rate = (0.08 + prox * 0.14) * aggression
		Phase.RELIEF:
			rate = -0.10
	if hidden:
		rate -= 0.04
	tension = clampf(tension + rate * delta, 0.0, 1.0)
	emit_signal("tension_changed", tension)

	# Presence FX & sub-bass drone + heartbeat
	var dread := clampf(maxf(prox * 0.95, tension * 0.75), 0.0, 1.0)
	if presence_fx:
		presence_fx.dread_level = dread
		presence_fx.hiding_blend = lerpf(presence_fx.hiding_blend, 1.0 if hidden else 0.0, clampf(delta * 8.0, 0.0, 1.0))

	if _drone_player and is_instance_valid(_drone_player):
		_drone_player.volume_db = lerpf(-26.0, -4.0, dread)

	if dread > 0.28:
		_heartbeat_timer -= delta
		if _heartbeat_timer <= 0.0:
			_heartbeat_timer = lerpf(1.05, 0.40, dread)
			VibeHorrorAudio.play_heartbeat(self, dread)

	# Pre-move dead silence ducking (pure mist-horror tension cue)
	if _silence_timer > 0.0:
		_silence_timer -= delta
		if _drone_player and is_instance_valid(_drone_player):
			_drone_player.volume_db = lerpf(_drone_player.volume_db, -42.0, clampf(delta * 8.0, 0.0, 1.0))
		if _wind_player and is_instance_valid(_wind_player):
			_wind_player.volume_db = lerpf(_wind_player.volume_db, -40.0, clampf(delta * 8.0, 0.0, 1.0))
	elif _wind_player and is_instance_valid(_wind_player):
		_wind_player.volume_db = lerpf(_wind_player.volume_db, lerpf(-13.0, -19.0, dread), clampf(delta * 3.0, 0.0, 1.0))

	if presence_mode == "hidden_in_fog":
		_process_mist_stalking(delta, dist, dread, hidden)
		return

	# CORE INVARIANT: never idle out in the open in the player's flashlight during CALM / BUILD_UP!
	if retreat_on_flashlight and phase in [Phase.CALM, Phase.BUILD_UP]:
		var fl_lit := creature.get_flashlight_exposure()
		if fl_lit > 0.22 and creature.anim_state != VibeHorrorCreature.AnimState.RECOIL_RETREAT:
			_retreat_to_cover()

	# Pacing state machine
	match phase:
		Phase.CALM:
			if tension >= 0.30 or _phase_timer > 9.0:
				_set_phase(Phase.BUILD_UP)
				trigger_stalk()
		Phase.BUILD_UP:
			if _fakeout_cd_timer <= 0.0 and tension >= 0.42:
				var kinds := ["footsteps_behind", "door_creak", "whisper", "light_flicker"]
				trigger_fakeout(kinds[_rng.randi() % kinds.size()])
			if tension >= 0.78 and _jumpscare_cd_timer <= 0.0 and not hidden:
				_set_phase(Phase.PEAK)
		Phase.PEAK:
			if _jumpscare_cd_timer <= 0.0 and not hidden and dist < 10.0:
				trigger_jumpscare()
			elif _phase_timer > 8.0:
				_enter_relief_after_scare()
		Phase.RELIEF:
			if _phase_timer >= relief_duration:
				_set_phase(Phase.CALM)


func _pick_cover_point(prefer_near_player: bool = true) -> Dictionary:
	if cover_points.is_empty():
		# Fallback: offset behind/beside player in peripheral shadow
		var back := player.global_transform.basis.z.normalized()
		var side := player.global_transform.basis.x.normalized() * (_rng.randf_range(-1.0, 1.0))
		return {
			"pos": player.global_position + back * 8.5 + side * 3.5,
			"kind": "shadow",
			"normal": Vector3.UP,
			"peek_side": 1.0,
		}
	var best: Dictionary = cover_points[0]
	var best_score := -9999.0
	var cam_fwd := -camera.global_transform.basis.z.normalized() if camera else -player.global_transform.basis.z.normalized()
	for cp in cover_points:
		var pos: Vector3 = cp["pos"]
		var d := pos.distance_to(player.global_position)
		var to_cp := (pos - player.global_position).normalized()
		var dot := cam_fwd.dot(to_cp)
		var score := 0.0
		if prefer_near_player:
			# Ideal stalking distance: 5.5m..14m, peripheral or doorways/ceilings
			score -= absf(d - 8.5) * 0.6
			# Prefer peripheral / behind / doorway peek over dead-center open corridor
			if dot > 0.85 and cp["kind"] == "shadow":
				score -= 4.0
			if cp["kind"] in ["doorway", "corner", "ceiling"]:
				score += 2.2
		else:
			# Retreat: far and out of view
			score += d * 0.8 - dot * 6.0
		score += _rng.randf_range(-0.8, 0.8)
		if score > best_score:
			best_score = score
			best = cp
	return best


func _retreat_to_cover() -> void:
	if not creature:
		return
	var cp := _pick_cover_point(false)
	creature.clear_wall_surface()
	creature.set_anim_state(VibeHorrorCreature.AnimState.RECOIL_RETREAT)
	creature.set_move_goal(cp["pos"])


func trigger_stalk(cover_kind_filter: String = "") -> Dictionary:
	## Positions the creature in a covert lurking anchor (doorway peek, corner,
	## ceiling perch, or peripheral shadow) — never idling in the open center.
	if not creature or not player:
		return {}
	var chosen: Dictionary = {}
	if not cover_kind_filter.is_empty():
		for cp in cover_points:
			if cp["kind"] == cover_kind_filter:
				chosen = cp
				break
	if chosen.is_empty():
		chosen = _pick_cover_point(true)

	var pos: Vector3 = chosen["pos"]
	var kind: String = chosen["kind"]
	creature.clear_move_goal()
	if kind == "ceiling":
		creature.set_wall_surface(chosen.get("normal", Vector3.DOWN), pos)
	else:
		creature.clear_wall_surface()
		creature.global_position = pos
		creature.face_toward(player.global_position, 100.0, 1.0)
		creature.set_peek_side(float(chosen.get("peek_side", 1.0)))
		if kind in ["doorway", "corner"]:
			creature.set_anim_state(VibeHorrorCreature.AnimState.STALK_PEEK)
		else:
			creature.set_anim_state(VibeHorrorCreature.AnimState.IDLE_TWITCH)

	emit_signal("stalk_started", kind, pos)
	return chosen


func trigger_fakeout(kind: String = "footsteps_behind") -> String:
	## Triggers a non-lethal tension spike: footsteps right behind the player,
	## distant door creak, breathy whisper, or flashlight electromagnetic flicker.
	_fakeout_cd_timer = fakeout_cooldown
	tension = clampf(tension + 0.14, 0.0, 1.0)
	var cam_pos := camera.global_position if camera else player.global_position + Vector3(0.0, 1.6, 0.0)
	var cam_fwd := -camera.global_transform.basis.z.normalized() if camera else -player.global_transform.basis.z.normalized()

	match kind:
		"footsteps_behind":
			VibeHorrorAudio.play_wet_step_3d(self, cam_pos - cam_fwd * 2.2, -1.5)
		"door_creak":
			var side := camera.global_transform.basis.x.normalized() if camera else Vector3.RIGHT
			VibeHorrorAudio.play_fakeout_door_creak(self, cam_pos + side * 6.0 + cam_fwd * 4.0)
		"whisper":
			var side := camera.global_transform.basis.x.normalized() if camera else Vector3.RIGHT
			VibeHorrorAudio.play_fakeout_whisper(self, cam_pos - cam_fwd * 1.1 + side * 0.9)
		"light_flicker":
			if presence_fx:
				presence_fx.trigger_flashlight_flicker(1.6)
		_:
			if presence_fx:
				presence_fx.trigger_flashlight_flicker(1.2)

	emit_signal("fakeout_triggered", kind)
	return kind


func trigger_jumpscare(force: bool = false) -> bool:
	## Executes a full frontal jumpscare reveal with cooldown protection:
	## snaps creature into close lunge range right in front of the camera,
	## unhinges jaw & reaches claws, fires stinger audio + camera shake + FOV punch + chromatic/blur.
	if not creature or not player:
		return false
	if not force and _jumpscare_cd_timer > 0.0:
		return false

	_jumpscare_cd_timer = jumpscare_cooldown
	time_since_last_scare = 0.0
	_jumpscare_active_timer = 1.65
	_set_phase(Phase.PEAK)

	var cam_pos := camera.global_position if camera else player.global_position + Vector3(0.0, 1.6, 0.0)
	var cam_fwd := -camera.global_transform.basis.z.normalized() if camera else -player.global_transform.basis.z.normalized()
	var flat_fwd := Vector3(cam_fwd.x, 0.0, cam_fwd.z).normalized()
	if flat_fwd.length_squared() < 0.01:
		flat_fwd = Vector3(0.0, 0.0, -1.0)

	# Place creature close (1.35m in front of camera) so its hunched torso, unhinged jaw & long claws fill the frame
	var lunge_pos := Vector3(cam_pos.x, player.global_position.y, cam_pos.z) + flat_fwd * 0.8
	creature.clear_wall_surface()
	creature.clear_move_goal()
	creature.global_position = lunge_pos
	creature.face_toward(cam_pos, 100.0, 1.0)
	creature.set_anim_state(VibeHorrorCreature.AnimState.JUMPSCARE_LUNGE)

	VibeHorrorAudio.play_jumpscare_stinger(self)
	if presence_fx:
		presence_fx.dread_level = 1.0
		presence_fx.trigger_jumpscare_punch(1.1, 1.0)

	emit_signal("jumpscare_triggered", lunge_pos)
	return true


func _enter_relief_after_scare() -> void:
	_set_phase(Phase.RELIEF)
	tension = minf(tension, 0.35)
	_retreat_to_cover()


func get_mist_behavior_name() -> String:
	match mist_behavior:
		MistBehavior.CIRCLE_OUTSIDE: return "CIRCLE_OUTSIDE"
		MistBehavior.APPROACH_UNSEEN: return "APPROACH_UNSEEN"
		MistBehavior.FREEZE_OBSERVED: return "FREEZE_OBSERVED"
		MistBehavior.RETREAT_LIT: return "RETREAT_LIT"
		MistBehavior.PRE_MOVE_SILENCE: return "PRE_MOVE_SILENCE"
		MistBehavior.RARE_LUNGE: return "RARE_LUNGE"
	return "CIRCLE_OUTSIDE"


func _set_mist_behavior(new_b: MistBehavior) -> void:
	if mist_behavior == new_b:
		return
	mist_behavior = new_b
	emit_signal("mist_behavior_changed", get_mist_behavior_name())


func trigger_silence_cue(duration: float = 1.8) -> void:
	_silence_timer = maxf(_silence_timer, duration)
	_set_mist_behavior(MistBehavior.PRE_MOVE_SILENCE)
	emit_signal("silence_cue_started", duration)


func _process_mist_stalking(delta: float, dist: float, dread: float, hidden: bool) -> void:
	var watched := creature.is_watched_by_player(46.0)
	var fl_lit := creature.get_flashlight_exposure()

	# 1. Never stand lit or let the player walk right up to it — melt back into the fog!
	if (retreat_on_flashlight and fl_lit > 0.28) or (dist < min_keepout_distance and mist_behavior != MistBehavior.RARE_LUNGE):
		if mist_behavior != MistBehavior.RETREAT_LIT:
			_set_mist_behavior(MistBehavior.RETREAT_LIT)
			var away := (creature.global_position - player.global_position)
			away.y = 0.0
			if away.length() < 0.1:
				away = -player.global_transform.basis.z
			away = away.normalized()
			var side := away.cross(Vector3.UP).normalized() * _circle_dir
			var retreat_pt := player.global_position + (away * 0.85 + side * 0.55).normalized() * (visibility_range + 4.8)
			creature.set_anim_state(VibeHorrorCreature.AnimState.FOG_RETREAT)
			creature.set_move_goal(retreat_pt)
			_circle_dir = -_circle_dir
		return

	if mist_behavior == MistBehavior.RETREAT_LIT:
		if dist >= visibility_range + 2.2:
			_set_mist_behavior(MistBehavior.CIRCLE_OUTSIDE)
			creature.clear_move_goal()
			creature.set_anim_state(VibeHorrorCreature.AnimState.FOG_LURK)
		return

	# 2. Freeze dead still when glanced at from the edge of visibility
	if watched and dist <= visibility_range + 2.8 and mist_behavior != MistBehavior.RARE_LUNGE:
		_set_mist_behavior(MistBehavior.FREEZE_OBSERVED)
		creature.clear_move_goal()
		creature.set_anim_state(VibeHorrorCreature.AnimState.FOG_LURK)
		creature.face_toward(player.global_position, 4.0, delta)
		return

	# 3. Rare split-second shadowed lunge only at peak dread
	if tension >= 0.92 and _jumpscare_cd_timer <= 0.0 and not hidden and dist <= visibility_range + 2.0:
		_set_mist_behavior(MistBehavior.RARE_LUNGE)
		_jumpscare_cd_timer = jumpscare_cooldown
		_jumpscare_active_timer = 0.85
		_set_phase(Phase.PEAK)
		creature.set_anim_state(VibeHorrorCreature.AnimState.FOG_SPLIT_REVEAL)
		creature.face_toward(player.global_position, 20.0, delta)
		VibeHorrorAudio.play_fog_reveal_stinger(self)
		if presence_fx:
			presence_fx.trigger_jumpscare_punch(0.65, 0.85)
			presence_fx.trigger_flashlight_flicker(1.1)
		emit_signal("jumpscare_triggered", creature.global_position)
		return

	# 4. Approach when player isn't looking; otherwise circle unseen outside visibility_range
	var target_r := visibility_range + 3.2
	if not watched and tension >= 0.45:
		_set_mist_behavior(MistBehavior.APPROACH_UNSEEN)
		target_r = maxf(min_keepout_distance + 1.8, visibility_range - 1.2)
	else:
		_set_mist_behavior(MistBehavior.CIRCLE_OUTSIDE)

	# Pre-move silence cue occasionally before shifting flanking angle
	_twig_timer -= delta
	if _twig_timer <= 0.0:
		_twig_timer = _rng.randf_range(5.0, 9.5)
		if _rng.randf() < 0.45:
			trigger_silence_cue(_rng.randf_range(1.4, 2.1))
		else:
			var back_dir := player.global_transform.basis.z.normalized()
			var flank := player.global_transform.basis.x.normalized() * _rng.randf_range(-1.0, 1.0)
			var snap_pos := player.global_position + (back_dir * 0.8 + flank * 0.6).normalized() * _rng.randf_range(5.5, 9.5)
			VibeHorrorAudio.play_twig_snap_3d(self, snap_pos, _rng.randf_range(0.85, 1.2))
			emit_signal("fakeout_triggered", "twig_snap_behind")

	# Advance circling orbit outside visibility
	_circle_angle += delta * _circle_dir * (0.28 if mist_behavior == MistBehavior.CIRCLE_OUTSIDE else 0.16)
	var orbit_pos := player.global_position + Vector3(cos(_circle_angle) * target_r, 0.0, sin(_circle_angle) * target_r)
	creature.set_anim_state(VibeHorrorCreature.AnimState.FOG_CROSSING)
	creature.set_move_goal(orbit_pos)

	# Extra heavy off-screen footstep cues while circling in the fog
	_mist_step_timer -= delta
	if _mist_step_timer <= 0.0:
		_mist_step_timer = _rng.randf_range(0.75, 1.45)
		VibeHorrorAudio.play_forest_footstep_3d(self, creature.global_position, _rng.randf_range(0.85, 1.25), "leaves")
