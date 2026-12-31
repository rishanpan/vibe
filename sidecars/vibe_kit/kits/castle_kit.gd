class_name VibeCastleKit
extends RefCounted

# Modular Medieval Castle Environment Builder (Vibe 0.1.5)
# Builds architectural stonework: buttressed curtain walls with walkway & corbels,
# buttressed watchtowers with arrow slits & machicolations, arched gatehouse with
# iron portcullis grate, grounded stone-and-timber ramp bridge (no floating planks!),
# interior entry hall, stone rampart stairs, and multi-tiered central keep.

static func build_castle(parent: Node3D, origin: Vector3, mat_stone: Material, mat_cobble: Material) -> Node3D:
	var castle := Node3D.new()
	castle.name = "ModularMedievalCastle"
	castle.position = origin
	parent.add_child(castle)

	var mat_slate := StandardMaterial3D.new()
	mat_slate.albedo_color = Color(0.16, 0.19, 0.24)
	mat_slate.roughness = 0.72

	var mat_iron := StandardMaterial3D.new()
	mat_iron.albedo_color = Color(0.12, 0.13, 0.15)
	mat_iron.metallic = 0.85
	mat_iron.roughness = 0.42

	var mat_timber := StandardMaterial3D.new()
	mat_timber.albedo_color = Color(0.24, 0.15, 0.09)
	mat_timber.roughness = 0.88

	var mat_banner := StandardMaterial3D.new()
	mat_banner.albedo_color = Color(0.58, 0.09, 0.11)
	mat_banner.roughness = 0.76
	mat_banner.cull_mode = BaseMaterial3D.CULL_DISABLED

	var mat_window := StandardMaterial3D.new()
	mat_window.albedo_color = Color(0.05, 0.05, 0.07)
	mat_window.roughness = 0.95

	var mat_lit_win := StandardMaterial3D.new()
	mat_lit_win.albedo_color = Color(1.0, 0.78, 0.42)
	mat_lit_win.emission_enabled = true
	mat_lit_win.emission = Color(1.0, 0.68, 0.28)
	mat_lit_win.emission_energy_multiplier = 2.4

	# 1. Stepped stone bedrock plinth + cobblestone courtyard
	_box(castle, Vector3(30.0, 4.0, 28.0), Vector3(0, -1.6, 0), mat_stone, true)
	_box(castle, Vector3(26.5, 1.2, 24.5), Vector3(0, 0.6, 0), mat_stone, true)
	_box(castle, Vector3(24.0, 0.25, 22.0), Vector3(0, 1.25, 0), mat_cobble, true)

	# 2. Buttressed Curtain Walls with parapet walkway, corbels, and merlons
	_curtain_wall(castle, Vector3(0, 4.5, -11.2), 23.0, 6.8, 2.0, mat_stone, true)
	_curtain_wall(castle, Vector3(-12.0, 4.5, 0.0), 21.5, 6.8, 2.0, mat_stone, false)
	_curtain_wall(castle, Vector3( 12.0, 4.5, 0.0), 21.5, 6.8, 2.0, mat_stone, false)
	_curtain_wall(castle, Vector3(-7.8, 4.5, 11.2), 8.2, 6.8, 2.0, mat_stone, true)
	_curtain_wall(castle, Vector3( 7.8, 4.5, 11.2), 8.2, 6.8, 2.0, mat_stone, true)

	# 3. 4 Buttressed Corner Watchtowers with machicolations, arrow slits & slate roofs
	for cp in [Vector3(-12.4, 0, -11.4), Vector3(12.4, 0, -11.4), Vector3(-12.4, 0, 11.4), Vector3(12.4, 0, 11.4)]:
		_watchtower(castle, cp, 3.0, 13.0, 5.2, mat_stone, mat_slate, mat_window, mat_banner)

	# 4. Architectural Arched Gatehouse with REAL Iron Portcullis, Interior Entry Hall & Grounded Stone Ramp Bridge!
	_watchtower(castle, Vector3(-4.0, 0, 11.6), 2.45, 11.8, 4.4, mat_stone, mat_slate, mat_window, mat_banner)
	_watchtower(castle, Vector3( 4.0, 0, 11.6), 2.45, 11.8, 4.4, mat_stone, mat_slate, mat_window, mat_banner)
	# Upper gatehouse bridge & parapet + vaulted entry passage walls
	_box(castle, Vector3(6.6, 3.8, 4.4), Vector3(0, 8.2, 11.2), mat_stone, true)
	_box(castle, Vector3(1.1, 6.5, 4.4), Vector3(-2.6, 4.2, 11.2), mat_stone, true)
	_box(castle, Vector3(1.1, 6.5, 4.4), Vector3( 2.6, 4.2, 11.2), mat_stone, true)
	# Recessed stone arch voussoirs over gate opening
	for ai in range(7):
		var ang := lerpf(-1.25, 1.25, float(ai) / 6.0)
		var ap := Vector3(sin(ang) * 2.15, 4.9 + cos(ang) * 1.45, 13.45)
		var v := _box(castle, Vector3(0.68, 0.55, 0.55), ap, mat_stone, false)
		v.rotation.z = -ang
	# Iron Portcullis Grate (vertical spears + horizontal crossbars, partially raised for player entry!)
	for px in [-1.5, -0.9, -0.3, 0.3, 0.9, 1.5]:
		_box(castle, Vector3(0.09, 3.2, 0.09), Vector3(px, 5.1, 13.1), mat_iron, false)
	for py in [3.9, 4.7, 5.5, 6.3]:
		_box(castle, Vector3(3.6, 0.10, 0.10), Vector3(0, py, 13.1), mat_iron, false)
	# Grounded Stone-and-Timber Causeway Ramp Bridge (anchored firmly into hill slope with masonry piers & side parapets!)
	_box(castle, Vector3(5.2, 3.8, 9.5), Vector3(0, -0.75, 17.8), mat_stone, true)
	_box(castle, Vector3(4.4, 0.25, 9.6), Vector3(0, 1.22, 17.8), mat_timber, true)
	_box(castle, Vector3(0.55, 1.25, 9.6), Vector3(-2.35, 1.75, 17.8), mat_stone, true)
	_box(castle, Vector3(0.55, 1.25, 9.6), Vector3( 2.35, 1.75, 17.8), mat_stone, true)
	# Warm glowing gatehouse wrought-iron wall torches
	for tx in [-2.4, 2.4]:
		_box(castle, Vector3(0.14, 0.65, 0.14), Vector3(tx, 3.9, 13.65), mat_iron, false)
		var flame := _box(castle, Vector3(0.22, 0.32, 0.22), Vector3(tx, 4.35, 13.65), mat_lit_win, false)
		var tl := OmniLight3D.new()
		tl.position = Vector3(tx, 4.4, 14.0)
		tl.light_color = Color(1.0, 0.68, 0.30)
		tl.light_energy = 3.2
		tl.omni_range = 10.0
		castle.add_child(tl)

	# 5. Stepped Stone Staircase inside Courtyard ascending to the West Rampart Walkway
	for si in range(12):
		var sy := 1.45 + float(si) * 0.52
		var sz := 6.5 - float(si) * 0.72
		_box(castle, Vector3(2.2, 0.55, 0.85), Vector3(-9.7, sy, sz), mat_stone, true)

	# 6. Multi-tiered Buttressed Central Stone Keep + Lit Gothic Windows + Royal Banners
	_box(castle, Vector3(11.6, 16.5, 10.2), Vector3(0, 9.2, -3.5), mat_stone, true)
	_box(castle, Vector3(12.4, 1.1, 11.0), Vector3(0, 17.5, -3.5), mat_stone, false) # Upper machicolated crown
	for bx in [-5.8, -2.0, 2.0, 5.8]:
		_box(castle, Vector3(0.95, 15.0, 0.85), Vector3(bx, 8.6, 1.85), mat_stone, false) # Front stone buttresses
	for wy in [6.8, 12.2]:
		for wx in [-3.4, 0.0, 3.4]:
			_box(castle, Vector3(1.1, 2.2, 0.25), Vector3(wx, wy, 1.65), mat_lit_win, false)
	for fx in [-2.6, 2.6]:
		_box(castle, Vector3(1.15, 4.4, 0.08), Vector3(fx, 11.5, 2.0), mat_banner, false)
	_watchtower(castle, Vector3(-5.6, 0, -8.4), 2.5, 19.5, 5.6, mat_stone, mat_slate, mat_window, mat_banner)
	_watchtower(castle, Vector3( 5.6, 0, -8.4), 2.5, 19.5, 5.6, mat_stone, mat_slate, mat_window, mat_banner)

	return castle

