/**************************************************************************/
/*  vibe_ai_plugin.cpp                                                    */
/**************************************************************************/

#include "vibe_ai_plugin.h"

#include "core/io/dir_access.h"
#include "core/io/file_access.h"
#include "core/io/image.h"
#include "core/math/math_defs.h"
#include "core/object/callable_mp.h"
#include "core/object/class_db.h"
#include "core/os/os.h"
#include "editor/docks/editor_dock_manager.h"
#include "editor/editor_interface.h"
#include "editor/editor_main_screen.h"
#include "editor/editor_node.h"
#include "editor/settings/editor_settings.h"
#include "scene/gui/separator.h"
#include "scene/resources/font.h"
#include "scene/resources/image_texture.h"
#include "scene/resources/style_box_flat.h"

// ============================================================================
// VibeStepperControl - Custom drawn vertical stepper matching Vibe UI mockups
// ============================================================================

VibeStepperControl::VibeStepperControl() {
	const char *titles[5] = { "Planner", "Designer", "Builder", "Tester", "Checker" };
	for (int i = 0; i < 5; i++) {
		StepItem it;
		it.title = titles[i];
		it.subtitle = "Pending";
		it.state = STEP_PENDING;
		steps.push_back(it);
	}
	set_h_size_flags(SIZE_EXPAND_FILL);
	set_custom_minimum_size(Size2(220, 210));
}

Size2 VibeStepperControl::get_minimum_size() const {
	return Size2(220, steps.size() * 42);
}

void VibeStepperControl::set_steps_state(int p_stage, const String &p_running_sublabel) {
	// Map VibeAgentOrchestrator::Stage -> 0..4 index
	// STAGE_IDLE=0, PLANNING=1, DESIGNING=2, BUILDING=3, TESTING=4, CHECKING=5, DONE=6, FAILED=7
	int active_idx = -1;
	if (p_stage >= 1 && p_stage <= 5) {
		active_idx = p_stage - 1;
	}
	const char *running_defaults[5] = {
		"Planning architecture...",
		"Designing scene & logic...",
		"Building scene & assets...",
		"Running playtest...",
		"Checking quality...",
	};

	for (int i = 0; i < steps.size(); i++) {
		StepItem &s = steps.write[i];
		if (p_stage == 6) {
			s.state = STEP_DONE;
			s.subtitle = "Completed";
		} else if (p_stage == 7) {
			if (s.state == STEP_RUNNING || (active_idx == -1 && i == 0 && s.state == STEP_PENDING)) {
				s.state = STEP_FAILED;
				s.subtitle = "Stopped";
			}
		} else if (active_idx >= 0) {
			if (i < active_idx) {
				s.state = STEP_DONE;
				s.subtitle = "Completed";
			} else if (i == active_idx) {
				s.state = STEP_RUNNING;
				s.subtitle = p_running_sublabel.is_empty() ? String(running_defaults[i]) : p_running_sublabel;
			} else {
				s.state = STEP_PENDING;
				s.subtitle = "Pending";
			}
		} else {
			s.state = STEP_PENDING;
			s.subtitle = "Pending";
		}
	}
	queue_redraw();
}

void VibeStepperControl::advance_spinner(float p_delta) {
	spinner_angle += p_delta * 5.2f;
	if (spinner_angle > Math::TAU) {
		spinner_angle -= Math::TAU;
	}
	queue_redraw();
}

void VibeStepperControl::_notification(int p_what) {
	if (p_what != NOTIFICATION_DRAW) {
		return;
	}

	Ref<Font> font = get_theme_font("font", "Label");
	Ref<Font> bold_font = get_theme_font("bold", "EditorFonts");
	if (bold_font.is_null()) {
		bold_font = font;
	}
	Color accent = get_theme_color("accent_color", "Editor");
	Color font_col = get_theme_color("font_color", "Editor");
	Color muted = Color(font_col.r, font_col.g, font_col.b, 0.52f);
	Color done_col = Color::html("#22C55E");
	Color fail_col = Color::html("#EF4444");
	Color line_col = Color(font_col.r, font_col.g, font_col.b, 0.18f);

	const float row_h = 42.0f;
	const float cx = 18.0f;
	const float r = 10.5f;

	for (int i = 0; i < steps.size(); i++) {
		const StepItem &s = steps[i];
		float cy = i * row_h + 20.0f;

		// Connecting line to next step
		if (i + 1 < steps.size()) {
			float next_cy = (i + 1) * row_h + 20.0f;
			Color lc = (s.state == STEP_DONE) ? Color(done_col.r, done_col.g, done_col.b, 0.65f) : line_col;
			draw_line(Point2(cx, cy + r + 2.0f), Point2(cx, next_cy - r - 2.0f), lc, 2.0f, true);
		}

		// Circle badge
		if (s.state == STEP_DONE) {
			draw_circle(Point2(cx, cy), r, done_col);
			// Crisp white checkmark
			Vector<Point2> chk;
			chk.push_back(Point2(cx - 4.5f, cy + 0.5f));
			chk.push_back(Point2(cx - 1.2f, cy + 3.8f));
			chk.push_back(Point2(cx + 5.0f, cy - 3.5f));
			draw_polyline(chk, Color(1, 1, 1, 1), 2.1f, true);
		} else if (s.state == STEP_RUNNING) {
			draw_circle(Point2(cx, cy), r, Color(accent.r, accent.g, accent.b, 0.18f));
			draw_arc(Point2(cx, cy), r - 1.5f, spinner_angle, spinner_angle + Math::PI * 1.35f, 24, accent, 2.4f, true);
			draw_circle(Point2(cx, cy), 3.2f, accent);
		} else if (s.state == STEP_FAILED) {
			draw_circle(Point2(cx, cy), r, fail_col);
			draw_line(Point2(cx - 3.5f, cy - 3.5f), Point2(cx + 3.5f, cy + 3.5f), Color(1, 1, 1, 1), 2.0f, true);
			draw_line(Point2(cx + 3.5f, cy - 3.5f), Point2(cx - 3.5f, cy + 3.5f), Color(1, 1, 1, 1), 2.0f, true);
		} else {
			draw_arc(Point2(cx, cy), r - 1.0f, 0.0f, Math::TAU, 24, line_col, 1.8f, true);
		}

		// Title + subtitle
		if (bold_font.is_valid()) {
			Color tcol = (s.state == STEP_PENDING) ? muted : font_col;
			draw_string(bold_font, Point2(cx + 20.0f, cy - 1.0f), s.title, HORIZONTAL_ALIGNMENT_LEFT, -1, 13, tcol);
		}
		if (font.is_valid()) {
			Color scol = (s.state == STEP_RUNNING) ? accent : ((s.state == STEP_DONE) ? done_col : muted);
			draw_string(font, Point2(cx + 20.0f, cy + 14.0f), s.subtitle, HORIZONTAL_ALIGNMENT_LEFT, -1, 11, scol);
		}
	}
}

