#include "core/object/callable_mp.h"
#include "core/object/class_db.h"
#include "storyboard_view.h"

#include "core/io/dir_access.h"
#include "core/io/file_access.h"
#include "core/io/image.h"
#include "core/io/json.h"
#include "scene/resources/image_texture.h"
#include "scene/resources/style_box_flat.h"

VibeStoryboardView::VibeStoryboardView() {
	set_v_size_flags(Control::SIZE_EXPAND_FILL);
	set_h_size_flags(Control::SIZE_EXPAND_FILL);
	add_theme_constant_override("separation", 6);

	toolbar = memnew(HBoxContainer);
	toolbar->add_theme_constant_override("separation", 8);

	btn_new_act = memnew(Button);
	btn_new_act->set_text("+ New Act");
	btn_new_act->connect("pressed", callable_mp(this, &VibeStoryboardView::_on_new_act_pressed));
	toolbar->add_child(btn_new_act);

	btn_new_scene = memnew(Button);
	btn_new_scene->set_text("+ New Scene");
	btn_new_scene->connect("pressed", callable_mp(this, &VibeStoryboardView::_on_new_scene_pressed));
	toolbar->add_child(btn_new_scene);

	btn_auto_layout = memnew(Button);
	btn_auto_layout->set_text("Auto-Layout");
	btn_auto_layout->connect("pressed", callable_mp(this, &VibeStoryboardView::_on_auto_layout_pressed));
	toolbar->add_child(btn_auto_layout);

	btn_refresh = memnew(Button);
	btn_refresh->set_text("Reload");
	btn_refresh->connect("pressed", callable_mp(this, &VibeStoryboardView::_on_refresh_pressed));
	toolbar->add_child(btn_refresh);

	Control *spacer = memnew(Control);
	spacer->set_h_size_flags(Control::SIZE_EXPAND_FILL);
	toolbar->add_child(spacer);

	status_pill = memnew(Label);
	status_pill->set_text("Draft");
	toolbar->add_child(status_pill);

	btn_approve = memnew(Button);
	btn_approve->set_text("Approve Storyboard");
	btn_approve->connect("pressed", callable_mp(this, &VibeStoryboardView::_on_approve_pressed));
	toolbar->add_child(btn_approve);

	add_child(toolbar);

	graph = memnew(GraphEdit);
	graph->set_v_size_flags(Control::SIZE_EXPAND_FILL);
	graph->set_h_size_flags(Control::SIZE_EXPAND_FILL);
	graph->set_show_grid(true);
	graph->set_grid_pattern(GraphEdit::GRID_PATTERN_DOTS);
	graph->set_minimap_enabled(false);
	add_child(graph);
}

void VibeStoryboardView::set_project_root(const String &p_abs_path) {
	project_root = p_abs_path;
	reload_from_disk();
}

void VibeStoryboardView::set_editable(bool p_editable) {
	editable_mode = p_editable;
	if (btn_new_act) {
		btn_new_act->set_visible(editable_mode);
	}
	if (btn_new_scene) {
		btn_new_scene->set_visible(editable_mode);
	}
	_rebuild_graph();
}

void VibeStoryboardView::reload_from_disk() {
	storyboard_data.clear();
	if (project_root.is_empty()) {
		_rebuild_graph();
		return;
	}
	String sb_path = project_root.path_join("storyboards/main.json");
	if (FileAccess::exists(sb_path)) {
		String raw = FileAccess::get_file_as_string(sb_path);
		Variant parsed = JSON::parse_string(raw);
		if (parsed.get_type() == Variant::DICTIONARY) {
			storyboard_data = parsed;
		}
	}
	_rebuild_graph();
}

void VibeStoryboardView::_save_to_disk() {
	if (project_root.is_empty()) {
		return;
	}
	String dir_p = project_root.path_join("storyboards");
	DirAccess::make_dir_recursive_absolute(dir_p);
	String sb_path = dir_p.path_join("main.json");
	Ref<FileAccess> f = FileAccess::open(sb_path, FileAccess::WRITE);
	if (f.is_valid()) {
		f->store_string(JSON::stringify(storyboard_data, "\t"));
	}
}

