/**************************************************************************/
/*  asset_finder.cpp                                                      */
/**************************************************************************/

#include "asset_finder.h"

#include "core/crypto/crypto.h"
#include "core/io/dir_access.h"
#include "core/io/file_access.h"
#include "core/io/http_client.h"
#include "core/io/json.h"
#include "modules/zip/zip_reader.h"
#include "core/object/class_db.h"
#include "core/os/os.h"

static bool _af_certs_loaded = false;

static String _af_slugify(const String &p_in) {
	String s = p_in.to_lower().strip_edges();
	String out;
	bool last_us = false;
	for (int i = 0; i < s.length(); i++) {
		char32_t c = s[i];
		if ((c >= 'a' && c <= 'z') || (c >= '0' && c <= '9')) {
			out += c;
			last_us = false;
		} else if (!last_us && out.length() > 0) {
			out += '_';
			last_us = true;
		}
		if (out.length() >= 48) {
			break;
		}
	}
	if (out.ends_with("_")) {
		out = out.substr(0, out.length() - 1);
	}
	return out.is_empty() ? String("asset") : out;
}

VibeAssetFinder::HttpResponse VibeAssetFinder::_https_get(const String &p_url, const Vector<String> &p_extra_headers, int p_timeout_ms) {
	HttpResponse resp;
	if (!_af_certs_loaded) {
		Crypto::load_default_certificates("");
		_af_certs_loaded = true;
	}

	String url = p_url;
	for (int redirects = 0; redirects < 4; redirects++) {
		bool use_tls = url.begins_with("https://");
		String rest = use_tls ? url.substr(8) : (url.begins_with("http://") ? url.substr(7) : url);
		int slash = rest.find("/");
		String host_port = slash >= 0 ? rest.substr(0, slash) : rest;
		String path = slash >= 0 ? rest.substr(slash) : "/";
		int port = use_tls ? 443 : 80;
		String host = host_port;
		int colon = host_port.find(":");
		if (colon >= 0) {
			host = host_port.substr(0, colon);
			port = host_port.substr(colon + 1).to_int();
		}

		Ref<HTTPClient> http = HTTPClient::create();
		Error err = http->connect_to_host(host, port, use_tls ? TLSOptions::client() : Ref<TLSOptions>());
		if (err != OK) {
			resp.error = "connect_failed";
			return resp;
		}

		uint64_t deadline = OS::get_singleton()->get_ticks_msec() + (uint64_t)p_timeout_ms;
		while (http->get_status() == HTTPClient::STATUS_CONNECTING || http->get_status() == HTTPClient::STATUS_RESOLVING) {
			http->poll();
			OS::get_singleton()->delay_usec(10000);
			if (OS::get_singleton()->get_ticks_msec() > deadline) {
				resp.error = "connect_timeout";
				return resp;
			}
		}

		if (http->get_status() != HTTPClient::STATUS_CONNECTED) {
			resp.error = "not_connected";
			return resp;
		}

		Vector<String> headers;
		headers.push_back("User-Agent: VibeEngine/0.1.2 (https://github.com/rishanpan/vibe)");
		headers.push_back("Accept: */*");
		for (const String &h : p_extra_headers) {
			headers.push_back(h);
		}

		err = http->request(HTTPClient::METHOD_GET, path, headers, nullptr, 0);
		if (err != OK) {
			resp.error = "request_failed";
			return resp;
		}

		while (http->get_status() == HTTPClient::STATUS_REQUESTING) {
			http->poll();
			OS::get_singleton()->delay_usec(10000);
			if (OS::get_singleton()->get_ticks_msec() > deadline) {
				resp.error = "request_timeout";
				return resp;
			}
		}

		resp.status = http->get_response_code();
		if (resp.status == 301 || resp.status == 302 || resp.status == 303 || resp.status == 307 || resp.status == 308) {
			List<String> rh_list;
			http->get_response_headers(&rh_list);
			String loc;
			for (const String &h : rh_list) {
				if (h.to_lower().begins_with("location:")) {
					loc = h.substr(9).strip_edges();
					break;
				}
			}
			if (!loc.is_empty()) {
				url = loc;
				continue;
			}
		}

		resp.body.clear();
		while (http->get_status() == HTTPClient::STATUS_BODY) {
			http->poll();
			PackedByteArray chunk = http->read_response_body_chunk();
			if (chunk.size() > 0) {
				resp.body.append_array(chunk);
			} else {
				OS::get_singleton()->delay_usec(5000);
			}
			if (OS::get_singleton()->get_ticks_msec() > deadline) {
				break;
			}
		}
		return resp;
	}
	resp.error = "too_many_redirects";
	return resp;
}

