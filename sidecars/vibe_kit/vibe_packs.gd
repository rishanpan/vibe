@tool
class_name VibePacks
extends RefCounted

## Reader for Vibe's built-in CC0 asset packs.
##
## Packs are downloaded by scripts/fetch_packs.py into a vibe-packs/ folder.
## They are not stored in the repository. Each pack folder has a manifest.json
## listing its assets (id, name, type, file, license, author, source, tags, lods).
##
## The packs folder is resolved in this order:
##   1. the VIBE_PACKS_DIR environment variable
##   2. res://vibe-packs
##   3. <project folder>/vibe-packs
##   4. <folder containing the Vibe executable>/vibe-packs
##   5. user://vibe-packs

const ENV_VAR := "VIBE_PACKS_DIR"


static func packs_root() -> String:
	var env := OS.get_environment(ENV_VAR)
	if not env.is_empty() and DirAccess.dir_exists_absolute(env):
		return env
	var candidates: Array[String] = [
		ProjectSettings.globalize_path("res://vibe-packs"),
		ProjectSettings.globalize_path("res://").path_join("vibe-packs"),
		OS.get_executable_path().get_base_dir().path_join("vibe-packs"),
		ProjectSettings.globalize_path("user://vibe-packs"),
	]
	for c in candidates:
		if DirAccess.dir_exists_absolute(c):
			return c
	return candidates[0]


static func _read_json(path: String) -> Variant:
	if not FileAccess.file_exists(path):
		return null
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		return null
	var parsed: Variant = JSON.parse_string(f.get_as_text())
	return parsed


## Returns the list of installed packs: [{id, name, manifest, asset_count, bytes, license}].
static func list_packs(root: String = "") -> Array:
	if root.is_empty():
		root = packs_root()
	var out: Array = []
	var dir := DirAccess.open(root)
	if dir == null:
		return out
	for sub in dir.get_directories():
		var m: Variant = _read_json(root.path_join(sub).path_join("manifest.json"))
		if m is Dictionary:
			out.append({
				"id": m.get("id", sub),
				"name": m.get("name", sub),
				"description": m.get("description", ""),
				"asset_count": m.get("asset_count", 0),
				"bytes": m.get("bytes", 0),
				"license": m.get("license", ""),
				"folder": root.path_join(sub),
			})
	out.sort_custom(func(a, b): return String(a["id"]) < String(b["id"]))
	return out


## Returns the manifest dictionary of one pack, or an empty dictionary.
static func load_manifest(pack_id: String, root: String = "") -> Dictionary:
	if root.is_empty():
		root = packs_root()
	var m: Variant = _read_json(root.path_join(pack_id).path_join("manifest.json"))
	return m if m is Dictionary else {}


## Returns assets matching an optional pack, type and text query (matched against name, id and tags).
static func find_assets(query: String = "", pack_id: String = "", type: String = "", root: String = "") -> Array:
	if root.is_empty():
		root = packs_root()
	var q := query.to_lower().strip_edges()
	var out: Array = []
	var packs: Array = []
	if pack_id.is_empty():
		for p in list_packs(root):
			packs.append(p["id"])
	else:
		packs.append(pack_id)
	for pid in packs:
		var m := load_manifest(pid, root)
		for a in m.get("assets", []):
			if not type.is_empty() and String(a.get("type", "")) != type:
				continue
			if not q.is_empty():
				var hay := (String(a.get("name", "")) + " " + String(a.get("id", "")) + " " + " ".join(PackedStringArray(a.get("tags", [])))).to_lower()
				var ok := true
				for word in q.split(" ", false):
					if not hay.contains(word):
						ok = false
						break
				if not ok:
					continue
			var item: Dictionary = a.duplicate()
			item["pack"] = pid
			item["path"] = root.path_join(pid).path_join(String(a.get("file", "")))
			out.append(item)
	return out


## Loads a model asset (.glb/.gltf) from disk and returns its scene root, or null.
static func instantiate_model(asset: Dictionary) -> Node:
	var path := String(asset.get("path", ""))
	if path.is_empty() or not FileAccess.file_exists(path):
		return null
	var doc := GLTFDocument.new()
	var state := GLTFState.new()
	if doc.append_from_file(path, state) != OK:
		return null
	return doc.generate_scene(state)


## Builds a StandardMaterial3D from a material asset's maps (diff, nor_gl, arm/rough/ao, disp).
static func make_material(asset: Dictionary) -> StandardMaterial3D:
	var maps: Dictionary = asset.get("maps", {})
	# Map paths are relative to the pack folder; asset.path points at the diffuse file.
	var pack_dir := String(asset.get("path", ""))
	var rel_file := String(asset.get("file", ""))
	for i in rel_file.split("/").size():
		pack_dir = pack_dir.get_base_dir()
	var base = pack_dir
	var mat := StandardMaterial3D.new()
	var diff := _load_tex(base.path_join(String(maps.get("diff", rel_file))))
	if diff:
		mat.albedo_texture = diff
	var nor := _load_tex(base.path_join(String(maps.get("nor_gl", "")))) if maps.has("nor_gl") else null
	if nor:
		mat.normal_enabled = true
		mat.normal_texture = nor
	if maps.has("arm"):
		var arm := _load_tex(base.path_join(String(maps["arm"])))
		if arm:
			mat.ao_enabled = true
			mat.ao_texture = arm
			mat.ao_texture_channel = BaseMaterial3D.TEXTURE_CHANNEL_RED
			mat.roughness_texture = arm
			mat.roughness_texture_channel = BaseMaterial3D.TEXTURE_CHANNEL_GREEN
	elif maps.has("rough"):
		var rough := _load_tex(base.path_join(String(maps["rough"])))
		if rough:
			mat.roughness_texture = rough
		if maps.has("ao"):
			var ao := _load_tex(base.path_join(String(maps["ao"])))
			if ao:
				mat.ao_enabled = true
				mat.ao_texture = ao
	if maps.has("disp"):
		var disp := _load_tex(base.path_join(String(maps["disp"])))
		if disp:
			# StandardMaterial3D has no displacement slot; keep it for callers that build their own shader.
			mat.set_meta("displacement_texture", disp)
	return mat


static func _load_tex(path: String) -> Texture2D:
	if path.is_empty() or not FileAccess.file_exists(path):
		return null
	var img := Image.load_from_file(path)
	if img == null or img.is_empty():
		return null
	return ImageTexture.create_from_image(img)