void VibeStoryboardView::_rebuild_graph() {
	if (!graph) {
		return;
	}
	graph->clear_connections();
	for (int i = graph->get_child_count() - 1; i >= 0; i--) {
		GraphNode *gn = Object::cast_to<GraphNode>(graph->get_child(i));
		if (gn) {
			graph->remove_child(gn);
			memdelete(gn);
		}
	}

	bool approved = storyboard_data.get("approved", false);
	if (status_pill) {
		status_pill->set_text(approved ? "Approved" : "Draft");
	}
	if (btn_approve) {
		btn_approve->set_text(approved ? "Approved (Click to Unapprove)" : "Approve Storyboard");
	}

	Array acts = storyboard_data.get("acts", Array());
	Array scenes = storyboard_data.get("scenes", Array());
	if (acts.is_empty() && scenes.is_empty()) {
		GraphNode *empty_node = memnew(GraphNode);
		empty_node->set_name("empty_hint");
		empty_node->set_title("Storyboard Empty");
		empty_node->set_position_offset(Vector2(60, 60));
		empty_node->set_custom_minimum_size(Vector2(320, 100));
		Label *hint = memnew(Label);
		hint->set_text("Generate a game with Vibe AI (Planner creates\nActs, Scenes, Beats & Dialogue) or click + New Act.");
		empty_node->add_child(hint);
		graph->add_child(empty_node);
		return;
	}

	const Color act_colors[3] = {
		Color(0.22f, 0.72f, 0.92f), // Cyan (Act 1)
		Color(0.28f, 0.80f, 0.62f), // Teal (Act 2)
		Color(0.64f, 0.48f, 0.94f), // Violet (Act 3)
	};

	// Layout acts as columns, scenes stacked underneath each act (matching vibe-ui-2.png)
	HashMap<String, int> act_col_map;
	for (int a = 0; a < acts.size(); a++) {
		Dictionary act = acts[a];
		String act_id = act.get("id", "act_" + itos(a + 1));
		String act_title = act.get("title", "Act " + itos(a + 1));
		String act_sub = act.get("subtitle", storyboard_data.get("title", "Vibe Game"));
		act_col_map[act_id] = a;

		GraphNode *gn = memnew(GraphNode);
		gn->set_name(act_id);
		gn->set_title(act_title);
		gn->set_position_offset(Vector2(40 + a * 340, 30));
		gn->set_custom_minimum_size(Vector2(290, 72));

		Ref<StyleBoxFlat> sb_title;
		sb_title.instantiate();
		sb_title->set_bg_color(act_colors[a % 3].darkened(0.45f));
		sb_title->set_border_color(act_colors[a % 3]);
		sb_title->set_border_width(SIDE_TOP, 4);
		sb_title->set_corner_radius_all(6);
		sb_title->set_content_margin_all(8);
		gn->add_theme_style_override("titlebar", sb_title);

		Label *sub = memnew(Label);
		sub->set_text(act_sub);
		sub->add_theme_color_override("font_color", Color(0.75f, 0.80f, 0.86f));
		gn->add_child(sub);
		gn->set_slot(0, true, 0, act_colors[a % 3], true, 0, act_colors[a % 3]);
		graph->add_child(gn);
	}

	HashMap<String, int> act_scene_row;
	String prev_scene_node;
	for (int s = 0; s < scenes.size(); s++) {
		Dictionary sc = scenes[s];
		String sc_id = sc.get("id", "scene_" + itos(s + 1));
		String act_id = sc.get("act_id", acts.size() > 0 ? String(Dictionary(acts[0]).get("id", "act_1")) : "act_1");
		int col = act_col_map.has(act_id) ? act_col_map[act_id] : (s / 2);
		int row = act_scene_row.has(act_id) ? act_scene_row[act_id] : 0;
		act_scene_row[act_id] = row + 1;

		GraphNode *gn = memnew(GraphNode);
		gn->set_name(sc_id);
		gn->set_title(sc.get("title", "Scene " + itos(s + 1)));
		gn->set_position_offset(Vector2(40 + col * 340, 145 + row * 290));
		gn->set_custom_minimum_size(Vector2(290, 245));

		// Sketch thumbnail (16:9)
		TextureRect *thumb = memnew(TextureRect);
		thumb->set_custom_minimum_size(Vector2(264, 118));
		thumb->set_expand_mode(TextureRect::EXPAND_IGNORE_SIZE);
		thumb->set_stretch_mode(TextureRect::STRETCH_KEEP_ASPECT_COVERED);
		String thumb_rel = sc.get("thumbnail", "res://thumbnails/" + sc_id + ".png");
		String thumb_abs = thumb_rel.begins_with("res://") ? project_root.path_join(thumb_rel.substr(6)) : thumb_rel;
		if (!project_root.is_empty() && FileAccess::exists(thumb_abs)) {
			Ref<Image> img = Image::load_from_file(thumb_abs);
			if (img.is_valid() && !img->is_empty()) {
				thumb->set_texture(ImageTexture::create_from_image(img));
			}
		}
		gn->add_child(thumb);

		String obj = sc.get("objective", "Explore & complete objective");
		String dlg = sc.get("dialogue", "");
		String aud = sc.get("audio", "Ambient");
		String dur = sc.get("duration", "60s");

		if (editable_mode) {
			LineEdit *ed_obj = memnew(LineEdit);
			ed_obj->set_text(obj);
			ed_obj->set_placeholder("Objective / Beat...");
			ed_obj->connect("text_submitted", callable_mp(this, &VibeStoryboardView::_on_node_text_changed).bind(sc_id, "objective"));
			gn->add_child(ed_obj);

			LineEdit *ed_dlg = memnew(LineEdit);
			ed_dlg->set_text(dlg);
			ed_dlg->set_placeholder("Dialogue line...");
			ed_dlg->connect("text_submitted", callable_mp(this, &VibeStoryboardView::_on_node_text_changed).bind(sc_id, "dialogue"));
			gn->add_child(ed_dlg);
		} else {
			Label *l_obj = memnew(Label);
			l_obj->set_text("Objective: " + obj);
			l_obj->set_autowrap_mode(TextServer::AUTOWRAP_WORD_SMART);
			gn->add_child(l_obj);

			if (!dlg.is_empty()) {
				Label *l_dlg = memnew(Label);
				l_dlg->set_text(""" + dlg + """);
				l_dlg->set_autowrap_mode(TextServer::AUTOWRAP_WORD_SMART);
				l_dlg->add_theme_color_override("font_color", Color(0.86f, 0.90f, 0.96f));
				gn->add_child(l_dlg);
			}
		}

		Label *l_meta = memnew(Label);
		l_meta->set_text("Audio: " + aud + "  |  " + dur);
		l_meta->add_theme_color_override("font_color", Color(0.62f, 0.68f, 0.76f));
		gn->add_child(l_meta);

		Color c = act_colors[col % 3];
		gn->set_slot(0, true, 0, c, true, 0, c);
		graph->add_child(gn);

		if (row == 0 && act_col_map.has(act_id)) {
			graph->connect_node(act_id, 0, sc_id, 0);
		} else if (!prev_scene_node.is_empty()) {
			graph->connect_node(prev_scene_node, 0, sc_id, 0);
		}
		prev_scene_node = sc_id;
	}
}