Array VibeAssetFinder::_search_polyhaven(const String &p_query, const String &p_type, int p_limit) {
	Array out;
	String ph_type = "textures";
	if (p_type == "hdri" || p_type == "sky") {
		ph_type = "hdris";
	} else if (p_type == "model" || p_type == "3d") {
		ph_type = "models";
	} else if (p_type == "all") {
		ph_type = "all";
	}

	String url = "https://api.polyhaven.com/assets";
	if (ph_type != "all") {
		url += "?t=" + ph_type;
	}

	HttpResponse r = _https_get(url);
	if (r.status != 200 || r.body.is_empty()) {
		return out;
	}

	Ref<JSON> json;
	json.instantiate();
	if (json->parse(String::utf8((const char *)r.body.ptr(), r.body.size())) != OK) {
		return out;
	}
	if (json->get_data().get_type() != Variant::DICTIONARY) {
		return out;
	}

	Dictionary assets = json->get_data();
	Vector<String> terms = p_query.to_lower().split(" ", false);

	for (const Variant &k : assets.keys()) {
		if (out.size() >= p_limit) {
			break;
		}
		String id = k;
		Dictionary info = assets[k];
		int type_num = info.get("type", 1);
		String kind = (type_num == 0) ? "hdri" : (type_num == 2 ? "model" : "texture");
		if (p_type != "all" && p_type != kind && !(p_type == "sky" && kind == "hdri")) {
			continue;
		}

		String name = info.get("name", id);
		String hay = (id + " " + name).to_lower();
		if (info.has("tags") && info["tags"].get_type() == Variant::ARRAY) {
			Array tags = info["tags"];
			for (int i = 0; i < tags.size(); i++) {
				hay += " " + String(tags[i]).to_lower();
			}
		}
		if (info.has("categories") && info["categories"].get_type() == Variant::ARRAY) {
			Array cats = info["categories"];
			for (int i = 0; i < cats.size(); i++) {
				hay += " " + String(cats[i]).to_lower();
			}
		}

		bool match = terms.is_empty();
		if (!match) {
			int hits = 0;
			for (const String &t : terms) {
				if (hay.contains(t)) {
					hits++;
				}
			}
			match = hits > 0;
		}
		if (!match) {
			continue;
		}

		Dictionary item;
		item["id"] = id;
		item["source"] = "polyhaven";
		item["title"] = name;
		item["type"] = kind;
		item["license"] = "CC0";
		item["author"] = "Poly Haven Contributors";
		item["source_url"] = "https://polyhaven.com/a/" + id;
		item["download_url"] = "";
		out.push_back(item);
	}
	return out;
}

String VibeAssetFinder::_resolve_polyhaven_download_url(const String &p_id, const String &p_type) {
	HttpResponse r = _https_get("https://api.polyhaven.com/files/" + p_id);
	if (r.status != 200 || r.body.is_empty()) {
		return String();
	}
	Ref<JSON> json;
	json.instantiate();
	if (json->parse(String::utf8((const char *)r.body.ptr(), r.body.size())) != OK) {
		return String();
	}
	if (json->get_data().get_type() != Variant::DICTIONARY) {
		return String();
	}
	Dictionary data = json->get_data();

	if (p_type == "hdri" || p_type == "sky") {
		if (data.has("hdri")) {
			Dictionary hdri = data["hdri"];
			for (const String &res : Vector<String>({ "1k", "2k" })) {
				if (hdri.has(res)) {
					Dictionary rd = hdri[res];
					if (rd.has("hdr")) {
						Dictionary fmt = rd["hdr"];
						return fmt.get("url", "");
					}
				}
			}
		}
	} else if (p_type == "model") {
		if (data.has("gltf")) {
			Dictionary gltf = data["gltf"];
			if (gltf.has("1k")) {
				Dictionary rd = gltf["1k"];
				if (rd.has("gltf")) {
					Dictionary fmt = rd["gltf"];
					return fmt.get("url", "");
				}
			}
		}
	} else {
		for (const String &map_key : Vector<String>({ "Diffuse", "col", "albedo", "BaseColor" })) {
			if (data.has(map_key)) {
				Dictionary md = data[map_key];
				for (const String &res : Vector<String>({ "1k", "2k" })) {
					if (md.has(res)) {
						Dictionary rd = md[res];
						for (const String &ext : Vector<String>({ "jpg", "png" })) {
							if (rd.has(ext)) {
								Dictionary fmt = rd[ext];
								return fmt.get("url", "");
							}
						}
					}
				}
			}
		}
	}
	return String();
}

Array VibeAssetFinder::_search_ambientcg(const String &p_query, int p_limit) {
	Array out;
	String q = p_query.uri_encode();
	String url = "https://ambientcg.com/api/v2/full_json?q=" + q + "&type=Material&include=downloadData&limit=" + itos(p_limit);
	HttpResponse r = _https_get(url);
	if (r.status != 200 || r.body.is_empty()) {
		return out;
	}

	Ref<JSON> json;
	json.instantiate();
	if (json->parse(String::utf8((const char *)r.body.ptr(), r.body.size())) != OK) {
		return out;
	}
	if (json->get_data().get_type() != Variant::DICTIONARY) {
		return out;
	}
	Dictionary root = json->get_data();
	if (!root.has("foundAssets") || root["foundAssets"].get_type() != Variant::ARRAY) {
		return out;
	}
	Array found = root["foundAssets"];
	for (int i = 0; i < found.size() && out.size() < p_limit; i++) {
		Dictionary a = found[i];
		String id = a.get("assetId", "");
		if (id.is_empty()) {
			continue;
		}
		String zip_url;
		if (a.has("downloadFolders") && a["downloadFolders"].get_type() == Variant::DICTIONARY) {
			Dictionary df = a["downloadFolders"];
			if (df.has("default") && df["default"].get_type() == Variant::DICTIONARY) {
				Dictionary def_f = df["default"];
				if (def_f.has("downloadFiletypeCategories") && def_f["downloadFiletypeCategories"].get_type() == Variant::DICTIONARY) {
					Dictionary cats = def_f["downloadFiletypeCategories"];
					if (cats.has("zip") && cats["zip"].get_type() == Variant::DICTIONARY) {
						Dictionary zc = cats["zip"];
						if (zc.has("downloads") && zc["downloads"].get_type() == Variant::ARRAY) {
							Array dls = zc["downloads"];
							for (int j = 0; j < dls.size(); j++) {
								Dictionary d = dls[j];
								String attr = String(d.get("attribute", ""));
								if (attr == "1K-JPG" || (zip_url.is_empty() && attr == "2K-JPG")) {
									zip_url = String(d.get("fullDownloadPath", ""));
									if (attr == "1K-JPG") {
										break;
									}
								}
							}
						}
					}
				}
			}
		}
		if (zip_url.is_empty()) {
			// Direct canonical ambientCG 1K-JPG zip endpoint
			zip_url = "https://ambientcg.com/get?file=" + id + "_1K-JPG.zip";
		}
		Dictionary item;
		item["id"] = id;
		item["source"] = "ambientcg";
		item["title"] = a.get("displayName", id);
		item["type"] = "texture";
		item["license"] = "CC0";
		item["author"] = "ambientCG (Lennart Demes)";
		item["source_url"] = a.get("shortLink", "https://ambientcg.com/view?id=" + id);
		item["download_url"] = zip_url;
		out.push_back(item);
	}
	return out;
}

