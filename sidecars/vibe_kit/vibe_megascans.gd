class_name VibeMegascans
extends RefCounted

## Fab / Quixel Megascans local importer for Vibe (0.1.7-dev).
## Supports local folders AND .zip archives downloaded from Fab (surfaces, 3D scans, Megaplants).
## Handles standard glTF + UE-packed Megascans textures:
##   _B / _BaseColor / _Albedo, _B-O (Albedo+Opacity alpha), _N / _Normal,
##   _ORM (R=AO, G=Roughness, B=Metallic), _ORT (R=AO, G=Roughness, B=Translucency),
##   _H / _Displacement, separate _Roughness / _AO / _Opacity.
## Registers imported assets in res://assets/megascans/registry.json (gitignored) and enforces
## the Fab license gate (strictly rejects UE-Only and Reference-Only assets).

const VibeGLB = preload("res://vibe_kit/vibe_glb.gd")

const REJECTED_LICENSE_TOKENS := [
	"ue-only", "ue_only", "ue only",
	"unreal-only", "unreal_only", "unreal engine only", "unreal only",
	"reference-only", "reference_only", "reference only",
	"editorial-only", "editorial only",
]

const LOD_DISTANCES := [
	[0.0, 28.0],
	[28.0, 65.0],
	[65.0, 140.0],
	[140.0, 280.0],
	[280.0, 560.0],
	[560.0, 1200.0],
]

static func check_license(meta: Dictionary) -> Dictionary:
	var lic_parts: PackedStringArray = []
	for key in ["license", "licenseType", "fabLicense", "license_type", "distribution", "compatibility", "tier"]:
		if meta.has(key) and meta[key] != null:
			lic_parts.append(str(meta[key]))
	if meta.has("tags") and meta["tags"] is Array:
		for t in meta["tags"]:
			lic_parts.append(str(t))
	var combined := " ".join(lic_parts).to_lower()
	for tok in REJECTED_LICENSE_TOKENS:
		if combined.contains(tok):
			return {
				"ok": false,
				"license": str(meta.get("license", meta.get("licenseType", tok))),
				"reason": "Rejected by Fab license gate: contains '" + tok + "' (UE-Only / Reference-Only assets are not allowed)."
			}
	var label := str(meta.get("license", meta.get("fabLicense", meta.get("licenseType", "Fab Standard"))))
	if label.strip_edges().is_empty():
		label = "Fab Standard"
	return {"ok": true, "license": label, "reason": ""}

static func _slugify(name_in: String) -> String:
	var s := name_in.to_lower().strip_edges()
	var out := ""
	var last_us := false
	for i in range(s.length()):
		var ch := s[i]
		if (ch >= "a" and ch <= "z") or (ch >= "0" and ch <= "9"):
			out += ch
			last_us = false
		elif not last_us and out.length() > 0:
			out += "_"
			last_us = true
	return out.trim_suffix("_") if out.length() > 0 else "megascan_asset"

static func _collect_files(dir_path: String, out_files: PackedStringArray) -> void:
	var da := DirAccess.open(dir_path)
	if da == null:
		return
	da.list_dir_begin()
	var fn := da.get_next()
	while fn != "":
		if not fn.begins_with("."):
			var full := dir_path.path_join(fn)
			if da.current_is_dir():
				_collect_files(full, out_files)
			else:
				out_files.append(full)
		fn = da.get_next()
	da.list_dir_end()

static func _extract_zip_to(zip_abs: String, dest_abs: String) -> bool:
	var zr := ZIPReader.new()
	if zr.open(zip_abs) != OK:
		return false
	DirAccess.make_dir_recursive_absolute(dest_abs)
	for rel in zr.get_files():
		if rel.ends_with("/") or rel.begins_with("__MACOSX"):
			continue
		var out_p := dest_abs.path_join(rel)
		DirAccess.make_dir_recursive_absolute(out_p.get_base_dir())
		var data := zr.read_file(rel)
		var fa := FileAccess.open(out_p, FileAccess.WRITE)
		if fa:
			fa.store_buffer(data)
			fa.close()
	zr.close()
	return true