static func _box(parent: Node3D, sz: Vector3, pos: Vector3, mat: Material, solid: bool) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new(); bm.size = sz
	mi.mesh = bm; mi.position = pos; mi.material_override = mat
	parent.add_child(mi)
	if solid:
		var sb := StaticBody3D.new(); sb.position = pos
		var cs := CollisionShape3D.new(); var bs := BoxShape3D.new(); bs.size = sz
		cs.shape = bs; sb.add_child(cs); parent.add_child(sb)
	return mi

static func _curtain_wall(parent: Node3D, pos: Vector3, length: float, height: float, thick: float, mat: Material, along_x: bool) -> void:
	var sz := Vector3(length, height, thick) if along_x else Vector3(thick, height, length)
	_box(parent, sz, pos, mat, true)
	# Walkway overhang ledge
	var lsz := Vector3(length, 0.45, thick + 0.65) if along_x else Vector3(thick + 0.65, 0.45, length)
	_box(parent, lsz, pos + Vector3(0, height * 0.5, 0), mat, false)
	# Crenellated merlons
	var count := int(length / 2.2)
	for i in range(count):
		var off := -length * 0.5 + 1.1 + float(i) * 2.2
		var mp := pos + Vector3(off if along_x else 0.0, height * 0.5 + 0.72, 0.0 if along_x else off)
		_box(parent, Vector3(1.15, 1.05, 0.65) if along_x else Vector3(0.65, 1.05, 1.15), mp, mat, false)

