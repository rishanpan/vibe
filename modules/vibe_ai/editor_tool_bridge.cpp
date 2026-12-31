#include "editor_tool_bridge.h"
#include "kits/motion/motion_kit_bridge.h"

#include "core/config/project_settings.h"
#include "core/io/config_file.h"
#include "core/io/dir_access.h"
#include "core/io/file_access.h"
#include "core/io/json.h"
#include "core/object/class_db.h"
#include "core/os/os.h"

#ifdef TOOLS_ENABLED
#include "editor/file_system/editor_file_system.h"
#endif

VibeEditorToolBridge::VibeEditorToolBridge() {
	forgen.instantiate();
	asset_finder.instantiate();
	if (ProjectSettings::get_singleton()) {
		project_root = ProjectSettings::get_singleton()->globalize_path("res://").simplify_path();
	}
}

void VibeEditorToolBridge::set_project_root(const String &p_abs_path) {
	project_root = p_abs_path.simplify_path();
	if (project_root.ends_with("/") && project_root.length() > 1) {
		project_root = project_root.substr(0, project_root.length() - 1);
	}
	if (project_root.is_empty()) {
		return;
	}
	// Auto-install Vibe runtime kit (render presets, PBR loader, GLB loader, procedural spatial audio)
	Vector<String> kit_dirs;
	String exe_dir = OS::get_singleton()->get_executable_path().get_base_dir();
	kit_dirs.push_back(exe_dir.path_join("sidecars/vibe_kit"));
	kit_dirs.push_back(exe_dir.path_join("../sidecars/vibe_kit"));
	kit_dirs.push_back("/workspace/vibe/sidecars/vibe_kit");
	String src_kit;
	for (const String &kd : kit_dirs) {
		if (FileAccess::exists(kd.path_join("vibe_render_preset.gd"))) {
			src_kit = kd;
			break;
		}
	}
	if (!src_kit.is_empty()) {
		String dst_kit = project_root.path_join("vibe_kit");
		DirAccess::make_dir_recursive_absolute(dst_kit);
		DirAccess::make_dir_recursive_absolute(dst_kit.path_join("kits"));
		DirAccess::make_dir_recursive_absolute(dst_kit.path_join("assets"));
		const char *files[14] = {
			"vibe_render_preset.gd", "vibe_pbr.gd", "vibe_glb.gd", "vibe_audio.gd",
			"vibe_terrain.gd", "vibe_foliage.gd", "vibe_foliage_cards.gd", "vibe_palm.gd", "vibe_megascans.gd",
			"vibe_story.gd", "vibe_entity_interface.gd",
			"kits/kit_registry.gd", "kits/castle_kit.gd", "kits/city_driving_kit.gd"
		};
		VibeMotionKitBridge::install_kit_files(project_root, src_kit);
		for (int i = 0; i < 14; i++) {
			String content = FileAccess::get_file_as_string(src_kit.path_join(files[i]));
			if (!content.is_empty()) {
				Ref<FileAccess> fa = FileAccess::open(dst_kit.path_join(files[i]), FileAccess::WRITE);
				if (fa.is_valid()) {
					fa->store_string(content);
				}
			}
		}
		const char *bin_assets[5] = {
			"assets/palm_frond_alpha.png", "assets/palm_frond_dead_alpha.png",
			"assets/leaf_cluster_alpha.png", "assets/dune_grass_alpha.png",
			"assets/meadow_grass_alpha.png"
		};
		for (int i = 0; i < 5; i++) {
			Vector<uint8_t> bytes = FileAccess::get_file_as_bytes(src_kit.path_join(bin_assets[i]));
			if (!bytes.is_empty()) {
				Ref<FileAccess> fa = FileAccess::open(dst_kit.path_join(bin_assets[i]), FileAccess::WRITE);
				if (fa.is_valid()) {
					fa->store_buffer(bytes.ptr(), bytes.size());
				}
			}
		}
	}
}

String VibeEditorToolBridge::get_project_root() const {
	return project_root;
}

String VibeEditorToolBridge::_resolve_safe_path(const String &p_res_path, String &r_error) const {
	if (project_root.is_empty()) {
		r_error = "Project root is not set.";
		return String();
	}
	String rel = p_res_path.strip_edges();
	if (rel.begins_with("res://")) {
		rel = rel.substr(6);
	} else if (rel.begins_with("/") || rel.contains(":")) {
		r_error = "Path must be inside res:// (" + p_res_path + ")";
		return String();
	}
	while (rel.begins_with("/")) {
		rel = rel.substr(1);
	}
	if (rel.contains("..") || rel.begins_with(".git/") || rel == ".git") {
		r_error = "Path traversal or .git access denied: " + p_res_path;
		return String();
	}
	String full = rel.is_empty() ? project_root : project_root.path_join(rel).simplify_path();
	if (!full.begins_with(project_root)) {
		r_error = "Resolved path escapes project root: " + p_res_path;
		return String();
	}
	return full;
}

void VibeEditorToolBridge::_push_undo(const String &p_abs_path, const String &p_description) {
	UndoEntry entry;
	entry.description = p_description;
	entry.abs_path = p_abs_path;
	entry.existed = FileAccess::exists(p_abs_path);
	if (entry.existed) {
		entry.previous_content = FileAccess::get_file_as_string(p_abs_path);
	}
	undo_stack.push_back(entry);
}

void VibeEditorToolBridge::_refresh_editor_fs() const {
#ifdef TOOLS_ENABLED
	if (EditorFileSystem::get_singleton()) {
		EditorFileSystem::get_singleton()->call_deferred("scan_changes");
	}
#endif
}

void VibeEditorToolBridge::_collect_files_recursive(const String &p_root, const String &p_rel_dir, Array &r_out, const String &p_ext_filter) {
	String abs_dir = p_rel_dir.is_empty() ? p_root : p_root.path_join(p_rel_dir);
	Ref<DirAccess> dir = DirAccess::open(abs_dir);
	if (dir.is_null()) {
		return;
	}
	dir->list_dir_begin();
	String name = dir->get_next();
	while (!name.is_empty()) {
		if (name != "." && name != ".." && name != ".godot" && name != ".git" && name != ".vibe") {
			String rel = p_rel_dir.is_empty() ? name : p_rel_dir.path_join(name);
			if (dir->current_is_dir()) {
				_collect_files_recursive(p_root, rel, r_out, p_ext_filter);
			} else {
				if (p_ext_filter.is_empty() || name.get_extension().to_lower() == p_ext_filter) {
					r_out.push_back("res://" + rel);
				}
			}
		}
		name = dir->get_next();
	}
	dir->list_dir_end();
}

