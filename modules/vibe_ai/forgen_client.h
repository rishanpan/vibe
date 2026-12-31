/**************************************************************************/
/*  forgen_client.h                                                       */
/**************************************************************************/
/*  Vibe — The AI Game engine                                             */
/*  Local Forgen Node.js sidecar client (GLB + LOD0/LOD1 generation).     */
/**************************************************************************/

#pragma once

#include "core/object/ref_counted.h"
#include "core/os/os.h"
#include "core/os/process_id.h"
#include "core/variant/dictionary.h"

class VibeForgenClient : public RefCounted {
	GDCLASS(VibeForgenClient, RefCounted);

private:
	String host = "127.0.0.1";
	int port = 14173;
	ProcessID sidecar_pid = 0;
	String active_job_id;
	bool cancel_requested = false;

	String _resolve_sidecar_script() const;
	Dictionary _http_json(const String &p_method, const String &p_path, const String &p_body = "");
	void _ensure_glb_loader_script(const String &p_project_dir);

protected:
	static void _bind_methods();

public:
	void set_port(int p_port) { port = p_port; }
	int get_port() const { return port; }

	bool is_healthy();
	bool ensure_running(const String &p_output_root = "");
	void shutdown();

	Dictionary generate_asset(
			const String &p_prompt,
			const String &p_category,
			const String &p_detail,
			const String &p_project_dir);

	void cancel_active_job();

	VibeForgenClient() = default;
	~VibeForgenClient() override;
};
