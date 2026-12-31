class_name VibePBR
extends RefCounted

static func _load_tex(res_path: String) -> ImageTexture:
	if res_path.is_empty():
		return null
	var abs_p := ProjectSettings.globalize_path(res_path)
	if not FileAccess.file_exists(abs_p):
		return null
	var img := Image.load_from_file(abs_p)
	if img == null or img.is_empty():
		return null
	img.generate_mipmaps()
	return ImageTexture.create_from_image(img)

static func load_material(manifest_or_tex_path: String, uv_scale: Vector3 = Vector3(0.35, 0.35, 0.35), tint: Color = Color.WHITE) -> StandardMaterial3D:
	var mat := StandardMaterial3D.new()
	mat.albedo_color = tint
	mat.roughness = 0.78
	mat.uv1_triplanar = true
	mat.uv1_world_triplanar = true
	mat.uv1_scale = uv_scale
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED

	if manifest_or_tex_path.ends_with(".json"):
		var abs_m := ProjectSettings.globalize_path(manifest_or_tex_path)
		if FileAccess.file_exists(abs_m):
			var parsed = JSON.parse_string(FileAccess.get_file_as_string(abs_m))
			if parsed is Dictionary:
				var alb := _load_tex(String(parsed.get("albedo", "")))
				if alb:
					mat.albedo_texture = alb
				var nrm := _load_tex(String(parsed.get("normal", "")))
				if nrm:
					mat.normal_enabled = true
					mat.normal_texture = nrm
					mat.normal_scale = 1.0
				var rgh := _load_tex(String(parsed.get("roughness", "")))
				if rgh:
					mat.roughness = 1.0
					mat.roughness_texture = rgh
				var ao := _load_tex(String(parsed.get("ao", "")))
				if ao:
					mat.ao_enabled = true
					mat.ao_texture = ao
				var met := _load_tex(String(parsed.get("metallic", "")))
				if met:
					mat.metallic = 1.0
					mat.metallic_texture = met
				return mat

	var single := _load_tex(manifest_or_tex_path)
	if single:
		mat.albedo_texture = single
	return mat