String VibeEditorToolBridge::_format_tscn_value(const Variant &p_val) {
	switch (p_val.get_type()) {
		case Variant::BOOL:
			return bool(p_val) ? "true" : "false";
		case Variant::INT:
			return itos(int64_t(p_val));
		case Variant::FLOAT:
			return rtos(double(p_val));
		case Variant::STRING: {
			String s = String(p_val).strip_edges();
			// Allow raw Godot literals like Vector3(0, 1, 0), Transform3D(...), Color(...), SubResource(...)
			if (s.begins_with("Vector2(") || s.begins_with("Vector3(") || s.begins_with("Color(") ||
					s.begins_with("Transform3D(") || s.begins_with("Basis(") || s.begins_with("SubResource(") ||
					s.begins_with("ExtResource(") || s == "true" || s == "false") {
				return s;
			}
			return "\"" + s.c_escape() + "\"";
		}
		default:
			return JSON::stringify(p_val);
	}
}

Dictionary VibeEditorToolBridge::list_files(const String &p_dir) const {
	Dictionary out;
	String err;
	String abs_dir = _resolve_safe_path(p_dir, err);
	if (!err.is_empty()) {
		out["ok"] = false;
		out["error"] = err;
		return out;
	}
	Array files;
	_collect_files_recursive(abs_dir, "", files);
	files.sort();
	out["ok"] = true;
	out["files"] = files;
	return out;
}

Dictionary VibeEditorToolBridge::read_file(const String &p_res_path) const {
	Dictionary out;
	String err;
	String abs_path = _resolve_safe_path(p_res_path, err);
	if (!err.is_empty()) {
		out["ok"] = false;
		out["error"] = err;
		return out;
	}
	if (!FileAccess::exists(abs_path)) {
		out["ok"] = false;
		out["error"] = "File does not exist: " + p_res_path;
		return out;
	}
	out["ok"] = true;
	out["path"] = p_res_path;
	out["content"] = FileAccess::get_file_as_string(abs_path);
	return out;
}

Dictionary VibeEditorToolBridge::write_file(const String &p_res_path, const String &p_content) {
	Dictionary out;
	String err;
	String abs_path = _resolve_safe_path(p_res_path, err);
	if (!err.is_empty()) {
		out["ok"] = false;
		out["error"] = err;
		return out;
	}
	DirAccess::make_dir_recursive_absolute(abs_path.get_base_dir());
	_push_undo(abs_path, "write_file " + p_res_path);
	Ref<FileAccess> f = FileAccess::open(abs_path, FileAccess::WRITE);
	if (f.is_null()) {
		out["ok"] = false;
		out["error"] = "Failed to open file for write: " + p_res_path;
		return out;
	}
	f->store_string(p_content);
	f->close();
	_refresh_editor_fs();
	out["ok"] = true;
	out["path"] = p_res_path;
	out["bytes"] = p_content.utf8().length();
	return out;
}

Dictionary VibeEditorToolBridge::delete_file(const String &p_res_path) {
	Dictionary out;
	String err;
	String abs_path = _resolve_safe_path(p_res_path, err);
	if (!err.is_empty()) {
		out["ok"] = false;
		out["error"] = err;
		return out;
	}
	if (!FileAccess::exists(abs_path)) {
		out["ok"] = false;
		out["error"] = "File not found: " + p_res_path;
		return out;
	}
	_push_undo(abs_path, "delete_file " + p_res_path);
	Error rm_err = DirAccess::remove_absolute(abs_path);
	if (rm_err != OK) {
		out["ok"] = false;
		out["error"] = "Failed to remove file: " + p_res_path;
		return out;
	}
	_refresh_editor_fs();
	out["ok"] = true;
	out["path"] = p_res_path;
	return out;
}

Dictionary VibeEditorToolBridge::create_scene(const String &p_res_path, const String &p_root_type, const String &p_root_name) {
	String content = "[gd_scene format=3]\n\n[node name=\"" + p_root_name.c_escape() + "\" type=\"" + p_root_type.c_escape() + "\"]\n";
	return write_file(p_res_path, content);
}

Dictionary VibeEditorToolBridge::add_node(const String &p_scene_path, const String &p_parent_path, const String &p_node_type, const String &p_node_name, const Dictionary &p_properties) {
	Dictionary read_res = read_file(p_scene_path);
	if (!bool(read_res["ok"])) {
		return read_res;
	}
	String content = read_res["content"];
	String parent = p_parent_path.strip_edges().is_empty() ? "." : p_parent_path.strip_edges();
	String block = "\n[node name=\"" + p_node_name.c_escape() + "\" type=\"" + p_node_type.c_escape() + "\" parent=\"" + parent.c_escape() + "\"]\n";
	Array keys = p_properties.keys();
	for (int i = 0; i < keys.size(); i++) {
		String k = String(keys[i]);
		block += k + " = " + _format_tscn_value(p_properties[k]) + "\n";
	}
	return write_file(p_scene_path, content + block);
}

Dictionary VibeEditorToolBridge::set_node_property(const String &p_scene_path, const String &p_node_name, const String &p_property, const Variant &p_value) {
	Dictionary read_res = read_file(p_scene_path);
	if (!bool(read_res["ok"])) {
		return read_res;
	}
	String content = read_res["content"];
	PackedStringArray lines = content.split("\n");
	String header_prefix = "[node name=\"" + p_node_name + "\"";
	int node_line = -1;
	int next_section = lines.size();
	for (int i = 0; i < lines.size(); i++) {
		if (lines[i].begins_with(header_prefix)) {
			node_line = i;
		} else if (node_line >= 0 && lines[i].begins_with("[")) {
			next_section = i;
			break;
		}
	}
	if (node_line < 0) {
		Dictionary err_out;
		err_out["ok"] = false;
		err_out["error"] = "Node not found in scene: " + p_node_name;
		return err_out;
	}
	String formatted_line = p_property + " = " + _format_tscn_value(p_value);
	bool replaced = false;
	for (int i = node_line + 1; i < next_section; i++) {
		if (lines[i].begins_with(p_property + " =")) {
			lines.set(i, formatted_line);
			replaced = true;
			break;
		}
	}
	if (!replaced) {
		lines.insert(node_line + 1, formatted_line);
	}
	return write_file(p_scene_path, String("\n").join(lines));
}

