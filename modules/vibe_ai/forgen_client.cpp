/**************************************************************************/
/*  forgen_client.cpp                                                     */
/**************************************************************************/

#include "forgen_client.h"

#include "core/io/dir_access.h"
#include "core/io/file_access.h"
#include "core/io/http_client.h"
#include "core/io/json.h"
#include "core/object/class_db.h"
#include "core/os/os.h"

#ifdef TOOLS_ENABLED
#include "editor/settings/editor_settings.h"
#endif

VibeForgenClient::~VibeForgenClient() {
	shutdown();
}

String VibeForgenClient::_resolve_sidecar_script() const {
	Vector<String> candidates;

#ifdef TOOLS_ENABLED
	if (EditorSettings::get_singleton() && EditorSettings::get_singleton()->has_setting("vibe/forgen/sidecar_path")) {
		String configured = EditorSettings::get_singleton()->get("vibe/forgen/sidecar_path");
		if (!configured.is_empty()) {
			candidates.push_back(configured);
		}
	}
#endif

	String env_path = OS::get_singleton()->get_environment("VIBE_FORGEN_SIDECAR");
	if (!env_path.is_empty()) {
		candidates.push_back(env_path);
	}

	String exe_dir = OS::get_singleton()->get_executable_path().get_base_dir();
	candidates.push_back(exe_dir.path_join("sidecars/forgen/server.mjs"));
	candidates.push_back(exe_dir.path_join("../sidecars/forgen/server.mjs"));
	candidates.push_back("/workspace/vibe/sidecars/forgen/server.mjs");

	for (const String &c : candidates) {
		if (FileAccess::exists(c)) {
			return c;
		}
	}
	return String();
}

Dictionary VibeForgenClient::_http_json(const String &p_method, const String &p_path, const String &p_body) {
	Dictionary out;
	out["ok"] = false;
	out["status"] = 0;

	Ref<HTTPClient> http = HTTPClient::create();
	Error err = http->connect_to_host(host, port);
	if (err != OK) {
		out["error"] = "connect_failed";
		return out;
	}

	uint64_t deadline = OS::get_singleton()->get_ticks_msec() + 5000;
	while (http->get_status() == HTTPClient::STATUS_CONNECTING || http->get_status() == HTTPClient::STATUS_RESOLVING) {
		http->poll();
		OS::get_singleton()->delay_usec(10000);
		if (OS::get_singleton()->get_ticks_msec() > deadline) {
			out["error"] = "connect_timeout";
			return out;
		}
	}

	if (http->get_status() != HTTPClient::STATUS_CONNECTED) {
		out["error"] = "not_connected";
		return out;
	}

	Vector<String> headers;
	if (p_method == "POST") { headers.push_back("Content-Type: application/json"); }
	headers.push_back("Connection: close");
	headers.push_back("Accept: application/json");

	HTTPClient::Method m = (p_method == "POST") ? HTTPClient::METHOD_POST : HTTPClient::METHOD_GET;
	CharString utf8 = p_body.utf8();
	err = http->request(m, p_path, headers, utf8.length() > 0 ? (const uint8_t *)utf8.get_data() : nullptr, utf8.length());
	if (err != OK) {
		out["error"] = "request_failed";
		return out;
	}

	deadline = OS::get_singleton()->get_ticks_msec() + 15000;
	while (http->get_status() == HTTPClient::STATUS_REQUESTING) {
		http->poll();
		OS::get_singleton()->delay_usec(10000);
		if (OS::get_singleton()->get_ticks_msec() > deadline) {
			out["error"] = "request_timeout";
			return out;
		}
	}

	out["status"] = http->get_response_code();
	PackedByteArray rb;
	while (http->get_status() == HTTPClient::STATUS_BODY) {
		http->poll();
		PackedByteArray chunk = http->read_response_body_chunk();
		if (chunk.size() > 0) {
			rb.append_array(chunk);
		} else {
			OS::get_singleton()->delay_usec(5000);
		}
		if (OS::get_singleton()->get_ticks_msec() > deadline) {
			break;
		}
	}

	String body_str = String::utf8((const char *)rb.ptr(), rb.size());
	out["raw"] = body_str;

	Ref<JSON> json;
	json.instantiate();
	if (json->parse(body_str) == OK && json->get_data().get_type() == Variant::DICTIONARY) {
		Dictionary parsed = json->get_data();
		out["data"] = parsed;
		out["ok"] = parsed.get("ok", http->get_response_code() >= 200 && http->get_response_code() < 300);
	}
	return out;
}

