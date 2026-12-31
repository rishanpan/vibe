#include "openrouter_client.h"

#include "core/crypto/crypto.h"
#include "core/io/file_access.h"
#include "core/io/http_client.h"
#include "core/io/json.h"
#include "core/crypto/crypto_core.h"
#include "core/object/class_db.h"
#include "core/os/os.h"

#ifdef TOOLS_ENABLED
#include "editor/settings/editor_settings.h"
#endif

void VibeOpenRouterClient::set_api_key(const String &p_key) {
	api_key_override = p_key.strip_edges();
}

String VibeOpenRouterClient::resolve_api_key() const {
	if (!api_key_override.is_empty()) {
		return api_key_override;
	}
#ifdef TOOLS_ENABLED
	EditorSettings *es = EditorSettings::get_singleton();
	if (es && es->has_setting("vibe/ai/openrouter_api_key")) {
		String key = String(es->get_setting("vibe/ai/openrouter_api_key")).strip_edges();
		if (!key.is_empty()) {
			return key;
		}
	}
#endif
	String env_key = OS::get_singleton()->get_environment("VIBE_OPENROUTER_API_KEY").strip_edges();
	if (!env_key.is_empty()) {
		return env_key;
	}
	return OS::get_singleton()->get_environment("OPENROUTER_API_KEY").strip_edges();
}

void VibeOpenRouterClient::set_base_url(const String &p_url) {
	String cleaned = p_url.strip_edges();
	while (cleaned.ends_with("/")) {
		cleaned = cleaned.substr(0, cleaned.length() - 1);
	}
	if (!cleaned.is_empty()) {
		base_url = cleaned;
	}
}

void VibeOpenRouterClient::set_model(const String &p_model) {
	String cleaned = p_model.strip_edges();
	if (!cleaned.is_empty()) {
		default_model = cleaned;
	}
}

void VibeOpenRouterClient::cancel() {
	cancel_flag.set();
}

void VibeOpenRouterClient::reset_cancel() {
	cancel_flag.clear();
}

bool VibeOpenRouterClient::is_cancelled() const {
	return cancel_flag.is_set();
}

void VibeOpenRouterClient::reset_usage() {
	total_prompt_tokens = 0;
	total_completion_tokens = 0;
	total_estimated_cost_usd = 0.0;
}

double VibeOpenRouterClient::_estimate_cost_usd(const String &p_model, int64_t p_prompt_tokens, int64_t p_completion_tokens) {
	// Conservative per-1M token estimates; exact spend is also reported when OpenRouter returns usage.cost.
	double in_per_m = 0.30;
	double out_per_m = 0.90;
	String m = p_model.to_lower();
	if (m.contains("flash") || m.contains("mini") || m.contains("deepseek")) {
		in_per_m = 0.14;
		out_per_m = 0.28;
	} else if (m.contains("sonnet") || m.contains("gpt-4.1") || m.contains("pro")) {
		in_per_m = 3.00;
		out_per_m = 15.00;
	}
	return (double(p_prompt_tokens) * in_per_m + double(p_completion_tokens) * out_per_m) / 1000000.0;
}

void VibeOpenRouterClient::_parse_url(const String &p_url, String &r_host, int &r_port, String &r_base_path, bool &r_use_tls) {
	String rest = p_url.strip_edges();
	r_use_tls = true;
	r_port = 443;
	if (rest.begins_with("https://")) {
		rest = rest.substr(8);
		r_use_tls = true;
		r_port = 443;
	} else if (rest.begins_with("http://")) {
		rest = rest.substr(7);
		r_use_tls = false;
		r_port = 80;
	}
	int slash_idx = rest.find("/");
	String host_port;
	if (slash_idx >= 0) {
		host_port = rest.substr(0, slash_idx);
		r_base_path = rest.substr(slash_idx);
	} else {
		host_port = rest;
		r_base_path = "";
	}
	int colon_idx = host_port.find(":");
	if (colon_idx >= 0) {
		r_host = host_port.substr(0, colon_idx);
		r_port = host_port.substr(colon_idx + 1).to_int();
	} else {
		r_host = host_port;
	}
}

