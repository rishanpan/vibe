/**************************************************************************/
/*  vibe_ai_plugin.h                                                      */
/**************************************************************************/
/*  Vibe — The AI Game engine                                             */
/*  Polished Vibe Mode & Advanced Mode UI, Vertical Stepper, Chat         */
/*  Bubbles, Live Game Viewer, Storyboard, and Assets Tab (Forgen + CC0). */
/**************************************************************************/

#pragma once

#include "agent_orchestrator.h"
#include "editor_tool_bridge.h"
#include "openrouter_client.h"
#include "storyboard_view.h"
#include "vibe_mcp_server.h"

#include "core/os/thread.h"
#include "editor/plugins/editor_plugin.h"
#include "scene/gui/box_container.h"
#include "scene/gui/button.h"
#include "scene/gui/check_button.h"
#include "scene/gui/control.h"
#include "scene/gui/file_dialog.h"
#include "scene/gui/item_list.h"
#include "scene/gui/label.h"
#include "scene/gui/line_edit.h"
#include "scene/gui/option_button.h"
#include "scene/gui/panel_container.h"
#include "scene/gui/progress_bar.h"
#include "scene/gui/rich_text_label.h"
#include "scene/gui/scroll_container.h"
#include "scene/gui/split_container.h"
#include "scene/gui/text_edit.h"
#include "scene/gui/texture_rect.h"
#include "scene/main/timer.h"

class VibeStepperControl : public Control {
	GDCLASS(VibeStepperControl, Control);

public:
	enum StepState {
		STEP_PENDING = 0,
		STEP_RUNNING,
		STEP_DONE,
		STEP_FAILED,
	};

private:
	struct StepItem {
		String title;
		String subtitle;
		StepState state = STEP_PENDING;
	};

	Vector<StepItem> steps;
	float spinner_angle = 0.0f;

protected:
	void _notification(int p_what);

public:
	void set_steps_state(int p_stage, const String &p_running_sublabel = "");
	void advance_spinner(float p_delta);
	Size2 get_minimum_size() const override;

	VibeStepperControl();
};

class VibeAIPlugin : public EditorPlugin {
	GDCLASS(VibeAIPlugin, EditorPlugin);

private:
	// Core AI & Phase 3 backend
	Ref<VibeOpenRouterClient> client;
	Ref<VibeEditorToolBridge> bridge;
	Ref<VibeAgentOrchestrator> orchestrator;
	Ref<VibeMCPServer> mcp_server;

	// Background worker thread for AI loop
	Thread worker_thread;
	bool worker_active = false;
	String pending_prompt;
	PackedStringArray pending_images;
	Dictionary worker_result;

	// Editor mode toggle
	Button *mode_toggle_btn = nullptr;
	bool is_vibe_mode = false;
	VBoxContainer *vibe_workspace_root = nullptr;
	Control *vibe_top_tabs_bar = nullptr;
	Button *tab_btn_game = nullptr;
	Button *tab_btn_storyboard = nullptr;
	Button *tab_btn_assets = nullptr;
	int active_vibe_tab = 0; // 0=Game, 1=Storyboard, 2=Assets

	HSplitContainer *vibe_main_split = nullptr;
	VBoxContainer *vibe_ai_panel = nullptr;
	VBoxContainer *vibe_right_stack = nullptr;

	// Right-side tab pages
	PanelContainer *page_game_viewer = nullptr;
	PanelContainer *page_storyboard = nullptr;
	PanelContainer *page_assets = nullptr;

	// Game viewer widgets
	Label *viewer_status_pill = nullptr;
	Button *viewer_play_btn = nullptr;
	TextureRect *viewer_preview_tex = nullptr;
	Label *viewer_empty_label = nullptr;
	String displayed_shot_path;

	// Storyboard widgets
	VibeStoryboardView *storyboard_graph = nullptr;
	RichTextLabel *storyboard_plan_view = nullptr;
	RichTextLabel *storyboard_design_view = nullptr;

	// Assets tab widgets (Forgen + Online Asset Finder + CREDITS.md)
	Label *assets_mode_note = nullptr;
	HBoxContainer *forgen_bar = nullptr;
	LineEdit *forgen_prompt_edit = nullptr;
	OptionButton *forgen_cat_opt = nullptr;
	Button *forgen_gen_btn = nullptr;
	Button *forgen_cancel_btn = nullptr;
	ProgressBar *forgen_progress = nullptr;
	Label *forgen_status_label = nullptr;

	HBoxContainer *finder_bar = nullptr;
	LineEdit *finder_query_edit = nullptr;
	OptionButton *finder_type_opt = nullptr;
	Button *finder_search_btn = nullptr;
	ItemList *finder_results_list = nullptr;
	Button *finder_download_btn = nullptr;
	Array last_finder_results;

	RichTextLabel *credits_view = nullptr;

	// Shared AI Dock (reparented between Advanced dock and Vibe left panel)
	VBoxContainer *dock_root = nullptr;
	VibeStepperControl *stepper = nullptr;
	OptionButton *model_picker = nullptr;
	ProgressBar *progress_bar = nullptr;
	Label *status_label = nullptr;
	ScrollContainer *chat_scroll = nullptr;
	VBoxContainer *chat_bubbles = nullptr;
	TextEdit *prompt_input = nullptr;
	Button *attach_img_btn = nullptr;
	Label *attached_label = nullptr;
	Button *generate_btn = nullptr;
	Button *cancel_btn = nullptr;
	Button *undo_btn = nullptr;
	Label *usage_label = nullptr;

	// Settings panel (Advanced mode)
	PanelContainer *settings_box = nullptr;
	LineEdit *api_key_input = nullptr;
	Button *save_key_btn = nullptr;
	CheckButton *mcp_enable_toggle = nullptr;
	Label *mcp_status_label = nullptr;

	FileDialog *img_dialog = nullptr;
	Timer *poll_timer = nullptr;
	int last_log_count = 0;

	void _register_editor_settings();
	void _build_ai_panel();
	void _build_vibe_workspace();
	void _build_game_viewer_page();
	void _build_storyboard_page();
	void _build_assets_page();
	void _apply_dynamic_theme_styles();
	void _select_vibe_tab(int p_idx);
	void _add_chat_bubble(const String &p_sender, const String &p_text, bool p_is_user);
	void _load_preview_image(const String &p_abs_path);
	void _refresh_assets_and_credits();

	void _apply_editor_mode(bool p_vibe_mode);
	void _on_mode_toggle_pressed();
	void _on_generate_pressed();
	void _on_cancel_pressed();
	void _on_undo_pressed();
	void _on_playtest_pressed();
	void _on_save_key_pressed();
	void _on_mcp_toggled(bool p_enabled);
	void _on_attach_image_pressed();
	void _on_image_selected(const String &p_path);
	void _on_forgen_generate_pressed();
	void _on_forgen_cancel_pressed();
	void _on_finder_search_pressed();
	void _on_finder_download_pressed();
	void _on_poll_timeout();

	static void _worker_entry(void *p_userdata);

protected:
	static void _bind_methods();
	void _notification(int p_what);

public:
	virtual String get_plugin_name() const override { return "Vibe AI"; }
	virtual bool has_main_screen() const override { return false; }

	VibeAIPlugin();
	~VibeAIPlugin() override;
};