// ============================================================================
// VibeAIPlugin
// ============================================================================

VibeAIPlugin::VibeAIPlugin() {
	_register_editor_settings();

	client.instantiate();
	bridge.instantiate();
	orchestrator.instantiate();
	orchestrator->set_client(client);
	orchestrator->set_bridge(bridge);

	_build_ai_panel();
	_build_vibe_workspace();

	// Add Mode Toggle button to Editor toolbar
	mode_toggle_btn = memnew(Button);
	mode_toggle_btn->set_text("Mode: Advanced");
	mode_toggle_btn->set_tooltip_text("Switch between Vibe Mode (fully AI-driven) and Advanced Mode (full Godot editor)");
	mode_toggle_btn->connect("pressed", callable_mp(this, &VibeAIPlugin::_on_mode_toggle_pressed));
	add_control_to_container(CONTAINER_TOOLBAR, mode_toggle_btn);

	// Default: attach AI panel in right dock (Advanced mode)
	add_control_to_dock(DOCK_SLOT_RIGHT_UL, dock_root);

	// Attach Vibe workspace beside EditorMainScreen (hidden until Vibe mode toggled)
	EditorMainScreen *ems = EditorNode::get_singleton()->get_editor_main_screen();
	if (ems && ems->get_parent()) {
		ems->get_parent()->add_child(vibe_workspace_root);
		vibe_workspace_root->set_visible(false);
	}

	poll_timer = memnew(Timer);
	poll_timer->set_wait_time(0.06);
	poll_timer->set_one_shot(false);
	poll_timer->connect("timeout", callable_mp(this, &VibeAIPlugin::_on_poll_timeout));
	add_child(poll_timer);
	poll_timer->start();

	_apply_dynamic_theme_styles();
	_refresh_assets_and_credits();

	// Restore saved editor mode
	bool start_vibe = false;
	if (EditorSettings::get_singleton() && EditorSettings::get_singleton()->has_setting("vibe/ui/editor_mode")) {
		String saved_mode = EditorSettings::get_singleton()->get("vibe/ui/editor_mode");
		start_vibe = (saved_mode == "Vibe");
	}
	if (start_vibe) {
		call_deferred("_apply_editor_mode", true);
	}
}

VibeAIPlugin::~VibeAIPlugin() {
	if (worker_thread.is_started()) {
		if (orchestrator.is_valid()) {
			orchestrator->cancel();
		}
		worker_thread.wait_to_finish();
	}
	if (bridge.is_valid() && bridge->get_forgen_client().is_valid()) {
		bridge->get_forgen_client()->shutdown();
	}
	if (mode_toggle_btn) {
		remove_control_from_container(CONTAINER_TOOLBAR, mode_toggle_btn);
		memdelete(mode_toggle_btn);
		mode_toggle_btn = nullptr;
	}
	if (dock_root) {
		if (dock_root->get_parent() == vibe_ai_panel) {
			vibe_ai_panel->remove_child(dock_root);
		} else if (dock_root->get_parent()) {
			remove_control_from_docks(dock_root);
		}
		memdelete(dock_root);
		dock_root = nullptr;
	}
	if (vibe_workspace_root) {
		if (vibe_workspace_root->get_parent()) {
			vibe_workspace_root->get_parent()->remove_child(vibe_workspace_root);
		}
		memdelete(vibe_workspace_root);
		vibe_workspace_root = nullptr;
	}
}

void VibeAIPlugin::_register_editor_settings() {
	EditorSettings *es = EditorSettings::get_singleton();
	if (!es) {
		return;
	}
	if (!es->has_setting("vibe/openrouter/api_key")) {
		es->set("vibe/openrouter/api_key", "");
	}
	if (!es->has_setting("vibe/openrouter/model")) {
		es->set("vibe/openrouter/model", "deepseek/deepseek-v4.1-flash-1214");
	}
	if (!es->has_setting("vibe/ui/editor_mode")) {
		es->set("vibe/ui/editor_mode", "Advanced");
	}
	if (!es->has_setting("vibe/forgen/sidecar_path")) {
		es->set("vibe/forgen/sidecar_path", "");
	}
	es->add_property_hint(PropertyInfo(Variant::STRING, "vibe/openrouter/api_key", PROPERTY_HINT_PASSWORD));
	es->add_property_hint(PropertyInfo(Variant::STRING, "vibe/ui/editor_mode", PROPERTY_HINT_ENUM, "Vibe,Advanced"));
}

