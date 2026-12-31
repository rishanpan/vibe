#pragma once

#ifdef TOOLS_ENABLED

#include "editor/plugins/editor_plugin.h"

class Button;
class Control;
class Label;
class LineEdit;
class TabContainer;
class VBoxContainer;

class VibeAIPlugin : public EditorPlugin {
	GDCLASS(VibeAIPlugin, EditorPlugin);

private:
	VBoxContainer *dock = nullptr;
	Control *vibe_main_screen = nullptr;
	TabContainer *vibe_workspace_tabs = nullptr;
	Button *mode_toggle_button = nullptr;

	LineEdit *api_key_edit = nullptr;
	LineEdit *model_edit = nullptr;
	LineEdit *forgen_url_edit = nullptr;
	Label *status_label = nullptr;
	Button *save_button = nullptr;

	void _register_settings();
	void _sync_from_settings();
	void _on_save_pressed();
	void _on_mode_toggle_pressed();
	void _update_status_label();
	void _apply_ui_mode();
	bool _is_vibe_mode() const;

protected:
	void _notification(int p_what);
	static void _bind_methods();

public:
	virtual String get_plugin_name() const override { return "Vibe"; }
	virtual bool has_main_screen() const override { return true; }
	virtual void make_visible(bool p_visible) override;
	VibeAIPlugin();
	~VibeAIPlugin();
};

#endif // TOOLS_ENABLED