void VibeStoryboardView::_on_new_act_pressed() {
	Array acts = storyboard_data.get("acts", Array());
	int idx = acts.size() + 1;
	Dictionary act;
	act["id"] = "act_" + itos(idx);
	act["title"] = "Act " + itos(idx) + ": New Act";
	act["subtitle"] = storyboard_data.get("title", "Vibe Game");
	acts.push_back(act);
	storyboard_data["acts"] = acts;
	_save_to_disk();
	_rebuild_graph();
}

void VibeStoryboardView::_on_new_scene_pressed() {
	Array acts = storyboard_data.get("acts", Array());
	if (acts.is_empty()) {
		_on_new_act_pressed();
		acts = storyboard_data.get("acts", Array());
	}
	Array scenes = storyboard_data.get("scenes", Array());
	int idx = scenes.size() + 1;
	Dictionary last_act = acts[acts.size() - 1];
	Dictionary sc;
	sc["id"] = "scene_" + itos(idx);
	sc["act_id"] = last_act.get("id", "act_1");
	sc["title"] = "Scene " + itos(idx) + ": New Scene";
	sc["objective"] = "Describe mission beat";
	sc["dialogue"] = "";
	sc["audio"] = "Ambient";
	sc["duration"] = "60s";
	scenes.push_back(sc);
	storyboard_data["scenes"] = scenes;
	_save_to_disk();
	_rebuild_graph();
}

void VibeStoryboardView::_on_auto_layout_pressed() {
	_rebuild_graph();
}

void VibeStoryboardView::_on_refresh_pressed() {
	reload_from_disk();
}

void VibeStoryboardView::_on_approve_pressed() {
	bool cur = storyboard_data.get("approved", false);
	storyboard_data["approved"] = !cur;
	_save_to_disk();
	_rebuild_graph();
	emit_signal("storyboard_approved", !cur);
}

void VibeStoryboardView::_on_node_text_changed(const String &p_new_text, const String &p_scene_id, const String &p_field) {
	Array scenes = storyboard_data.get("scenes", Array());
	for (int i = 0; i < scenes.size(); i++) {
		Dictionary sc = scenes[i];
		if (String(sc.get("id", "")) == p_scene_id) {
			sc[p_field] = p_new_text;
			scenes[i] = sc;
			break;
		}
	}
	storyboard_data["scenes"] = scenes;
	_save_to_disk();
}

void VibeStoryboardView::_bind_methods() {
	ADD_SIGNAL(MethodInfo("storyboard_approved", PropertyInfo(Variant::BOOL, "approved")));
}
