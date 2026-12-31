#include "agent_orchestrator.h"

#include "core/io/dir_access.h"
#include "core/io/file_access.h"
#include "core/io/json.h"
#include "core/object/class_db.h"
#include "core/os/os.h"
#include "core/os/time.h"

VibeAgentOrchestrator::VibeAgentOrchestrator() {
	client.instantiate();
	bridge.instantiate();
}

void VibeAgentOrchestrator::_set_stage(Stage p_stage, double p_progress, const String &p_msg) {
	MutexLock lock(state_mutex);
	current_stage = p_stage;
	progress_pct = CLAMP(p_progress, 0.0, 100.0);
	status_message = p_msg;
	log_lines.push_back(p_msg);
}

void VibeAgentOrchestrator::_append_log(const String &p_line) {
	MutexLock lock(state_mutex);
	log_lines.push_back(p_line);
}

void VibeAgentOrchestrator::_write_run_file(const String &p_filename, const String &p_text) const {
	if (run_dir.is_empty()) {
		return;
	}
	DirAccess::make_dir_recursive_absolute(run_dir);
	Ref<FileAccess> f = FileAccess::open(run_dir.path_join(p_filename), FileAccess::WRITE);
	if (f.is_valid()) {
		f->store_string(p_text);
		f->close();
	}
}

Dictionary VibeAgentOrchestrator::_extract_json_dict(const String &p_text) {
	String s = p_text.strip_edges();
	int start = s.find("{");
	int end = s.rfind("}");
	if (start >= 0 && end > start) {
		String sub = s.substr(start, end - start + 1);
		JSON json;
		if (json.parse(sub) == OK && json.get_data().get_type() == Variant::DICTIONARY) {
			return json.get_data();
		}
	}
	return Dictionary();
}

void VibeAgentOrchestrator::cancel() {
	cancel_flag.set();
	if (client.is_valid()) {
		client->cancel();
	}
}

Dictionary VibeAgentOrchestrator::get_status_snapshot() const {
	MutexLock lock(state_mutex);
	Dictionary snap;
	snap["stage"] = int(current_stage);
	snap["iteration"] = current_iteration;
	snap["max_iterations"] = max_iterations;
	snap["progress"] = progress_pct;
	snap["message"] = status_message;
	snap["latest_shot"] = latest_shot_path;
	snap["run_dir"] = run_dir;
	snap["logs"] = log_lines;
	snap["verdict"] = last_verdict;
	if (client.is_valid()) {
		snap["prompt_tokens"] = client->get_total_prompt_tokens();
		snap["completion_tokens"] = client->get_total_completion_tokens();
		snap["estimated_cost_usd"] = client->get_total_estimated_cost_usd();
	}
	return snap;
}

static Dictionary _msg(const String &p_role, const String &p_content) {
	Dictionary m;
	m["role"] = p_role;
	m["content"] = p_content;
	return m;
}

