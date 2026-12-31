class_name VibeGLB
extends RefCounted

static func load_glb(glb_res_path: String) -> Node3D:
	var wrapper := Node3D.new()
	if glb_res_path.is_empty():
		return wrapper
	var abs_p := ProjectSettings.globalize_path(glb_res_path)
	if not FileAccess.file_exists(abs_p):
		return wrapper
	var doc := GLTFDocument.new()
	var state := GLTFState.new()
	if doc.append_from_file(abs_p, state) == OK:
		var scene := doc.generate_scene(state)
		if scene:
			_polish_materials(scene)
			wrapper.add_child(scene)
	return wrapper

static func _polish_materials(n: Node) -> void:
	if n is MeshInstance3D:
		n.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
		var mesh: Mesh = n.mesh
		if mesh:
			for s in range(mesh.get_surface_count()):
				var mat := mesh.surface_get_material(s)
				if mat is BaseMaterial3D:
					# Boost baked glTF emissive parts (horror eyes, industrial lamp bulbs)
					if mat.emission_enabled or mat.emission.get_luminance() > 0.05:
						mat.emission_enabled = true
						mat.emission_energy_multiplier = maxf(mat.emission_energy_multiplier, 5.0)
	for c in n.get_children():
		_polish_materials(c)
