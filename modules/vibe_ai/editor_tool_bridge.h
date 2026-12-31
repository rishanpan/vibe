#pragma once

#include "core/object/ref_counted.h"
#include "core/templates/vector.h"
#include "core/variant/array.h"
#include "asset_finder.h"
#include "forgen_client.h"
#include "core/variant/dictionary.h"

class VibeEditorToolBridge : public RefCounted {
	GDCLASS(VibeEditorToolBridge, RefCounted);

private:
	struct UndoEntry {
		String description;
		String abs_path;
		bool existed = false;
		String previous_content;
	};

	String project_root;
	Vector<UndoEntry> undo_stack;
	Ref<VibeForgenClient> forgen;
	Ref<VibeAssetFinder> asset_finder;

	String _resolve_safe_path(const String &p_res_path, String &r_error) const;
	void _push_undo(const String &p_abs_path, const String &p_description);
	void _refresh_editor_fs() const;
	static void _collect_files_recursive(const String &p_root, const String &p_rel_dir, Array &r_out, const String &p_ext_filter = String());
	static String _format_tscn_value(const Variant &p_val);

protected:
	static void _bind_methods();

public:
	void set_project_root(const String &p_abs_path);
	String get_project_root() const;

	Array get_tool_schemas() const;
	Dictionary execute_tool(const String &p_tool_name, const Dictionary &p_args);

	// Individual tool implementations (also directly callable for unit tests)
	Dictionary list_files(const String &p_dir = "res://") const;
	Dictionary read_file(const String &p_res_path) const;
	Dictionary write_file(const String &p_res_path, const String &p_content);
	Dictionary delete_file(const String &p_res_path);
	Dictionary create_scene(const String &p_res_path, const String &p_root_type = "Node3D", const String &p_root_name = "Main");
	Dictionary add_node(const String &p_scene_path, const String &p_parent_path, const String &p_node_type, const String &p_node_name, const Dictionary &p_properties = Dictionary());
	Dictionary set_node_property(const String &p_scene_path, const String &p_node_name, const String &p_property, const Variant &p_value);
	Dictionary attach_script(const String &p_scene_path, const String &p_node_name, const String &p_script_path);
	Dictionary set_main_scene(const String &p_scene_path);
	Dictionary set_project_setting(const String &p_section, const String &p_key, const Variant &p_value);
	Dictionary add_input_action(const String &p_action_name, const PackedStringArray &p_keys);
	Dictionary validate_scripts() const;
	Dictionary run_playtest(double p_duration_sec = 2.5, const Array &p_inputs = Array(), const String &p_shot_dir = "", const String &p_rendering_driver = "opengl3");
	Dictionary generate_3d_asset(const String &p_prompt, const String &p_category = "prop", const String &p_detail = "standard");
	Dictionary search_online_assets(const String &p_query, const String &p_type = "all", const String &p_license_filter = "cc0", int p_limit = 8);
	Dictionary download_online_asset(const String &p_source, const String &p_id, const String &p_download_url, const String &p_title, const String &p_type, const String &p_license, const String &p_author, const String &p_source_url);
	Dictionary import_megascans(const String &p_source_path);
	Dictionary modify_asset(const String &p_res_path, const Dictionary &p_mods);
	Dictionary create_storyboard(const String &p_title, const Array &p_acts, const Array &p_scenes);
	Dictionary get_storyboard() const;
	Dictionary update_storyboard_node(const String &p_scene_id, const Dictionary &p_patch);
	Dictionary install_terrain3d_addon();
	Ref<VibeForgenClient> get_forgen_client() const { return forgen; }
	Ref<VibeAssetFinder> get_asset_finder() const { return asset_finder; }
	Dictionary undo_last_action();
	int get_undo_stack_size() const { return undo_stack.size(); }

	VibeEditorToolBridge();
};