Dictionary VibeOpenRouterClient::parse_sse_line(const String &p_line) {
	Dictionary out;
	out["type"] = "ignore";
	String trimmed = p_line.strip_edges();
	if (!trimmed.begins_with("data:")) {
		return out;
	}
	String payload = trimmed.substr(5).strip_edges();
	if (payload == "[DONE]") {
		out["type"] = "done";
		return out;
	}
	JSON json;
	if (json.parse(payload) != OK) {
		out["type"] = "error";
		out["error"] = "Invalid SSE JSON";
		return out;
	}
	Variant parsed = json.get_data();
	if (parsed.get_type() != Variant::DICTIONARY) {
		return out;
	}
	out["type"] = "data";
	out["data"] = parsed;
	return out;
}

Dictionary VibeOpenRouterClient::make_user_message_with_images(const String &p_text, const PackedStringArray &p_image_paths) {
	Dictionary msg;
	msg["role"] = "user";
	if (p_image_paths.is_empty()) {
		msg["content"] = p_text;
		return msg;
	}
	Array parts;
	Dictionary text_part;
	text_part["type"] = "text";
	text_part["text"] = p_text;
	parts.push_back(text_part);

	for (int i = 0; i < p_image_paths.size(); i++) {
		String path = p_image_paths[i];
		Ref<FileAccess> f = FileAccess::open(path, FileAccess::READ);
		if (f.is_null()) {
			continue;
		}
		PackedByteArray bytes = f->get_buffer(f->get_length());
		String b64 = CryptoCore::b64_encode_str(bytes.ptr(), bytes.size());
		String mime = "image/png";
		String ext = path.get_extension().to_lower();
		if (ext == "jpg" || ext == "jpeg") {
			mime = "image/jpeg";
		} else if (ext == "webp") {
			mime = "image/webp";
		}
		Dictionary img_url;
		img_url["url"] = "data:" + mime + ";base64," + b64;
		Dictionary img_part;
		img_part["type"] = "image_url";
		img_part["image_url"] = img_url;
		parts.push_back(img_part);
	}
	msg["content"] = parts;
	return msg;
}

