#ifdef TOOLS_ENABLED

#include "vibe_ai_plugin.h"

#include "core/io/image.h"
#include "core/object/callable_mp.h"
#include "core/object/class_db.h"
#include "core/version.h"
#include "editor/docks/editor_dock_manager.h"
#include "editor/editor_interface.h"
#include "editor/editor_main_screen.h"
#include "editor/editor_node.h"
#include "editor/run/editor_run_bar.h"
#include "editor/settings/editor_settings.h"
#include "editor/themes/editor_scale.h"
#include "scene/animation/tween.h"
#include "scene/gui/box_container.h"
#include "scene/gui/button.h"
#include "scene/gui/file_dialog.h"
#include "scene/gui/label.h"
#include "scene/gui/line_edit.h"
#include "scene/gui/option_button.h"
#include "scene/gui/panel_container.h"
#include "scene/gui/progress_bar.h"
#include "scene/gui/rich_text_label.h"
#include "scene/gui/separator.h"
#include "scene/gui/split_container.h"
#include "scene/gui/tab_bar.h"
#include "scene/gui/tab_container.h"
#include "scene/gui/text_edit.h"
#include "scene/gui/texture_rect.h"
#include "scene/main/timer.h"
#include "scene/resources/image_texture.h"

static constexpr const char *SETTING_OPENROUTER_KEY = "vibe/ai/openrouter_api_key";
static constexpr const char *SETTING_OPENROUTER_URL = "vibe/ai/openrouter_base_url";
static constexpr const char *SETTING_DEFAULT_MODEL = "vibe/ai/default_model";
static constexpr const char *SETTING_FORGEN_URL = "vibe/ai/forgen_url";
static constexpr const char *SETTING_UI_MODE = "vibe/ui/mode";

static const char *CURATED_MODELS[] = {
	"deepseek/deepseek-v4.1-flash-1214",
	"deepseek/deepseek-chat",
	"anthropic/claude-sonnet-4.5",
	"openai/gpt-4.1",
	"google/gemini-2.5-pro",
	nullptr
};

static const char *STEP_NAMES[5] = {
	"Planner",
	"Designer",
	"Builder",
	"Tester",
	"Checker"
};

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
		es->set_setting(SETTING_DEFAULT_MODEL, "deepseek/deepseek-v4.1-flash-1214");
	}
	es->set_initial_value(SETTING_DEFAULT_MODEL, "deepseek/deepseek-v4.1-flash-1214", false);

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
	String cur_model = String(es->get_setting(SETTING_DEFAULT_MODEL));
	if (api_key_edit) {
		api_key_edit->set_text(String(es->get_setting(SETTING_OPENROUTER_KEY)));
	}
	if (model_edit) {
		model_edit->set_text(cur_model);
	}
	if (forgen_url_edit) {
		forgen_url_edit->set_text(String(es->get_setting(SETTING_FORGEN_URL)));
	}
	if (vibe_model_picker) {
		for (int i = 0; i < vibe_model_picker->get_item_count(); i++) {
			if (vibe_model_picker->get_item_text(i) == cur_model) {
				vibe_model_picker->select(i);
				break;
			}
		}
	}
	if (orchestrator.is_valid() && orchestrator->get_client().is_valid()) {
		orchestrator->get_client()->set_model(cur_model);
		orchestrator->get_client()->set_base_url(String(es->get_setting(SETTING_OPENROUTER_URL)));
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
				if (vibe_main_screen) {
					vibe_main_screen->set_visible(vibe_mode);
				}
				main_screen->set_visible(!vibe_mode);
			}
		}
	}
}

void VibeAIPlugin::_animate_progress(ProgressBar *p_bar, double p_target) {
	if (!p_bar || !is_inside_tree()) {
		return;
	}
	Ref<Tween> tw = create_tween();
	if (tw.is_valid()) {
		tw->set_trans(Tween::TRANS_CUBIC);
		tw->set_ease(Tween::EASE_OUT);
		tw->tween_property(p_bar, NodePath("value"), p_target, 0.35);
	} else {
		p_bar->set_value(p_target);
	}
}