void VibeAIPlugin::_build_ai_panel() {
	dock_root = memnew(VBoxContainer);
	dock_root->set_name("AI");
	dock_root->set_custom_minimum_size(Size2(320, 420));
	dock_root->set_v_size_flags(Control::SIZE_EXPAND_FILL);
	dock_root->set_h_size_flags(Control::SIZE_EXPAND_FILL);
	dock_root->add_theme_constant_override("separation", 8);

	// Header row
	HBoxContainer *hdr = memnew(HBoxContainer);
	Label *title = memnew(Label);
	title->set_text("AI Assistant");
	title->add_theme_font_size_override("font_size", 16);
	title->set_h_size_flags(Control::SIZE_EXPAND_FILL);
	hdr->add_child(title);

	undo_btn = memnew(Button);
	undo_btn->set_text("Undo");
	undo_btn->set_tooltip_text("Undo last AI file edit");
	undo_btn->connect("pressed", callable_mp(this, &VibeAIPlugin::_on_undo_pressed));
	hdr->add_child(undo_btn);
	dock_root->add_child(hdr);

	// Model picker row
	HBoxContainer *mrow = memnew(HBoxContainer);
	Label *mlbl = memnew(Label);
	mlbl->set_text("Model:");
	mrow->add_child(mlbl);
	model_picker = memnew(OptionButton);
	model_picker->set_h_size_flags(Control::SIZE_EXPAND_FILL);
	model_picker->add_item("deepseek/deepseek-v4.1-flash-1214");
	model_picker->add_item("anthropic/claude-sonnet-4");
	model_picker->add_item("openai/gpt-4o");
	model_picker->add_item("google/gemini-2.5-pro");
	mrow->add_child(model_picker);
	dock_root->add_child(mrow);

	// Vertical Stepper inside a clean rounded card
	PanelContainer *step_card = memnew(PanelContainer);
	step_card->set_name("StepperCard");
	stepper = memnew(VibeStepperControl);
	step_card->add_child(stepper);
	dock_root->add_child(step_card);

	// Smooth Progress bar + status
	progress_bar = memnew(ProgressBar);
	progress_bar->set_min(0);
	progress_bar->set_max(100);
	progress_bar->set_value(0);
	progress_bar->set_show_percentage(false);
	progress_bar->set_custom_minimum_size(Size2(0, 6));
	dock_root->add_child(progress_bar);

	status_label = memnew(Label);
	status_label->set_text("Ready - describe the game you want Vibe to build.");
	status_label->set_autowrap_mode(TextServer::AUTOWRAP_WORD_SMART);
	status_label->add_theme_font_size_override("font_size", 12);
	dock_root->add_child(status_label);

	// Chat bubbles scroll area
	chat_scroll = memnew(ScrollContainer);
	chat_scroll->set_v_size_flags(Control::SIZE_EXPAND_FILL);
	chat_scroll->set_h_size_flags(Control::SIZE_EXPAND_FILL);
	chat_scroll->set_horizontal_scroll_mode(ScrollContainer::SCROLL_MODE_DISABLED);
	chat_bubbles = memnew(VBoxContainer);
	chat_bubbles->set_h_size_flags(Control::SIZE_EXPAND_FILL);
	chat_bubbles->add_theme_constant_override("separation", 8);
	chat_scroll->add_child(chat_bubbles);
	dock_root->add_child(chat_scroll);

	_add_chat_bubble("Vibe AI", "Describe your game idea below. I will plan, design, generate 3D assets with Forgen, fetch CC0 textures, build scripts, and playtest it automatically.", false);

	// Prompt input
	prompt_input = memnew(TextEdit);
	prompt_input->set_custom_minimum_size(Size2(0, 74));
	prompt_input->set_placeholder("e.g. A 3D FPS horror game where you explore a dark foggy maze hunted by an unknown entity...");
	prompt_input->set_line_wrapping_mode(TextEdit::LINE_WRAPPING_BOUNDARY);
	dock_root->add_child(prompt_input);

	// Action buttons row
	HBoxContainer *act = memnew(HBoxContainer);
	act->add_theme_constant_override("separation", 6);

	attach_img_btn = memnew(Button);
	attach_img_btn->set_text("+ Ref");
	attach_img_btn->set_tooltip_text("Attach a reference image or sketch");
	attach_img_btn->connect("pressed", callable_mp(this, &VibeAIPlugin::_on_attach_image_pressed));
	act->add_child(attach_img_btn);

	generate_btn = memnew(Button);
	generate_btn->set_text("Generate");
	generate_btn->set_h_size_flags(Control::SIZE_EXPAND_FILL);
	generate_btn->set_custom_minimum_size(Size2(0, 34));
	generate_btn->connect("pressed", callable_mp(this, &VibeAIPlugin::_on_generate_pressed));
	act->add_child(generate_btn);

	cancel_btn = memnew(Button);
	cancel_btn->set_text("Cancel");
	cancel_btn->set_visible(false);
	cancel_btn->connect("pressed", callable_mp(this, &VibeAIPlugin::_on_cancel_pressed));
	act->add_child(cancel_btn);
	dock_root->add_child(act);

	attached_label = memnew(Label);
	attached_label->set_visible(false);
	attached_label->add_theme_font_size_override("font_size", 11);
	dock_root->add_child(attached_label);

	usage_label = memnew(Label);
	usage_label->set_text("Tokens: 0  |  Est. cost: $0.0000");
	usage_label->add_theme_font_size_override("font_size", 11);
	dock_root->add_child(usage_label);

	// OpenRouter API key quick-save (shown in Advanced mode)
	settings_box = memnew(PanelContainer);
	VBoxContainer *sbv = memnew(VBoxContainer);
	Label *slbl = memnew(Label);
	slbl->set_text("OpenRouter API Key (or set OPENROUTER_API_KEY)");
	slbl->add_theme_font_size_override("font_size", 11);
	sbv->add_child(slbl);
	HBoxContainer *skrow = memnew(HBoxContainer);
	api_key_input = memnew(LineEdit);
	api_key_input->set_secret(true);
	api_key_input->set_placeholder("sk-or-...");
	api_key_input->set_h_size_flags(Control::SIZE_EXPAND_FILL);
	skrow->add_child(api_key_input);
	save_key_btn = memnew(Button);
	save_key_btn->set_text("Save");
	save_key_btn->connect("pressed", callable_mp(this, &VibeAIPlugin::_on_save_key_pressed));
	skrow->add_child(save_key_btn);
	sbv->add_child(skrow);
	// Opt-in local token-protected MCP server (disabled by default)
	HBoxContainer *mcp_row = memnew(HBoxContainer);
	mcp_enable_toggle = memnew(CheckButton);
	mcp_enable_toggle->set_text("Local MCP Server (127.0.0.1:41937)");
	mcp_enable_toggle->set_pressed(false);
	mcp_enable_toggle->connect("toggled", callable_mp(this, &VibeAIPlugin::_on_mcp_toggled));
	mcp_row->add_child(mcp_enable_toggle);
	sbv->add_child(mcp_row);

	mcp_status_label = memnew(Label);
	mcp_status_label->set_text("MCP: Off (opt-in, Bearer token protected)");
	mcp_status_label->add_theme_color_override("font_color", Color(0.65f, 0.72f, 0.80f));
	sbv->add_child(mcp_status_label);

	settings_box->add_child(sbv);
	dock_root->add_child(settings_box);

	img_dialog = memnew(FileDialog);
	img_dialog->set_file_mode(FileDialog::FILE_MODE_OPEN_FILE);
	img_dialog->set_access(FileDialog::ACCESS_FILESYSTEM);
	img_dialog->add_filter("*.png, *.jpg, *.jpeg, *.webp", "Images");
	img_dialog->connect("file_selected", callable_mp(this, &VibeAIPlugin::_on_image_selected));
	dock_root->add_child(img_dialog);
}