static func _detect_pbr_maps(files: PackedStringArray) -> Dictionary:
	var maps := {}
	for f in files:
		var ext := f.get_extension().to_lower()
		if ext not in ["jpg", "jpeg", "png", "webp", "exr"]:
			continue
		var low := f.get_file().to_lower()
		var base := low.get_basename()
		if low.contains("preview") or low.contains("thumb") or low.contains("billboard"):
			continue
		# BaseColor + Opacity packed in RGBA (_B-O)
		if base.ends_with("_b-o") or base.ends_with("_bo"):
			maps["albedo"] = f
			maps["albedo_has_alpha"] = "true"
		elif (low.contains("albedo") or low.contains("basecolor") or low.contains("diffuse") or base.ends_with("_b")) and not maps.has("albedo"):
			maps["albedo"] = f
		elif (low.contains("normal") or low.contains("_nor") or base.ends_with("_n")) and not maps.has("normal"):
			maps["normal"] = f
		elif (base.ends_with("_orm") or low.contains("_orm.")) and not maps.has("orm"):
			maps["orm"] = f
		elif (base.ends_with("_ort") or low.contains("_ort.")) and not maps.has("ort"):
			maps["ort"] = f
		elif low.contains("rough") and not maps.has("roughness"):
			maps["roughness"] = f
		elif (low.contains("_ao") or low.contains("ambientocclusion") or low.contains("occlusion")) and not maps.has("ao"):
			maps["ao"] = f
		elif (low.contains("displacement") or low.contains("height") or low.contains("bump") or base.ends_with("_h")) and not maps.has("displacement"):
			maps["displacement"] = f
		elif (low.contains("opacity") or low.contains("alpha") or low.contains("mask")) and not maps.has("opacity"):
			maps["opacity"] = f
		elif low.contains("translucency") and not maps.has("translucency"):
			maps["translucency"] = f
	return maps

static func _bin_size_for_gltf(gltf_path: String, all_files: PackedStringArray) -> int:
	var dir_p := gltf_path.get_base_dir()
	var total := 0
	for f in all_files:
		if f.get_extension().to_lower() == "bin" and (f.get_base_dir() == dir_p or f.get_base_dir() == dir_p.get_base_dir()):
			var fa := FileAccess.open(f, FileAccess.READ)
			if fa:
				total += fa.get_length()
				fa.close()
	return total

static func _detect_lod_meshes(files: PackedStringArray) -> Array:
	var lods := []
	var has_non_ue := false
	for f in files:
		if f.get_extension().to_lower() == "gltf" and f.get_file().to_lower().contains("nonue"):
			has_non_ue = true
			break
	for f in files:
		var ext := f.get_extension().to_lower()
		if ext not in ["glb", "gltf"]:
			continue
		var low := f.get_file().to_lower()
		# If a nonUE glTF exists (Fab Megaplants standard/ folder), prefer it over the UE-only root glTF
		if has_non_ue and not low.contains("nonue"):
			continue
		# Filter out tiny 2-triangle surface preview planes (_tier_2.gltf with < 4KB .bin)
		if ext == "gltf" and low.contains("_tier_"):
			var bsz := _bin_size_for_gltf(f, files)
			if bsz > 0 and bsz < 4096:
				continue
		var level := 0
		for lv in range(6):
			if low.contains("lod" + str(lv)):
				level = lv
				break
		lods.append({"level": level, "path": f})
	lods.sort_custom(func(a, b): return int(a["level"]) < int(b["level"]))
	return lods

static func _load_tex(abs_or_res_path: String) -> ImageTexture:
	if abs_or_res_path.is_empty():
		return null
	var p := ProjectSettings.globalize_path(abs_or_res_path) if abs_or_res_path.begins_with("res://") else abs_or_res_path
	if not FileAccess.file_exists(p):
		return null
	var img := Image.load_from_file(p)
	if img == null or img.is_empty():
		return null
	img.generate_mipmaps()
	return ImageTexture.create_from_image(img)