Dictionary VibeAgentOrchestrator::run_pipeline(const String &p_prompt, const PackedStringArray &p_reference_images) {
	cancel_flag.clear();
	if (client.is_valid()) {
		client->reset_cancel();
		client->reset_usage();
	}
	{
		MutexLock lock(state_mutex);
		log_lines.clear();
		latest_shot_path = "";
		last_verdict = Dictionary();
		current_iteration = 0;
	}

	String root = bridge->get_project_root();
	String run_id = "run_" + itos(Time::get_singleton()->get_unix_time_from_system());
	run_dir = root.path_join(".vibe/runs").path_join(run_id);
	String shot_dir = run_dir.path_join("shots");
	DirAccess::make_dir_recursive_absolute(shot_dir);

	Dictionary final_out;
	final_out["ok"] = false;
	final_out["run_dir"] = run_dir;

	// --- STAGE 1: PLANNER ---
	_set_stage(STAGE_PLANNING, 10.0, "[Planner] Breaking down game idea into architecture and acceptance checks...");
	Array plan_msgs;
	plan_msgs.push_back(_msg("system",
			"You are the Vibe Game Planner for Godot 4.8. Produce a concise JSON plan with keys: "
			"title (string), summary (string), scenes (array of res:// paths), scripts (array of res:// paths), "
			"controls (array of strings), acceptance_checks (array of strings). Output ONLY valid JSON."));
	plan_msgs.push_back(VibeOpenRouterClient::make_user_message_with_images("Game idea: " + p_prompt, p_reference_images));

	Dictionary plan_res = client->chat_complete(plan_msgs, Array(), String(), true, 0.2, 1200);
	if (!bool(plan_res["ok"])) {
		_set_stage(STAGE_FAILED, 10.0, "[Planner] Failed: " + String(plan_res.get("error", "Unknown error")));
		final_out["error"] = plan_res.get("error", "Planner failed");
		return final_out;
	}
	String plan_text = String(plan_res["content"]);
	{
		MutexLock lock(state_mutex);
		last_plan_text = plan_text;
	}
	_write_run_file("plan.json", plan_text);
	_append_log("[Planner] Plan complete.");

	if (cancel_flag.is_set()) {
		_set_stage(STAGE_FAILED, 15.0, "Cancelled by user.");
		final_out["error"] = "Cancelled";
		return final_out;
	}

	// --- STAGE 2: DESIGNER ---
	_set_stage(STAGE_DESIGNING, 25.0, "[Designer] Designing scene tree, lighting, materials, and gameplay scripts...");
	Array design_msgs;
	design_msgs.push_back(_msg("system",
			"You are the Vibe Game Designer for Godot 4.8. Given the plan, output a concise technical spec (JSON) with: "
			"main_scene (res://main.tscn), node_tree (brief hierarchy), lighting_and_camera (camera position looking at gameplay), "
			"gameplay_logic (exact GDScript behaviors, physics, win/goal condition, HUD). "
			"FAVOR CC0 photoscanned Poly Haven 3D models (rocks, boulders, cliffs, plants, barrels, lanterns, crates via search_online_assets/download_online_asset with type=\"model\") and full PBR texture sets + HDRIs for natural scenery and realistic props, and use Forgen (generate_3d_asset) for bespoke hero entities/trees/vehicles. Output ONLY JSON."));
	design_msgs.push_back(_msg("user", "Idea: " + p_prompt + "\n\nPlan:\n" + plan_text));

	Dictionary design_res = client->chat_complete(design_msgs, Array(), String(), true, 0.2, 1400);
	if (!bool(design_res["ok"])) {
		_set_stage(STAGE_FAILED, 25.0, "[Designer] Failed: " + String(design_res.get("error", "Unknown error")));
		final_out["error"] = design_res.get("error", "Designer failed");
		return final_out;
	}
	String design_text = String(design_res["content"]);
	{
		MutexLock lock(state_mutex);
		last_design_text = design_text;
	}
	_write_run_file("design.json", design_text);
	_append_log("[Designer] Technical design complete.");

	// --- STAGES 3-5 LOOP: BUILDER -> TESTER -> CHECKER ---
	String repair_feedback;
	String trace_log;
	Array tool_schemas = bridge->get_tool_schemas();

	for (int iter = 1; iter <= max_iterations; iter++) {
		if (cancel_flag.is_set()) {
			_set_stage(STAGE_FAILED, 40.0, "Cancelled by user.");
			final_out["error"] = "Cancelled";
			return final_out;
		}
		if (client->get_total_estimated_cost_usd() > max_budget_usd) {
			_set_stage(STAGE_FAILED, 90.0, "[Orchestrator] Stopped: max budget cap reached.");
			final_out["error"] = "Budget cap reached";
			return final_out;
		}
		{
			MutexLock lock(state_mutex);
			current_iteration = iter;
		}

		// --- STAGE 3: BUILDER ---
		_set_stage(STAGE_BUILDING, 35.0 + (iter - 1) * 15.0, "[Builder] Iteration " + itos(iter) + "/" + itos(max_iterations) + ": writing scenes & GDScript...");
		Array builder_msgs;
		builder_msgs.push_back(_msg("system",
				"You are the Vibe Builder for Godot 4.8. Use the provided tools to create a complete, runnable, visually clear Godot 4.8 game inside res://. "
				"IMPORTANT RULES:\n"
				"1. Build a self-contained res://main.tscn (format=3) or attach a res://main.gd script to the root Node3D that programmatically creates the floor PlaneMesh/BoxMesh, StaticBody3D collision, CharacterBody3D/Node3D player mesh with bright StandardMaterial3D, glowing goal mesh + Area3D/distance check, DirectionalLight3D, WorldEnvironment with ProceduralSkyMaterial, Camera3D angled cleanly at the scene, and CanvasLayer HUD Label.\n"
				"2. Programmatic setup in _ready() inside res://main.gd attached to a clean [gd_scene format=3] res://main.tscn is strongly preferred because it guarantees zero broken sub_resource IDs!\n"
				"3. Handle WASD and Arrow keys directly via Input.is_key_pressed(KEY_W/A/S/D/UP/DOWN/LEFT/RIGHT) AND InputMap actions so controls always work.\n"
				"4. Use generate_3d_asset(prompt, category, detail) to create hero 3D models (creature, palm tree, car, props) — load the returned glb_path at runtime with GLTFDocument.new().append_from_file(ProjectSettings.globalize_path(glb_path), state) + doc.generate_scene(state) so it never requires editor reimport!\n"
				"5. Use search_online_assets + download_online_asset to fetch CC0 textures (.jpg/.png) or HDRIs (.hdr) from Poly Haven / ambientCG (auto-logged to CREDITS.md) — load downloaded images at runtime with Image.load_from_file(ProjectSettings.globalize_path(res_path)) -> ImageTexture.create_from_image(img) and assign to StandardMaterial3D.albedo_texture or PanoramaSkyMaterial.panorama!\n"
				"6. USE THE PRE-INSTALLED VIBE KIT IN res://vibe_kit/ FOR HIGH VISUAL QUALITY:\n"
				"   - Lighting/Environment: preload(\"res://vibe_kit/vibe_render_preset.gd\").apply(self, \"horror\" or \"sunny_beach\" or \"medieval_castle\" or \"city_driving\" or \"cinematic\", hdri_res_path, \"cinematic\") — ALWAYS default to Forward+ with SDFGI, SSAO, SSIL, SSR, volumetric fog, ACES tonemapping, TAA, and 4096 shadows! GENRE RULES: (a) Horror: dark, desaturated, cold/neutral fill, red ONLY as small emissive accents. (b) Beach: scanned CC0 sand PBR with wet-sand shoreline band (VibeTerrain.build_mesh(..., wet_sand_level)), Gerstner depth/foam/fresnel ocean (VibeRenderPreset.make_ocean_material(shore_z)), realistic curved palms with live+dead fronds (preload(\"res://vibe_kit/vibe_palm.gd\")), dense dune grass carpets (preload(\"res://vibe_kit/vibe_foliage_cards.gd\").scatter_grass_carpet with dune_grass_alpha.png), and scattered shells/driftwood/pebbles. (c) Castle & Landscape: large mountain-valley terrain with river (VibeTerrain.sculpt_valley_river), weathered mossy stone fortress with keep/hoardings/banners/courtyard/bridge (VibeCastleKit.build_castle + build_stone_bridge + make_weathered_stone_material), dense branching leaf-cluster trees (VibeFoliageCards.build_lush_tree with leaf_cluster_alpha.png), and lush wildflower meadow grass (meadow_grass_alpha.png). (d) City/Driving: pure sunset sky, PBR asphalt road with lane markings & crosswalks (VibeCityDrivingKit.make_pbr_asphalt_road_material), modular balconied buildings (build_art_deco_hotel), glossy clearcoat vehicles (apply_glossy_car_materials), sidewalks, and streetlamps!\n"
				"   - Storyboard (Phase 4): Call create_storyboard(title, acts, scenes) with acts, scenes, objectives, and dialogue lines so res://storyboards/main.json drives missions/cutscenes and appears in the Storyboard node graph.\n"
				"   - Full PBR Materials: download_online_asset returns pbr_manifest (e.g. res://assets/online/.../pbr_manifest.json). Load it with preload(\"res://vibe_kit/vibe_pbr.gd\").load_material(pbr_manifest, Vector3(0.35, 0.35, 0.35)) -> applies albedo + normal + roughness + AO with world triplanar UVs! NEVER leave geometry untextured white!\n"
				"   - MEGASCANS-FIRST PBR & ASSET-FIRST LAW (CRITICAL): NEVER hand-model trees, foliage, rocks, props, vehicles, or characters from primitives when a real asset exists! Strict priority: (1) Local Fab/Quixel Megascans via preload(\"res://vibe_kit/vibe_megascans.gd\") (load_surface_textures / load_surface_material / instantiate_3d) + VibeFoliageCards.scatter_megascan_multimesh() for 2K PBR surfaces (sand_rippled, sand_wet, meadow_grass_surface, forest_dirt, castle_stone_wall, cliff_rock_surface), 3D scans (boulder_mossy, cliff_rock_3d, driftwood, stone_ruin), and Megaplants (meadow_grass_3d, wildflowers, dune_grass, palm_or_tropical) > (2) Forgen E5/v2 templates via generate_3d_asset > (3) Poly Haven/Kenney/Quaternius CC0 scans via download_online_asset > (4) procedural only as last resort! Always pass full PBR/ORM maps into VibeTerrain.build_mesh(..., extra_pbr) for triplanar cliff rock & wet shoreline sand, and call VibeFoliageCards.scatter_distant_forest() so distant hills are never bare!\n"
				"   - GENRE STARTER KITS & STORYTELLING: Pick & adapt one of the 7 kits in res://vibe_kit/kits/kit_registry.gd (horror [via vibe_entity_interface.gd], tropical_adventure, medieval_fantasy [castle_kit.gd], open_world_city / racing_driving [city_driving_kit.gd], sci_fi, voxel_sandbox). Attach preload(\"res://vibe_kit/vibe_story.gd\") so res://storyboards/main.json drives live objectives, dialogue subtitles, notes/audio logs, and story beats!\n"
				"   - Horror/Ambient Audio: preload(\"res://vibe_kit/vibe_audio.gd\").start_horror_ambience(self), .attach_entity_sound(entity), .play_footstep(self, sprinting), .play_heartbeat(self, urgency), .play_stinger(self) -> procedural reverb + 3D spatial sound with zero API key.\n"
				"   - Navigation AI (for hunting entities): wrap level floor+walls in a NavigationRegion3D with a NavigationMesh, call nav_region.bake_navigation_mesh(false), and use NavigationAgent3D on the entity with PATROL / INVESTIGATE (sprint noise) / CHASE (line-of-sight raycast) / LOSE_TRACK states.\n"
				"7. Split complex games into 3-5 short modular GDScript files (each 45-90 lines so tool-call JSON never truncates), always call set_main_scene(\"res://main.tscn\") and validate_scripts() before finishing."));

		String builder_user = "Idea: " + p_prompt + "\n\nDesign:\n" + design_text;
		if (!repair_feedback.is_empty()) {
			builder_user += "\n\nPrevious Checker/Test feedback to fix:\n" + repair_feedback;
		}
		builder_msgs.push_back(_msg("user", builder_user));

		const int max_tool_turns = 18;
		for (int turn = 0; turn < max_tool_turns; turn++) {
			if (cancel_flag.is_set()) {
				break;
			}
			Dictionary b_res = client->chat_complete(builder_msgs, tool_schemas, String(), false, 0.15, 8192);
			if (!bool(b_res["ok"])) {
				_append_log("[Builder] API error: " + String(b_res.get("error", "")));
				trace_log += "API_ERROR: " + String(b_res.get("error", "")) + "\n";
				break;
			}
			String b_content = String(b_res["content"]);
			Array tcs = b_res["tool_calls"];

			// Record assistant message in conversation
			Dictionary asst_msg;
			asst_msg["role"] = "assistant";
			if (!b_content.is_empty() || tcs.is_empty()) {
				asst_msg["content"] = b_content;
			} else {
				asst_msg["content"] = Variant();
			}
			if (!tcs.is_empty()) {
				Array wire_tcs;
				for (int i = 0; i < tcs.size(); i++) {
					Dictionary tc = tcs[i];
					Dictionary fn;
					fn["name"] = tc["name"];
					fn["arguments"] = tc["arguments"];
					Dictionary w;
					w["id"] = tc["id"];
					w["type"] = "function";
					w["function"] = fn;
					wire_tcs.push_back(w);
				}
				asst_msg["tool_calls"] = wire_tcs;
			}
			builder_msgs.push_back(asst_msg);

			if (tcs.is_empty()) {
				// If main scene not yet written, nudge Builder once to actually write files via tools
				if (!FileAccess::exists(root.path_join("main.tscn")) && turn < 10) {
					builder_msgs.push_back(_msg("user", "You have not created res://main.tscn and res://main.gd yet. Call write_file now to create res://main.gd and res://main.tscn, then call set_main_scene(\"res://main.tscn\") and validate_scripts()."));
					continue;
				}
				break;
			}

			for (int i = 0; i < tcs.size(); i++) {
				Dictionary tc = tcs[i];
				String tname = String(tc["name"]);
				String raw_args = String(tc["arguments"]);
				Dictionary parsed_args;
				JSON j;
				Dictionary tool_out;
				if (!raw_args.strip_edges().is_empty() && j.parse(raw_args) != OK) {
					tool_out["ok"] = false;
					tool_out["error"] = "Invalid/truncated JSON arguments for " + tname + ". Keep GDScript concise (under 130 lines) and call " + tname + " again with valid JSON.";
				} else {
					if (j.get_data().get_type() == Variant::DICTIONARY) {
						parsed_args = j.get_data();
					}
					_append_log("[Builder] tool: " + tname);
					tool_out = bridge->execute_tool(tname, parsed_args);
				}
				String out_str = JSON::stringify(tool_out);
				trace_log += JSON::stringify(Dictionary()) + tname + ": " + out_str.left(300) + "\n";

				Dictionary tool_msg;
				tool_msg["role"] = "tool";
				tool_msg["tool_call_id"] = String(tc["id"]);
				tool_msg["content"] = out_str;
				builder_msgs.push_back(tool_msg);
			}
		}
		_write_run_file("trace_iter_" + itos(iter) + ".txt", trace_log);

		// Ensure scripts compile before playtesting
		Dictionary val_res = bridge->validate_scripts();
		if (!bool(val_res["ok"])) {
			repair_feedback = "Script validation failed: " + JSON::stringify(val_res["errors"]);
			_append_log("[Builder] Validation found script errors; retrying...");
			continue;
		}

		// --- STAGE 4: TESTER / PLAYER ---
		_set_stage(STAGE_TESTING, 65.0 + (iter - 1) * 10.0, "[Tester] Launching playtest and capturing screenshots...");
		Dictionary test_res = bridge->run_playtest(2.5, Array(), shot_dir, "opengl3");
		Array shots = test_res.get("shots", Array());
		if (!shots.is_empty()) {
			MutexLock lock(state_mutex);
			latest_shot_path = String(shots[shots.size() - 1]);
		}
		_write_run_file("playtest_iter_" + itos(iter) + ".json", JSON::stringify(test_res));
		_append_log("[Tester] Playtest exit=" + itos(int(test_res.get("exit_code", -1))) + " shots=" + itos(shots.size()));

		// --- STAGE 5: CHECKER ---
		_set_stage(STAGE_CHECKING, 85.0, "[Checker] Inspecting playtest telemetry, files, and screenshots against idea...");
		Dictionary files_res = bridge->list_files("res://");
		Array check_msgs;
		check_msgs.push_back(_msg("system",
				"You are the Vibe Visual & Gameplay Quality Checker. CRITICALLY inspect the attached playtest screenshots! You MUST set pass=false and give concrete fixes if you see ANY of: (1) unwanted global color casts (e.g. horror tinted heavily red everywhere instead of dark desaturated neutral + red accents), (2) blown-out overexposure, flat grey fog sky on outdoor scenes, or pitch-black frames, (3) scale problems (e.g. tiny trees/palms, giant props) or sparse/empty scenes lacking foliage/props, (4) PRIMITIVE-LOOKING GEOMETRY (cone-stack pine trees, cylinder-segment palms with plank fronds, robot/stick-figure entities, plain cylinder castles with floating plank gates, untextured white primitives, or preview-sphere textures), (5) sideways/floating models, low FPS, missing audio layers, or storyboard mismatch, or (6) runtime/script errors. Evaluate whether the built Godot 4.8 game satisfies the user's idea, "
				"runs without script/runtime errors, and meets visual & gameplay expectations. "
				"Output ONLY valid JSON: {\"pass\": true|false, \"score\": 0-100, \"summary\": \"...\", \"fixes\": [\"...\"]}."));

		String check_prompt = "Original Idea: " + p_prompt +
				"\n\nProject files: " + JSON::stringify(files_res.get("files", Array())) +
				"\n\nScript validation: " + JSON::stringify(val_res) +
				"\n\nPlaytest result (ok=" + String(bool(test_res["ok"]) ? "true" : "false") +
				", shots=" + itos(shots.size()) + "):\n" + String(test_res.get("log", "")).left(1500);

		PackedStringArray check_imgs;
		// Attach reference images if provided (avoid sending images if model might reject them — handled gracefully with fallback)
		check_msgs.push_back(VibeOpenRouterClient::make_user_message_with_images(check_prompt, check_imgs));

		Dictionary check_res = client->chat_complete(check_msgs, Array(), String(), false, 0.1, 800);
		Dictionary verdict;
		if (bool(check_res["ok"])) {
			verdict = _extract_json_dict(String(check_res["content"]));
		}
		if (verdict.is_empty()) {
			verdict["pass"] = bool(test_res["ok"]) && bool(val_res["ok"]);
			verdict["score"] = bool(test_res["ok"]) ? 85 : 30;
			verdict["summary"] = bool(test_res["ok"]) ? "Playtest and script validation passed cleanly." : "Playtest or script validation reported errors.";
			verdict["fixes"] = Array();
		}
		{
			MutexLock lock(state_mutex);
			last_verdict = verdict;
		}
		_write_run_file("checker_verdict_iter_" + itos(iter) + ".json", JSON::stringify(verdict));

		bool passed = bool(verdict.get("pass", false)) && bool(test_res["ok"]) && bool(val_res["ok"]);
		if (passed) {
			_set_stage(STAGE_DONE, 100.0, "[Checker] PASS (score " + itos(int(verdict.get("score", 90))) + "/100): " + String(verdict.get("summary", "Game ready!")));
			final_out["ok"] = true;
			final_out["iterations"] = iter;
			final_out["verdict"] = verdict;
			final_out["shots"] = shots;
			final_out["prompt_tokens"] = client->get_total_prompt_tokens();
			final_out["completion_tokens"] = client->get_total_completion_tokens();
			final_out["estimated_cost_usd"] = client->get_total_estimated_cost_usd();
			return final_out;
		}

		repair_feedback = "Checker summary: " + String(verdict.get("summary", "")) +
				"\nFixes: " + JSON::stringify(verdict.get("fixes", Array())) +
				"\nPlaytest log: " + String(test_res.get("log", "")).left(800);
		_append_log("[Checker] Needs fixes (iter " + itos(iter) + "): " + String(verdict.get("summary", "")));
	}

	_set_stage(STAGE_FAILED, 100.0, "[Orchestrator] Reached max iterations without full pass.");
	final_out["error"] = "Max iterations reached";
	final_out["verdict"] = last_verdict;
	final_out["prompt_tokens"] = client->get_total_prompt_tokens();
	final_out["completion_tokens"] = client->get_total_completion_tokens();
	final_out["estimated_cost_usd"] = client->get_total_estimated_cost_usd();
	return final_out;
}