void VibeAIPlugin::_build_vibe_workspace() {
	vibe_workspace_root = memnew(VBoxContainer);
	vibe_workspace_root->set_name("VibeWorkspace");
	vibe_workspace_root->set_v_size_flags(Control::SIZE_EXPAND_FILL);
	vibe_workspace_root->set_h_size_flags(Control::SIZE_EXPAND_FILL);
	vibe_workspace_root->add_theme_constant_override("separation", 6);

	// Top Vibe Mode tab strip (AI-relevant tabs only: Game, Storyboard, Assets)
	HBoxContainer *tabs = memnew(HBoxContainer);
	tabs->add_theme_constant_override("separation", 6);
	vibe_top_tabs_bar = tabs;

	Label *brand = memnew(Label);
	brand->set_text("Vibe Mode");
	brand->add_theme_font_size_override("font_size", 14);
	tabs->add_child(brand);

	Control *spacer_l = memnew(Control);
	spacer_l->set_h_size_flags(Control::SIZE_EXPAND_FILL);
	tabs->add_child(spacer_l);

	tab_btn_storyboard = memnew(Button);
	tab_btn_storyboard->set_text("Storyboard");
	tab_btn_storyboard->set_toggle_mode(true);
	tab_btn_storyboard->connect("pressed", callable_mp(this, &VibeAIPlugin::_select_vibe_tab).bind(1));
	tabs->add_child(tab_btn_storyboard);

	tab_btn_assets = memnew(Button);
	tab_btn_assets->set_text("Assets");
	tab_btn_assets->set_toggle_mode(true);
	tab_btn_assets->connect("pressed", callable_mp(this, &VibeAIPlugin::_select_vibe_tab).bind(2));
	tabs->add_child(tab_btn_assets);

	tab_btn_game = memnew(Button);
	tab_btn_game->set_text("Game");
	tab_btn_game->set_toggle_mode(true);
	tab_btn_game->connect("pressed", callable_mp(this, &VibeAIPlugin::_select_vibe_tab).bind(0));
	tabs->add_child(tab_btn_game);

	Control *spacer_r = memnew(Control);
	spacer_r->set_h_size_flags(Control::SIZE_EXPAND_FILL);
	tabs->add_child(spacer_r);

	vibe_workspace_root->add_child(tabs);

	// Main split: AI Assistant on left (~360px), Live Game / Storyboard / Assets on right
	vibe_main_split = memnew(HSplitContainer);
	vibe_main_split->set_v_size_flags(Control::SIZE_EXPAND_FILL);
	vibe_main_split->set_h_size_flags(Control::SIZE_EXPAND_FILL);
	vibe_main_split->set_split_offset(360);

	vibe_ai_panel = memnew(VBoxContainer);
	vibe_ai_panel->set_custom_minimum_size(Size2(340, 400));
	vibe_ai_panel->set_v_size_flags(Control::SIZE_EXPAND_FILL);
	vibe_main_split->add_child(vibe_ai_panel);

	vibe_right_stack = memnew(VBoxContainer);
	vibe_right_stack->set_v_size_flags(Control::SIZE_EXPAND_FILL);
	vibe_right_stack->set_h_size_flags(Control::SIZE_EXPAND_FILL);
	vibe_main_split->add_child(vibe_right_stack);

	_build_game_viewer_page();
	_build_storyboard_page();
	_build_assets_page();

	vibe_workspace_root->add_child(vibe_main_split);
	_select_vibe_tab(0);
}

void VibeAIPlugin::_build_game_viewer_page() {
	page_game_viewer = memnew(PanelContainer);
	page_game_viewer->set_v_size_flags(Control::SIZE_EXPAND_FILL);
	page_game_viewer->set_h_size_flags(Control::SIZE_EXPAND_FILL);

	VBoxContainer *vb = memnew(VBoxContainer);
	vb->set_v_size_flags(Control::SIZE_EXPAND_FILL);
	vb->set_h_size_flags(Control::SIZE_EXPAND_FILL);
	vb->add_theme_constant_override("separation", 8);

	// Viewer top bar
	HBoxContainer *bar = memnew(HBoxContainer);
	Label *vtitle = memnew(Label);
	vtitle->set_text("Game Viewer");
	vtitle->add_theme_font_size_override("font_size", 15);
	bar->add_child(vtitle);

	viewer_status_pill = memnew(Label);
	viewer_status_pill->set_text("  |  Idle");
	viewer_status_pill->add_theme_font_size_override("font_size", 12);
	viewer_status_pill->set_h_size_flags(Control::SIZE_EXPAND_FILL);
	bar->add_child(viewer_status_pill);

	Label *res_badge = memnew(Label);
	res_badge->set_text("1280 x 720  ");
	res_badge->add_theme_font_size_override("font_size", 12);
	bar->add_child(res_badge);

	viewer_play_btn = memnew(Button);
	viewer_play_btn->set_text("Playtest");
	viewer_play_btn->connect("pressed", callable_mp(this, &VibeAIPlugin::_on_playtest_pressed));
	bar->add_child(viewer_play_btn);
	vb->add_child(bar);

	// Viewport display frame
	PanelContainer *frame = memnew(PanelContainer);
	frame->set_name("GameViewportFrame");
	frame->set_v_size_flags(Control::SIZE_EXPAND_FILL);
	frame->set_h_size_flags(Control::SIZE_EXPAND_FILL);

	viewer_preview_tex = memnew(TextureRect);
	viewer_preview_tex->set_v_size_flags(Control::SIZE_EXPAND_FILL);
	viewer_preview_tex->set_h_size_flags(Control::SIZE_EXPAND_FILL);
	viewer_preview_tex->set_expand_mode(TextureRect::EXPAND_IGNORE_SIZE);
	viewer_preview_tex->set_stretch_mode(TextureRect::STRETCH_KEEP_ASPECT_CENTERED);
	frame->add_child(viewer_preview_tex);

	viewer_empty_label = memnew(Label);
	viewer_empty_label->set_text("Describe your game on the left - live playtest preview appears here.");
	viewer_empty_label->set_horizontal_alignment(HORIZONTAL_ALIGNMENT_CENTER);
	viewer_empty_label->set_vertical_alignment(VERTICAL_ALIGNMENT_CENTER);
	viewer_empty_label->set_v_size_flags(Control::SIZE_EXPAND_FILL);
	viewer_empty_label->set_h_size_flags(Control::SIZE_EXPAND_FILL);
	frame->add_child(viewer_empty_label);

	vb->add_child(frame);
	page_game_viewer->add_child(vb);
	vibe_right_stack->add_child(page_game_viewer);
}