Array VibeAssetFinder::_search_kenney_catalog(const String &p_query, const String &p_type, int p_limit) {
	Array out;
	struct KenneyPack {
		const char *id;
		const char *title;
		const char *type;
		const char *tags;
		const char *url;
	};
	static const KenneyPack PACKS[] = {
		{ "nature-kit", "Kenney Nature Kit (Trees, Rocks, Foliage)", "model", "nature tree palm rock grass forest", "https://kenney.nl/assets/nature-kit" },
		{ "car-kit", "Kenney Car Kit (Vehicles)", "model", "car vehicle roadster sedan truck", "https://kenney.nl/assets/car-kit" },
		{ "city-kit-suburban", "Kenney City Kit Suburban", "model", "city building house street urban", "https://kenney.nl/assets/city-kit-suburban" },
		{ "graveyard-kit", "Kenney Graveyard & Horror Kit", "model", "horror dark graveyard spooky crypt fog", "https://kenney.nl/assets/graveyard-kit" },
		{ "prototype-textures", "Kenney Prototype Textures", "texture", "grid dark concrete floor wall", "https://kenney.nl/assets/prototype-textures" },
		{ "impact-sounds", "Kenney Impact & Footstep Sounds", "audio", "audio sound footstep impact horror", "https://kenney.nl/assets/impact-sounds" },
	};

	Vector<String> terms = p_query.to_lower().split(" ", false);
	for (const KenneyPack &pk : PACKS) {
		if (out.size() >= p_limit) {
			break;
		}
		if (p_type != "all" && p_type != pk.type) {
			continue;
		}
		String hay = String(pk.title).to_lower() + " " + pk.tags;
		bool match = terms.is_empty();
		for (const String &t : terms) {
			if (hay.contains(t)) {
				match = true;
				break;
			}
		}
		if (!match) {
			continue;
		}
		Dictionary item;
		item["id"] = pk.id;
		item["source"] = "kenney";
		item["title"] = pk.title;
		item["type"] = pk.type;
		item["license"] = "CC0";
		item["author"] = "Kenney (kenney.nl)";
		item["source_url"] = pk.url;
		item["download_url"] = "";
		out.push_back(item);
	}
	return out;
}

Array VibeAssetFinder::_search_sketchfab(const String &p_query, int p_limit) {
	Array out;
	String url = "https://api.sketchfab.com/v3/search?type=models&downloadable=true&q=" + p_query.uri_encode() + "&count=" + itos(p_limit);
	HttpResponse r = _https_get(url);
	if (r.status != 200 || r.body.is_empty()) {
		return out;
	}
	Ref<JSON> json;
	json.instantiate();
	if (json->parse(String::utf8((const char *)r.body.ptr(), r.body.size())) != OK) {
		return out;
	}
	if (json->get_data().get_type() != Variant::DICTIONARY) {
		return out;
	}
	Dictionary root = json->get_data();
	if (!root.has("results") || root["results"].get_type() != Variant::ARRAY) {
		return out;
	}
	Array results = root["results"];
	for (int i = 0; i < results.size() && out.size() < p_limit; i++) {
		Dictionary m = results[i];
		String lic = "CC-BY";
		if (m.has("license") && m["license"].get_type() == Variant::DICTIONARY) {
			Dictionary ld = m["license"];
			lic = ld.get("label", "CC-BY");
		}
		String author = "Sketchfab Creator";
		if (m.has("user") && m["user"].get_type() == Variant::DICTIONARY) {
			Dictionary ud = m["user"];
			author = ud.get("displayName", author);
		}
		Dictionary item;
		item["id"] = m.get("uid", "");
		item["source"] = "sketchfab";
		item["title"] = m.get("name", "Sketchfab Model");
		item["type"] = "model";
		item["license"] = lic;
		item["author"] = author;
		item["source_url"] = m.get("viewerUrl", "");
		item["download_url"] = "";
		out.push_back(item);
	}
	return out;
}

Dictionary VibeAssetFinder::search(
		const String &p_query,
		const String &p_type,
		const String &p_license_filter,
		int p_limit) {
	Dictionary result;
	Array items;

	int per_source = MAX(3, p_limit / 2);
	Array ph = _search_polyhaven(p_query, p_type, per_source);
	for (int i = 0; i < ph.size(); i++) {
		items.push_back(ph[i]);
	}

	if (p_type == "all" || p_type == "texture") {
		Array acg = _search_ambientcg(p_query, per_source);
		for (int i = 0; i < acg.size(); i++) {
			items.push_back(acg[i]);
		}
	}

	Array ms = _search_local_megascans(p_query, p_type, 4);
	for (int i = 0; i < ms.size(); i++) {
		items.push_back(ms[i]);
	}

	Array kn = _search_kenney_catalog(p_query, p_type, 3);
	for (int i = 0; i < kn.size(); i++) {
		items.push_back(kn[i]);
	}

	if ((p_type == "model" || p_type == "all") && p_license_filter != "cc0") {
		Array sf = _search_sketchfab(p_query, 3);
		for (int i = 0; i < sf.size(); i++) {
			items.push_back(sf[i]);
		}
	}

	Array filtered;
	for (int i = 0; i < items.size() && filtered.size() < p_limit; i++) {
		Dictionary it = items[i];
		String lic = String(it.get("license", "")).to_lower();
		if (p_license_filter.to_lower() == "cc0" && !lic.contains("cc0")) {
			continue;
		}
		filtered.push_back(it);
	}

	result["ok"] = true;
	result["count"] = filtered.size();
	result["results"] = filtered;
	return result;
}