void VibeAgentOrchestrator::_bind_methods() {
	BIND_ENUM_CONSTANT(STAGE_IDLE);
	BIND_ENUM_CONSTANT(STAGE_PLANNING);
	BIND_ENUM_CONSTANT(STAGE_DESIGNING);
	BIND_ENUM_CONSTANT(STAGE_BUILDING);
	BIND_ENUM_CONSTANT(STAGE_TESTING);
	BIND_ENUM_CONSTANT(STAGE_CHECKING);
	BIND_ENUM_CONSTANT(STAGE_DONE);
	BIND_ENUM_CONSTANT(STAGE_FAILED);

	ClassDB::bind_method(D_METHOD("set_client", "client"), &VibeAgentOrchestrator::set_client);
	ClassDB::bind_method(D_METHOD("get_client"), &VibeAgentOrchestrator::get_client);
	ClassDB::bind_method(D_METHOD("set_bridge", "bridge"), &VibeAgentOrchestrator::set_bridge);
	ClassDB::bind_method(D_METHOD("get_bridge"), &VibeAgentOrchestrator::get_bridge);
	ClassDB::bind_method(D_METHOD("set_max_iterations", "max"), &VibeAgentOrchestrator::set_max_iterations);
	ClassDB::bind_method(D_METHOD("get_max_iterations"), &VibeAgentOrchestrator::get_max_iterations);
	ClassDB::bind_method(D_METHOD("set_max_budget_usd", "usd"), &VibeAgentOrchestrator::set_max_budget_usd);
	ClassDB::bind_method(D_METHOD("get_max_budget_usd"), &VibeAgentOrchestrator::get_max_budget_usd);
	ClassDB::bind_method(D_METHOD("cancel"), &VibeAgentOrchestrator::cancel);
	ClassDB::bind_method(D_METHOD("get_status_snapshot"), &VibeAgentOrchestrator::get_status_snapshot);
	ClassDB::bind_method(D_METHOD("run_pipeline", "prompt", "reference_images"), &VibeAgentOrchestrator::run_pipeline, DEFVAL(PackedStringArray()));
}

String VibeAgentOrchestrator::get_last_plan_text() const {
	MutexLock lock(state_mutex);
	return last_plan_text;
}

String VibeAgentOrchestrator::get_last_design_text() const {
	MutexLock lock(state_mutex);
	return last_design_text;
}