void VibeAIPlugin::_build_storyboard_page() {
	page_storyboard = memnew(PanelContainer);
	page_storyboard->set_v_size_flags(Control::SIZE_EXPAND_FILL);
	page_storyboard->set_h_size_flags(Control::SIZE_EXPAND_FILL);

	VBoxContainer *vb = memnew(VBoxContainer);
	vb->set_v_size_flags(Control::SIZE_EXPAND_FILL);
	vb->set_h_size_flags(Control::SIZE_EXPAND_FILL);
	vb->add_theme_constant_override("separation", 8);

	Label *hdr = memnew(Label);
	hdr->set_text("Storyboard Graph (Acts, Scenes, Beats & Dialogue)");
	hdr->add_theme_font_size_override("font_size", 16);
	vb->add_child(hdr);

	storyboard_graph = memnew(VibeStoryboardView);
	storyboard_graph->set_custom_minimum_size(Vector2(0, 380));
	vb->add_child(storyboard_graph);

	Label *pl = memnew(Label);
	pl->set_text("Planner Architecture");
	vb->add_child(pl);

	storyboard_plan_view = memnew(RichTextLabel);
	storyboard_plan_view->set_v_size_flags(Control::SIZE_EXPAND_FILL);
	storyboard_plan_view->set_text("No plan generated yet. Describe your game and click Generate.");
	vb->add_child(storyboard_plan_view);

	Label *dl = memnew(Label);
	dl->set_text("Designer Spec");
	vb->add_child(dl);

	storyboard_design_view = memnew(RichTextLabel);
	storyboard_design_view->set_v_size_flags(Control::SIZE_EXPAND_FILL);
	storyboard_design_view->set_text("Technical scene tree, lighting, assets, and gameplay loop will appear here.");
	vb->add_child(storyboard_design_view);

	page_storyboard->add_child(vb);
	vibe_right_stack->add_child(page_storyboard);
}

void VibeAIPlugin::_build_assets_page() {
	page_assets = memnew(PanelContainer);
	page_assets->set_v_size_flags(Control::SIZE_EXPAND_FILL);
	page_assets->set_h_size_flags(Control::SIZE_EXPAND_FILL);

	VBoxContainer *vb = memnew(VBoxContainer);
	vb->set_v_size_flags(Control::SIZE_EXPAND_FILL);
	vb->set_h_size_flags(Control::SIZE_EXPAND_FILL);
	vb->add_theme_constant_override("separation", 8);

	Label *hdr = memnew(Label);
	hdr->set_text("Assets - Forgen 3D & Free CC0 Library");
	hdr->add_theme_font_size_override("font_size", 16);
	vb->add_child(hdr);

	assets_mode_note = memnew(Label);
	assets_mode_note->set_text("In Vibe Mode, the AI automatically generates 3D models with Forgen and downloads CC0 textures/HDRIs.");
	assets_mode_note->add_theme_font_size_override("font_size", 12);
	vb->add_child(assets_mode_note);

	// Forgen Local Generator bar
	forgen_bar = memnew(HBoxContainer);
	forgen_prompt_edit = memnew(LineEdit);
	forgen_prompt_edit->set_placeholder("Forgen 3D prompt (e.g. tropical palm tree, unknown horror entity)...");
	forgen_prompt_edit->set_h_size_flags(Control::SIZE_EXPAND_FILL);
	forgen_bar->add_child(forgen_prompt_edit);

	forgen_cat_opt = memnew(OptionButton);
	forgen_cat_opt->add_item("prop");
	forgen_cat_opt->add_item("nature");
	forgen_cat_opt->add_item("vehicle");
	forgen_cat_opt->add_item("architecture");
	forgen_bar->add_child(forgen_cat_opt);

	forgen_gen_btn = memnew(Button);
	forgen_gen_btn->set_text("Generate 3D");
	forgen_gen_btn->connect("pressed", callable_mp(this, &VibeAIPlugin::_on_forgen_generate_pressed));
	forgen_bar->add_child(forgen_gen_btn);

	forgen_cancel_btn = memnew(Button);
	forgen_cancel_btn->set_text("Cancel");
	forgen_cancel_btn->set_visible(false);
	forgen_cancel_btn->connect("pressed", callable_mp(this, &VibeAIPlugin::_on_forgen_cancel_pressed));
	forgen_bar->add_child(forgen_cancel_btn);
	vb->add_child(forgen_bar);

	forgen_progress = memnew(ProgressBar);
	forgen_progress->set_custom_minimum_size(Size2(0, 6));
	forgen_progress->set_show_percentage(false);
	forgen_progress->set_visible(false);
	vb->add_child(forgen_progress);

	forgen_status_label = memnew(Label);
	forgen_status_label->set_text("Forgen Sidecar: ready (local procedural GLB + LOD0/LOD1)");
	forgen_status_label->add_theme_font_size_override("font_size", 11);
	vb->add_child(forgen_status_label);

	// Online Asset Finder bar
	finder_bar = memnew(HBoxContainer);
	finder_query_edit = memnew(LineEdit);
	finder_query_edit->set_placeholder("Search free CC0 assets (Poly Haven, ambientCG, Kenney)...");
	finder_query_edit->set_h_size_flags(Control::SIZE_EXPAND_FILL);
	finder_bar->add_child(finder_query_edit);

	finder_type_opt = memnew(OptionButton);
	finder_type_opt->add_item("all");
	finder_type_opt->add_item("texture");
	finder_type_opt->add_item("hdri");
	finder_type_opt->add_item("model");
	finder_bar->add_child(finder_type_opt);

	finder_search_btn = memnew(Button);
	finder_search_btn->set_text("Search CC0");
	finder_search_btn->connect("pressed", callable_mp(this, &VibeAIPlugin::_on_finder_search_pressed));
	finder_bar->add_child(finder_search_btn);

	finder_download_btn = memnew(Button);
	finder_download_btn->set_text("Download Selected");
	finder_download_btn->connect("pressed", callable_mp(this, &VibeAIPlugin::_on_finder_download_pressed));
	finder_bar->add_child(finder_download_btn);
	vb->add_child(finder_bar);

	finder_results_list = memnew(ItemList);
	finder_results_list->set_custom_minimum_size(Size2(0, 140));
	finder_results_list->set_v_size_flags(Control::SIZE_EXPAND_FILL);
	vb->add_child(finder_results_list);

	Label *cl = memnew(Label);
	cl->set_text("Project Assets & License Credits (res://CREDITS.md)");
	vb->add_child(cl);

	credits_view = memnew(RichTextLabel);
	credits_view->set_v_size_flags(Control::SIZE_EXPAND_FILL);
	vb->add_child(credits_view);

	page_assets->add_child(vb);
	vibe_right_stack->add_child(page_assets);
}