void VibeAssetFinder::_append_credit(
		const String &p_project_dir,
		const String &p_title,
		const String &p_source,
		const String &p_author,
		const String &p_license,
		const String &p_url,
		const String &p_local_path) {
	String credits_path = p_project_dir.path_join("CREDITS.md");
	String existing;
	if (FileAccess::exists(credits_path)) {
		existing = FileAccess::get_file_as_string(credits_path);
	} else {
		existing = "# Asset Credits & Licenses\n\nGenerated automatically by Vibe Asset Finder.\n\n| Asset | Source | Author | License | Local Path | URL |\n|---|---|---|---|---|---|\n";
	}

	if (existing.contains(p_local_path)) {
		return;
	}

	String row = "| " + p_title + " | " + p_source + " | " + p_author + " | " + p_license + " | " + p_local_path + " | " + p_url + " |\n";
	Ref<FileAccess> fa = FileAccess::open(credits_path, FileAccess::WRITE);
	if (fa.is_valid()) {
		fa->store_string(existing + row);
	}
}

Dictionary VibeAssetFinder::download_asset(
		const String &p_source,
		const String &p_id,
		const String &p_download_url,
		const String &p_title,
		const String &p_type,
		const String &p_license,
		const String &p_author,
		const String &p_source_url,
		const String &p_project_dir) {
	Dictionary out;
	out["ok"] = false;

	String slug = _af_slugify(p_id.is_empty() ? p_title : p_id);
	String rel_dir = String("assets/online/") + _af_slugify(p_source) + "/" + slug;
	String abs_dir = p_project_dir.path_join(rel_dir);
	DirAccess::make_dir_recursive_absolute(abs_dir);

	// CASE 1: Poly Haven full PBR texture set (albedo + normal + roughness + ao)
	if (p_source == "polyhaven" && p_type == "texture") {
		HttpResponse r_meta = _https_get("https://api.polyhaven.com/files/" + p_id);
		if (r_meta.status != 200 || r_meta.body.is_empty()) {
			out["error"] = "Poly Haven metadata fetch failed for " + p_id;
			return out;
		}
		Ref<JSON> json;
		json.instantiate();
		if (json->parse(String::utf8((const char *)r_meta.body.ptr(), r_meta.body.size())) != OK || json->get_data().get_type() != Variant::DICTIONARY) {
			out["error"] = "Invalid Poly Haven JSON";
			return out;
		}
		Dictionary data = json->get_data();
		auto pick_map_url = [&](const Vector<String> &p_keys) -> String {
			for (const String &mk : p_keys) {
				if (data.has(mk) && data[mk].get_type() == Variant::DICTIONARY) {
					Dictionary md = data[mk];
					for (const String &res : Vector<String>({ "1k", "2k" })) {
						if (md.has(res) && md[res].get_type() == Variant::DICTIONARY) {
							Dictionary rd = md[res];
							for (const String &ext : Vector<String>({ "jpg", "png" })) {
								if (rd.has(ext) && rd[ext].get_type() == Variant::DICTIONARY) {
									Dictionary fd = rd[ext];
									String u = fd.get("url", "");
									if (!u.is_empty()) {
										return u;
									}
								}
							}
						}
					}
				}
			}
			return String();
		};

		Dictionary manifest;
		int64_t total_bytes = 0;
		struct MapSpec {
			const char *slot;
			Vector<String> keys;
		};
		Vector<MapSpec> specs;
		specs.push_back({ "albedo", { "Diffuse", "col", "albedo", "BaseColor" } });
		specs.push_back({ "normal", { "nor_gl", "Normal", "nor_dx" } });
		specs.push_back({ "roughness", { "Rough", "roughness", "arm" } });
		specs.push_back({ "ao", { "ao", "AO" } });

		for (const MapSpec &sp : specs) {
			String murl = pick_map_url(sp.keys);
			if (murl.is_empty()) {
				continue;
			}
			HttpResponse mr = _https_get(murl, Vector<String>(), 35000);
			if (mr.status == 200 && !mr.body.is_empty()) {
				String ext = murl.get_extension().to_lower();
				if (ext.is_empty() || ext.length() > 5) {
					ext = "jpg";
				}
				String fn = slug + "_" + String(sp.slot) + "." + ext;
				Ref<FileAccess> fa = FileAccess::open(abs_dir.path_join(fn), FileAccess::WRITE);
				if (fa.is_valid()) {
					fa->store_buffer(mr.body);
					total_bytes += mr.body.size();
					manifest[String(sp.slot)] = "res://" + rel_dir + "/" + fn;
				}
			}
		}

		if (!manifest.has("albedo")) {
			out["error"] = "No albedo texture found for Poly Haven " + p_id;
			return out;
		}
		String man_res = "res://" + rel_dir + "/pbr_manifest.json";
		Ref<FileAccess> mfa = FileAccess::open(abs_dir.path_join("pbr_manifest.json"), FileAccess::WRITE);
		if (mfa.is_valid()) {
			mfa->store_string(JSON::stringify(manifest, "\t"));
		}
		_append_credit(p_project_dir, p_title.is_empty() ? slug : p_title, p_source, p_author, p_license, p_source_url, man_res);

		out["ok"] = true;
		out["res_path"] = manifest["albedo"];
		out["pbr_manifest"] = man_res;
		out["maps"] = manifest;
		out["bytes"] = total_bytes;
		out["license"] = p_license;
		out["credits_path"] = "res://CREDITS.md";
		return out;
	}


	// CASE 1B: Poly Haven photoscanned 3D GLTF model + all included .bin & textures/*.jpg
	if (p_source == "polyhaven" && (p_type == "model" || p_type == "3d")) {
		HttpResponse r_meta = _https_get("https://api.polyhaven.com/files/" + p_id);
		if (r_meta.status != 200 || r_meta.body.is_empty()) {
			out["error"] = "Poly Haven model metadata fetch failed for " + p_id;
			return out;
		}
		Ref<JSON> json;
		json.instantiate();
		if (json->parse(String::utf8((const char *)r_meta.body.ptr(), r_meta.body.size())) != OK || json->get_data().get_type() != Variant::DICTIONARY) {
			out["error"] = "Invalid Poly Haven model JSON";
			return out;
		}
		Dictionary data = json->get_data();
		if (!data.has("gltf") || data["gltf"].get_type() != Variant::DICTIONARY) {
			out["error"] = "Poly Haven model has no gltf format: " + p_id;
			return out;
		}
		Dictionary gltf_root = data["gltf"];
		Dictionary fmt;
		for (const String &res : Vector<String>({ "1k", "2k" })) {
			if (gltf_root.has(res) && gltf_root[res].get_type() == Variant::DICTIONARY) {
				Dictionary rd = gltf_root[res];
				if (rd.has("gltf") && rd["gltf"].get_type() == Variant::DICTIONARY) {
					fmt = rd["gltf"];
					break;
				}
			}
		}
		String gltf_url = fmt.get("url", "");
		if (gltf_url.is_empty()) {
			out["error"] = "No 1k/2k gltf url for " + p_id;
			return out;
		}

		HttpResponse gr = _https_get(gltf_url, Vector<String>(), 35000);
		if (gr.status != 200 || gr.body.is_empty()) {
			out["error"] = "Failed to download gltf for " + p_id;
			return out;
		}
		String gltf_fn = gltf_url.get_file();
		Ref<FileAccess> gfa = FileAccess::open(abs_dir.path_join(gltf_fn), FileAccess::WRITE);
		if (gfa.is_null()) {
			out["error"] = "Could not write gltf file";
			return out;
		}
		gfa->store_buffer(gr.body);
		gfa.unref();
		int64_t total_bytes = gr.body.size();

		if (fmt.has("include") && fmt["include"].get_type() == Variant::DICTIONARY) {
			Dictionary inc = fmt["include"];
			for (const Variant &k : inc.keys()) {
				String rel_inc = String(k);
				Dictionary idict = inc[k];
				String iurl = idict.get("url", "");
				if (iurl.is_empty()) {
					continue;
				}
				HttpResponse ir = _https_get(iurl, Vector<String>(), 35000);
				if (ir.status == 200 && !ir.body.is_empty()) {
					String target_abs = abs_dir.path_join(rel_inc);
					DirAccess::make_dir_recursive_absolute(target_abs.get_base_dir());
					Ref<FileAccess> ifa = FileAccess::open(target_abs, FileAccess::WRITE);
					if (ifa.is_valid()) {
						ifa->store_buffer(ir.body);
						total_bytes += ir.body.size();
					}
				}
			}
		}

		String gltf_res = "res://" + rel_dir + "/" + gltf_fn;
		_append_credit(p_project_dir, p_title.is_empty() ? slug : p_title, p_source, p_author, p_license, p_source_url, gltf_res);
		out["ok"] = true;
		out["res_path"] = gltf_res;
		out["glb_path"] = gltf_res;
		out["bytes"] = total_bytes;
		out["license"] = p_license;
		out["credits_path"] = "res://CREDITS.md";
		return out;
	}

	// CASE 2: ambientCG 1K-JPG ZIP download + built-in ZIPReader extraction!
	String dl_url = p_download_url;
	if (dl_url.is_empty() && p_source == "polyhaven") {
		dl_url = _resolve_polyhaven_download_url(p_id, p_type);
	}
	if (dl_url.is_empty() && p_source == "ambientcg") {
		dl_url = "https://ambientcg.com/get?file=" + p_id + "_1K-JPG.zip";
	}
	if (dl_url.is_empty()) {
		out["error"] = "No direct download URL available for " + p_source + "/" + p_id;
		return out;
	}

	HttpResponse r = _https_get(dl_url, Vector<String>(), 45000);
	if (r.status != 200 || r.body.is_empty()) {
		out["error"] = "Download failed (HTTP " + itos(r.status) + "): " + r.error;
		return out;
	}

	bool is_zip = dl_url.to_lower().contains(".zip") || (r.body.size() >= 4 && r.body[0] == 'P' && r.body[1] == 'K');
	if (is_zip) {
		String zip_abs = abs_dir.path_join(slug + ".zip");
		{
			Ref<FileAccess> zf = FileAccess::open(zip_abs, FileAccess::WRITE);
			if (zf.is_null()) {
				out["error"] = "Could not write zip " + zip_abs;
				return out;
			}
			zf->store_buffer(r.body);
		}
		Ref<ZIPReader> zr;
		zr.instantiate();
		Dictionary manifest;
		if (zr->open(zip_abs) == OK) {
			PackedStringArray zfiles = zr->get_files();
			for (int i = 0; i < zfiles.size(); i++) {
				String fn = zfiles[i];
				String fl = fn.to_lower();
				if (!fl.ends_with(".jpg") && !fl.ends_with(".png")) {
					continue;
				}
				String slot;
				if (fl.contains("_color.")) {
					slot = "albedo";
				} else if (fl.contains("_normalgl.")) {
					slot = "normal";
				} else if (fl.contains("_roughness.")) {
					slot = "roughness";
				} else if (fl.contains("_ambientocclusion.")) {
					slot = "ao";
				} else if (fl.contains("_metalness.")) {
					slot = "metallic";
				} else {
					continue;
				}
				PackedByteArray data = zr->read_file(fn, true);
				if (!data.is_empty()) {
					String out_fn = fn.get_file();
					Ref<FileAccess> ef = FileAccess::open(abs_dir.path_join(out_fn), FileAccess::WRITE);
					if (ef.is_valid()) {
						ef->store_buffer(data);
						manifest[slot] = "res://" + rel_dir + "/" + out_fn;
					}
				}
			}
			zr->close();
		}
		DirAccess::remove_absolute(zip_abs);

		if (manifest.has("albedo")) {
			String man_res = "res://" + rel_dir + "/pbr_manifest.json";
			Ref<FileAccess> mfa = FileAccess::open(abs_dir.path_join("pbr_manifest.json"), FileAccess::WRITE);
			if (mfa.is_valid()) {
				mfa->store_string(JSON::stringify(manifest, "\t"));
			}
			_append_credit(p_project_dir, p_title.is_empty() ? slug : p_title, p_source, p_author, p_license, p_source_url, man_res);

			out["ok"] = true;
			out["res_path"] = manifest["albedo"];
			out["pbr_manifest"] = man_res;
			out["maps"] = manifest;
			out["bytes"] = r.body.size();
			out["license"] = p_license;
			out["credits_path"] = "res://CREDITS.md";
			return out;
		}
		out["error"] = "ZIP extracted no PBR maps for " + p_id;
		return out;
	}

	// CASE 3: Single file (HDRI .hdr, single texture, etc.)
	String ext = dl_url.get_extension().to_lower();
	int qpos = ext.find("?");
	if (qpos >= 0) {
		ext = ext.substr(0, qpos);
	}
	if (ext.is_empty() || ext.length() > 5) {
		ext = (p_type == "hdri" || p_type == "sky") ? "hdr" : "jpg";
	}
	String file_name = slug + "." + ext;
	String abs_file = abs_dir.path_join(file_name);
	String res_file = "res://" + rel_dir + "/" + file_name;
	Ref<FileAccess> fa = FileAccess::open(abs_file, FileAccess::WRITE);
	if (fa.is_null()) {
		out["error"] = "Could not write " + abs_file;
		return out;
	}
	fa->store_buffer(r.body);
	fa.unref();

	_append_credit(p_project_dir, p_title.is_empty() ? slug : p_title, p_source, p_author, p_license, p_source_url, res_file);
	out["ok"] = true;
	out["res_path"] = res_file;
	out["bytes"] = r.body.size();
	out["license"] = p_license;
	out["credits_path"] = "res://CREDITS.md";
	return out;
}

