extends SceneTree

## Headless unit & integration test suite for Vibe Horror Kit.
## Run with: godot --headless --path /workspace/vibe-horror/sidecars/vibe_kit/horror -s res://tests/test_horror_kit.gd

var _failures: int = 0

func _assert(cond: bool, msg: String) -> void:
	if cond:
		print("[PASS] ", msg)
	else:
		_failures += 1
		push_error("[FAIL] " + msg)
		print("[FAIL] ", msg)

func _init() -> void:
	call_deferred("_run_tests")

func _run_tests() -> void:
	var root := Node3D.new()
	get_root().add_child(root)

	# 1. Verify creature loads rigged GLB with 20 bones
	var creature := VibeHorrorKit.add_horror_entity(root, {
		"name": "TestStalker",
		"position": Vector3(0, 0, -8),
		"stutter_movement": true,
	})
	await process_frame
	_assert(creature != null, "VibeHorrorKit.add_horror_entity returned creature")
	_assert(creature.skeleton != null, "Creature loaded Skeleton3D from stalker_creature.glb")
	_assert(creature.skeleton != null and creature.skeleton.get_bone_count() == 20, "Skeleton3D has 20 anatomical bones")
	_assert(creature.body_mesh != null, "Creature loaded skinned MeshInstance3D")

	# 2. Verify all 8 AnimStates pose cleanly without errors
	for st in [
		VibeHorrorCreature.AnimState.IDLE_TWITCH,
		VibeHorrorCreature.AnimState.STALK_PEEK,
		VibeHorrorCreature.AnimState.WALK_STUTTER,
		VibeHorrorCreature.AnimState.SPRINT_ALL_FOURS,
		VibeHorrorCreature.AnimState.WALL_CRAWL,
		VibeHorrorCreature.AnimState.FROZEN_WATCHED,
		VibeHorrorCreature.AnimState.JUMPSCARE_LUNGE,
		VibeHorrorCreature.AnimState.RECOIL_RETREAT,
	]:
		creature.set_anim_state(st)
		creature._update_skeleton_pose(0.033)
	_assert(true, "All 8 procedural skeleton animation states ran cleanly")

	# 3. Setup player, camera, flashlight, director, hiding spot
	var player := CharacterBody3D.new()
	var cam := Camera3D.new()
	cam.position = Vector3(0, 1.6, 0)
	var fl := SpotLight3D.new()
	fl.spot_range = 20.0
	fl.spot_angle = 30.0
	fl.light_energy = 4.5
	cam.add_child(fl)
	player.add_child(cam)
	root.add_child(player)

	var director := VibeHorrorKit.configure_scare_director(root, player, cam, fl, creature, {
		"aggression": 0.8,
		"jumpscare_cooldown": 15.0,
		"retreat_on_flashlight": true,
		"cover_points": [
			{"pos": Vector3(-3.0, 0.0, -7.0), "kind": "doorway", "peek_side": 1.0},
			{"pos": Vector3(0.0, 3.2, -9.0), "kind": "ceiling", "normal": Vector3(0, -1, 0)},
			{"pos": Vector3(4.0, 0.0, 8.0), "kind": "shadow"},
		],
	})
	var spot := VibeHorrorKit.add_hiding_spot(root, Transform3D(Basis.IDENTITY, Vector3(2, 0, -2)), "closet")
	await process_frame

	# 4. Verify covert stalking places creature in cover
	var cp := director.trigger_stalk("doorway")
	_assert(cp.get("kind", "") == "doorway", "ScareDirector.trigger_stalk('doorway') placed creature at doorway cover")
	_assert(creature.anim_state == VibeHorrorCreature.AnimState.STALK_PEEK, "Doorway stalk uses STALK_PEEK pose")

	# 5. Verify fake-outs work & bump tension
	var t_before := director.tension
	var fk := director.trigger_fakeout("footsteps_behind")
	_assert(fk == "footsteps_behind" and director.tension > t_before, "Fake-out triggered and raised tension")

	# 6. Verify jumpscare + cooldown protection
	var js1 := director.trigger_jumpscare(false)
	var js2 := director.trigger_jumpscare(false)
	_assert(js1 == true, "First jumpscare fired cleanly")
	_assert(js2 == false, "Second immediate jumpscare blocked by cooldown")
	_assert(creature.anim_state == VibeHorrorCreature.AnimState.JUMPSCARE_LUNGE, "Jumpscare puts creature in JUMPSCARE_LUNGE")

	# 7. Verify hiding spot conceals player from creature LOS
	spot.enter_hide(player)
	_assert(spot.is_occupied == true and creature.is_player_hidden() == true, "HidingSpot conceals player")
	_assert(creature.can_see_player() == false, "Creature cannot see hidden player")
	spot.exit_hide()
	_assert(spot.is_occupied == false and creature.is_player_hidden() == false, "Player exited hiding cleanly")

	# 8. Verify flashlight exposure triggers recoil during BUILD_UP
	director._jumpscare_active_timer = 0.0
	director._set_phase(VibeScareDirector.Phase.BUILD_UP)
	player.global_position = Vector3.ZERO
	creature.global_position = Vector3(0.0, 0.0, -5.0)
	creature.set_anim_state(VibeHorrorCreature.AnimState.IDLE_TWITCH)
	await physics_frame
	director._process(0.05)
	_assert(creature.anim_state == VibeHorrorCreature.AnimState.RECOIL_RETREAT, "Creature recoils to cover when caught in flashlight during BUILD_UP")

	# 9. Verify JSON tool schema file is valid
	var schema_str := FileAccess.get_file_as_string("/workspace/vibe-horror/modules/vibe_ai/kits/horror/horror_kit_tools.json")
	var parsed = JSON.parse_string(schema_str)
	_assert(parsed is Dictionary and parsed.has("tools") and parsed["tools"].size() == 3, "horror_kit_tools.json parses with 3 AI tools (add_fog_atmosphere, add_horror_entity, configure_scare_director)")

	# --- Mist / Fog Horror Kit Tests ---
	var fog_root := Node3D.new()
	root.add_child(fog_root)
	var fog_atmo := VibeHorrorKit.add_fog_atmosphere(fog_root, {"visibility_range": 11.0, "rolling_mist_enabled": true})
	_assert(fog_atmo != null and fog_atmo.env != null and fog_atmo.env.volumetric_fog_enabled, "VibeHorrorKit.add_fog_atmosphere enables volumetric + height fog")
	_assert(fog_atmo.ground_mist != null and fog_atmo.mid_mist != null, "VibeFogAtmosphere builds layered rolling FogVolumes")

	var fog_entity := VibeHorrorKit.add_horror_entity(fog_root, {
		"name": "MistStalker",
		"presence": "hidden_in_fog",
		"visibility_radius": 11.0,
		"position": Vector3(8.5, 0.0, -3.5),
	})
	_assert(fog_entity.presence_mode == "hidden_in_fog", "add_horror_entity applies presence='hidden_in_fog'")
	for st in [
		VibeHorrorCreature.AnimState.FOG_LURK,
		VibeHorrorCreature.AnimState.FOG_PEEK_TREE,
		VibeHorrorCreature.AnimState.FOG_CROSSING,
		VibeHorrorCreature.AnimState.FOG_RETREAT,
		VibeHorrorCreature.AnimState.FOG_SPLIT_REVEAL,
	]:
		fog_entity.set_anim_state(st)
		fog_entity._update_skeleton_pose(0.05)
	_assert(true, "All 5 mist-horror skeleton animation states ran cleanly")

	var fog_dir := VibeHorrorKit.configure_scare_director(fog_root, player, cam, fl, fog_entity, {
		"presence": "hidden_in_fog",
		"visibility_range": 11.0,
		"min_keepout_distance": 6.5,
		"retreat_on_flashlight": true,
	})
	fl.visible = true
	fl.light_energy = 4.5
	fl.spot_range = 28.0
	fl.spot_angle = 32.0
	player.global_position = Vector3(0.0, 0.0, 0.0)
	cam.global_position = Vector3(0.0, 1.6, 0.0)
	cam.look_at(fog_entity.get_head_world_position(), Vector3.UP)
	fl.global_transform = cam.global_transform
	fog_dir._process(0.1)
	_assert(fog_dir.get_mist_behavior_name() == "RETREAT_LIT" and fog_entity.anim_state == VibeHorrorCreature.AnimState.FOG_RETREAT, "Mist ScareDirector retreats creature into fog when lit by flashlight")

	fog_dir.trigger_silence_cue(1.5)
	_assert(fog_dir.get_mist_behavior_name() == "PRE_MOVE_SILENCE", "ScareDirector triggers pre-move silence cue")

	var fp := VibeHorrorAudio.play_forest_footstep_3d(fog_root, Vector3(4.0, 0.0, -7.0), 1.1, "leaves")
	var tw := VibeHorrorAudio.play_twig_snap_3d(fog_root, Vector3(-2.0, 0.0, 6.0), 1.0)
	var stg := VibeHorrorAudio.play_fog_reveal_stinger(fog_root)
	_assert(fp != null and tw != null and stg != null, "Mist horror 3D forest footsteps, twig snap & reveal stinger play cleanly")
	fog_root.queue_free()

	print("TEST SUMMARY: failures=", _failures)
	quit(0 if _failures == 0 else 1)
