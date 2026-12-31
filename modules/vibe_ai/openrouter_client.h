#pragma once

#include "core/object/ref_counted.h"
#include "core/templates/safe_refcount.h"
#include "core/variant/array.h"
#include "core/variant/callable.h"
#include "core/variant/dictionary.h"

class VibeOpenRouterClient : public RefCounted {
	GDCLASS(VibeOpenRouterClient, RefCounted);

private:
	String api_key_override;
	String base_url = "https://openrouter.ai/api/v1";
	String default_model = "deepseek/deepseek-v4.1-flash-1214";
	SafeFlag cancel_flag;

	int64_t total_prompt_tokens = 0;
	int64_t total_completion_tokens = 0;
	double total_estimated_cost_usd = 0.0;

	static double _estimate_cost_usd(const String &p_model, int64_t p_prompt_tokens, int64_t p_completion_tokens);
	static void _parse_url(const String &p_url, String &r_host, int &r_port, String &r_base_path, bool &r_use_tls);

protected:
	static void _bind_methods();

public:
	void set_api_key(const String &p_key);
	String resolve_api_key() const;
	void set_base_url(const String &p_url);
	String get_base_url() const { return base_url; }
	void set_model(const String &p_model);
	String get_model() const { return default_model; }

	void cancel();
	void reset_cancel();
	bool is_cancelled() const;

	int64_t get_total_prompt_tokens() const { return total_prompt_tokens; }
	int64_t get_total_completion_tokens() const { return total_completion_tokens; }
	double get_total_estimated_cost_usd() const { return total_estimated_cost_usd; }
	void reset_usage();

	// Static helpers exposed for unit testing & multimodal message construction
	static Dictionary parse_sse_line(const String &p_line);
	static Dictionary make_user_message_with_images(const String &p_text, const PackedStringArray &p_image_paths);

	// Synchronous (thread-safe, works in background Thread and headless CLI)
	Dictionary chat_complete(
			const Array &p_messages,
			const Array &p_tools = Array(),
			const String &p_model_override = String(),
			bool p_stream = true,
			double p_temperature = 0.2,
			int p_max_tokens = 4096,
			const Callable &p_on_delta = Callable());

	VibeOpenRouterClient() = default;
};
