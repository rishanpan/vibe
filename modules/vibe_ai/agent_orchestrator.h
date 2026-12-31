#pragma once

#include "core/object/ref_counted.h"
#include "core/os/mutex.h"
#include "core/templates/safe_refcount.h"
#include "core/variant/array.h"
#include "core/variant/binder_common.h"
#include "core/variant/dictionary.h"

#include "editor_tool_bridge.h"
#include "openrouter_client.h"

class VibeAgentOrchestrator : public RefCounted {
	GDCLASS(VibeAgentOrchestrator, RefCounted);

public:
	enum Stage {
		STAGE_IDLE = 0,
		STAGE_PLANNING = 1,
		STAGE_DESIGNING = 2,
		STAGE_BUILDING = 3,
		STAGE_TESTING = 4,
		STAGE_CHECKING = 5,
		STAGE_DONE = 6,
		STAGE_FAILED = 7,
	};

private:
	Ref<VibeOpenRouterClient> client;
	Ref<VibeEditorToolBridge> bridge;

	mutable Mutex state_mutex;
	Stage current_stage = STAGE_IDLE;
	int current_iteration = 0;
	int max_iterations = 3;
	double max_budget_usd = 0.50;
	double progress_pct = 0.0;
	String status_message;
	String latest_shot_path;
	String last_plan_text;
	String last_design_text;
	String run_dir;
	PackedStringArray log_lines;
	Dictionary last_verdict;
	SafeFlag cancel_flag;

	void _set_stage(Stage p_stage, double p_progress, const String &p_msg);
	void _append_log(const String &p_line);
	void _write_run_file(const String &p_filename, const String &p_text) const;
	static Dictionary _extract_json_dict(const String &p_text);

protected:
	static void _bind_methods();

public:
	void set_client(const Ref<VibeOpenRouterClient> &p_client) { client = p_client; }
	Ref<VibeOpenRouterClient> get_client() const { return client; }
	void set_bridge(const Ref<VibeEditorToolBridge> &p_bridge) { bridge = p_bridge; }
	Ref<VibeEditorToolBridge> get_bridge() const { return bridge; }

	void set_max_iterations(int p_max) { max_iterations = MAX(1, MIN(10, p_max)); }
	int get_max_iterations() const { return max_iterations; }
	void set_max_budget_usd(double p_usd) { max_budget_usd = MAX(0.01, p_usd); }
	double get_max_budget_usd() const { return max_budget_usd; }

	void cancel();
	Dictionary get_status_snapshot() const;

	// Full 6-stage loop: Idea -> Planner -> Designer -> Builder -> Tester -> Checker (loops until pass or max_iterations)
	Dictionary run_pipeline(const String &p_prompt, const PackedStringArray &p_reference_images = PackedStringArray());

	String get_last_plan_text() const;
	String get_last_design_text() const;

	VibeAgentOrchestrator();
};

VARIANT_ENUM_CAST(VibeAgentOrchestrator::Stage);
