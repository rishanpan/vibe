#pragma once

#ifdef TOOLS_ENABLED

#include "core/os/thread.h"
#include "editor/plugins/editor_plugin.h"

#include "agent_orchestrator.h"

class Button;
class Control;
class FileDialog;
class Label;
class LineEdit;
class OptionButton;
class ProgressBar;
class RichTextLabel;
class TabContainer;
class TextureRect;
class Timer;
class TextEdit;
class VBoxContainer;

class VibeAIPlugin : public EditorPlugin {
	GDCLASS(VibeAIPlugin, EditorPlugin);

private:
	VBoxContainer *dock = nullptr;
	Control *vibe_main_screen = nullptr;
	TabContainer *vibe_workspace_tabs = nullptr;
	Button *mode_toggle_button = nullptr;

	// Vibe Mode UI
	TextureRect *game_preview_rect = nullptr;
	Label *game_preview_status = nullptr;
	Button *play_game_button = nullptr;
	OptionButton *vibe_model_picker = nullptr;
	RichTextLabel *chat_log = nullptr;
	TextEdit *vibe_prompt_edit = nullptr;
	Button *attach_image_button = nullptr;
	Button *vibe_generate_button = nullptr;
	Button *vibe_cancel_button = nullptr;
	Label *attached_images_label = nullptr;
	ProgressBar *vibe_progress_bar = nullptr;
	Label *step_labels[5] = { nullptr, nullptr, nullptr, nullptr, nullptr };
	Label *spend_label = nullptr;
	FileDialog *image_file_dialog = nullptr;

	// Advanced Mode AI Dock UI
	LineEdit *api_key_edit = nullptr;
	LineEdit *model_edit = nullptr;
	LineEdit *forgen_url_edit = nullptr;
	Label *status_label = nullptr;
	Button *save_button = nullptr;
	Button *undo_ai_button = nullptr;
	ProgressBar *dock_progress_bar = nullptr;
	Label *dock_stage_label = nullptr;

	// Agent execution state
	Ref<VibeAgentOrchestrator> orchestrator;
	Thread worker_thread;
	bool worker_running = false;
	String pending_prompt;
	PackedStringArray attached_images;
	String last_displayed_shot;
	int last_log_count = 0;
	double last_progress_target = 0.0;
	Timer *poll_timer = nullptr;

	static void _worker_thread_func(void *p_userdata);
	void _register_settings();
	void _sync_from_settings();
	void _on_save_pressed();
	void _on_mode_toggle_pressed();
	void _on_generate_pressed();
	void _on_cancel_pressed();
	void _on_play_game_pressed();
	void _on_attach_image_pressed();
	void _on_image_selected(const String &p_path);
	void _on_model_selected(int p_idx);
	void _on_undo_ai_pressed();
	void _on_poll_timeout();
	void _update_status_label();
	void _apply_ui_mode();
	void _animate_progress(ProgressBar *p_bar, double p_target);
	void _update_step_badges(int p_stage);
	bool _is_vibe_mode() const;

protected:
	void _notification(int p_what);
	static void _bind_methods();

public:
	virtual String get_plugin_name() const override { return "Vibe"; }
	virtual bool has_main_screen() const override { return false; }
	virtual void make_visible(bool p_visible) override;
	VibeAIPlugin();
	~VibeAIPlugin();
};

#endif // TOOLS_ENABLED
