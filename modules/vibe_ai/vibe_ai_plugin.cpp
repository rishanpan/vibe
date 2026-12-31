#ifdef TOOLS_ENABLED

#include "vibe_ai_plugin.h"

#include "core/object/callable_mp.h"
#include "core/object/class_db.h"
#include "core/version.h"
#include "editor/docks/editor_dock_manager.h"
#include "editor/editor_main_screen.h"
#include "editor/editor_node.h"
#include "editor/settings/editor_settings.h"
#include "editor/themes/editor_scale.h"
#include "scene/gui/box_container.h"
#include "scene/gui/button.h"
#include "scene/gui/label.h"
#include "scene/gui/line_edit.h"
#include "scene/gui/separator.h"
#include "scene/gui/split_container.h"
#include "scene/gui/tab_bar.h"
#include "scene/gui/tab_container.h"
#include "scene/gui/text_edit.h"

static constexpr const char *SETTING_OPENROUTER_KEY = "vibe/ai/openrouter_api_key";
static constexpr const char *SETTING_OPENROUTER_URL = "vibe/ai/openrouter_base_url";
static constexpr const char *SETTING_DEFAULT_MODEL = "vibe/ai/default_model";
static constexpr const char *SETTING_FORGEN_URL = "vibe/ai/forgen_url";
static constexpr const char *SETTING_UI_MODE = "vibe/ui/mode";

void VibeAIPlugin::_register_settings() {
	EditorSettings *es = EditorSettings::get_singleton();
	if (!es) {
		return;
	}
	if (!es->has_setting(SETTING_OPENROUTER_KEY)) {
		es->set_setting(SETTING_OPENROUTER_KEY, "");
	}
	es->set_initial_value(SETTING_OPENROUTER_KEY, "", false);

	if (!es->has_setting(SETTING_OPENROUTER_URL)) {
		es->set_setting(SETTING_OPENROUTER_URL, "https://openrouter.ai/api/v1");
	}
	es->set_initial_value(SETTING_OPENROUTER_URL, "https://openrouter.ai/api/v1", false);

	if (!es->has_setting(SETTING_DEFAULT_MODEL)) {
		es->set_setting(SETTING_DEFAULT_MODEL, "deepseek/deepseek-chat");
	}
	es->set_initial_value(SETTING_DEFAULT_MODEL, "deepseek/deepseek-chat", false);

	if (!es->has_setting(SETTING_FORGEN_URL)) {
		es->set_setting(SETTING_FORGEN_URL, "http://127.0.0.1:4173");
	}
	es->set_initial_value(SETTING_FORGEN_URL, "http://127.0.0.1:4173", false);

	if (!es->has_setting(SETTING_UI_MODE)) {
		es->set_setting(SETTING_UI_MODE, "vibe");
	}
	es->set_initial_value(SETTING_UI_MODE, "vibe", false);
	es->add_property_hint(PropertyInfo(Variant::STRING, SETTING_UI_MODE, PROPERTY_HINT_ENUM, "vibe,advanced"));
}

bool VibeAIPlugin::_is_vibe_mode() const {
	EditorSettings *es = EditorSettings::get_singleton();
	if (!es || !es->has_setting(SETTING_UI_MODE)) {
		return true;
	}
	return String(es->get_setting(SETTING_UI_MODE)).to_lower() != "advanced";
}

void VibeAIPlugin::_sync_from_settings() {
	EditorSettings *es = EditorSettings::get_singleton();
	if (!es) {
		return;
	}
	if (api_key_edit) {
		api_key_edit->set_text(String(es->get_setting(SETTING_OPENROUTER_KEY)));
	}
	if (model_edit) {
		model_edit->set_text(String(es->get_setting(SETTING_DEFAULT_MODEL)));
	}
	if (forgen_url_edit) {
		forgen_url_edit->set_text(String(es->get_setting(SETTING_FORGEN_URL)));
	}
	_update_status_label();
	_apply_ui_mode();
}