void VibeAIPlugin::_apply_dynamic_theme_styles() {
	Control *base_ctrl = EditorInterface::get_singleton() ? EditorInterface::get_singleton()->get_base_control() : nullptr;
	Color accent = base_ctrl ? base_ctrl->get_theme_color("accent_color", "Editor") : Color::html("#4B8BF5");
	Color base_col = base_ctrl ? base_ctrl->get_theme_color("base_color", "Editor") : Color::html("#181A20");

	if (generate_btn) {
		Ref<StyleBoxFlat> sb;
		sb.instantiate();
		sb->set_bg_color(accent);
		sb->set_corner_radius_all(6);
		sb->set_content_margin_all(8);
		generate_btn->add_theme_style_override("normal", sb);

		Ref<StyleBoxFlat> sbh = sb->duplicate();
		sbh->set_bg_color(accent.lightened(0.12f));
		generate_btn->add_theme_style_override("hover", sbh);

		Ref<StyleBoxFlat> sbp = sb->duplicate();
		sbp->set_bg_color(accent.darkened(0.12f));
		generate_btn->add_theme_style_override("pressed", sbp);

		generate_btn->add_theme_color_override("font_color", Color(1, 1, 1, 1));
		generate_btn->add_theme_color_override("font_hover_color", Color(1, 1, 1, 1));
	}

	if (page_game_viewer) {
		Control *frame = Object::cast_to<Control>(page_game_viewer->find_child("GameViewportFrame", true, false));
		if (frame) {
			Ref<StyleBoxFlat> fsb;
			fsb.instantiate();
			fsb->set_bg_color(base_col.darkened(0.28f));
			fsb->set_border_width_all(1);
			fsb->set_border_color(Color(accent.r, accent.g, accent.b, 0.25f));
			fsb->set_corner_radius_all(8);
			frame->add_theme_style_override("panel", fsb);
		}
	}
}

void VibeAIPlugin::_select_vibe_tab(int p_idx) {
	active_vibe_tab = p_idx;
	if (page_game_viewer) {
		page_game_viewer->set_visible(p_idx == 0);
	}
	if (page_storyboard) {
		page_storyboard->set_visible(p_idx == 1);
	}
	if (page_assets) {
		page_assets->set_visible(p_idx == 2);
		if (p_idx == 2) {
			_refresh_assets_and_credits();
		}
	}
	if (tab_btn_game) {
		tab_btn_game->set_pressed_no_signal(p_idx == 0);
	}
	if (tab_btn_storyboard) {
		tab_btn_storyboard->set_pressed_no_signal(p_idx == 1);
	}
	if (tab_btn_assets) {
		tab_btn_assets->set_pressed_no_signal(p_idx == 2);
	}
}

void VibeAIPlugin::_add_chat_bubble(const String &p_sender, const String &p_text, bool p_is_user) {
	if (!chat_bubbles) {
		return;
	}
	Control *base_ctrl = EditorInterface::get_singleton() ? EditorInterface::get_singleton()->get_base_control() : nullptr;
	Color accent = base_ctrl ? base_ctrl->get_theme_color("accent_color", "Editor") : Color::html("#4B8BF5");
	Color base_col = base_ctrl ? base_ctrl->get_theme_color("base_color", "Editor") : Color::html("#1E2028");

	PanelContainer *card = memnew(PanelContainer);
	card->set_h_size_flags(Control::SIZE_EXPAND_FILL);

	Ref<StyleBoxFlat> sb;
	sb.instantiate();
	sb->set_corner_radius_all(8);
	sb->set_content_margin_individual(10, 7, 10, 7);
	if (p_is_user) {
		sb->set_bg_color(Color(accent.r, accent.g, accent.b, 0.22f));
		sb->set_border_width_all(1);
		sb->set_border_color(Color(accent.r, accent.g, accent.b, 0.45f));
	} else {
		sb->set_bg_color(base_col.lightened(0.06f));
		sb->set_border_width_all(1);
		sb->set_border_color(Color(1, 1, 1, 0.08f));
	}
	card->add_theme_style_override("panel", sb);

	VBoxContainer *inner = memnew(VBoxContainer);
	inner->add_theme_constant_override("separation", 3);

	Label *who = memnew(Label);
	who->set_text(p_sender);
	who->add_theme_font_size_override("font_size", 11);
	if (p_is_user) {
		who->add_theme_color_override("font_color", accent.lightened(0.25f));
	}
	inner->add_child(who);

	Label *body = memnew(Label);
	body->set_text(p_text);
	body->set_autowrap_mode(TextServer::AUTOWRAP_WORD_SMART);
	body->add_theme_font_size_override("font_size", 12);
	inner->add_child(body);

	card->add_child(inner);
	chat_bubbles->add_child(card);
}

void VibeAIPlugin::_load_preview_image(const String &p_abs_path) {
	if (p_abs_path.is_empty() || !FileAccess::exists(p_abs_path) || p_abs_path == displayed_shot_path) {
		return;
	}
	Ref<Image> img = Image::load_from_file(p_abs_path);
	if (img.is_valid() && !img->is_empty()) {
		Ref<ImageTexture> tex = ImageTexture::create_from_image(img);
		if (viewer_preview_tex) {
			viewer_preview_tex->set_texture(tex);
		}
		if (viewer_empty_label) {
			viewer_empty_label->set_visible(false);
		}
		displayed_shot_path = p_abs_path;
	}
}

void VibeAIPlugin::_refresh_assets_and_credits() {
	if (!credits_view || bridge.is_null()) {
		return;
	}
	String root = bridge->get_project_root();
	String txt;

	String credits_path = root.path_join("CREDITS.md");
	if (FileAccess::exists(credits_path)) {
		txt += FileAccess::get_file_as_string(credits_path) + "\n";
	} else {
		txt += "No online CC0 assets downloaded yet (CREDITS.md will be created automatically on first download).\n\n";
	}

	Dictionary gen_files = bridge->list_files("res://assets/generated");
	if (bool(gen_files.get("ok", false))) {
		Array fl = gen_files.get("files", Array());
		txt += "\nGenerated Forgen 3D Assets (" + itos(fl.size()) + " files):\n";
		for (int i = 0; i < fl.size(); i++) {
			txt += "  - " + String(fl[i]) + "\n";
		}
	}
	credits_view->set_text(txt);
	// Auto-load most recent playtest screenshot into Game Viewer if none displayed yet
	if (displayed_shot_path.is_empty()) {
		String runs_dir = root.path_join(".vibe/runs");
		Ref<DirAccess> rd = DirAccess::open(runs_dir);
		if (rd.is_valid()) {
			String best_shot;
			rd->list_dir_begin();
			String rname = rd->get_next();
			while (!rname.is_empty()) {
				if (rd->current_is_dir() && rname.begins_with("run_")) {
					String sdir = runs_dir.path_join(rname).path_join("shots");
					Ref<DirAccess> sd = DirAccess::open(sdir);
					if (sd.is_valid()) {
						sd->list_dir_begin();
						String fn = sd->get_next();
						while (!fn.is_empty()) {
							if (fn.ends_with(".png")) {
								String full = sdir.path_join(fn);
								if (full > best_shot) {
									best_shot = full;
								}
							}
							fn = sd->get_next();
						}
						sd->list_dir_end();
					}
				}
				rname = rd->get_next();
			}
			rd->list_dir_end();
			if (!best_shot.is_empty()) {
				_load_preview_image(best_shot);
			}
		}
	}
}