Dictionary VibeAssetFinder::modify_asset(
		const String &p_res_path,
		const String &p_project_dir,
		const Dictionary &p_mods) {
	Dictionary out;
	out["ok"] = false;

	if (!p_res_path.begins_with("res://")) {
		out["error"] = "res_path must start with res://";
		return out;
	}

	String mod_dir = p_project_dir.path_join("assets/modified");
	DirAccess::make_dir_recursive_absolute(mod_dir);
	String slug = _af_slugify(p_res_path.get_file().get_basename()) + "_mod";

	Vector3 scale_v(1, 1, 1);
	if (p_mods.has("scale") && p_mods["scale"].get_type() == Variant::ARRAY) {
		Array sa = p_mods["scale"];
		if (sa.size() == 3) {
			scale_v = Vector3(float(sa[0]), float(sa[1]), float(sa[2]));
		}
	}

	String recolor = p_mods.get("recolor", "");
	float roughness = float(p_mods.get("roughness", 0.65));
	float metallic = float(p_mods.get("metallic", 0.0));

	if (p_res_path.ends_with(".glb") || p_res_path.ends_with(".tscn")) {
		String glb_target = p_res_path;
		String out_tscn_abs = mod_dir.path_join(slug + ".tscn");
		String out_tscn_res = "res://assets/modified/" + slug + ".tscn";
		Color col = recolor.is_empty() ? Color(1, 1, 1, 1) : Color::html(recolor);

		String tscn =
				"[gd_scene load_steps=2 format=3]\n\n"
				"[ext_resource type=\"Script\" path=\"res://assets/generated/vibe_glb_loader.gd\" id=\"1\"]\n\n"
				"[node name=\"" + slug.capitalize().replace(" ", "") + "\" type=\"Node3D\"]\n"
				"transform = Transform3D(" + rtos(scale_v.x) + ", 0, 0, 0, " + rtos(scale_v.y) + ", 0, 0, 0, " + rtos(scale_v.z) + ", 0, 0, 0)\n"
				"script = ExtResource(\"1\")\n"
				"glb_path = \"" + glb_target + "\"\n"
				"use_tint = " + String(recolor.is_empty() ? "false" : "true") + "\n"
				"tint_color = Color(" + rtos(col.r) + ", " + rtos(col.g) + ", " + rtos(col.b) + ", 1)\n"
				"mesh_roughness = " + rtos(roughness) + "\n"
				"mesh_metallic = " + rtos(metallic) + "\n";

		Ref<FileAccess> fa = FileAccess::open(out_tscn_abs, FileAccess::WRITE);
		if (fa.is_valid()) {
			fa->store_string(tscn);
			out["ok"] = true;
			out["modified_path"] = out_tscn_res;
			return out;
		}
	} else {
		String out_mat_abs = mod_dir.path_join(slug + ".tres");
		String out_mat_res = "res://assets/modified/" + slug + ".tres";
		Color col = recolor.is_empty() ? Color(1, 1, 1, 1) : Color::html(recolor);
		String tres =
				"[gd_resource type=\"StandardMaterial3D\" format=3]\n\n"
				"[resource]\n"
				"albedo_color = Color(" + rtos(col.r) + ", " + rtos(col.g) + ", " + rtos(col.b) + ", 1)\n"
				"roughness = " + rtos(roughness) + "\n"
				"metallic = " + rtos(metallic) + "\n";
		Ref<FileAccess> fa = FileAccess::open(out_mat_abs, FileAccess::WRITE);
		if (fa.is_valid()) {
			fa->store_string(tres);
			out["ok"] = true;
			out["modified_path"] = out_mat_res;
			return out;
		}
	}

	out["error"] = "Failed to write modified asset";
	return out;
}