bool VibeForgenClient::is_healthy() {
	Dictionary res = _http_json("GET", "/api/health");
	return bool(res.get("ok", false));
}

bool VibeForgenClient::ensure_running(const String &p_output_root) {
	if (is_healthy()) {
		return true;
	}

	String script = _resolve_sidecar_script();
	if (script.is_empty()) {
		return false;
	}

	OS::get_singleton()->set_environment("VIBE_FORGEN_PORT", itos(port));
	if (!p_output_root.is_empty()) {
		OS::get_singleton()->set_environment("VIBE_FORGEN_OUT_DIR", p_output_root);
	}

	List<String> args;
	args.push_back(script);
	Error err = OS::get_singleton()->create_process("node", args, &sidecar_pid);
	if (err != OK) {
		return false;
	}

	uint64_t deadline = OS::get_singleton()->get_ticks_msec() + 8000;
	while (OS::get_singleton()->get_ticks_msec() < deadline) {
		OS::get_singleton()->delay_usec(200000);
		if (is_healthy()) {
			return true;
		}
	}
	return false;
}

void VibeForgenClient::shutdown() {
	if (sidecar_pid != 0) {
		OS::get_singleton()->kill(sidecar_pid);
		sidecar_pid = 0;
	}
}

void VibeForgenClient::_ensure_glb_loader_script(const String &p_project_dir) {
	String gen_dir = p_project_dir.path_join("assets/generated");
	DirAccess::make_dir_recursive_absolute(gen_dir);
	String loader_path = gen_dir.path_join("vibe_glb_loader.gd");
	if (FileAccess::exists(loader_path)) {
		return;
	}

	String gd =
			"extends Node3D\n"
			"@export var glb_path: String = \"\"\n"
			"@export var tint_color: Color = Color(1, 1, 1, 1)\n"
			"@export var use_tint: bool = false\n"
			"@export var mesh_roughness: float = 0.65\n"
			"@export var mesh_metallic: float = 0.0\n"
			"\n"
			"func _ready() -> void:\n"
			"\tif glb_path.is_empty():\n"
			"\t\treturn\n"
			"\tvar abs_path := ProjectSettings.globalize_path(glb_path)\n"
			"\tvar doc := GLTFDocument.new()\n"
			"\tvar state := GLTFState.new()\n"
			"\tvar err := doc.append_from_file(abs_path, state)\n"
			"\tif err == OK:\n"
			"\t\tvar scene := doc.generate_scene(state)\n"
			"\t\tif scene:\n"
			"\t\t\tadd_child(scene)\n"
			"\t\t\tif use_tint:\n"
			"\t\t\t\t_apply_tint(scene)\n"
			"\n"
			"func _apply_tint(n: Node) -> void:\n"
			"\tif n is MeshInstance3D:\n"
			"\t\tvar mat := StandardMaterial3D.new()\n"
			"\t\tmat.albedo_color = tint_color\n"
			"\t\tmat.roughness = mesh_roughness\n"
			"\t\tmat.metallic = mesh_metallic\n"
			"\t\tn.material_override = mat\n"
			"\tfor c in n.get_children():\n"
			"\t\t_apply_tint(c)\n";

	Ref<FileAccess> fa = FileAccess::open(loader_path, FileAccess::WRITE);
	if (fa.is_valid()) {
		fa->store_string(gd);
	}
}