static func build_surface_material(
	maps: Dictionary,
	uv_scale: Vector3 = Vector3(0.35, 0.35, 0.35),
	is_foliage: bool = false,
	tint: Color = Color(1.0, 1.0, 1.0),
	normal_scale: float = 1.15,
	triplanar: bool = true
) -> StandardMaterial3D:
	var mat := StandardMaterial3D.new()
	mat.albedo_color = tint
	if not is_foliage and triplanar:
		mat.uv1_triplanar = true
		mat.uv1_world_triplanar = true
		mat.uv1_scale = uv_scale
	elif not is_foliage:
		mat.uv1_scale = uv_scale

	if maps.has("albedo"):
		var t := _load_tex(str(maps["albedo"]))
		if t:
			mat.albedo_texture = t
	if maps.has("normal"):
		var t := _load_tex(str(maps["normal"]))
		if t:
			mat.normal_enabled = true
			mat.normal_texture = t
			mat.normal_scale = normal_scale

	# Packed ORM (R=AO, G=Roughness, B=Metallic) or ORT (R=AO, G=Roughness, B=Translucency)
	if maps.has("orm") or maps.has("ort"):
		var packed_key := "orm" if maps.has("orm") else "ort"
		var pt := _load_tex(str(maps[packed_key]))
		if pt:
			mat.ao_enabled = true
			mat.ao_texture = pt
			mat.ao_texture_channel = BaseMaterial3D.TEXTURE_CHANNEL_RED
			mat.ao_light_affect = 0.65
			mat.roughness_texture = pt
			mat.roughness_texture_channel = BaseMaterial3D.TEXTURE_CHANNEL_GREEN
			mat.roughness = 0.95
			mat.metallic = 0.0
	else:
		if maps.has("roughness"):
			var t := _load_tex(str(maps["roughness"]))
			if t:
				mat.roughness_texture = t
				mat.roughness = 1.0
		else:
			mat.roughness = 0.78
		if maps.has("ao"):
			var t := _load_tex(str(maps["ao"]))
			if t:
				mat.ao_enabled = true
				mat.ao_texture = t
				mat.ao_light_affect = 0.65

	if is_foliage or maps.has("opacity") or maps.has("albedo_has_alpha") or maps.has("ort") or maps.has("translucency"):
		mat.cull_mode = BaseMaterial3D.CULL_DISABLED
		mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA_SCISSOR
		mat.alpha_scissor_threshold = 0.42
		mat.backlight_enabled = true
		mat.backlight = Color(0.07, 0.09, 0.035)
		mat.roughness = 0.78
		if tint == Color.WHITE:
			mat.albedo_color = Color(0.82, 0.84, 0.76)
	return mat

static func _compute_unit_correction(mesh: Mesh, is_foliage: bool) -> Dictionary:
	var aabb := mesh.get_aabb()
	var max_dim := maxf(aabb.size.x, maxf(aabb.size.y, aabb.size.z))
	var scale_fix := 0.01 if max_dim > 28.0 else 1.0
	var rot_x := 0.0
	# Detect Z-up UE Megaplants foliage cards (y nearly flat, height along Z): always cm-scale (0.01x) and rotated upright!
	if is_foliage and aabb.size.y < max_dim * 0.08 and aabb.size.z > max_dim * 0.2:
		rot_x = PI * 0.5
		if max_dim > 5.0:
			scale_fix = 0.01
	return {"scale": scale_fix, "rot_x": rot_x, "aabb": aabb}

static func build_lod_scene(lod_meshes: Array, maps: Dictionary, is_foliage: bool = false, asset_name: String = "MegascanAsset") -> Node3D:
	var root := Node3D.new()
	root.name = asset_name
	var mat := build_surface_material(maps, Vector3.ONE, is_foliage, Color.WHITE, 1.15, false)
	for i in range(lod_meshes.size()):
		var p: String = lod_meshes[i]["path"]
		var inst := VibeGLB.load_glb(p)
		if inst == null:
			continue
		var d_idx := clampi(i, 0, LOD_DISTANCES.size() - 1)
		var d_begin: float = LOD_DISTANCES[d_idx][0] if i > 0 else 0.0
		var d_end: float = LOD_DISTANCES[d_idx][1] if i < lod_meshes.size() - 1 else 0.0
		_apply_lod_recursive(inst, d_begin, d_end, mat if maps.size() > 0 else null, is_foliage)
		# Auto-normalize UE centimeter glTFs (>28 units) to Godot meters (0.01x) and stand Z-up foliage upright
		var first_mi := _find_first_mesh_instance(inst)
		if first_mi != null and first_mi.mesh != null:
			var corr := _compute_unit_correction(first_mi.mesh, is_foliage)
			var sf: float = corr["scale"]
			if sf < 0.5:
				inst.scale *= sf
			if absf(float(corr["rot_x"])) > 0.01:
				inst.rotation.x += float(corr["rot_x"])
		root.add_child(inst)
	return root