void VibeAIPlugin::_apply_editor_mode(bool p_vibe_mode) {
	is_vibe_mode = p_vibe_mode;
	if (storyboard_graph) {
		storyboard_graph->set_editable(!p_vibe_mode);
	}
	if (mode_toggle_btn) {
		mode_toggle_btn->set_text(is_vibe_mode ? "Mode: Vibe" : "Mode: Advanced");
	}
	if (EditorSettings::get_singleton()) {
		EditorSettings::get_singleton()->set("vibe/ui/editor_mode", is_vibe_mode ? "Vibe" : "Advanced");
	}

	EditorMainScreen *ems = EditorNode::get_singleton()->get_editor_main_screen();
	EditorDockManager *dm = EditorDockManager::get_singleton();

	if (is_vibe_mode) {
		if (dock_root->get_parent() != vibe_ai_panel) {
			remove_control_from_docks(dock_root);
			vibe_ai_panel->add_child(dock_root);
		}
		if (dm) {
			dm->set_docks_visible(false);
		}
		if (ems) {
			ems->set_visible(false);
		}
		if (vibe_workspace_root) {
			vibe_workspace_root->set_visible(true);
		}
		if (settings_box) {
			settings_box->set_visible(false);
		}
		// Vibe Mode: Assets tab is read-only library view (manual bars hidden)
		if (forgen_bar) {
			forgen_bar->set_visible(false);
		}
		if (finder_bar) {
			finder_bar->set_visible(false);
		}
		if (assets_mode_note) {
			assets_mode_note->set_text("Vibe Mode: AI automatically generates 3D models (Forgen) and downloads CC0 assets. Switch to Advanced Mode for manual asset tools.");
		}
	} else {
		if (vibe_workspace_root) {
			vibe_workspace_root->set_visible(false);
		}
		if (ems) {
			ems->set_visible(true);
		}
		if (dock_root->get_parent() == vibe_ai_panel) {
			vibe_ai_panel->remove_child(dock_root);
			add_control_to_dock(DOCK_SLOT_RIGHT_UL, dock_root);
		}
		if (dm) {
			dm->set_docks_visible(true);
		}
		if (settings_box) {
			settings_box->set_visible(true);
		}
		if (forgen_bar) {
			forgen_bar->set_visible(true);
		}
		if (finder_bar) {
			finder_bar->set_visible(true);
		}
		if (assets_mode_note) {
			assets_mode_note->set_text("Advanced Mode: manually generate 3D models with Forgen or search & download CC0 online assets.");
		}
	}
	_apply_dynamic_theme_styles();
}

void VibeAIPlugin::_on_mode_toggle_pressed() {
	_apply_editor_mode(!is_vibe_mode);
}

void VibeAIPlugin::_worker_entry(void *p_userdata) {
	VibeAIPlugin *self = static_cast<VibeAIPlugin *>(p_userdata);
	self->worker_result = self->orchestrator->run_pipeline(self->pending_prompt, self->pending_images);
	self->worker_active = false;
}

void VibeAIPlugin::_on_generate_pressed() {
	if (worker_active) {
		return;
	}
	String prompt = prompt_input->get_text().strip_edges();
	if (prompt.is_empty()) {
		return;
	}
	if (model_picker && model_picker->get_selected() >= 0) {
		client->set_model(model_picker->get_item_text(model_picker->get_selected()));
	}
	pending_prompt = prompt;
	prompt_input->set_text("");
	_add_chat_bubble("You", prompt, true);
	last_log_count = 0;

	if (worker_thread.is_started()) {
		worker_thread.wait_to_finish();
	}
	worker_active = true;
	generate_btn->set_disabled(true);
	cancel_btn->set_visible(true);
	if (viewer_status_pill) {
		viewer_status_pill->set_text("  |  Building...");
	}
	worker_thread.start(_worker_entry, this);
}

void VibeAIPlugin::_on_cancel_pressed() {
	if (orchestrator.is_valid()) {
		orchestrator->cancel();
	}
}

void VibeAIPlugin::_on_undo_pressed() {
	if (bridge.is_valid()) {
		Dictionary r = bridge->undo_last_action();
		_add_chat_bubble("Vibe AI", bool(r["ok"]) ? ("Undid: " + String(r["undone"])) : String(r.get("error", "Nothing to undo")), false);
	}
}

void VibeAIPlugin::_on_playtest_pressed() {
	if (bridge.is_null() || worker_active) {
		return;
	}
	if (viewer_status_pill) {
		viewer_status_pill->set_text("  |  Playtesting...");
	}
	Dictionary pt = bridge->run_playtest(2.5);
	Array shots = pt.get("shots", Array());
	if (shots.size() > 0) {
		_load_preview_image(String(shots[shots.size() - 1]));
	}
	if (viewer_status_pill) {
		viewer_status_pill->set_text(bool(pt.get("ok", false)) ? "  |  Playtest OK" : "  |  Playtest Error");
	}
}

void VibeAIPlugin::_on_save_key_pressed() {
	if (EditorSettings::get_singleton() && api_key_input) {
		EditorSettings::get_singleton()->set("vibe/openrouter/api_key", api_key_input->get_text().strip_edges());
		_add_chat_bubble("Vibe AI", "OpenRouter API key saved to Editor Settings.", false);
	}
}

void VibeAIPlugin::_on_attach_image_pressed() {
	if (img_dialog) {
		img_dialog->popup_centered_ratio(0.6);
	}
}

void VibeAIPlugin::_on_image_selected(const String &p_path) {
	pending_images.push_back(p_path);
	if (attached_label) {
		attached_label->set_text("Attached: " + p_path.get_file() + " (" + itos(pending_images.size()) + ")");
		attached_label->set_visible(true);
	}
}