static bool _af_is_megascans_license_allowed(const Dictionary &p_meta, String &r_license, String &r_reason) {
	String combined;
	const char *keys[7] = { "license", "licenseType", "fabLicense", "license_type", "distribution", "compatibility", "tier" };
	for (int i = 0; i < 7; i++) {
		if (p_meta.has(keys[i])) {
			combined += " " + String(p_meta[keys[i]]);
		}
	}
	if (p_meta.has("tags") && p_meta["tags"].get_type() == Variant::ARRAY) {
		Array tags = p_meta["tags"];
		for (int i = 0; i < tags.size(); i++) {
			combined += " " + String(tags[i]);
		}
	}
	String low = combined.to_lower();
	const char *blocked[11] = {
		"ue-only", "ue_only", "ue only",
		"unreal-only", "unreal_only", "unreal engine only", "unreal only",
		"reference-only", "reference_only", "reference only", "editorial only"
	};
	for (int i = 0; i < 11; i++) {
		if (low.contains(blocked[i])) {
			r_license = String(p_meta.get("license", p_meta.get("licenseType", blocked[i])));
			r_reason = String("Rejected by Fab license gate: contains '") + blocked[i] + "' (UE-Only / Reference-Only assets are prohibited).";
			return false;
		}
	}
	r_license = String(p_meta.get("license", p_meta.get("fabLicense", p_meta.get("licenseType", "Fab Standard"))));
	if (r_license.strip_edges().is_empty()) {
		r_license = "Fab Standard";
	}
	return true;
}