static func _find_first_mesh_instance(node: Node) -> MeshInstance3D:
	if node is MeshInstance3D and (node as MeshInstance3D).mesh != null:
		return node as MeshInstance3D
	for ch in node.get_children():
		var r := _find_first_mesh_instance(ch)
		if r != null:
			return r
	return null

static func _apply_lod_recursive(node: Node, d_begin: float, d_end: float, mat: Material, is_foliage: bool = false) -> void:
	if node is MeshInstance3D:
		var mi := node as MeshInstance3D
		if d_begin > 0.0 or d_end > 0.0:
			mi.visibility_range_begin = d_begin
			mi.visibility_range_end = d_end
			mi.visibility_range_fade_mode = GeometryInstance3D.VISIBILITY_RANGE_FADE_SELF
		if mat != null:
			mi.material_override = mat
		if is_foliage:
			mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
	for ch in node.get_children():
		_apply_lod_recursive(ch, d_begin, d_end, mat, is_foliage)

static func import_asset_folder(source_dir: String, target_root: String = "res://assets/megascans", alias_slug: String = "") -> Dictionary:
	var abs_src := ProjectSettings.globalize_path(source_dir) if source_dir.begins_with("res://") else source_dir
	var working_src := abs_src
	var temp_extract := ""

	# Support direct .zip file OR a directory containing a single .zip file
	if abs_src.to_lower().ends_with(".zip") and FileAccess.file_exists(abs_src):
		temp_extract = OS.get_cache_dir().path_join("vibe_ms_extract_" + _slugify(abs_src.get_file().get_basename()))
		if not _extract_zip_to(abs_src, temp_extract):
			return {"ok": false, "error": "Failed to extract zip: " + abs_src}
		working_src = temp_extract
	else:
		var probe := PackedStringArray()
		_collect_files(abs_src, probe)
		var zips := []
		for f in probe:
			if f.get_extension().to_lower() == "zip":
				zips.append(f)
		var has_ready_mesh := false
		for f in probe:
			if f.get_extension().to_lower() in ["glb", "gltf"]:
				has_ready_mesh = true
				break
		if zips.size() > 0 and not has_ready_mesh:
			var zf: String = zips[0]
			temp_extract = OS.get_cache_dir().path_join("vibe_ms_extract_" + _slugify(abs_src.get_file()))
			if not _extract_zip_to(zf, temp_extract):
				return {"ok": false, "error": "Failed to extract zip: " + zf}
			working_src = temp_extract

	var files := PackedStringArray()
	_collect_files(working_src, files)
	if files.is_empty():
		return {"ok": false, "error": "No files found in " + abs_src}

	var meta := {}
	for f in files:
		if f.get_extension().to_lower() == "json":
			var txt := FileAccess.get_file_as_string(f)
			var parsed = JSON.parse_string(txt)
			if parsed is Dictionary:
				meta = parsed
				break

	var lic_check := check_license(meta)
	if not bool(lic_check["ok"]):
		return {"ok": false, "rejected": true, "license": lic_check["license"], "error": lic_check["reason"]}

	var folder_slug := _slugify(abs_src.get_file().get_basename())
	var title := str(meta.get("name", folder_slug))
	var slug := _slugify(alias_slug) if not alias_slug.is_empty() else folder_slug
	var maps := _detect_pbr_maps(files)
	var lods := _detect_lod_meshes(files)
	var cats := str(meta.get("categories", "")).to_lower() + " " + title.to_lower() + " " + slug
	var is_foliage := cats.contains("plant") or cats.contains("tree") or cats.contains("grass") or cats.contains("flower") or cats.contains("poppy") or cats.contains("foliage") or maps.has("opacity") or maps.has("albedo_has_alpha") or maps.has("ort")
	var asset_type := "3d" if lods.size() > 0 else "surface"
	if asset_type == "3d" and is_foliage:
		asset_type = "foliage_3d"

	var abs_dst := ProjectSettings.globalize_path(target_root).path_join(slug)
	DirAccess.make_dir_recursive_absolute(abs_dst)

	# Copy all relevant files preserving relative layout so glTF -> .bin / Textures/ URIs stay intact!
	var prefix := working_src
	if not prefix.ends_with("/"):
		prefix += "/"
	for src_f in files:
		var ext := src_f.get_extension().to_lower()
		if ext not in ["gltf", "glb", "bin", "png", "jpg", "jpeg", "webp", "json"]:
			continue
		var rel := src_f.trim_prefix(prefix)
		var dst_f := abs_dst.path_join(rel)
		if src_f != dst_f:
			DirAccess.make_dir_recursive_absolute(dst_f.get_base_dir())
			var bytes := FileAccess.get_file_as_bytes(src_f)
			var fa := FileAccess.open(dst_f, FileAccess.WRITE)
			if fa:
				fa.store_buffer(bytes)
				fa.close()

	var res_maps := {}
	for slot in maps.keys():
		if slot == "albedo_has_alpha":
			res_maps[slot] = "true"
			continue
		var src_f: String = maps[slot]
		var rel := src_f.trim_prefix(prefix)
		res_maps[slot] = target_root.path_join(slug).path_join(rel)

	var res_lods := []
	for entry in lods:
		var src_f: String = entry["path"]
		var rel := src_f.trim_prefix(prefix)
		res_lods.append({"level": entry["level"], "path": target_root.path_join(slug).path_join(rel)})

	var manifest_res := target_root.path_join(slug).path_join("pbr_manifest.json")
	var mfa := FileAccess.open(abs_dst.path_join("pbr_manifest.json"), FileAccess.WRITE)
	if mfa:
		mfa.store_string(JSON.stringify(res_maps, "\t"))
		mfa.close()

	var record := {
		"id": slug,
		"megascan_id": str(meta.get("id", "")),
		"title": title,
		"type": asset_type,
		"is_foliage": is_foliage,
		"license": lic_check["license"],
		"redistributable": false,
		"pbr_manifest": manifest_res,
		"maps": res_maps,
		"lods": res_lods,
		"source": "megascans_local",
	}
	_register_asset(target_root, record)
	return {"ok": true, "asset": record}