Dictionary VibeEditorToolBridge::attach_script(const String &p_scene_path, const String &p_node_name, const String &p_script_path) {
	Dictionary read_res = read_file(p_scene_path);
	if (!bool(read_res["ok"])) {
		return read_res;
	}
	String content = read_res["content"];
	String res_id = "vibe_script_" + p_node_name.to_lower().validate_filename();
	String ext_line = "[ext_resource type=\"Script\" path=\"" + p_script_path + "\" id=\"" + res_id + "\"]";
	if (!content.contains(ext_line)) {
		int first_nl = content.find("\n");
		if (first_nl >= 0) {
			content = content.substr(0, first_nl + 1) + "\n" + ext_line + "\n" + content.substr(first_nl + 1);
		} else {
			content = content + "\n" + ext_line + "\n";
		}
		write_file(p_scene_path, content);
	}
	return set_node_property(p_scene_path, p_node_name, "script", "ExtResource(\"" + res_id + "\")");
}

Dictionary VibeEditorToolBridge::set_project_setting(const String &p_section, const String &p_key, const Variant &p_value) {
	Dictionary out;
	String err;
	String abs_path = _resolve_safe_path("res://project.godot", err);
	if (!err.is_empty()) {
		out["ok"] = false;
		out["error"] = err;
		return out;
	}
	_push_undo(abs_path, "set_project_setting " + p_section + "/" + p_key);
	Ref<ConfigFile> cf;
	cf.instantiate();
	if (FileAccess::exists(abs_path)) {
		cf->load(abs_path);
	}
	cf->set_value(p_section, p_key, p_value);
	Error save_err = cf->save(abs_path);
	if (save_err != OK) {
		out["ok"] = false;
		out["error"] = "Failed to save project.godot";
		return out;
	}
	out["ok"] = true;
	return out;
}

Dictionary VibeEditorToolBridge::set_main_scene(const String &p_scene_path) {
	return set_project_setting("application", "run/main_scene", p_scene_path);
}

Dictionary VibeEditorToolBridge::add_input_action(const String &p_action_name, const PackedStringArray &p_keys) {
	Dictionary out;
	String err;
	String abs_path = _resolve_safe_path("res://project.godot", err);
	if (!err.is_empty()) {
		out["ok"] = false;
		out["error"] = err;
		return out;
	}
	_push_undo(abs_path, "add_input_action " + p_action_name);
	String content = FileAccess::exists(abs_path) ? FileAccess::get_file_as_string(abs_path) : "config_version=5\n";
	PackedStringArray ev_strs;
	for (int i = 0; i < p_keys.size(); i++) {
		String k = p_keys[i].strip_edges().to_upper();
		int keycode = 0;
		if (k.length() == 1 && k[0] >= 'A' && k[0] <= 'Z') {
			keycode = int(k[0]);
		} else if (k == "SPACE") {
			keycode = 32;
		} else if (k == "UP") {
			keycode = 4194320;
		} else if (k == "DOWN") {
			keycode = 4194322;
		} else if (k == "LEFT") {
			keycode = 4194319;
		} else if (k == "RIGHT") {
			keycode = 4194321;
		}
		if (keycode > 0) {
			ev_strs.push_back("Object(InputEventKey,\"resource_local_to_scene\":false,\"resource_name\":\"\",\"device\":-1,\"window_id\":0,\"alt_pressed\":false,\"shift_pressed\":false,\"ctrl_pressed\":false,\"meta_pressed\":false,\"pressed\":false,\"keycode\":" + itos(keycode) + ",\"physical_keycode\":" + itos(keycode) + ",\"key_label\":0,\"unicode\":0,\"location\":0,\"echo\":false,\"script\":null)");
		}
	}
	String entry = p_action_name + "={\n\"deadzone\": 0.2,\n\"events\": [" + String(", ").join(ev_strs) + "]\n}\n";
	if (!content.contains("[input]")) {
		content += "\n[input]\n\n" + entry;
	} else {
		int idx = content.find("[input]");
		int nl = content.find("\n", idx);
		if (nl >= 0) {
			content = content.substr(0, nl + 1) + entry + content.substr(nl + 1);
		} else {
			content += "\n" + entry;
		}
	}
	Ref<FileAccess> f = FileAccess::open(abs_path, FileAccess::WRITE);
	if (f.is_null()) {
		out["ok"] = false;
		out["error"] = "Failed to write project.godot";
		return out;
	}
	f->store_string(content);
	f->close();
	out["ok"] = true;
	return out;
}

Dictionary VibeEditorToolBridge::validate_scripts() const {
	Dictionary out;
	Array scripts;
	_collect_files_recursive(project_root, "", scripts, "gd");
	Array errors;
	String exe = OS::get_singleton()->get_executable_path();

	for (int i = 0; i < scripts.size(); i++) {
		String res_path = scripts[i];
		List<String> args;
		args.push_back("--headless");
		args.push_back("--path");
		args.push_back(project_root);
		args.push_back("--check-only");
		args.push_back("--script");
		args.push_back(res_path);
		String output;
		int exit_code = 0;
		OS::get_singleton()->execute(exe, args, &output, &exit_code, true);
		if (exit_code != 0 || output.contains("SCRIPT ERROR") || output.contains("Parse Error")) {
			Dictionary e;
			e["file"] = res_path;
			e["exit_code"] = exit_code;
			e["output"] = output.left(1000);
			errors.push_back(e);
		}
	}

	out["ok"] = errors.is_empty();
	out["checked_count"] = scripts.size();
	out["errors"] = errors;
	return out;
}