void VibeAIPlugin::_on_forgen_generate_pressed() {
	if (bridge.is_null() || !forgen_prompt_edit) {
		return;
	}
	String p = forgen_prompt_edit->get_text().strip_edges();
	if (p.is_empty()) {
		return;
	}
	String cat = forgen_cat_opt ? forgen_cat_opt->get_item_text(forgen_cat_opt->get_selected()) : "prop";
	if (forgen_progress) {
		forgen_progress->set_visible(true);
		forgen_progress->set_value(35);
	}
	if (forgen_status_label) {
		forgen_status_label->set_text("Generating 3D GLB via local Forgen sidecar...");
	}
	Dictionary res = bridge->generate_3d_asset(p, cat, "standard");
	if (forgen_progress) {
		forgen_progress->set_value(100);
		forgen_progress->set_visible(false);
	}
	if (bool(res.get("ok", false))) {
		forgen_status_label->set_text("Generated " + String(res["glb_path"]) + " (" + itos(int(res["tris"])) + " tris)");
		_refresh_assets_and_credits();
	} else {
		forgen_status_label->set_text("Forgen error: " + String(res.get("error", "unknown")));
	}
}

void VibeAIPlugin::_on_forgen_cancel_pressed() {
	if (bridge.is_valid() && bridge->get_forgen_client().is_valid()) {
		bridge->get_forgen_client()->cancel_active_job();
	}
}

void VibeAIPlugin::_on_finder_search_pressed() {
	if (bridge.is_null() || !finder_query_edit || !finder_results_list) {
		return;
	}
	String q = finder_query_edit->get_text().strip_edges();
	String t = finder_type_opt ? finder_type_opt->get_item_text(finder_type_opt->get_selected()) : "all";
	Dictionary res = bridge->search_online_assets(q, t, "cc0", 12);
	last_finder_results = res.get("results", Array());
	finder_results_list->clear();
	for (int i = 0; i < last_finder_results.size(); i++) {
		Dictionary it = last_finder_results[i];
		String label = "[" + String(it["source"]) + " | " + String(it["license"]) + "] " + String(it["title"]) + " (" + String(it["type"]) + ")";
		finder_results_list->add_item(label);
	}
}

void VibeAIPlugin::_on_finder_download_pressed() {
	if (bridge.is_null() || !finder_results_list) {
		return;
	}
	PackedInt32Array sel = finder_results_list->get_selected_items();
	if (sel.is_empty() || sel[0] >= last_finder_results.size()) {
		return;
	}
	Dictionary it = last_finder_results[sel[0]];
	Dictionary r = bridge->download_online_asset(
			String(it["source"]),
			String(it["id"]),
			String(it["download_url"]),
			String(it["title"]),
			String(it["type"]),
			String(it["license"]),
			String(it["author"]),
			String(it["source_url"]));
	if (bool(r.get("ok", false))) {
		forgen_status_label->set_text("Downloaded " + String(r["res_path"]) + " (logged in CREDITS.md)");
		_refresh_assets_and_credits();
	} else {
		forgen_status_label->set_text("Download error: " + String(r.get("error", "unknown")));
	}
}

void VibeAIPlugin::_on_mcp_toggled(bool p_enabled) {
	if (!mcp_server.is_valid()) {
		mcp_server.instantiate();
		mcp_server->set_bridge(bridge);
	}
	if (p_enabled) {
		String tok = VibeMCPServer::generate_token();
		Error err = mcp_server->start(41937, tok);
		if (err == OK) {
			if (mcp_status_label) {
				mcp_status_label->set_text("MCP: Listening on http://127.0.0.1:41937/mcp (Bearer token copied to EditorSettings)");
			}
			EditorSettings::get_singleton()->set_setting("vibe_ai/mcp_token", tok);
		} else if (mcp_status_label) {
			mcp_status_label->set_text("MCP: Failed to bind 127.0.0.1:41937");
		}
	} else {
		mcp_server->stop();
		if (mcp_status_label) {
			mcp_status_label->set_text("MCP: Off (opt-in, Bearer token protected)");
		}
	}
}

void VibeAIPlugin::_on_poll_timeout() {
	if (mcp_server.is_valid() && mcp_server->is_running()) {
		mcp_server->poll();
	}
	if (orchestrator.is_null()) {
		return;
	}
	Dictionary st_dict = orchestrator->get_status_snapshot();
	int st = int(st_dict.get("stage", 0));
	double prog = double(st_dict.get("progress", 0.0));

	if (stepper) {
		stepper->set_steps_state(st);
		if (st >= 1 && st <= 5) {
			stepper->advance_spinner(0.06f);
		}
	}
	if (progress_bar) {
		double cur = progress_bar->get_value();
		progress_bar->set_value(cur + (prog - cur) * 0.25);
	}

	PackedStringArray logs = st_dict.get("log", PackedStringArray());
	for (int i = last_log_count; i < logs.size(); i++) {
		status_label->set_text(logs[i]);
		_add_chat_bubble("Vibe AI", logs[i], false);
	}
	last_log_count = logs.size();

	String shot = st_dict.get("latest_shot_path", "");
	if (!shot.is_empty()) {
		_load_preview_image(shot);
	}

	if (storyboard_graph) {
		storyboard_graph->set_project_root(bridge->get_project_root());
	}
	if (storyboard_plan_view && !orchestrator->get_last_plan_text().is_empty()) {
		storyboard_plan_view->set_text(orchestrator->get_last_plan_text());
	}
	if (storyboard_design_view && !orchestrator->get_last_design_text().is_empty()) {
		storyboard_design_view->set_text(orchestrator->get_last_design_text());
	}

	if (client.is_valid() && usage_label) {
		int64_t tok = client->get_total_prompt_tokens() + client->get_total_completion_tokens();
		double cost = client->get_total_estimated_cost_usd();
		usage_label->set_text("Tokens: " + itos(tok) + "  |  Est. cost: $" + String::num(cost, 4));
	}

	if (!worker_active && generate_btn && generate_btn->is_disabled()) {
		generate_btn->set_disabled(false);
		cancel_btn->set_visible(false);
		pending_images.clear();
		if (attached_label) {
			attached_label->set_visible(false);
		}
		if (viewer_status_pill) {
			viewer_status_pill->set_text(st == VibeAgentOrchestrator::STAGE_DONE ? "  |  Ready" : "  |  Idle");
		}
		_refresh_assets_and_credits();
	}
}

void VibeAIPlugin::_notification(int p_what) {
	if (p_what == NOTIFICATION_ENTER_TREE) {
		_apply_dynamic_theme_styles();
	}
}

void VibeAIPlugin::_bind_methods() {
	ClassDB::bind_method(D_METHOD("_apply_editor_mode", "vibe_mode"), &VibeAIPlugin::_apply_editor_mode);
}