static func import_all_in_folder(source_root: String, target_root: String = "res://assets/megascans") -> Dictionary:
	var abs_root := ProjectSettings.globalize_path(source_root) if source_root.begins_with("res://") else source_root
	var da := DirAccess.open(abs_root)
	if da == null:
		return {"ok": false, "imported": 0, "error": "Cannot open " + abs_root}
	var results := []
	var ok_count := 0
	da.list_dir_begin()
	var fn := da.get_next()
	while fn != "":
		if not fn.begins_with("."):
			var full := abs_root.path_join(fn)
			if da.current_is_dir() or fn.to_lower().ends_with(".zip"):
				var r := import_asset_folder(full, target_root, fn.get_basename())
				results.append(r)
				if bool(r.get("ok", false)):
					ok_count += 1
		fn = da.get_next()
	da.list_dir_end()
	return {"ok": ok_count > 0, "imported": ok_count, "results": results}

static func _load_registry(target_root: String = "res://assets/megascans") -> Array:
	var reg_abs := ProjectSettings.globalize_path(target_root).path_join("registry.json")
	if not FileAccess.file_exists(reg_abs):
		return []
	var parsed = JSON.parse_string(FileAccess.get_file_as_string(reg_abs))
	if parsed is Dictionary and parsed.has("assets") and parsed["assets"] is Array:
		return parsed["assets"]
	return []