void VibeAIPlugin::_update_step_badges(int p_stage) {
	for (int i = 0; i < 5; i++) {
		if (!step_labels[i]) {
			continue;
		}
		int stage_idx = i + 1;
		String state_txt;
		Color col(0.58, 0.65, 0.73, 0.85);
		if (p_stage == VibeAgentOrchestrator::STAGE_DONE || (p_stage > stage_idx && p_stage != VibeAgentOrchestrator::STAGE_FAILED)) {
			state_txt = String("[OK] ") + STEP_NAMES[i] + " - Completed";
			col = Color(0.145, 0.714, 1.0, 1.0);
		} else if (p_stage == stage_idx) {
			state_txt = String("[>>] ") + STEP_NAMES[i] + " - Running...";
			col = Color(0.95, 0.98, 1.0, 1.0);
		} else if (p_stage == VibeAgentOrchestrator::STAGE_FAILED && stage_idx == 5) {
			state_txt = String("[!!] ") + STEP_NAMES[i] + " - Needs attention";
			col = Color(1.0, 0.45, 0.40, 1.0);
		} else {
			state_txt = String("[  ] ") + STEP_NAMES[i] + " - Pending";
		}
		step_labels[i]->set_text(state_txt);
		step_labels[i]->set_self_modulate(col);
	}
}