Dictionary VibeOpenRouterClient::chat_complete(
		const Array &p_messages,
		const Array &p_tools,
		const String &p_model_override,
		bool p_stream,
		double p_temperature,
		int p_max_tokens,
		const Callable &p_on_delta) {
	Dictionary result;
	result["ok"] = false;
	result["http_status"] = 0;
	result["content"] = "";
	result["tool_calls"] = Array();
	result["prompt_tokens"] = 0;
	result["completion_tokens"] = 0;
	result["estimated_cost_usd"] = 0.0;

	String key = resolve_api_key();
	if (key.is_empty()) {
		result["error"] = "OpenRouter API key is not configured. Set it in Vibe AI settings or VIBE_OPENROUTER_API_KEY.";
		return result;
	}

	String model = p_model_override.strip_edges().is_empty() ? default_model : p_model_override.strip_edges();

	Dictionary body_dict;
	body_dict["model"] = model;
	body_dict["messages"] = p_messages;
	body_dict["temperature"] = p_temperature;
	body_dict["max_tokens"] = p_max_tokens;
	body_dict["stream"] = p_stream;
	if (p_stream) {
		Dictionary stream_opts;
		stream_opts["include_usage"] = true;
		body_dict["stream_options"] = stream_opts;
	}
	if (!p_tools.is_empty()) {
		body_dict["tools"] = p_tools;
		body_dict["tool_choice"] = "auto";
	}

	String body_json = JSON::stringify(body_dict);
	CharString body_utf8 = body_json.utf8();

	String host;
	int port = 443;
	String base_path;
	bool use_tls = true;
	_parse_url(base_url, host, port, base_path, use_tls);
	String endpoint = base_path + "/chat/completions";

	const int max_attempts = 3;
	for (int attempt = 0; attempt < max_attempts; attempt++) {
		if (is_cancelled()) {
			result["error"] = "Cancelled";
			return result;
		}

		Ref<HTTPClient> http = HTTPClient::create();
		Ref<TLSOptions> tls;
		if (use_tls) {
			static bool certs_loaded = false;
			if (!certs_loaded) {
				Crypto::load_default_certificates("");
				certs_loaded = true;
			}
			tls = TLSOptions::client();
		}
		Error err = http->connect_to_host(host, port, tls);
		if (err != OK) {
			result["error"] = "Failed to connect to OpenRouter host: " + host;
			OS::get_singleton()->delay_usec(500000);
			continue;
		}

		uint64_t start_ms = OS::get_singleton()->get_ticks_msec();
		while (http->get_status() == HTTPClient::STATUS_CONNECTING || http->get_status() == HTTPClient::STATUS_RESOLVING) {
			if (is_cancelled()) {
				http->close();
				result["error"] = "Cancelled";
				return result;
			}
			http->poll();
			OS::get_singleton()->delay_usec(5000);
			if (OS::get_singleton()->get_ticks_msec() - start_ms > 30000) {
				break;
			}
		}

		if (http->get_status() != HTTPClient::STATUS_CONNECTED) {
			result["error"] = "Connection failed with status " + itos(http->get_status());
			http->close();
			OS::get_singleton()->delay_usec(500000);
			continue;
		}

		Vector<String> headers;
		headers.push_back("Authorization: Bearer " + key);
		headers.push_back("Content-Type: application/json");
		headers.push_back("HTTP-Referer: https://github.com/rishanpan/vibe");
		headers.push_back("X-Title: Vibe AI Game Engine");

		err = http->request(HTTPClient::METHOD_POST, endpoint, headers, (const uint8_t *)body_utf8.get_data(), body_utf8.length());
		if (err != OK) {
			result["error"] = "HTTP request failed to send";
			http->close();
			continue;
		}

		while (http->get_status() == HTTPClient::STATUS_REQUESTING) {
			if (is_cancelled()) {
				http->close();
				result["error"] = "Cancelled";
				return result;
			}
			http->poll();
			OS::get_singleton()->delay_usec(5000);
			if (OS::get_singleton()->get_ticks_msec() - start_ms > 120000) {
				break;
			}
		}

		if (!http->has_response()) {
			result["error"] = "No HTTP response received from OpenRouter";
			http->close();
			continue;
		}

		int status_code = http->get_response_code();
		result["http_status"] = status_code;

		String content_accum;
		String sse_buffer;
		PackedByteArray raw_body;
		Dictionary tool_calls_by_index;
		int64_t prompt_toks = 0;
		int64_t completion_toks = 0;
		double reported_cost = -1.0;

		while (http->get_status() == HTTPClient::STATUS_BODY) {
			if (is_cancelled()) {
				http->close();
				result["error"] = "Cancelled";
				return result;
			}
			http->poll();
			PackedByteArray chunk = http->read_response_body_chunk();
			if (chunk.is_empty()) {
				OS::get_singleton()->delay_usec(3000);
				continue;
			}

			if (!p_stream || status_code < 200 || status_code >= 300) {
				raw_body.append_array(chunk);
				continue;
			}

			String chunk_str;
			chunk_str.append_utf8((const char *)chunk.ptr(), chunk.size());
			sse_buffer += chunk_str;

			int nl_idx = sse_buffer.find("\n");
			while (nl_idx >= 0) {
				String line = sse_buffer.substr(0, nl_idx);
				sse_buffer = sse_buffer.substr(nl_idx + 1);
				nl_idx = sse_buffer.find("\n");

				Dictionary evt = parse_sse_line(line);
				if (String(evt["type"]) != "data") {
					continue;
				}
				Dictionary d = evt["data"];
				if (d.has("usage") && d["usage"].get_type() == Variant::DICTIONARY) {
					Dictionary u = d["usage"];
					prompt_toks = int64_t(u.get("prompt_tokens", prompt_toks));
					completion_toks = int64_t(u.get("completion_tokens", completion_toks));
					if (u.has("cost")) {
						reported_cost = double(u["cost"]);
					}
				}
				if (d.has("choices") && d["choices"].get_type() == Variant::ARRAY) {
					Array choices = d["choices"];
					if (!choices.is_empty() && choices[0].get_type() == Variant::DICTIONARY) {
						Dictionary c0 = choices[0];
						Dictionary delta = c0.get("delta", Dictionary());
						if (delta.has("content") && delta["content"].get_type() == Variant::STRING) {
							String tok = delta["content"];
							content_accum += tok;
							if (p_on_delta.is_valid()) {
								p_on_delta.call(tok);
							}
						}
						if (delta.has("tool_calls") && delta["tool_calls"].get_type() == Variant::ARRAY) {
							Array tcs = delta["tool_calls"];
							for (int i = 0; i < tcs.size(); i++) {
								Dictionary tc = tcs[i];
								int idx = int(tc.get("index", i));
								Dictionary cur = tool_calls_by_index.get(idx, Dictionary());
								if (!cur.has("id")) {
									cur["id"] = "";
									cur["name"] = "";
									cur["arguments"] = "";
								}
								if (tc.has("id") && tc["id"].get_type() == Variant::STRING && !String(tc["id"]).is_empty()) {
									cur["id"] = String(tc["id"]);
								}
								if (tc.has("function") && tc["function"].get_type() == Variant::DICTIONARY) {
									Dictionary fn = tc["function"];
									if (fn.has("name") && fn["name"].get_type() == Variant::STRING) {
										cur["name"] = String(cur["name"]) + String(fn["name"]);
									}
									if (fn.has("arguments") && fn["arguments"].get_type() == Variant::STRING) {
										cur["arguments"] = String(cur["arguments"]) + String(fn["arguments"]);
									}
								}
								tool_calls_by_index[idx] = cur;
							}
						}
					}
				}
			}
		}

		http->close();

		if (status_code == 429 || status_code == 502 || status_code == 503 || status_code == 504) {
			OS::get_singleton()->delay_usec((attempt + 1) * 1000000);
			continue;
		}

		if (status_code < 200 || status_code >= 300) {
			String err_body;
			if (!raw_body.is_empty()) {
				err_body.append_utf8((const char *)raw_body.ptr(), raw_body.size());
			}
			result["error"] = "OpenRouter HTTP " + itos(status_code) + ": " + err_body.left(400);
			return result;
		}

		Array final_tool_calls;
		if (!p_stream) {
			String full_str;
			if (!raw_body.is_empty()) {
				full_str.append_utf8((const char *)raw_body.ptr(), raw_body.size());
			}
			JSON json;
			if (json.parse(full_str) != OK || json.get_data().get_type() != Variant::DICTIONARY) {
				result["error"] = "Invalid JSON response from OpenRouter";
				return result;
			}
			Dictionary d = json.get_data();
			if (d.has("usage") && d["usage"].get_type() == Variant::DICTIONARY) {
				Dictionary u = d["usage"];
				prompt_toks = int64_t(u.get("prompt_tokens", 0));
				completion_toks = int64_t(u.get("completion_tokens", 0));
				if (u.has("cost")) {
					reported_cost = double(u["cost"]);
				}
			}
			if (d.has("choices") && d["choices"].get_type() == Variant::ARRAY) {
				Array choices = d["choices"];
				if (!choices.is_empty() && choices[0].get_type() == Variant::DICTIONARY) {
					Dictionary msg = Dictionary(choices[0]).get("message", Dictionary());
					if (msg.has("content") && msg["content"].get_type() == Variant::STRING) {
						content_accum = msg["content"];
						if (p_on_delta.is_valid()) {
							p_on_delta.call(content_accum);
						}
					}
					if (msg.has("tool_calls") && msg["tool_calls"].get_type() == Variant::ARRAY) {
						Array tcs = msg["tool_calls"];
						for (int i = 0; i < tcs.size(); i++) {
							Dictionary tc = tcs[i];
							Dictionary fn = tc.get("function", Dictionary());
							Dictionary norm;
							norm["id"] = String(tc.get("id", "call_" + itos(i)));
							norm["name"] = String(fn.get("name", ""));
							norm["arguments"] = String(fn.get("arguments", "{}"));
							final_tool_calls.push_back(norm);
						}
					}
				}
			}
		} else {
			Array keys = tool_calls_by_index.keys();
			keys.sort();
			for (int i = 0; i < keys.size(); i++) {
				final_tool_calls.push_back(tool_calls_by_index[keys[i]]);
			}
		}

		double call_cost = (reported_cost >= 0.0) ? reported_cost : _estimate_cost_usd(model, prompt_toks, completion_toks);
		total_prompt_tokens += prompt_toks;
		total_completion_tokens += completion_toks;
		total_estimated_cost_usd += call_cost;

		result["ok"] = true;
		result["content"] = content_accum;
		result["tool_calls"] = final_tool_calls;
		result["prompt_tokens"] = prompt_toks;
		result["completion_tokens"] = completion_toks;
		result["estimated_cost_usd"] = call_cost;
		return result;
	}

	return result;
}