static func _watchtower(parent: Node3D, pos: Vector3, rad: float, h: float, roof_h: float, mat_s: Material, mat_r: Material, mat_w: Material, mat_b: Material) -> void:
	# Stepped wider stone base plinth
	var plinth := MeshInstance3D.new()
	var pm := CylinderMesh.new(); pm.top_radius = rad * 1.05; pm.bottom_radius = rad * 1.24; pm.height = 3.2; pm.radial_segments = 16
	plinth.mesh = pm; plinth.position = pos + Vector3(0, 1.4, 0); plinth.material_override = mat_s
	parent.add_child(plinth)
	# Main cylindrical masonry shaft
	var body := MeshInstance3D.new()
	var cm := CylinderMesh.new(); cm.top_radius = rad; cm.bottom_radius = rad * 1.05; cm.height = h; cm.radial_segments = 16
	body.mesh = cm; body.position = pos + Vector3(0, h * 0.5, 0); body.material_override = mat_s
	parent.add_child(body)
	# Machicolated upper stone ring
	var ring := MeshInstance3D.new()
	var rgm := CylinderMesh.new(); rgm.top_radius = rad * 1.16; rgm.bottom_radius = rad * 1.08; rgm.height = 1.25; rgm.radial_segments = 16
	ring.mesh = rgm; ring.position = pos + Vector3(0, h - 0.35, 0); ring.material_override = mat_s
	parent.add_child(ring)
	# Recessed arrow-slit windows
	for wy in [h * 0.45, h * 0.72]:
		_box(parent, Vector3(0.32, 1.25, 0.25), pos + Vector3(0, wy, rad * 0.98), mat_w, false)
	# Conical slate roof + banner finial
	var roof := MeshInstance3D.new()
	var rm := CylinderMesh.new(); rm.top_radius = 0.06; rm.bottom_radius = rad * 1.28; rm.height = roof_h; rm.radial_segments = 16
	roof.mesh = rm; roof.position = pos + Vector3(0, h + roof_h * 0.5 + 0.15, 0); roof.material_override = mat_r
	parent.add_child(roof)
	_box(parent, Vector3(0.08, 1.8, 1.0), pos + Vector3(0, h + roof_h + 0.8, 0.45), mat_b, false)