Dictionary VibeForgenClient::generate_asset(
		const String &p_prompt,
		const String &p_category,
		const String &p_detail,
		const String &p_project_dir) {
	Dictionary result;
	result["ok"] = false;
	cancel_requested = false;

	String out_root = p_project_dir.path_join("assets/generated");
	DirAccess::make_dir_recursive_absolute(out_root);

	if (!ensure_running(out_root)) {
		result["error"] = "Forgen local sidecar could not start (ensure node is installed and sidecars/forgen/server.mjs exists).";
		return result;
	}

	Dictionary payload;
	payload["prompt"] = p_prompt;
	payload["category"] = p_category.is_empty() ? String("prop") : p_category;
	payload["detail"] = p_detail.is_empty() ? String("standard") : p_detail;
	payload["output_dir"] = out_root;

	Dictionary start_res = _http_json("POST", "/api/generate", JSON::stringify(payload));
	if (!bool(start_res.get("ok", false))) {
		result["error"] = String("Forgen generate request failed: ") + String(start_res.get("raw", ""));
		return result;
	}

	Dictionary start_data = start_res["data"];
	active_job_id = start_data.get("job_id", "");
	String slug = start_data.get("slug", "asset");

	uint64_t deadline = OS::get_singleton()->get_ticks_msec() + 90000;
	Dictionary final_job;
	while (OS::get_singleton()->get_ticks_msec() < deadline) {
		if (cancel_requested) {
			_http_json("POST", "/api/jobs/" + active_job_id + "/cancel", "{}");
			active_job_id = "";
			result["error"] = "Cancelled by user";
			return result;
		}

		OS::get_singleton()->delay_usec(250000);
		Dictionary poll_res = _http_json("GET", "/api/jobs/" + active_job_id);
		if (!bool(poll_res.get("ok", false))) {
			continue;
		}
		Dictionary jd = poll_res["data"];
		String st = jd.get("status", "");
		if (st == "done") {
			final_job = jd;
			break;
		}
		if (st == "error" || st == "cancelled") {
			active_job_id = "";
			result["error"] = String(jd.get("error", "Forgen job failed"));
			return result;
		}
	}

	active_job_id = "";
	if (final_job.is_empty()) {
		result["error"] = "Forgen generation timed out";
		return result;
	}

	Dictionary files = final_job.get("files", Dictionary());
	String lod0_abs = files.get("lod0", "");
	String lod1_abs = files.get("lod1", "");
	String glb_rel = String("res://assets/generated/") + slug + "/" + slug + "_lod0.glb";
	String lod1_rel = String("res://assets/generated/") + slug + "/" + slug + "_lod1.glb";
	String tscn_rel = String("res://assets/generated/") + slug + "/" + slug + ".tscn";
	String tscn_abs = p_project_dir.path_join("assets/generated").path_join(slug).path_join(slug + ".tscn");

	_ensure_glb_loader_script(p_project_dir);
	String tscn =
			"[gd_scene load_steps=2 format=3]\n\n"
			"[ext_resource type=\"Script\" path=\"res://assets/generated/vibe_glb_loader.gd\" id=\"1\"]\n\n"
			"[node name=\"" + slug.capitalize().replace(" ", "") + "\" type=\"Node3D\"]\n"
			"script = ExtResource(\"1\")\n"
			"glb_path = \"" + glb_rel + "\"\n";

	Ref<FileAccess> fa = FileAccess::open(tscn_abs, FileAccess::WRITE);
	if (fa.is_valid()) {
		fa->store_string(tscn);
	}

	result["ok"] = true;
	result["slug"] = slug;
	result["prompt"] = p_prompt;
	result["tris"] = final_job.get("tris", 0);
	result["glb_path"] = glb_rel;
	result["lod1_path"] = lod1_rel;
	result["scene_path"] = tscn_rel;
	result["lod0_abs"] = lod0_abs;
	result["lod1_abs"] = lod1_abs;
	result["license"] = "Generated (Forgen Procedural)";
	return result;
}

void VibeForgenClient::cancel_active_job() {
	cancel_requested = true;
	if (!active_job_id.is_empty()) {
		_http_json("POST", "/api/jobs/" + active_job_id + "/cancel", "{}");
	}
}

void VibeForgenClient::_bind_methods() {
	ClassDB::bind_method(D_METHOD("is_healthy"), &VibeForgenClient::is_healthy);
	ClassDB::bind_method(D_METHOD("ensure_running", "output_root"), &VibeForgenClient::ensure_running, DEFVAL(""));
	ClassDB::bind_method(D_METHOD("generate_asset", "prompt", "category", "detail", "project_dir"), &VibeForgenClient::generate_asset);
	ClassDB::bind_method(D_METHOD("cancel_active_job"), &VibeForgenClient::cancel_active_job);
}