void VibeAIPlugin::_update_status_label() {
	if (!status_label) {
		return;
	}
	EditorSettings *es = EditorSettings::get_singleton();
	const String key = es ? String(es->get_setting(SETTING_OPENROUTER_KEY)).strip_edges() : String();
	if (key.is_empty()) {
		status_label->set_text(TTR("OpenRouter key: Not configured (stored locally in Editor Settings)"));
	} else {
		status_label->set_text(TTR("OpenRouter key: Configured locally"));
	}
}

void VibeAIPlugin::_apply_ui_mode() {
	const bool vibe_mode = _is_vibe_mode();

	if (mode_toggle_button) {
		mode_toggle_button->set_text(vibe_mode ? TTR("Mode: Vibe") : TTR("Mode: Advanced"));
		mode_toggle_button->set_tooltip_text(
				vibe_mode
						? TTR("Vibe Mode (100% AI-driven, no manual editing: describe, approve/redirect, give feedback, and play). Click for Advanced Mode.")
						: TTR("Advanced Mode (full Godot editor + AI panels). Click to switch to Vibe Mode."));
	}

	if (EditorDockManager::get_singleton()) {
		EditorDockManager::get_singleton()->set_docks_visible(!vibe_mode);
	}

	if (EditorNode::get_singleton()) {
		EditorMainScreen *main_screen = EditorNode::get_editor_main_screen();
		if (main_screen) {
			TabBar *tb = main_screen->get_tab_bar();
			if (tb) {
				int vibe_tab_idx = -1;
				for (int i = 0; i < tb->get_tab_count(); i++) {
					const bool is_vibe_tab = (tb->get_tab_title(i) == "Vibe");
					if (is_vibe_tab) {
						vibe_tab_idx = i;
						tb->set_tab_hidden(i, false);
					} else {
						tb->set_tab_hidden(i, vibe_mode);
					}
				}
				if (vibe_mode && vibe_tab_idx >= 0) {
					main_screen->set_current_tab(vibe_tab_idx);
				}
			}
		}
	}
}

void VibeAIPlugin::_on_mode_toggle_pressed() {
	EditorSettings *es = EditorSettings::get_singleton();
	if (!es) {
		return;
	}
	const String next_mode = _is_vibe_mode() ? "advanced" : "vibe";
	es->set_setting(SETTING_UI_MODE, next_mode);
	es->save();
	_apply_ui_mode();
}

void VibeAIPlugin::_on_save_pressed() {
	EditorSettings *es = EditorSettings::get_singleton();
	if (!es) {
		return;
	}
	if (api_key_edit) {
		es->set_setting(SETTING_OPENROUTER_KEY, api_key_edit->get_text().strip_edges());
	}
	if (model_edit) {
		es->set_setting(SETTING_DEFAULT_MODEL, model_edit->get_text().strip_edges());
	}
	if (forgen_url_edit) {
		es->set_setting(SETTING_FORGEN_URL, forgen_url_edit->get_text().strip_edges());
	}
	es->save();
	_update_status_label();
}

void VibeAIPlugin::make_visible(bool p_visible) {
	if (vibe_main_screen) {
		vibe_main_screen->set_visible(p_visible);
	}
}

void VibeAIPlugin::_notification(int p_what) {
	switch (p_what) {
		case NOTIFICATION_ENTER_TREE: {
			_register_settings();
			_sync_from_settings();
			callable_mp(this, &VibeAIPlugin::_apply_ui_mode).call_deferred();
		} break;
		case EditorSettings::NOTIFICATION_EDITOR_SETTINGS_CHANGED: {
			_sync_from_settings();
		} break;
	}
}

void VibeAIPlugin::_bind_methods() {
	ClassDB::bind_method(D_METHOD("_on_save_pressed"), &VibeAIPlugin::_on_save_pressed);
	ClassDB::bind_method(D_METHOD("_on_mode_toggle_pressed"), &VibeAIPlugin::_on_mode_toggle_pressed);
}

