class_name VibeMegascans
extends RefCounted

## Fab / Quixel Megascans local importer for Vibe.
## Users sign into their own Fab account and download assets locally (e.g. /workspace/megascans/ or Downloads).
## Vibe converts surfaces, 3D scans, and Megaplants into Godot materials/scenes with LODs,
## registers them in res://assets/megascans/registry.json (gitignored), and enforces license rules:
## strictly rejects UE-Only and Reference-Only assets.

const VibeGLB = preload("res://vibe_kit/vibe_glb.gd")

const REJECTED_LICENSE_TOKENS := [
	"ue-only", "ue_only", "ue only",
	"unreal-only", "unreal_only", "unreal engine only", "unreal only",
	"reference-only", "reference_only", "reference only",
	"editorial-only", "editorial only",
]

const LOD_DISTANCES := [
	[0.0, 22.0],
	[22.0, 55.0],
	[55.0, 120.0],
	[120.0, 260.0],
	[260.0, 520.0],
	[520.0, 1200.0],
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

static func _detect_pbr_maps(files: PackedStringArray) -> Dictionary:
	var maps := {}
	for f in files:
		var ext := f.get_extension().to_lower()
		if ext not in ["jpg", "jpeg", "png", "webp", "exr"]:
			continue
		var low := f.get_file().to_lower()
		if low.contains("preview") or low.contains("thumb"):
			continue
		if (low.contains("albedo") or low.contains("basecolor") or low.contains("diffuse")) and not maps.has("albedo"):
			maps["albedo"] = f
		elif (low.contains("normal") or low.contains("_nor")) and not maps.has("normal"):
			maps["normal"] = f
		elif low.contains("rough") and not maps.has("roughness"):
			maps["roughness"] = f
		elif (low.contains("_ao") or low.contains("ambientocclusion") or low.contains("occlusion")) and not maps.has("ao"):
			maps["ao"] = f
		elif (low.contains("displacement") or low.contains("height") or low.contains("bump")) and not maps.has("displacement"):
			maps["displacement"] = f
		elif (low.contains("opacity") or low.contains("alpha") or low.contains("mask")) and not maps.has("opacity"):
			maps["opacity"] = f
		elif low.contains("translucency") and not maps.has("translucency"):
			maps["translucency"] = f
	return maps

static func _detect_lod_meshes(files: PackedStringArray) -> Array:
	var lods := []
	for f in files:
		var ext := f.get_extension().to_lower()
		if ext not in ["glb", "gltf"]:
			continue
		var low := f.get_file().to_lower()
		var level := 0
		for lv in range(6):
			if low.contains("lod" + str(lv)):
				level = lv
				break
		lods.append({"level": level, "path": f})
	lods.sort_custom(func(a, b): return int(a["level"]) < int(b["level"]))
	return lods

static func _load_tex(abs_or_res_path: String) -> ImageTexture:
	var p := ProjectSettings.globalize_path(abs_or_res_path) if abs_or_res_path.begins_with("res://") else abs_or_res_path
	var img := Image.load_from_file(p)
	if img == null or img.is_empty():
		return null
	img.generate_mipmaps()
	return ImageTexture.create_from_image(img)

static func build_surface_material(maps: Dictionary, uv_scale: Vector3 = Vector3(0.35, 0.35, 0.35), is_foliage: bool = false) -> StandardMaterial3D:
	var mat := StandardMaterial3D.new()
	mat.uv1_triplanar = not is_foliage
	mat.uv1_world_triplanar = not is_foliage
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
			mat.normal_scale = 1.15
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
	if is_foliage or maps.has("opacity") or maps.has("translucency"):
		mat.cull_mode = BaseMaterial3D.CULL_DISABLED
		mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA_SCISSOR
		mat.alpha_scissor_threshold = 0.38
		mat.backlight_enabled = true
		mat.backlight = Color(0.28, 0.36, 0.14)
	return mat

static func build_lod_scene(asset_name: String, lod_meshes: Array, maps: Dictionary, is_foliage: bool = false) -> Node3D:
	var root := Node3D.new()
	root.name = asset_name
	var mat := build_surface_material(maps, Vector3(1, 1, 1), is_foliage)
	for i in range(lod_meshes.size()):
		var entry: Dictionary = lod_meshes[i]
		var inst := VibeGLB.load_glb(str(entry["path"]))
		if inst == null:
			continue
		inst.name = "LOD" + str(entry["level"])
		var d_idx := mini(i, LOD_DISTANCES.size() - 1)
		var d_begin: float = LOD_DISTANCES[d_idx][0] if i > 0 else 0.0
		var d_end: float = LOD_DISTANCES[d_idx][1] if i < lod_meshes.size() - 1 else 0.0
		_apply_lod_recursive(inst, d_begin, d_end, mat if maps.size() > 0 else null)
		root.add_child(inst)
	return root

static func _apply_lod_recursive(node: Node, d_begin: float, d_end: float, mat: Material) -> void:
	if node is MeshInstance3D:
		var mi := node as MeshInstance3D
		mi.visibility_range_begin = d_begin
		mi.visibility_range_end = d_end
		mi.visibility_range_fade_mode = GeometryInstance3D.VISIBILITY_RANGE_FADE_SELF
		if mat != null:
			mi.material_override = mat
	for ch in node.get_children():
		_apply_lod_recursive(ch, d_begin, d_end, mat)

static func import_asset_folder(source_dir: String, target_root: String = "res://assets/megascans") -> Dictionary:
	var abs_src := ProjectSettings.globalize_path(source_dir) if source_dir.begins_with("res://") else source_dir
	var files := PackedStringArray()
	_collect_files(abs_src, files)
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

	var title := str(meta.get("name", abs_src.get_file()))
	var slug := _slugify(str(meta.get("id", title)))
	var maps := _detect_pbr_maps(files)
	var lods := _detect_lod_meshes(files)
	var cats := str(meta.get("categories", "")).to_lower()
	var is_foliage := cats.contains("plant") or cats.contains("tree") or cats.contains("grass") or cats.contains("foliage") or maps.has("opacity")
	var asset_type := "3d" if lods.size() > 0 else "surface"

	var abs_dst := ProjectSettings.globalize_path(target_root).path_join(slug)
	DirAccess.make_dir_recursive_absolute(abs_dst)

	var res_maps := {}
	for slot in maps.keys():
		var src_f: String = maps[slot]
		var dst_f := abs_dst.path_join(src_f.get_file())
		if src_f != dst_f:
			var bytes := FileAccess.get_file_as_bytes(src_f)
			var fa := FileAccess.open(dst_f, FileAccess.WRITE)
			if fa:
				fa.store_buffer(bytes)
		res_maps[slot] = target_root.path_join(slug).path_join(src_f.get_file())

	var res_lods := []
	for entry in lods:
		var src_f: String = entry["path"]
		var dst_f := abs_dst.path_join(src_f.get_file())
		if src_f != dst_f:
			var bytes := FileAccess.get_file_as_bytes(src_f)
			var fa := FileAccess.open(dst_f, FileAccess.WRITE)
			if fa:
				fa.store_buffer(bytes)
		res_lods.append({"level": entry["level"], "path": target_root.path_join(slug).path_join(src_f.get_file())})

	var manifest_res := target_root.path_join(slug).path_join("pbr_manifest.json")
	var mfa := FileAccess.open(abs_dst.path_join("pbr_manifest.json"), FileAccess.WRITE)
	if mfa:
		mfa.store_string(JSON.stringify(res_maps, "\t"))

	var record := {
		"id": slug,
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