void VibeOpenRouterClient::_bind_methods() {
	ClassDB::bind_method(D_METHOD("set_api_key", "key"), &VibeOpenRouterClient::set_api_key);
	ClassDB::bind_method(D_METHOD("resolve_api_key"), &VibeOpenRouterClient::resolve_api_key);
	ClassDB::bind_method(D_METHOD("set_base_url", "url"), &VibeOpenRouterClient::set_base_url);
	ClassDB::bind_method(D_METHOD("get_base_url"), &VibeOpenRouterClient::get_base_url);
	ClassDB::bind_method(D_METHOD("set_model", "model"), &VibeOpenRouterClient::set_model);
	ClassDB::bind_method(D_METHOD("get_model"), &VibeOpenRouterClient::get_model);
	ClassDB::bind_method(D_METHOD("cancel"), &VibeOpenRouterClient::cancel);
	ClassDB::bind_method(D_METHOD("reset_cancel"), &VibeOpenRouterClient::reset_cancel);
	ClassDB::bind_method(D_METHOD("is_cancelled"), &VibeOpenRouterClient::is_cancelled);
	ClassDB::bind_method(D_METHOD("get_total_prompt_tokens"), &VibeOpenRouterClient::get_total_prompt_tokens);
	ClassDB::bind_method(D_METHOD("get_total_completion_tokens"), &VibeOpenRouterClient::get_total_completion_tokens);
	ClassDB::bind_method(D_METHOD("get_total_estimated_cost_usd"), &VibeOpenRouterClient::get_total_estimated_cost_usd);
	ClassDB::bind_method(D_METHOD("reset_usage"), &VibeOpenRouterClient::reset_usage);
	ClassDB::bind_method(D_METHOD("chat_complete", "messages", "tools", "model_override", "stream", "temperature", "max_tokens", "on_delta"), &VibeOpenRouterClient::chat_complete, DEFVAL(Array()), DEFVAL(String()), DEFVAL(true), DEFVAL(0.2), DEFVAL(4096), DEFVAL(Callable()));
	ClassDB::bind_static_method("VibeOpenRouterClient", D_METHOD("parse_sse_line", "line"), &VibeOpenRouterClient::parse_sse_line);
	ClassDB::bind_static_method("VibeOpenRouterClient", D_METHOD("make_user_message_with_images", "text", "image_paths"), &VibeOpenRouterClient::make_user_message_with_images);
}