Dictionary VibeEditorToolBridge::run_playtest(double p_duration_sec, const Array &p_inputs, const String &p_shot_dir, const String &p_rendering_driver) {
	Dictionary out;
	String shot_dir = p_shot_dir.is_empty() ? project_root.path_join(".vibe/playtest_shots") : p_shot_dir;
	DirAccess::make_dir_recursive_absolute(shot_dir);

	// Determine main scene from project.godot
	String main_scene;
	String pg_path = project_root.path_join("project.godot");
	if (FileAccess::exists(pg_path)) {
		Ref<ConfigFile> cf;
		cf.instantiate();
		if (cf->load(pg_path) == OK) {
			main_scene = String(cf->get_value("application", "run/main_scene", ""));
		}
	}
	if (main_scene.is_empty()) {
		out["ok"] = false;
		out["error"] = "No application/run/main_scene configured in project.godot";
		return out;
	}

	// Write a lightweight self-contained playtest wrapper scene + script under .vibe/
	String vibe_dir = project_root.path_join(".vibe");
	DirAccess::make_dir_recursive_absolute(vibe_dir);

	String harness_gd = "extends Node\n\n"
			"var _elapsed := 0.0\n"
			"var _frames := 0\n"
			"var _shot_idx := 0\n"
			"var _duration := " + rtos(MAX(1.0, p_duration_sec)) + "\n"
			"var _shot_dir := \"" + shot_dir.c_escape() + "\"\n"
			"var _main_scene_path := \"" + main_scene.c_escape() + "\"\n\n"
			"func _ready() -> void:\n"
			"\tvar packed := load(_main_scene_path)\n"
			"\tif packed == null:\n"
			"\t\tprint(\"VIBE_PLAYTEST_ERROR: failed to load \" + _main_scene_path)\n"
			"\t\tget_tree().quit(2)\n"
			"\t\treturn\n"
			"\tvar inst = packed.instantiate()\n"
			"\tadd_child(inst)\n"
			"\tprint(\"VIBE_PLAYTEST_READY: \" + _main_scene_path)\n\n"
			"func _capture(tag: String) -> void:\n"
			"\tvar tex = get_viewport().get_texture()\n"
			"\tif tex == null:\n"
			"\t\treturn\n"
			"\tvar img = tex.get_image()\n"
			"\tif img != null and not img.is_empty():\n"
			"\t\tvar p = _shot_dir.path_join(\"shot_\" + tag + \".png\")\n"
			"\t\timg.save_png(p)\n"
			"\t\tprint(\"VIBE_PLAYTEST_SHOT: \" + p)\n\n"
			"func _send_key(keycode: int, pressed: bool) -> void:\n"
			"\tvar ev := InputEventKey.new()\n"
			"\tev.keycode = keycode\n"
			"\tev.physical_keycode = keycode\n"
			"\tev.pressed = pressed\n"
			"\tInput.parse_input_event(ev)\n\n"
			"func _process(delta: float) -> void:\n"
			"\t_elapsed += delta\n"
			"\t_frames += 1\n"
			"\tif _shot_idx == 0 and _elapsed >= 0.4:\n"
			"\t\t_shot_idx = 1\n"
			"\t\t_capture(\"01_start\")\n"
			"\t\t_send_key(KEY_W, true)\n"
			"\t\t_send_key(KEY_UP, true)\n"
			"\telif _shot_idx == 1 and _elapsed >= (_duration * 0.55):\n"
			"\t\t_shot_idx = 2\n"
			"\t\t_send_key(KEY_W, false)\n"
			"\t\t_send_key(KEY_UP, false)\n"
			"\t\t_send_key(KEY_D, true)\n"
			"\t\t_capture(\"02_mid\")\n"
			"\telif _elapsed >= _duration:\n"
			"\t\t_send_key(KEY_D, false)\n"
			"\t\t_capture(\"03_end\")\n"
			"\t\tprint(\"VIBE_PLAYTEST_DONE frames=\" + str(_frames) + \" fps=\" + str(Engine.get_frames_per_second()))\n"
			"\t\tget_tree().quit(0)\n";

	String harness_gd_path = vibe_dir.path_join("playtest_harness.gd");
	{
		Ref<FileAccess> f = FileAccess::open(harness_gd_path, FileAccess::WRITE);
		f->store_string(harness_gd);
	}

	String wrapper_tscn = "[gd_scene load_steps=2 format=3]\n\n"
			"[ext_resource type=\"Script\" path=\"res://.vibe/playtest_harness.gd\" id=\"1\"]\n\n"
			"[node name=\"VibePlaytestRoot\" type=\"Node\"]\n"
			"script = ExtResource(\"1\")\n";
	String wrapper_path = vibe_dir.path_join("playtest_wrapper.tscn");
	{
		Ref<FileAccess> f = FileAccess::open(wrapper_path, FileAccess::WRITE);
		f->store_string(wrapper_tscn);
	}

	String exe = OS::get_singleton()->get_executable_path();
	List<String> args;
	args.push_back("--path");
	args.push_back(project_root);
	String display_env = OS::get_singleton()->get_environment("DISPLAY");
	bool has_display = !display_env.is_empty();
#ifdef WINDOWS_ENABLED
	has_display = true;
#endif
	if (!has_display) {
		args.push_back("--headless");
	} else {
		args.push_back("--rendering-driver");
		args.push_back(p_rendering_driver.is_empty() ? "opengl3" : p_rendering_driver);
		args.push_back("--windowed");
		args.push_back("--resolution");
		args.push_back("1280x720");
	}
	args.push_back("res://.vibe/playtest_wrapper.tscn");

	String output;
	int exit_code = 0;
	OS::get_singleton()->execute(exe, args, &output, &exit_code, true);

	Array shots;
	Ref<DirAccess> sd = DirAccess::open(shot_dir);
	if (sd.is_valid()) {
		sd->list_dir_begin();
		String fn = sd->get_next();
		while (!fn.is_empty()) {
			if (fn.ends_with(".png")) {
				shots.push_back(shot_dir.path_join(fn));
			}
			fn = sd->get_next();
		}
		sd->list_dir_end();
		shots.sort();
	}

	bool has_script_err = output.contains("SCRIPT ERROR") || output.contains("Parse Error") || output.contains("VIBE_PLAYTEST_ERROR");
	out["ok"] = (exit_code == 0 && !has_script_err && output.contains("VIBE_PLAYTEST_DONE"));
	out["exit_code"] = exit_code;
	out["shots"] = shots;
	out["log"] = output.left(3000);
	return out;
}

