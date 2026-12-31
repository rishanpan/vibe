#pragma once

#include "core/io/config_file.h"
#include "core/io/dir_access.h"
#include "core/os/os.h"
#include "modules/gdscript/gdscript.h"
#include "core/io/file_access.h"
#include "core/io/json.h"
#include "core/object/script_language.h"
#include "core/variant/array.h"
#include "core/variant/dictionary.h"

// Plug-in interface for the Vibe motion and physics kit (locomotion, mocap
// retargeting, ragdolls, raycast vehicles and physics material presets).
// Included by VibeEditorToolBridge:
//   1) VibeMotionKitBridge::install_kit_files(project_root, src_vibe_kit_dir) in set_project_root().
//   2) Append VibeMotionKitBridge::get_tool_schemas() in get_tool_schemas().
//   3) Dispatch handles_tool() names to VibeMotionKitBridge::execute_tool().
class VibeMotionKitBridge {
	static String _find_kit_file(const String &p_project_root, const String &p_rel) {
		Vector<String> candidates;
		if (!p_project_root.is_empty()) {
			candidates.push_back(p_project_root.path_join("vibe_kit").path_join(p_rel));
		}
		String exe_dir = OS::get_singleton()->get_executable_path().get_base_dir();
		candidates.push_back(exe_dir.path_join("sidecars/vibe_kit").path_join(p_rel));
		candidates.push_back(exe_dir.path_join("../sidecars/vibe_kit").path_join(p_rel));
		for (const String &c : candidates) {
			if (FileAccess::exists(c)) {
				return c;
			}
		}
		return String();
	}

public:
	static void install_kit_files(const String &p_project_root, const String &p_src_vibe_kit_dir) {
		if (p_project_root.is_empty() || p_src_vibe_kit_dir.is_empty()) {
			return;
		}
		String dst = p_project_root.path_join("vibe_kit");
		DirAccess::make_dir_recursive_absolute(dst);
		const char *files[] = {
			"vibe_locomotion.gd", "vibe_mocap_retarget.gd", "vibe_physics.gd",
			"vibe_motion_tools.gd", "motion_tools.json"
		};
		for (const char *rel : files) {
			String src = p_src_vibe_kit_dir.path_join(rel);
			if (!FileAccess::exists(src)) {
				continue;
			}
			String content = FileAccess::get_file_as_string(src);
			Ref<FileAccess> fa = FileAccess::open(dst.path_join(rel), FileAccess::WRITE);
			if (fa.is_valid()) {
				fa->store_string(content);
			}
		}
		// The locomotion, ragdoll and vehicle helpers are tuned for Jolt Physics.
		String project_file = p_project_root.path_join("project.godot");
		if (FileAccess::exists(project_file)) {
			Ref<ConfigFile> cf;
			cf.instantiate();
			if (cf->load(project_file) == OK && String(cf->get_value("physics", "3d/physics_engine", "")) != "Jolt Physics") {
				cf->set_value("physics", "3d/physics_engine", "Jolt Physics");
				cf->save(project_file);
			}
		}
	}

	static bool handles_tool(const String &p_tool_name) {
		return p_tool_name == "add_character_controller" || p_tool_name == "import_mocap" ||
				p_tool_name == "enable_ragdoll" || p_tool_name == "add_vehicle" ||
				p_tool_name == "set_physics_material";
	}

	static Array get_tool_schemas(const String &p_project_root) {
		Array out;
		String path = _find_kit_file(p_project_root, "motion_tools.json");
		if (path.is_empty()) {
			return out;
		}
		Variant parsed = JSON::parse_string(FileAccess::get_file_as_string(path));
		if (parsed.get_type() != Variant::ARRAY) {
			return out;
		}
		Array tools = parsed;
		for (int i = 0; i < tools.size(); i++) {
			if (tools[i].get_type() != Variant::DICTIONARY) {
				continue;
			}
			Dictionary d = tools[i];
			Dictionary fn;
			fn["name"] = d.get("name", "");
			fn["description"] = d.get("description", "");
			fn["parameters"] = d.get("inputSchema", d.get("parameters", Dictionary()));
			Dictionary tool;
			tool["type"] = "function";
			tool["function"] = fn;
			out.push_back(tool);
		}
		return out;
	}

	static Dictionary execute_tool(const String &p_tool_name, const Dictionary &p_args, const String &p_project_root) {
		Dictionary res;
		String path = _find_kit_file(p_project_root, "vibe_motion_tools.gd");
		if (path.is_empty()) {
			res["ok"] = false;
			res["error"] = "Motion kit script vibe_motion_tools.gd is not installed.";
			return res;
		}
		String source = FileAccess::get_file_as_string(path);
		Ref<GDScript> script;
		script.instantiate();
		script->set_source_code(source);
		if (script->reload() != OK) {
			res["ok"] = false;
			res["error"] = "Motion kit script failed to compile.";
			return res;
		}
		Variant result = script->call("execute", p_tool_name, p_args, p_project_root);
		if (result.get_type() != Variant::DICTIONARY) {
			res["ok"] = false;
			res["error"] = "Motion tool did not return a result.";
			return res;
		}
		return result;
	}
};