static func find_asset(id_or_query: String, target_root: String = "res://assets/megascans") -> Dictionary:
	var q := id_or_query.to_lower().strip_edges()
	var arr := _load_registry(target_root)
	# Exact id match first
	for item in arr:
		if item is Dictionary and str(item.get("id", "")).to_lower() == q:
			return item
	# Substring match on id or title
	for item in arr:
		if item is Dictionary:
			var hay := (str(item.get("id", "")) + " " + str(item.get("title", ""))).to_lower()
			if hay.contains(q):
				return item
	return {}

static func load_surface_textures(id_or_query: String, target_root: String = "res://assets/megascans") -> Dictionary:
	var rec := find_asset(id_or_query, target_root)
	if rec.is_empty():
		return {}
	var maps: Dictionary = rec.get("maps", {})
	var out := {}
	for k in ["albedo", "normal", "orm", "ort", "roughness", "ao", "displacement"]:
		if maps.has(k):
			var t := _load_tex(str(maps[k]))
			if t:
				out[k] = t
	return out

static func load_surface_material(
	id_or_query: String,
	uv_scale: Vector3 = Vector3(0.30, 0.30, 0.30),
	tint: Color = Color.WHITE,
	normal_scale: float = 1.15,
	target_root: String = "res://assets/megascans"
) -> StandardMaterial3D:
	var rec := find_asset(id_or_query, target_root)
	if rec.is_empty():
		return null
	var maps: Dictionary = rec.get("maps", {})
	return build_surface_material(maps, uv_scale, bool(rec.get("is_foliage", false)), tint, normal_scale, true)

static func instantiate_3d(id_or_query: String, target_root: String = "res://assets/megascans") -> Node3D:
	var rec := find_asset(id_or_query, target_root)
	if rec.is_empty():
		return null
	var lods: Array = rec.get("lods", [])
	if lods.is_empty():
		return null
	var maps: Dictionary = rec.get("maps", {})
	return build_lod_scene(lods, maps, bool(rec.get("is_foliage", false)), str(rec.get("id", "Megascan3D")))

static func extract_meshes(id_or_query: String, target_root: String = "res://assets/megascans") -> Dictionary:
	var rec := find_asset(id_or_query, target_root)
	var is_fol := bool(rec.get("is_foliage", false))
	var inst := instantiate_3d(id_or_query, target_root)
	if inst == null:
		return {"meshes": [], "material": null, "unit_scale": 1.0, "rot_x": 0.0}
	var meshes: Array = []
	var mat: Material = null
	var unit_scale := 1.0
	var rot_x := 0.0
	var stack: Array = [inst]
	while not stack.is_empty():
		var n: Node = stack.pop_back()
		if n is MeshInstance3D:
			var mi := n as MeshInstance3D
			if mi.mesh != null:
				if meshes.is_empty():
					var corr := _compute_unit_correction(mi.mesh, is_fol)
					unit_scale = float(corr["scale"])
					rot_x = float(corr["rot_x"])
				meshes.append(mi.mesh)
				if mat == null and mi.material_override != null:
					mat = mi.material_override
		for ch in n.get_children():
			stack.append(ch)
	inst.free()
	return {"meshes": meshes, "material": mat, "unit_scale": unit_scale, "rot_x": rot_x}

static func _register_asset(target_root: String, record: Dictionary) -> void:
	var reg_abs := ProjectSettings.globalize_path(target_root).path_join("registry.json")
	DirAccess.make_dir_recursive_absolute(reg_abs.get_base_dir())
	var reg := {"assets": []}
	if FileAccess.file_exists(reg_abs):
		var parsed = JSON.parse_string(FileAccess.get_file_as_string(reg_abs))
		if parsed is Dictionary and parsed.has("assets"):
			reg = parsed
	var arr: Array = reg["assets"]
	var replaced := false
	for i in range(arr.size()):
		if arr[i] is Dictionary and str(arr[i].get("id", "")) == str(record["id"]):
			arr[i] = record
			replaced = true
			break
	if not replaced:
		arr.append(record)
	var fa := FileAccess.open(reg_abs, FileAccess.WRITE)
	if fa:
		fa.store_string(JSON.stringify(reg, "\t"))
		fa.close()
