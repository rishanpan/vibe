/**************************************************************************/
/*  storyboard_view.h                                                     */
/**************************************************************************/
/*  Vibe — Phase 4 Storyboard Node Graph                                  */
/*  Matches /workspace/vibe/docs/vibe-ui-2.png: Acts, Scenes, Beats,      */
/*  Sketch Thumbnails, Dialogue Lines, Editable (Advanced) & Approvable   */
/*  (Vibe Mode). Persists to res://storyboards/main.json.                 */
/**************************************************************************/

#pragma once

#include "core/variant/dictionary.h"
#include "scene/gui/box_container.h"
#include "scene/gui/button.h"
#include "scene/gui/graph_edit.h"
#include "scene/gui/graph_node.h"
#include "scene/gui/label.h"
#include "scene/gui/line_edit.h"
#include "scene/gui/text_edit.h"
#include "scene/gui/texture_rect.h"

class VibeStoryboardView : public VBoxContainer {
	GDCLASS(VibeStoryboardView, VBoxContainer);

private:
	String project_root;
	Dictionary storyboard_data;
	bool editable_mode = true; // true = Advanced editable, false = Vibe approvable

	HBoxContainer *toolbar = nullptr;
	Button *btn_new_act = nullptr;
	Button *btn_new_scene = nullptr;
	Button *btn_auto_layout = nullptr;
	Button *btn_refresh = nullptr;
	Button *btn_approve = nullptr;
	Label *status_pill = nullptr;

	GraphEdit *graph = nullptr;

	void _rebuild_graph();
	void _save_to_disk();
	void _on_new_act_pressed();
	void _on_new_scene_pressed();
	void _on_auto_layout_pressed();
	void _on_refresh_pressed();
	void _on_approve_pressed();
	void _on_node_text_changed(const String &p_new_text, const String &p_scene_id, const String &p_field);

protected:
	static void _bind_methods();

public:
	void set_project_root(const String &p_abs_path);
	void set_editable(bool p_editable);
	void reload_from_disk();
	Dictionary get_storyboard_data() const { return storyboard_data; }

	VibeStoryboardView();
};
