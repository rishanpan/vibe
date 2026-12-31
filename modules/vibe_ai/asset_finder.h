/**************************************************************************/
/*  asset_finder.h                                                        */
/**************************************************************************/
/*  Vibe — The AI Game engine                                             */
/*  Free Online Asset Finder (Poly Haven, ambientCG, Kenney,              */
/*  OpenGameArt, Freesound CC0, Sketchfab CC) + CREDITS.md + modifier.    */
/**************************************************************************/

#pragma once

#include "core/object/ref_counted.h"
#include "core/variant/array.h"
#include "core/variant/dictionary.h"

class VibeAssetFinder : public RefCounted {
	GDCLASS(VibeAssetFinder, RefCounted);

private:
	struct HttpResponse {
		int status = 0;
		PackedByteArray body;
		String error;
	};

	HttpResponse _https_get(const String &p_url, const Vector<String> &p_extra_headers = Vector<String>(), int p_timeout_ms = 20000);
	Array _search_polyhaven(const String &p_query, const String &p_type, int p_limit);
	Array _search_ambientcg(const String &p_query, int p_limit);
	Array _search_kenney_catalog(const String &p_query, const String &p_type, int p_limit);
	Array _search_sketchfab(const String &p_query, int p_limit);
	Array _search_local_megascans(const String &p_query, const String &p_type, int p_limit, const String &p_project_dir = String());
	String _resolve_polyhaven_download_url(const String &p_id, const String &p_type);
	void _append_credit(
			const String &p_project_dir,
			const String &p_title,
			const String &p_source,
			const String &p_author,
			const String &p_license,
			const String &p_url,
			const String &p_local_path);

protected:
	static void _bind_methods();

public:
	Dictionary search(
			const String &p_query,
			const String &p_type = "all",
			const String &p_license_filter = "cc0",
			int p_limit = 10);

	Dictionary download_asset(
			const String &p_source,
			const String &p_id,
			const String &p_download_url,
			const String &p_title,
			const String &p_type,
			const String &p_license,
			const String &p_author,
			const String &p_source_url,
			const String &p_project_dir);

	Dictionary import_megascans(
			const String &p_source_path,
			const String &p_project_dir);

	Dictionary modify_asset(
			const String &p_res_path,
			const String &p_project_dir,
			const Dictionary &p_mods);
};