Dictionary VibeEditorToolBridge::generate_3d_asset(const String &p_prompt, const String &p_category, const String &p_detail) {
	if (forgen.is_null()) {
		forgen.instantiate();
	}
	Dictionary res = forgen->generate_asset(p_prompt, p_category, p_detail, project_root);
	_refresh_editor_fs();
	return res;
}

Dictionary VibeEditorToolBridge::search_online_assets(const String &p_query, const String &p_type, const String &p_license_filter, int p_limit) {
	if (asset_finder.is_null()) {
		asset_finder.instantiate();
	}
	return asset_finder->search(p_query, p_type, p_license_filter, p_limit);
}

Dictionary VibeEditorToolBridge::download_online_asset(const String &p_source, const String &p_id, const String &p_download_url, const String &p_title, const String &p_type, const String &p_license, const String &p_author, const String &p_source_url) {
	if (asset_finder.is_null()) {
		asset_finder.instantiate();
	}
	Dictionary res = asset_finder->download_asset(p_source, p_id, p_download_url, p_title, p_type, p_license, p_author, p_source_url, project_root);
	_refresh_editor_fs();
	return res;
}

Dictionary VibeEditorToolBridge::import_megascans(const String &p_source_path) {
	if (asset_finder.is_null()) {
		asset_finder.instantiate();
	}
	Dictionary res = asset_finder->import_megascans(p_source_path, project_root);
	if (bool(res.get("ok", false))) {
		_refresh_editor_fs();
	}
	return res;
}

Dictionary VibeEditorToolBridge::modify_asset(const String &p_res_path, const Dictionary &p_mods) {
	if (asset_finder.is_null()) {
		asset_finder.instantiate();
	}
	Dictionary res = asset_finder->modify_asset(p_res_path, project_root, p_mods);
	_refresh_editor_fs();
	return res;
}

Dictionary VibeEditorToolBridge::undo_last_action() {
	Dictionary out;
	if (undo_stack.is_empty()) {
		out["ok"] = false;
		out["error"] = "Undo stack is empty.";
		return out;
	}
	UndoEntry entry = undo_stack[undo_stack.size() - 1];
	undo_stack.remove_at(undo_stack.size() - 1);
	if (entry.existed) {
		DirAccess::make_dir_recursive_absolute(entry.abs_path.get_base_dir());
		Ref<FileAccess> f = FileAccess::open(entry.abs_path, FileAccess::WRITE);
		if (f.is_valid()) {
			f->store_string(entry.previous_content);
			f->close();
		}
	} else if (FileAccess::exists(entry.abs_path)) {
		DirAccess::remove_absolute(entry.abs_path);
	}
	_refresh_editor_fs();
	out["ok"] = true;
	out["undone"] = entry.description;
	return out;
}

static Dictionary _make_tool_schema(const String &p_name, const String &p_desc, const Dictionary &p_props, const PackedStringArray &p_required) {
	Dictionary params;
	params["type"] = "object";
	params["properties"] = p_props;
	Array req;
	for (int i = 0; i < p_required.size(); i++) {
		req.push_back(p_required[i]);
	}
	params["required"] = req;

	Dictionary fn;
	fn["name"] = p_name;
	fn["description"] = p_desc;
	fn["parameters"] = params;

	Dictionary tool;
	tool["type"] = "function";
	tool["function"] = fn;
	return tool;
}

static Dictionary _prop_str(const String &p_desc) {
	Dictionary d;
	d["type"] = "string";
	d["description"] = p_desc;
	return d;
}