VibeAIPlugin::VibeAIPlugin() {
	_register_settings();

	// Top-toolbar mode toggle button (Vibe Mode <-> Advanced Mode)
	mode_toggle_button = memnew(Button);
	mode_toggle_button->set_flat(false);
	mode_toggle_button->set_text(TTR("Mode: Vibe"));
	mode_toggle_button->connect(SceneStringName(pressed), callable_mp(this, &VibeAIPlugin::_on_mode_toggle_pressed));
	add_control_to_container(CONTAINER_TOOLBAR, mode_toggle_button);

	// Vibe Mode main-screen workspace scaffold (Game Viewer, Storyboard, Assets + AI panel)
	vibe_main_screen = memnew(HSplitContainer);
	vibe_main_screen->set_name("Vibe");
	vibe_main_screen->set_h_size_flags(Control::SIZE_EXPAND_FILL);
	vibe_main_screen->set_v_size_flags(Control::SIZE_EXPAND_FILL);
	vibe_main_screen->hide();

	vibe_workspace_tabs = memnew(TabContainer);
	vibe_workspace_tabs->set_h_size_flags(Control::SIZE_EXPAND_FILL);
	vibe_workspace_tabs->set_v_size_flags(Control::SIZE_EXPAND_FILL);
	vibe_main_screen->add_child(vibe_workspace_tabs);

	Label *game_view_placeholder = memnew(Label);
	game_view_placeholder->set_name(TTR("Game Viewer"));
	game_view_placeholder->set_horizontal_alignment(HORIZONTAL_ALIGNMENT_CENTER);
	game_view_placeholder->set_vertical_alignment(VERTICAL_ALIGNMENT_CENTER);
	game_view_placeholder->set_text(TTR("Game Viewer & Live Playtest Viewport\nDescribe your game on the right, or switch to Advanced Mode anytime."));
	vibe_workspace_tabs->add_child(game_view_placeholder);

	Label *storyboard_placeholder = memnew(Label);
	storyboard_placeholder->set_name(TTR("Storyboard"));
	storyboard_placeholder->set_horizontal_alignment(HORIZONTAL_ALIGNMENT_CENTER);
	storyboard_placeholder->set_vertical_alignment(VERTICAL_ALIGNMENT_CENTER);
	storyboard_placeholder->set_text(TTR("Storyboard Editor (Acts -> Scenes -> Beats -> Missions)\nSketch frames, dialogue, and quest compilation."));
	vibe_workspace_tabs->add_child(storyboard_placeholder);

	Label *assets_placeholder = memnew(Label);
	assets_placeholder->set_name(TTR("Assets"));
	assets_placeholder->set_horizontal_alignment(HORIZONTAL_ALIGNMENT_CENTER);
	assets_placeholder->set_vertical_alignment(VERTICAL_ALIGNMENT_CENTER);
	assets_placeholder->set_text(TTR("Assets Gallery (Forgen 3D + Free CC0/CC Libraries)\\nPreview AI-selected assets, check licenses, and ask AI to swap or regenerate."));
	vibe_workspace_tabs->add_child(assets_placeholder);

	VBoxContainer *vibe_ai_sidebar = memnew(VBoxContainer);
	vibe_ai_sidebar->set_custom_minimum_size(Size2(320, 0) * EDSCALE);
	vibe_main_screen->add_child(vibe_ai_sidebar);

	Label *sidebar_title = memnew(Label);
	sidebar_title->set_text(String("Vibe AI  (v") + VIBE_VERSION_STRING + ")");
	sidebar_title->set_theme_type_variation("HeaderSmall");
	vibe_ai_sidebar->add_child(sidebar_title);

	TextEdit *prompt_box = memnew(TextEdit);
	prompt_box->set_placeholder(TTR("Describe your game, approve a checkpoint, or give feedback..."));
	prompt_box->set_custom_minimum_size(Size2(0, 110) * EDSCALE);
	vibe_ai_sidebar->add_child(prompt_box);

	Label *pipeline_steps = memnew(Label);
	pipeline_steps->set_autowrap_mode(TextServer::AUTOWRAP_WORD_SMART);
	pipeline_steps->set_text(TTR("Step Progress:\n1. Planner\n2. Designer\n3. Builder\n4. Tester\n5. Checker"));
	pipeline_steps->set_self_modulate(Color(0.75, 0.82, 0.86, 0.92));
	vibe_ai_sidebar->add_child(pipeline_steps);

	if (EditorNode::get_singleton() && EditorNode::get_editor_main_screen()) {
		EditorNode::get_editor_main_screen()->get_control()->add_child(vibe_main_screen);
	}

	// AI Dock for Advanced Mode (OpenRouter & Forgen settings + status)
	dock = memnew(VBoxContainer);
	dock->set_name("AI");
	dock->set_custom_minimum_size(Size2(220, 0) * EDSCALE);

	Label *title = memnew(Label);
	title->set_text(String("Vibe AI  (v") + VIBE_VERSION_STRING + ")");
	title->set_theme_type_variation("HeaderSmall");
	dock->add_child(title);

	Label *subtitle = memnew(Label);
	subtitle->set_text(VIBE_TAGLINE);
	subtitle->set_self_modulate(Color(0.65, 0.72, 0.78, 0.9));
	dock->add_child(subtitle);

	dock->add_child(memnew(HSeparator));

	Label *key_label = memnew(Label);
	key_label->set_text(TTR("OpenRouter API Key"));
	dock->add_child(key_label);

	api_key_edit = memnew(LineEdit);
	api_key_edit->set_secret(true);
	api_key_edit->set_placeholder("sk-or-v1-...");
	api_key_edit->set_clear_button_enabled(true);
	dock->add_child(api_key_edit);

	Label *model_label = memnew(Label);
	model_label->set_text(TTR("Default Model"));
	dock->add_child(model_label);

	model_edit = memnew(LineEdit);
	model_edit->set_placeholder("deepseek/deepseek-chat");
	dock->add_child(model_edit);

	Label *forgen_label = memnew(Label);
	forgen_label->set_text(TTR("Forgen Local Sidecar URL"));
	dock->add_child(forgen_label);

	forgen_url_edit = memnew(LineEdit);
	forgen_url_edit->set_placeholder("http://127.0.0.1:4173");
	dock->add_child(forgen_url_edit);

	save_button = memnew(Button);
	save_button->set_text(TTR("Save AI Settings"));
	save_button->connect(SceneStringName(pressed), callable_mp(this, &VibeAIPlugin::_on_save_pressed));
	dock->add_child(save_button);

	status_label = memnew(Label);
	status_label->set_autowrap_mode(TextServer::AUTOWRAP_WORD_SMART);
	status_label->set_self_modulate(Color(0.68, 0.85, 0.78, 1.0));
	dock->add_child(status_label);

	dock->add_child(memnew(HSeparator));

	Label *roadmap_label = memnew(Label);
	roadmap_label->set_autowrap_mode(TextServer::AUTOWRAP_WORD_SMART);
	roadmap_label->set_text(TTR("Modes: Vibe Mode (default) | Advanced Mode\nSwitch anytime from the top toolbar or Editor Settings (vibe/ui/mode)."));
	roadmap_label->set_self_modulate(Color(0.75, 0.78, 0.82, 0.85));
	dock->add_child(roadmap_label);

	add_control_to_dock(DOCK_SLOT_RIGHT_UL, dock);
	_sync_from_settings();
}

VibeAIPlugin::~VibeAIPlugin() {
	if (mode_toggle_button) {
		remove_control_from_container(CONTAINER_TOOLBAR, mode_toggle_button);
		memdelete(mode_toggle_button);
		mode_toggle_button = nullptr;
	}
	if (vibe_main_screen) {
		memdelete(vibe_main_screen);
		vibe_main_screen = nullptr;
	}
	if (dock) {
		remove_control_from_docks(dock);
		memdelete(dock);
		dock = nullptr;
	}
}

#endif // TOOLS_ENABLED