void VibeAIPlugin::_worker_thread_func(void *p_userdata) {
	VibeAIPlugin *self = static_cast<VibeAIPlugin *>(p_userdata);
	if (self && self->orchestrator.is_valid()) {
		self->orchestrator->run_pipeline(self->pending_prompt, self->attached_images);
	}
	if (self) {
		self->worker_running = false;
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

void VibeAIPlugin::_on_model_selected(int p_idx) {
	if (!vibe_model_picker || p_idx < 0) {
		return;
	}
	String model = vibe_model_picker->get_item_text(p_idx);
	EditorSettings *es = EditorSettings::get_singleton();
	if (es) {
		es->set_setting(SETTING_DEFAULT_MODEL, model);
		es->save();
	}
	if (model_edit) {
		model_edit->set_text(model);
	}
	if (orchestrator.is_valid() && orchestrator->get_client().is_valid()) {
		orchestrator->get_client()->set_model(model);
	}
}

void VibeAIPlugin::_on_attach_image_pressed() {
	if (image_file_dialog) {
		image_file_dialog->popup_centered_ratio(0.5);
	}
}

void VibeAIPlugin::_on_image_selected(const String &p_path) {
	if (!p_path.is_empty()) {
		attached_images.push_back(p_path);
		if (attached_images_label) {
			attached_images_label->set_text(vformat(TTR("Reference images attached: %d"), attached_images.size()));
		}
	}
}

void VibeAIPlugin::_on_generate_pressed() {
	if (worker_running) {
		return;
	}
	String prompt = vibe_prompt_edit ? vibe_prompt_edit->get_text().strip_edges() : String();
	if (prompt.is_empty()) {
		return;
	}
	if (worker_thread.is_started()) {
		worker_thread.wait_to_finish();
	}
	pending_prompt = prompt;
	last_log_count = 0;
	last_progress_target = 0.0;
	if (chat_log) {
		chat_log->append_text("\n[color=#25B6FF][b]You:[/b][/color] " + prompt + "\n");
	}
	if (vibe_prompt_edit) {
		vibe_prompt_edit->clear();
	}
	worker_running = true;
	if (vibe_generate_button) {
		vibe_generate_button->set_disabled(true);
	}
	if (vibe_cancel_button) {
		vibe_cancel_button->set_disabled(false);
	}
	worker_thread.start(_worker_thread_func, this);
}

void VibeAIPlugin::_on_cancel_pressed() {
	if (orchestrator.is_valid()) {
		orchestrator->cancel();
	}
}

void VibeAIPlugin::_on_play_game_pressed() {
	if (EditorRunBar::get_singleton()) {
		EditorRunBar::get_singleton()->play_main_scene();
	}
}

void VibeAIPlugin::_on_undo_ai_pressed() {
	if (orchestrator.is_valid() && orchestrator->get_bridge().is_valid()) {
		Dictionary res = orchestrator->get_bridge()->undo_last_action();
		if (dock_stage_label) {
			dock_stage_label->set_text(bool(res["ok"]) ? ("Undid: " + String(res.get("undone", ""))) : String(res.get("error", "Nothing to undo")));
		}
	}
}

void VibeAIPlugin::_on_poll_timeout() {
	if (_is_vibe_mode() && vibe_main_screen && !vibe_main_screen->is_visible()) {
		_apply_ui_mode();
	}
	if (!orchestrator.is_valid()) {
		return;
	}
	Dictionary snap = orchestrator->get_status_snapshot();
	int stage = int(snap.get("stage", 0));
	double prog = double(snap.get("progress", 0.0));
	String msg = String(snap.get("message", ""));
	PackedStringArray logs = snap.get("logs", PackedStringArray());
	String shot = String(snap.get("latest_shot", ""));
	double cost = double(snap.get("estimated_cost_usd", 0.0));
	int64_t ptok = int64_t(snap.get("prompt_tokens", 0));
	int64_t ctok = int64_t(snap.get("completion_tokens", 0));

	if (logs.size() > last_log_count && chat_log) {
		for (int i = last_log_count; i < logs.size(); i++) {
			chat_log->append_text("[color=#9BB0C5]" + logs[i] + "[/color]\n");
		}
		last_log_count = logs.size();
	}

	if (Math::abs(prog - last_progress_target) > 0.5) {
		last_progress_target = prog;
		_animate_progress(vibe_progress_bar, prog);
		_animate_progress(dock_progress_bar, prog);
	}

	_update_step_badges(stage);

	if (dock_stage_label && !msg.is_empty()) {
		dock_stage_label->set_text(msg);
	}
	if (spend_label) {
		spend_label->set_text(vformat("Tokens: %d in / %d out  |  Est. spend: $%.4f", ptok, ctok, cost));
	}

	if (!shot.is_empty() && shot != last_displayed_shot && game_preview_rect) {
		Ref<Image> img = Image::load_from_file(shot);
		if (img.is_valid() && !img->is_empty()) {
			Ref<ImageTexture> tex = ImageTexture::create_from_image(img);
			game_preview_rect->set_texture(tex);
			last_displayed_shot = shot;
			if (game_preview_status) {
				game_preview_status->set_text(TTR("Latest playtest capture loaded. Click Play Game to test live."));
			}
		}
	}

	if (!worker_running) {
		if (vibe_generate_button) {
			vibe_generate_button->set_disabled(false);
		}
		if (vibe_cancel_button) {
			vibe_cancel_button->set_disabled(true);
		}
	}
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
	_sync_from_settings();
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
			if (poll_timer) {
				poll_timer->start();
			}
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
	ClassDB::bind_method(D_METHOD("_on_generate_pressed"), &VibeAIPlugin::_on_generate_pressed);
	ClassDB::bind_method(D_METHOD("_on_cancel_pressed"), &VibeAIPlugin::_on_cancel_pressed);
	ClassDB::bind_method(D_METHOD("_on_play_game_pressed"), &VibeAIPlugin::_on_play_game_pressed);
	ClassDB::bind_method(D_METHOD("_on_attach_image_pressed"), &VibeAIPlugin::_on_attach_image_pressed);
	ClassDB::bind_method(D_METHOD("_on_image_selected", "path"), &VibeAIPlugin::_on_image_selected);
	ClassDB::bind_method(D_METHOD("_on_model_selected", "index"), &VibeAIPlugin::_on_model_selected);
	ClassDB::bind_method(D_METHOD("_on_undo_ai_pressed"), &VibeAIPlugin::_on_undo_ai_pressed);
	ClassDB::bind_method(D_METHOD("_on_poll_timeout"), &VibeAIPlugin::_on_poll_timeout);
}

VibeAIPlugin::VibeAIPlugin() {
	_register_settings();
	orchestrator.instantiate();

	// Poll timer for smooth thread-safe UI updates
	poll_timer = memnew(Timer);
	poll_timer->set_wait_time(0.1);
	poll_timer->set_one_shot(false);
	poll_timer->connect("timeout", callable_mp(this, &VibeAIPlugin::_on_poll_timeout));
	add_child(poll_timer);

	image_file_dialog = memnew(FileDialog);
	image_file_dialog->set_file_mode(FileDialog::FILE_MODE_OPEN_FILE);
	image_file_dialog->set_access(FileDialog::ACCESS_FILESYSTEM);
	image_file_dialog->add_filter("*.png, *.jpg, *.jpeg, *.webp", "Reference Images");
	image_file_dialog->connect("file_selected", callable_mp(this, &VibeAIPlugin::_on_image_selected));
	add_child(image_file_dialog);

	// Top-toolbar mode toggle button (Vibe Mode <-> Advanced Mode)
	mode_toggle_button = memnew(Button);
	mode_toggle_button->set_flat(false);
	mode_toggle_button->set_text(TTR("Mode: Vibe"));
	mode_toggle_button->connect(SceneStringName(pressed), callable_mp(this, &VibeAIPlugin::_on_mode_toggle_pressed));
	add_control_to_container(CONTAINER_TOOLBAR, mode_toggle_button);

	// --- VIBE MODE MAIN SCREEN (100% AI-driven, zero manual editing tools) ---
	HSplitContainer *split = memnew(HSplitContainer);
	split->set_name("Vibe");
	split->set_h_size_flags(Control::SIZE_EXPAND_FILL);
	split->set_v_size_flags(Control::SIZE_EXPAND_FILL);
	split->hide();
	vibe_main_screen = split;

	vibe_workspace_tabs = memnew(TabContainer);
	vibe_workspace_tabs->set_h_size_flags(Control::SIZE_EXPAND_FILL);
	vibe_workspace_tabs->set_v_size_flags(Control::SIZE_EXPAND_FILL);
	split->add_child(vibe_workspace_tabs);

	// Tab 1: Game Viewer & Playtest
	VBoxContainer *viewer_vb = memnew(VBoxContainer);
	viewer_vb->set_name(TTR("Game Viewer"));
	viewer_vb->set_h_size_flags(Control::SIZE_EXPAND_FILL);
	viewer_vb->set_v_size_flags(Control::SIZE_EXPAND_FILL);
	vibe_workspace_tabs->add_child(viewer_vb);

	HBoxContainer *viewer_bar = memnew(HBoxContainer);
	viewer_vb->add_child(viewer_bar);

	game_preview_status = memnew(Label);
	game_preview_status->set_text(TTR("Game Viewer & Playtest - Describe your game on the right; AI builds and tests automatically."));
	game_preview_status->set_h_size_flags(Control::SIZE_EXPAND_FILL);
	viewer_bar->add_child(game_preview_status);

	play_game_button = memnew(Button);
	play_game_button->set_text(TTR("Play Game"));
	play_game_button->connect(SceneStringName(pressed), callable_mp(this, &VibeAIPlugin::_on_play_game_pressed));
	viewer_bar->add_child(play_game_button);

	game_preview_rect = memnew(TextureRect);
	game_preview_rect->set_h_size_flags(Control::SIZE_EXPAND_FILL);
	game_preview_rect->set_v_size_flags(Control::SIZE_EXPAND_FILL);
	game_preview_rect->set_expand_mode(TextureRect::EXPAND_IGNORE_SIZE);
	game_preview_rect->set_stretch_mode(TextureRect::STRETCH_KEEP_ASPECT_CENTERED);
	viewer_vb->add_child(game_preview_rect);

	// Tab 2: Storyboard (Review & Approve)
	Label *storyboard_placeholder = memnew(Label);
	storyboard_placeholder->set_name(TTR("Storyboard"));
	storyboard_placeholder->set_horizontal_alignment(HORIZONTAL_ALIGNMENT_CENTER);
	storyboard_placeholder->set_vertical_alignment(VERTICAL_ALIGNMENT_CENTER);
	storyboard_placeholder->set_text(TTR("Storyboard Review (Acts -> Scenes -> Beats -> Missions)\nReview AI-generated story beats and approve or redirect them in chat."));
	vibe_workspace_tabs->add_child(storyboard_placeholder);

	// Tab 3: Assets (Gallery)
	Label *assets_placeholder = memnew(Label);
	assets_placeholder->set_name(TTR("Assets"));
	assets_placeholder->set_horizontal_alignment(HORIZONTAL_ALIGNMENT_CENTER);
	assets_placeholder->set_vertical_alignment(VERTICAL_ALIGNMENT_CENTER);
	assets_placeholder->set_text(TTR("Assets Gallery (Forgen 3D + Free CC0/CC Libraries)\nPreview AI-selected assets, check licenses, and ask AI to swap or regenerate."));
	vibe_workspace_tabs->add_child(assets_placeholder);

	// Right Panel: Vibe AI Chat + Animated Step Progress
	PanelContainer *sidebar_panel = memnew(PanelContainer);
	sidebar_panel->set_custom_minimum_size(Size2(340, 0) * EDSCALE);
	split->add_child(sidebar_panel);

	VBoxContainer *vibe_ai_sidebar = memnew(VBoxContainer);
	vibe_ai_sidebar->add_theme_constant_override("separation", 8 * EDSCALE);
	sidebar_panel->add_child(vibe_ai_sidebar);

	Label *sidebar_title = memnew(Label);
	sidebar_title->set_text(String("Vibe AI  v") + VIBE_VERSION_STRING);
	sidebar_title->set_theme_type_variation("HeaderSmall");
	vibe_ai_sidebar->add_child(sidebar_title);

	vibe_model_picker = memnew(OptionButton);
	for (int i = 0; CURATED_MODELS[i] != nullptr; i++) {
		vibe_model_picker->add_item(CURATED_MODELS[i]);
	}
	vibe_model_picker->connect("item_selected", callable_mp(this, &VibeAIPlugin::_on_model_selected));
	vibe_ai_sidebar->add_child(vibe_model_picker);

	chat_log = memnew(RichTextLabel);
	chat_log->set_use_bbcode(true);
	chat_log->set_scroll_follow(true);
	chat_log->set_v_size_flags(Control::SIZE_EXPAND_FILL);
	chat_log->set_text("[color=#8C99AA]Ready. Describe a game idea below and click Generate.[/color]\n");
	vibe_ai_sidebar->add_child(chat_log);

	vibe_prompt_edit = memnew(TextEdit);
	vibe_prompt_edit->set_placeholder(TTR("Describe your game, approve a checkpoint, or give feedback..."));
	vibe_prompt_edit->set_custom_minimum_size(Size2(0, 88) * EDSCALE);
	vibe_ai_sidebar->add_child(vibe_prompt_edit);

	attached_images_label = memnew(Label);
	attached_images_label->set_text(TTR("Reference images attached: 0"));
	attached_images_label->set_self_modulate(Color(0.65, 0.72, 0.80, 0.9));
	vibe_ai_sidebar->add_child(attached_images_label);

	HBoxContainer *action_hb = memnew(HBoxContainer);
	vibe_ai_sidebar->add_child(action_hb);

	attach_image_button = memnew(Button);
	attach_image_button->set_text(TTR("Attach Image"));
	attach_image_button->connect(SceneStringName(pressed), callable_mp(this, &VibeAIPlugin::_on_attach_image_pressed));
	action_hb->add_child(attach_image_button);

	vibe_generate_button = memnew(Button);
	vibe_generate_button->set_text(TTR("Generate"));
	vibe_generate_button->set_h_size_flags(Control::SIZE_EXPAND_FILL);
	vibe_generate_button->connect(SceneStringName(pressed), callable_mp(this, &VibeAIPlugin::_on_generate_pressed));
	action_hb->add_child(vibe_generate_button);

	vibe_cancel_button = memnew(Button);
	vibe_cancel_button->set_text(TTR("Cancel"));
	vibe_cancel_button->set_disabled(true);
	vibe_cancel_button->connect(SceneStringName(pressed), callable_mp(this, &VibeAIPlugin::_on_cancel_pressed));
	action_hb->add_child(vibe_cancel_button);

	vibe_ai_sidebar->add_child(memnew(HSeparator));

	Label *step_hdr = memnew(Label);
	step_hdr->set_text(TTR("Step Progress"));
	step_hdr->set_theme_type_variation("HeaderSmall");
	vibe_ai_sidebar->add_child(step_hdr);

	vibe_progress_bar = memnew(ProgressBar);
	vibe_progress_bar->set_min(0);
	vibe_progress_bar->set_max(100);
	vibe_progress_bar->set_value(0);
	vibe_ai_sidebar->add_child(vibe_progress_bar);

	for (int i = 0; i < 5; i++) {
		step_labels[i] = memnew(Label);
		vibe_ai_sidebar->add_child(step_labels[i]);
	}
	_update_step_badges(VibeAgentOrchestrator::STAGE_IDLE);

	spend_label = memnew(Label);
	spend_label->set_text("Tokens: 0 in / 0 out  |  Est. spend: $0.0000");
	spend_label->set_self_modulate(Color(0.62, 0.72, 0.82, 0.85));
	vibe_ai_sidebar->add_child(spend_label);

	if (EditorNode::get_singleton() && EditorNode::get_editor_main_screen()) {
		Control *ms_parent = Object::cast_to<Control>(EditorNode::get_editor_main_screen()->get_parent());
		if (ms_parent) {
			ms_parent->add_child(vibe_main_screen);
		}
	}

	// --- ADVANCED MODE AI DOCK ---
	dock = memnew(VBoxContainer);
	dock->set_name("AI");
	dock->set_custom_minimum_size(Size2(240, 0) * EDSCALE);

	Label *title = memnew(Label);
	title->set_text(String("Vibe AI  v") + VIBE_VERSION_STRING);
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
	model_edit->set_placeholder("deepseek/deepseek-v4.1-flash-1214");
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
	status_label->set_self_modulate(Color(0.55, 0.82, 1.0, 1.0));
	dock->add_child(status_label);

	dock->add_child(memnew(HSeparator));

	dock_progress_bar = memnew(ProgressBar);
	dock_progress_bar->set_min(0);
	dock_progress_bar->set_max(100);
	dock->add_child(dock_progress_bar);

	dock_stage_label = memnew(Label);
	dock_stage_label->set_autowrap_mode(TextServer::AUTOWRAP_WORD_SMART);
	dock_stage_label->set_text(TTR("Idle - switch to Vibe Mode to run the full AI loop."));
	dock->add_child(dock_stage_label);

	undo_ai_button = memnew(Button);
	undo_ai_button->set_text(TTR("Undo Last AI Edit"));
	undo_ai_button->connect(SceneStringName(pressed), callable_mp(this, &VibeAIPlugin::_on_undo_ai_pressed));
	dock->add_child(undo_ai_button);

	add_control_to_dock(DOCK_SLOT_RIGHT_UL, dock);
	_sync_from_settings();
}

VibeAIPlugin::~VibeAIPlugin() {
	if (orchestrator.is_valid()) {
		orchestrator->cancel();
	}
	if (worker_thread.is_started()) {
		worker_thread.wait_to_finish();
	}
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