static void _af_collect_files_rec(const String &p_dir, Vector<String> &r_files) {
	Ref<DirAccess> da = DirAccess::open(p_dir);
	if (da.is_null()) {
		return;
	}
	da->list_dir_begin();
	String fn = da->get_next();
	while (!fn.is_empty()) {
		if (!fn.begins_with(".")) {
			String full = p_dir.path_join(fn);
			if (da->current_is_dir()) {
				_af_collect_files_rec(full, r_files);
			} else {
				r_files.push_back(full);
			}
		}
		fn = da->get_next();
	}
	da->list_dir_end();
}

Array VibeAssetFinder::_search_local_megascans(const String &p_query, const String &p_type, int p_limit, const String &p_project_dir) {
	Array out;
	Vector<String> reg_paths;
	if (!p_project_dir.is_empty()) {
		reg_paths.push_back(p_project_dir.path_join("assets/megascans/registry.json"));
	}
	reg_paths.push_back("/workspace/megascans/registry.json");

	String q = p_query.to_lower().strip_edges();
	for (const String &rp : reg_paths) {
		if (!FileAccess::exists(rp)) {
			continue;
		}
		Ref<JSON> j;
		j.instantiate();
		if (j->parse(FileAccess::get_file_as_string(rp)) != OK || j->get_data().get_type() != Variant::DICTIONARY) {
			continue;
		}
		Dictionary root = j->get_data();
		Array assets = root.get("assets", Array());
		for (int i = 0; i < assets.size() && out.size() < p_limit; i++) {
			Dictionary a = assets[i];
			String hay = (String(a.get("title", "")) + " " + String(a.get("id", "")) + " " + String(a.get("type", ""))).to_lower();
			if (!q.is_empty() && !hay.contains(q)) {
				continue;
			}
			Dictionary item;
			item["id"] = a.get("id", "");
			item["title"] = a.get("title", "");
			item["source"] = "megascans_local";
			item["type"] = a.get("type", "surface");
			item["license"] = String(a.get("license", "Fab Standard")) + " (local only)";
			item["pbr_manifest"] = a.get("pbr_manifest", "");
			item["lods"] = a.get("lods", Array());
			out.push_back(item);
		}
	}
	return out;
}

