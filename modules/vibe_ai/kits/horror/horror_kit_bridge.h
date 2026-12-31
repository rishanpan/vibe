#pragma once

#include "core/io/dir_access.h"
#include "core/io/file_access.h"
#include "core/io/json.h"
#include "core/variant/array.h"
#include "core/variant/dictionary.h"

// Plug-in interface for the Vibe Horror Kit.
// Designed to be included by VibeEditorToolBridge with zero merge friction:
//   1) Call VibeHorrorKitBridge::install_kit_files(project_root, src_vibe_kit_dir) in set_project_root().
//   2) Append VibeHorrorKitBridge::get_tool_schemas() in get_tool_schemas().
//   3) Dispatch "add_fog_atmosphere", "add_horror_entity", and "configure_scare_director" to VibeHorrorKitBridge::execute_tool().
class VibeHorrorKitBridge {
public:
	static String get_planner_prompt_guidance() {
		return "HORROR KIT (res://vibe_kit/horror/):\n"
			   "- For mist/fog horror games (Silent Hill-style), call add_fog_atmosphere (visibility_range 8..15m),\n"
			   "  add_horror_entity with presence='hidden_in_fog', and configure_scare_director with presence='hidden_in_fog'.\n"
			   "- Keep the creature mostly hidden at the edge of fog visibility: tall dark silhouette, faint reflective eyes,\n"
			   "  heavy 3D footsteps and twig snaps circling the player, retreating into the mist when lit by the flashlight,\n"
			   "  and reserving split-second shadowed reveals for peak tension.\n"
			   "- Register cover_points (tree, fog_bank, doorway, corner, ceiling, shadow) so the Scare Director never\n"
			   "  leaves the monster standing fully lit in the open.\n";
	}

	static void install_kit_files(const String &p_project_root, const String &p_src_vibe_kit_dir) {
		String src_horror = p_src_vibe_kit_dir.path_join("horror");
		if (!DirAccess::dir_exists_absolute(src_horror)) {
			return;
		}
		String dst_horror = p_project_root.path_join("vibe_kit/horror");
		DirAccess::make_dir_recursive_absolute(dst_horror.path_join("assets"));
		DirAccess::make_dir_recursive_absolute(dst_horror.path_join("shaders"));

		const char *text_files[] = {
			"fog_atmosphere.gd",
			"horror_audio.gd",
			"horror_creature.gd",
			"horror_hiding_spot.gd",
			"horror_presence_fx.gd",
			"scare_director.gd",
			"horror_kit.gd",
			"CREDITS.md",
			"shaders/horror_presence.gdshader",
			"shaders/rolling_mist.gdshader",
			"shaders/dead_eye.gdshader",
			"shaders/dead_skin.gdshader",
		};
		for (const char *rel : text_files) {
			String s = src_horror.path_join(rel);
			if (FileAccess::exists(s)) {
				String content = FileAccess::get_file_as_string(s);
				Ref<FileAccess> fa = FileAccess::open(dst_horror.path_join(rel), FileAccess::WRITE);
				if (fa.is_valid()) {
					fa->store_string(content);
				}
			}
		}
		// Binary GLB creature asset
		String src_glb = src_horror.path_join("assets/stalker_creature.glb");
		if (FileAccess::exists(src_glb)) {
			PackedByteArray bytes = FileAccess::get_file_as_bytes(src_glb);
			Ref<FileAccess> fa = FileAccess::open(dst_horror.path_join("assets/stalker_creature.glb"), FileAccess::WRITE);
			if (fa.is_valid()) {
				fa->store_buffer(bytes);
			}
		}
	}

	static bool handles_tool(const String &p_tool_name) {
		return p_tool_name == "add_fog_atmosphere" || p_tool_name == "add_horror_entity" || p_tool_name == "configure_scare_director";
	}

	static Array get_tool_schemas(const String &p_schema_json_path = "modules/vibe_ai/kits/horror/horror_kit_tools.json") {
		Array out;
		if (!FileAccess::exists(p_schema_json_path)) {
			return out;
		}
		String raw = FileAccess::get_file_as_string(p_schema_json_path);
		Variant parsed = JSON::parse_string(raw);
		if (parsed.get_type() == Variant::DICTIONARY) {
			Dictionary d = parsed;
			if (d.has("tools") && d["tools"].get_type() == Variant::ARRAY) {
				out = d["tools"];
			}
		}
		return out;
	}

	static Dictionary execute_tool(const String &p_tool_name, const Dictionary &p_args, const String &p_project_root) {
		Dictionary res;
		if (p_project_root.is_empty()) {
			res["ok"] = false;
			res["error"] = "Project root is not set.";
			return res;
		}
		String cfg_dir = p_project_root.path_join("vibe_kit/horror");
		DirAccess::make_dir_recursive_absolute(cfg_dir);

		if (p_tool_name == "add_fog_atmosphere") {
			String cfg_path = cfg_dir.path_join("fog_config.json");
			Ref<FileAccess> fa = FileAccess::open(cfg_path, FileAccess::WRITE);
			if (fa.is_valid()) {
				fa->store_string(JSON::stringify(p_args, "  "));
			}
			res["ok"] = true;
			res["config_path"] = "res://vibe_kit/horror/fog_config.json";
			res["gdscript_snippet"] = "var fog = VibeHorrorKit.add_fog_atmosphere(self, config)";
			return res;
		}
		if (p_tool_name == "add_horror_entity") {
			String cfg_path = cfg_dir.path_join("entity_config.json");
			Ref<FileAccess> fa = FileAccess::open(cfg_path, FileAccess::WRITE);
			if (fa.is_valid()) {
				fa->store_string(JSON::stringify(p_args, "  "));
			}
			res["ok"] = true;
			res["config_path"] = "res://vibe_kit/horror/entity_config.json";
			res["gdscript_snippet"] = "var entity = VibeHorrorKit.add_horror_entity(self, config)";
			return res;
		}
		if (p_tool_name == "configure_scare_director") {
			String cfg_path = cfg_dir.path_join("director_config.json");
			Ref<FileAccess> fa = FileAccess::open(cfg_path, FileAccess::WRITE);
			if (fa.is_valid()) {
				fa->store_string(JSON::stringify(p_args, "  "));
			}
			res["ok"] = true;
			res["config_path"] = "res://vibe_kit/horror/director_config.json";
			res["gdscript_snippet"] = "var director = VibeHorrorKit.configure_scare_director(self, player, camera, flashlight, entity, config)";
			return res;
		}
		res["ok"] = false;
		res["error"] = "Unknown horror kit tool: " + p_tool_name;
		return res;
	}
};