Array VibeEditorToolBridge::get_tool_schemas() const {
	Array tools;
	{
		Dictionary p;
		p["dir"] = _prop_str("Directory under res:// (default res://)");
		tools.push_back(_make_tool_schema("list_files", "List project files under res://", p, {}));
	}
	{
		Dictionary p;
		p["path"] = _prop_str("File path inside res://");
		tools.push_back(_make_tool_schema("read_file", "Read a text file inside res://", p, { "path" }));
	}
	{
		Dictionary p;
		p["path"] = _prop_str("File path inside res:// (e.g. res://main.tscn or res://player.gd)");
		p["content"] = _prop_str("Complete UTF-8 file contents");
		tools.push_back(_make_tool_schema("write_file", "Create or overwrite a file inside res:// (recorded in undo stack)", p, { "path", "content" }));
	}
	{
		Dictionary p;
		p["path"] = _prop_str("Scene path inside res:// (e.g. res://main.tscn)");
		p["root_type"] = _prop_str("Godot node class for root (e.g. Node3D)");
		p["root_name"] = _prop_str("Root node name (e.g. Main)");
		tools.push_back(_make_tool_schema("create_scene", "Create a new Godot 4 .tscn scene", p, { "path", "root_type", "root_name" }));
	}
	{
		Dictionary p;
		p["scene_path"] = _prop_str("Target .tscn path inside res://");
		p["parent_path"] = _prop_str("Parent node path in scene (e.g. '.' or 'Player')");
		p["node_type"] = _prop_str("Godot node class (e.g. CharacterBody3D, Camera3D, MeshInstance3D)");
		p["node_name"] = _prop_str("New node name");
		Dictionary props_schema;
		props_schema["type"] = "object";
		props_schema["description"] = "Optional node properties as key/value pairs";
		p["properties"] = props_schema;
		tools.push_back(_make_tool_schema("add_node", "Add a child node to an existing .tscn scene", p, { "scene_path", "parent_path", "node_type", "node_name" }));
	}
	{
		Dictionary p;
		p["scene_path"] = _prop_str("Target .tscn path inside res://");
		p["node_name"] = _prop_str("Target node name");
		p["script_path"] = _prop_str("GDScript path inside res://");
		tools.push_back(_make_tool_schema("attach_script", "Attach a GDScript to a node in a .tscn scene", p, { "scene_path", "node_name", "script_path" }));
	}
	{
		Dictionary p;
		p["scene_path"] = _prop_str("Main scene path inside res:// (e.g. res://main.tscn)");
		tools.push_back(_make_tool_schema("set_main_scene", "Set project.godot application/run/main_scene", p, { "scene_path" }));
	}
	{
		Dictionary p;
		p["action_name"] = _prop_str("Input action name (e.g. move_forward)");
		Dictionary keys_schema;
		keys_schema["type"] = "array";
		keys_schema["items"] = _prop_str("Key name like W, A, S, D, SPACE, UP, DOWN, LEFT, RIGHT");
		p["keys"] = keys_schema;
		tools.push_back(_make_tool_schema("add_input_action", "Add an input action with keyboard bindings to project.godot", p, { "action_name", "keys" }));
	}
	{
		Dictionary p;
		tools.push_back(_make_tool_schema("validate_scripts", "Syntax-check all .gd scripts in res:// using Godot --check-only", p, {}));
	}
	{
		Dictionary p;
		p["prompt"] = _prop_str("3D model description (e.g. 'tropical palm tree', 'unknown horror entity creature', 'red sports car')");
		p["category"] = _prop_str("Category: prop, nature, vehicle, architecture, character");
		p["detail"] = _prop_str("Detail preset: draft, standard, high");
		tools.push_back(_make_tool_schema("generate_3d_asset", "Generate a procedural 3D GLB + LOD model locally using Forgen into res://assets/generated/<slug>/ and return glb_path and scene_path (.tscn)", p, { "prompt" }));
	}
	{
		Dictionary p;
		p["query"] = _prop_str("Search keywords (e.g. 'dark concrete', 'night forest', 'sand beach')");
		p["type"] = _prop_str("Asset type: all, texture, hdri, model, audio");
		p["license_filter"] = _prop_str("License filter: cc0 (default) or all");
		tools.push_back(_make_tool_schema("search_online_assets", "Search free CC0/CC asset libraries (Poly Haven, ambientCG, Kenney, Sketchfab)", p, { "query" }));
	}
	{
		Dictionary p;
		p["source"] = _prop_str("Source name from search_online_assets (e.g. polyhaven, ambientcg)");
		p["id"] = _prop_str("Asset id from search_online_assets");
		p["download_url"] = _prop_str("Optional direct download_url from search results (empty ok for polyhaven)");
		p["title"] = _prop_str("Asset title");
		p["type"] = _prop_str("Asset type: texture, hdri, model");
		p["license"] = _prop_str("License string (e.g. CC0)");
		p["author"] = _prop_str("Author name");
		p["source_url"] = _prop_str("Source page URL");
		{
		Dictionary mp;
		mp["source_path"] = _prop_str("Absolute path to a user-downloaded Fab/Quixel Megascans folder or .zip (rejects UE-Only and Reference-Only licenses; gitignored)");
		tools.push_back(_make_tool_schema("import_megascans", "Import a locally downloaded Fab/Quixel Megascans surface, 3D scan, or Megaplant into res://assets/megascans/ with LODs and license enforcement", mp, { "source_path" }));
	}
	tools.push_back(_make_tool_schema("download_online_asset", "Download a free online asset into res://assets/online/ and automatically record its license in res://CREDITS.md", p, { "source", "id", "type" }));
	}
	{
		Dictionary p;
		p["res_path"] = _prop_str("Path to existing asset inside res:// (e.g. .glb, .tscn, .jpg)");
		Dictionary scale_s;
		scale_s["type"] = "array";
		scale_s["items"] = _prop_str("Number");
		p["scale"] = scale_s;
		p["recolor"] = _prop_str("Hex color tint like #223344");
		p["roughness"] = _prop_str("Roughness 0.0-1.0");
		p["metallic"] = _prop_str("Metallic 0.0-1.0");
		tools.push_back(_make_tool_schema("modify_asset", "Create a scaled/recolored/re-materialed variant of a generated or downloaded asset in res://assets/modified/", p, { "res_path" }));
	}
	{
		Dictionary p;
		p["title"] = _prop_str("Game title");
		Dictionary arr_s; arr_s["type"] = "array";
		p["acts"] = arr_s;
		p["scenes"] = arr_s;
		tools.push_back(_make_tool_schema("create_storyboard", "Create or update res://storyboards/main.json with Acts, Scenes, Beats, Objectives, Dialogue lines, and Thumbnail paths", p, { "title", "acts", "scenes" }));
	}
	{
		Dictionary p;
		tools.push_back(_make_tool_schema("get_storyboard", "Read res://storyboards/main.json (acts, scenes, beats, dialogue, approval status)", p, {}));
	}
	{
		Dictionary p;
		p["scene_id"] = _prop_str("Scene id in storyboard (e.g. scene_1)");
		Dictionary obj_s; obj_s["type"] = "object";
		p["patch"] = obj_s;
		tools.push_back(_make_tool_schema("update_storyboard_node", "Update fields (objective, dialogue, thumbnail, audio, duration) of a scene node in res://storyboards/main.json", p, { "scene_id", "patch" }));
	}
	{
		Dictionary p;
		tools.push_back(_make_tool_schema("install_terrain3d_addon", "Install the bundled MIT-licensed Terrain3D GDExtension addon into res://addons/terrain_3d/ for terrain sculpting, layered materials, and foliage instancing", p, {}));
	}
	tools.append_array(VibeMotionKitBridge::get_tool_schemas(project_root));
	return tools;
}