Dictionary VibeAssetFinder::import_megascans(const String &p_source_path, const String &p_project_dir) {
	Dictionary out;
	out["ok"] = false;

	String src = p_source_path.strip_edges();
	if (src.is_empty()) {
		out["error"] = "source_path is required (path to a user-downloaded Fab/Megascans folder or .zip).";
		return out;
	}

	String work_dir = src;
	String slug = _af_slugify(src.get_file().get_basename());
	String rel_dir = "assets/megascans/" + slug;
	String abs_dst = p_project_dir.path_join(rel_dir);

	if (src.to_lower().ends_with(".zip")) {
		Ref<ZIPReader> zr;
		zr.instantiate();
		if (zr->open(src) != OK) {
			out["error"] = "Failed to open Megascans zip: " + src;
			return out;
		}
		DirAccess::make_dir_recursive_absolute(abs_dst);
		PackedStringArray zfiles = zr->get_files();
		for (int i = 0; i < zfiles.size(); i++) {
			String zf = zfiles[i];
			if (zf.ends_with("/") || zf.contains("..")) {
				continue;
			}
			String target = abs_dst.path_join(zf.get_file());
			Ref<FileAccess> fa = FileAccess::open(target, FileAccess::WRITE);
			if (fa.is_valid()) {
				fa->store_buffer(zr->read_file(zf, true));
			}
		}
		zr->close();
		work_dir = abs_dst;
	}

	Vector<String> files;
	_af_collect_files_rec(work_dir, files);
	if (files.is_empty()) {
		out["error"] = "No files found in Megascans path: " + src;
		return out;
	}

	Dictionary meta;
	for (const String &f : files) {
		if (f.get_extension().to_lower() == "json") {
			Ref<JSON> j;
			j.instantiate();
			if (j->parse(FileAccess::get_file_as_string(f)) == OK && j->get_data().get_type() == Variant::DICTIONARY) {
				meta = j->get_data();
				break;
			}
		}
	}

	String lic_label, lic_reason;
	if (!_af_is_megascans_license_allowed(meta, lic_label, lic_reason)) {
		out["rejected"] = true;
		out["license"] = lic_label;
		out["error"] = lic_reason;
		return out;
	}

	DirAccess::make_dir_recursive_absolute(abs_dst);
	Dictionary maps;
	Array lods;
	for (const String &f : files) {
		String ext = f.get_extension().to_lower();
		String fn = f.get_file();
		String low = fn.to_lower();
		String dst_f = abs_dst.path_join(fn);
		if (f != dst_f) {
			Vector<uint8_t> bytes = FileAccess::get_file_as_bytes(f);
			Ref<FileAccess> fa = FileAccess::open(dst_f, FileAccess::WRITE);
			if (fa.is_valid()) {
				fa->store_buffer(bytes.ptr(), bytes.size());
			}
		}
		String res_p = "res://" + rel_dir + "/" + fn;
		if (ext == "glb" || ext == "gltf") {
			int lv = 0;
			for (int k = 0; k < 6; k++) {
				if (low.contains("lod" + itos(k))) {
					lv = k;
					break;
				}
			}
			Dictionary le;
			le["level"] = lv;
			le["path"] = res_p;
			lods.push_back(le);
		} else if (ext == "jpg" || ext == "jpeg" || ext == "png" || ext == "webp") {
			if ((low.contains("albedo") || low.contains("basecolor") || low.contains("diffuse")) && !maps.has("albedo")) {
				maps["albedo"] = res_p;
			} else if ((low.contains("normal") || low.contains("_nor")) && !maps.has("normal")) {
				maps["normal"] = res_p;
			} else if (low.contains("rough") && !maps.has("roughness")) {
				maps["roughness"] = res_p;
			} else if ((low.contains("_ao") || low.contains("occlusion")) && !maps.has("ao")) {
				maps["ao"] = res_p;
			} else if ((low.contains("opacity") || low.contains("alpha")) && !maps.has("opacity")) {
				maps["opacity"] = res_p;
			}
		}
	}

	String man_res = "res://" + rel_dir + "/pbr_manifest.json";
	Ref<FileAccess> mfa = FileAccess::open(abs_dst.path_join("pbr_manifest.json"), FileAccess::WRITE);
	if (mfa.is_valid()) {
		mfa->store_string(JSON::stringify(maps, "\t"));
	}

	String title = String(meta.get("name", slug));
	String reg_abs = p_project_dir.path_join("assets/megascans/registry.json");
	Dictionary reg;
	Array reg_assets;
	if (FileAccess::exists(reg_abs)) {
		Ref<JSON> rj;
		rj.instantiate();
		if (rj->parse(FileAccess::get_file_as_string(reg_abs)) == OK && rj->get_data().get_type() == Variant::DICTIONARY) {
			reg = rj->get_data();
			reg_assets = reg.get("assets", Array());
		}
	}
	Dictionary rec;
	rec["id"] = slug;
	rec["title"] = title;
	rec["type"] = lods.size() > 0 ? "3d" : "surface";
	rec["license"] = lic_label;
	rec["redistributable"] = false;
	rec["pbr_manifest"] = man_res;
	rec["maps"] = maps;
	rec["lods"] = lods;
	reg_assets.push_back(rec);
	reg["assets"] = reg_assets;
	Ref<FileAccess> rfa = FileAccess::open(reg_abs, FileAccess::WRITE);
	if (rfa.is_valid()) {
		rfa->store_string(JSON::stringify(reg, "\t"));
	}

	_append_credit(p_project_dir, title, "Fab / Quixel Megascans (local)", "Quixel", lic_label + " (no raw redistribution)", "https://www.fab.com", man_res);

	out["ok"] = true;
	out["id"] = slug;
	out["title"] = title;
	out["type"] = rec["type"];
	out["license"] = lic_label;
	out["pbr_manifest"] = man_res;
	out["lods"] = lods;
	out["maps"] = maps;
	return out;
}

void VibeAssetFinder::_bind_methods() {
	ClassDB::bind_method(D_METHOD("search", "query", "type", "license_filter", "limit"), &VibeAssetFinder::search, DEFVAL("all"), DEFVAL("cc0"), DEFVAL(10));
	ClassDB::bind_method(D_METHOD("download_asset", "source", "id", "download_url", "title", "type", "license", "author", "source_url", "project_dir"), &VibeAssetFinder::download_asset);
	ClassDB::bind_method(D_METHOD("import_megascans", "source_path", "project_dir"), &VibeAssetFinder::import_megascans);
	ClassDB::bind_method(D_METHOD("modify_asset", "res_path", "project_dir", "mods"), &VibeAssetFinder::modify_asset);
}