Dictionary VibeEditorToolBridge::execute_tool(const String &p_tool_name, const Dictionary &p_args) {
	if (p_tool_name == "list_files") {
		return list_files(String(p_args.get("dir", "res://")));
	} else if (p_tool_name == "read_file") {
		return read_file(String(p_args.get("path", "")));
	} else if (p_tool_name == "write_file") {
		String wp = p_args.has("path") ? String(p_args["path"]) : (p_args.has("res_path") ? String(p_args["res_path"]) : String(p_args.get("file_path", "")));
		return write_file(wp, String(p_args.get("content", "")));
	} else if (p_tool_name == "delete_file") {
		return delete_file(String(p_args.get("path", "")));
	} else if (p_tool_name == "create_scene") {
		return create_scene(String(p_args.get("path", "res://main.tscn")), String(p_args.get("root_type", "Node3D")), String(p_args.get("root_name", "Main")));
	} else if (p_tool_name == "add_node") {
		return add_node(String(p_args.get("scene_path", "")), String(p_args.get("parent_path", ".")), String(p_args.get("node_type", "Node3D")), String(p_args.get("node_name", "Node")), p_args.get("properties", Dictionary()));
	} else if (p_tool_name == "set_node_property") {
		return set_node_property(String(p_args.get("scene_path", "")), String(p_args.get("node_name", "")), String(p_args.get("property", "")), p_args.get("value", Variant()));
	} else if (p_tool_name == "attach_script") {
		return attach_script(String(p_args.get("scene_path", "")), String(p_args.get("node_name", "")), String(p_args.get("script_path", "")));
	} else if (p_tool_name == "set_main_scene") {
		return set_main_scene(String(p_args.get("scene_path", "")));
	} else if (p_tool_name == "add_input_action") {
		Array keys_arr = p_args.get("keys", Array());
		PackedStringArray keys;
		for (int i = 0; i < keys_arr.size(); i++) {
			keys.push_back(String(keys_arr[i]));
		}
		return add_input_action(String(p_args.get("action_name", "")), keys);
	} else if (p_tool_name == "validate_scripts") {
		return validate_scripts();
	} else if (p_tool_name == "generate_3d_asset") {
		return generate_3d_asset(String(p_args.get("prompt", "")), String(p_args.get("category", "prop")), String(p_args.get("detail", "standard")));
	} else if (p_tool_name == "search_online_assets") {
		return search_online_assets(String(p_args.get("query", "")), String(p_args.get("type", "all")), String(p_args.get("license_filter", "cc0")), int(p_args.get("limit", 8)));
	} else if (p_tool_name == "import_megascans") {
		return import_megascans(String(p_args.get("source_path", "")));
	} else if (p_tool_name == "download_online_asset") {
		return download_online_asset(
				String(p_args.get("source", "")),
				String(p_args.get("id", "")),
				String(p_args.get("download_url", "")),
				String(p_args.get("title", "")),
				String(p_args.get("type", "texture")),
				String(p_args.get("license", "CC0")),
				String(p_args.get("author", "Unknown")),
				String(p_args.get("source_url", "")));
	} else if (p_tool_name == "modify_asset") {
		return modify_asset(String(p_args.get("res_path", "")), p_args);
	} else if (p_tool_name == "create_storyboard") {
		return create_storyboard(String(p_args.get("title", "Vibe Game")), p_args.get("acts", Array()), p_args.get("scenes", Array()));
	} else if (p_tool_name == "get_storyboard") {
		return get_storyboard();
	} else if (p_tool_name == "update_storyboard_node") {
		return update_storyboard_node(String(p_args.get("scene_id", "")), p_args.get("patch", Dictionary()));
	} else if (p_tool_name == "install_terrain3d_addon") {
		return install_terrain3d_addon();
	} else if (p_tool_name == "undo_last_action") {
		return undo_last_action();
	}
	if (VibeMotionKitBridge::handles_tool(p_tool_name)) {
		return VibeMotionKitBridge::execute_tool(p_tool_name, p_args, project_root);
	}
	Dictionary out;
	out["ok"] = false;
	out["error"] = "Unknown tool: " + p_tool_name;
	return out;
}


Dictionary VibeEditorToolBridge::create_storyboard(const String &p_title, const Array &p_acts, const Array &p_scenes) {
	Dictionary out;
	if (project_root.is_empty()) {
		out["ok"] = false;
		out["error"] = "Project root is not set.";
		return out;
	}
	String dir_p = project_root.path_join("storyboards");
	DirAccess::make_dir_recursive_absolute(dir_p);
	DirAccess::make_dir_recursive_absolute(project_root.path_join("thumbnails"));
	String sb_path = dir_p.path_join("main.json");
	_push_undo(sb_path, "create_storyboard");

	Dictionary sb;
	sb["title"] = p_title.is_empty() ? "Vibe Game" : p_title;
	sb["approved"] = false;
	sb["acts"] = p_acts;
	sb["scenes"] = p_scenes;

	Ref<FileAccess> fa = FileAccess::open(sb_path, FileAccess::WRITE);
	if (fa.is_null()) {
		out["ok"] = false;
		out["error"] = "Failed to write res://storyboards/main.json";
		return out;
	}
	fa->store_string(JSON::stringify(sb, "\t"));
	_refresh_editor_fs();
	out["ok"] = true;
	out["path"] = "res://storyboards/main.json";
	out["acts"] = p_acts.size();
	out["scenes"] = p_scenes.size();
	return out;
}

Dictionary VibeEditorToolBridge::get_storyboard() const {
	Dictionary out;
	String sb_path = project_root.path_join("storyboards/main.json");
	if (!FileAccess::exists(sb_path)) {
		out["ok"] = false;
		out["error"] = "No storyboard found at res://storyboards/main.json";
		return out;
	}
	Variant parsed = JSON::parse_string(FileAccess::get_file_as_string(sb_path));
	if (parsed.get_type() != Variant::DICTIONARY) {
		out["ok"] = false;
		out["error"] = "Invalid storyboard JSON";
		return out;
	}
	out["ok"] = true;
	out["storyboard"] = parsed;
	return out;
}

Dictionary VibeEditorToolBridge::update_storyboard_node(const String &p_scene_id, const Dictionary &p_patch) {
	Dictionary cur = get_storyboard();
	if (!bool(cur.get("ok", false))) {
		return cur;
	}
	Dictionary sb = cur["storyboard"];
	Array scenes = sb.get("scenes", Array());
	bool found = false;
	for (int i = 0; i < scenes.size(); i++) {
		Dictionary sc = scenes[i];
		if (String(sc.get("id", "")) == p_scene_id) {
			Array keys = p_patch.keys();
			for (int k = 0; k < keys.size(); k++) {
				sc[keys[k]] = p_patch[keys[k]];
			}
			scenes[i] = sc;
			found = true;
			break;
		}
	}
	if (!found) {
		Dictionary out;
		out["ok"] = false;
		out["error"] = "Scene id not found: " + p_scene_id;
		return out;
	}
	sb["scenes"] = scenes;
	String sb_path = project_root.path_join("storyboards/main.json");
	Ref<FileAccess> fa = FileAccess::open(sb_path, FileAccess::WRITE);
	if (fa.is_valid()) {
		fa->store_string(JSON::stringify(sb, "\t"));
	}
	Dictionary out;
	out["ok"] = true;
	out["scene_id"] = p_scene_id;
	return out;
}

Dictionary VibeEditorToolBridge::install_terrain3d_addon() {
	Dictionary out;
	if (project_root.is_empty()) {
		out["ok"] = false;
		out["error"] = "Project root is not set.";
		return out;
	}
	Vector<String> src_candidates;
	String exe_dir = OS::get_singleton()->get_executable_path().get_base_dir();
	src_candidates.push_back(exe_dir.path_join("sidecars/addons/terrain_3d"));
	src_candidates.push_back(exe_dir.path_join("../sidecars/addons/terrain_3d"));
	src_candidates.push_back("/workspace/vibe/sidecars/addons/terrain_3d");
	String src;
	for (const String &c : src_candidates) {
		if (FileAccess::exists(c.path_join("plugin.cfg"))) {
			src = c;
			break;
		}
	}
	if (src.is_empty()) {
		out["ok"] = false;
		out["error"] = "Bundled MIT Terrain3D addon not found in sidecars/addons/terrain_3d";
		return out;
	}
	String dst = project_root.path_join("addons/terrain_3d");
	DirAccess::make_dir_recursive_absolute(dst);
	Ref<DirAccess> da = DirAccess::create(DirAccess::ACCESS_FILESYSTEM);
	Error err = da->copy_dir(src, dst);
	if (err != OK) {
		out["ok"] = false;
		out["error"] = "Failed copying Terrain3D addon";
		return out;
	}
	out["ok"] = true;
	out["path"] = "res://addons/terrain_3d";
	out["license"] = "MIT (Tokisan Games Terrain3D)";
	return out;
}

void VibeEditorToolBridge::_bind_methods() {
	ClassDB::bind_method(D_METHOD("set_project_root", "abs_path"), &VibeEditorToolBridge::set_project_root);
	ClassDB::bind_method(D_METHOD("get_project_root"), &VibeEditorToolBridge::get_project_root);
	ClassDB::bind_method(D_METHOD("get_tool_schemas"), &VibeEditorToolBridge::get_tool_schemas);
	ClassDB::bind_method(D_METHOD("execute_tool", "tool_name", "args"), &VibeEditorToolBridge::execute_tool);
	ClassDB::bind_method(D_METHOD("list_files", "dir"), &VibeEditorToolBridge::list_files, DEFVAL("res://"));
	ClassDB::bind_method(D_METHOD("read_file", "res_path"), &VibeEditorToolBridge::read_file);
	ClassDB::bind_method(D_METHOD("write_file", "res_path", "content"), &VibeEditorToolBridge::write_file);
	ClassDB::bind_method(D_METHOD("delete_file", "res_path"), &VibeEditorToolBridge::delete_file);
	ClassDB::bind_method(D_METHOD("create_scene", "res_path", "root_type", "root_name"), &VibeEditorToolBridge::create_scene, DEFVAL("Node3D"), DEFVAL("Main"));
	ClassDB::bind_method(D_METHOD("add_node", "scene_path", "parent_path", "node_type", "node_name", "properties"), &VibeEditorToolBridge::add_node, DEFVAL(Dictionary()));
	ClassDB::bind_method(D_METHOD("set_node_property", "scene_path", "node_name", "property", "value"), &VibeEditorToolBridge::set_node_property);
	ClassDB::bind_method(D_METHOD("attach_script", "scene_path", "node_name", "script_path"), &VibeEditorToolBridge::attach_script);
	ClassDB::bind_method(D_METHOD("set_main_scene", "scene_path"), &VibeEditorToolBridge::set_main_scene);
	ClassDB::bind_method(D_METHOD("add_input_action", "action_name", "keys"), &VibeEditorToolBridge::add_input_action);
	ClassDB::bind_method(D_METHOD("validate_scripts"), &VibeEditorToolBridge::validate_scripts);
	ClassDB::bind_method(D_METHOD("run_playtest", "duration_sec", "inputs", "shot_dir", "rendering_driver"), &VibeEditorToolBridge::run_playtest, DEFVAL(2.5), DEFVAL(Array()), DEFVAL(""), DEFVAL("opengl3"));
	ClassDB::bind_method(D_METHOD("generate_3d_asset", "prompt", "category", "detail"), &VibeEditorToolBridge::generate_3d_asset, DEFVAL("prop"), DEFVAL("standard"));
	ClassDB::bind_method(D_METHOD("search_online_assets", "query", "type", "license_filter", "limit"), &VibeEditorToolBridge::search_online_assets, DEFVAL("all"), DEFVAL("cc0"), DEFVAL(8));
	ClassDB::bind_method(D_METHOD("download_online_asset", "source", "id", "download_url", "title", "type", "license", "author", "source_url"), &VibeEditorToolBridge::download_online_asset);
	ClassDB::bind_method(D_METHOD("modify_asset", "res_path", "mods"), &VibeEditorToolBridge::modify_asset);
	ClassDB::bind_method(D_METHOD("create_storyboard", "title", "acts", "scenes"), &VibeEditorToolBridge::create_storyboard);
	ClassDB::bind_method(D_METHOD("get_storyboard"), &VibeEditorToolBridge::get_storyboard);
	ClassDB::bind_method(D_METHOD("update_storyboard_node", "scene_id", "patch"), &VibeEditorToolBridge::update_storyboard_node);
	ClassDB::bind_method(D_METHOD("install_terrain3d_addon"), &VibeEditorToolBridge::install_terrain3d_addon);
	ClassDB::bind_method(D_METHOD("undo_last_action"), &VibeEditorToolBridge::undo_last_action);
	ClassDB::bind_method(D_METHOD("get_undo_stack_size"), &VibeEditorToolBridge::get_undo_stack_size);
}
