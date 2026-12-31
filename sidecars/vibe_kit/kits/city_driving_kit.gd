class_name VibeCityDrivingKit
extends RefCounted

# Golden-Hour Coastal City & Driving Starter Kit (Vibe 0.1.5)
# Builds a sunlit coastal boulevard, sidewalks, modern glass/concrete skyline towers,
# Forgen E5 streetlights & coconut palms, ocean bay, and drivable Forgen sports car.

static func build_boulevard(parent: Node3D, mat_road: Material, mat_concrete: Material, palm_glb: String, lamp_glb: String) -> void:
	# Multi-lane asphalt highway (220m long x 16m wide)
	var road := MeshInstance3D.new()
	var rm := BoxMesh.new(); rm.size = Vector3(16.0, 0.3, 220.0)
	road.mesh = rm; road.position = Vector3(0, -0.15, -60.0); road.material_override = mat_road
	parent.add_child(road)

	# Dashed yellow center lane & crisp white edge stripes
	var mat_yel := StandardMaterial3D.new(); mat_yel.albedo_color = Color(0.96, 0.78, 0.18); mat_yel.roughness = 0.6
	var mat_wht := StandardMaterial3D.new(); mat_wht.albedo_color = Color(0.94, 0.94, 0.94); mat_wht.roughness = 0.6
	for z in range(-150, 45, 8):
		var dash := MeshInstance3D.new()
		var dm := BoxMesh.new(); dm.size = Vector3(0.24, 0.03, 3.6)
		dash.mesh = dm; dash.position = Vector3(0, 0.02, float(z)); dash.material_override = mat_yel
		parent.add_child(dash)
	for sx in [-7.3, 7.3]:
		var stripe := MeshInstance3D.new()
		var sm := BoxMesh.new(); sm.size = Vector3(0.20, 0.03, 220.0)
		stripe.mesh = sm; stripe.position = Vector3(sx, 0.02, -60.0); stripe.material_override = mat_wht
		parent.add_child(stripe)

	# Concrete sidewalks & oceanfront seawall promenade
	for sx in [-12.5, 11.5]:
		var sw := MeshInstance3D.new()
		var swm := BoxMesh.new(); swm.size = Vector3(9.0, 0.55, 220.0)
		sw.mesh = swm; sw.position = Vector3(sx, 0.0, -60.0); sw.material_override = mat_concrete
		parent.add_child(sw)

	# Architectural glass-and-concrete skyline towers on the West side (x < -19)
	var mat_glass := StandardMaterial3D.new()
	mat_glass.albedo_color = Color(0.18, 0.28, 0.40)
	mat_glass.metallic = 0.78
	mat_glass.roughness = 0.12
	var mat_warm_win := StandardMaterial3D.new()
	mat_warm_win.albedo_color = Color(1.0, 0.76, 0.42)
	mat_warm_win.emission_enabled = true
	mat_warm_win.emission = Color(1.0, 0.68, 0.30)
	mat_warm_win.emission_energy_multiplier = 1.6

	var rng := RandomNumberGenerator.new(); rng.seed = 909
	for i in range(11):
		var bz := 18.0 - float(i) * 16.0
		var bw := rng.randf_range(9.0, 13.5)
		var bd := rng.randf_range(10.0, 13.5)
		var bh := rng.randf_range(18.0, 46.0)
		var bx := -18.5 - bw * 0.5
		var b := MeshInstance3D.new()
		var bm := BoxMesh.new(); bm.size = Vector3(bw, bh, bd)
		b.mesh = bm; b.position = Vector3(bx, bh * 0.5, bz)
		b.material_override = mat_glass if (i % 2 == 0) else mat_concrete
		parent.add_child(b)
		# Golden-hour illuminated window bands
		for fy in range(4, int(bh) - 2, 5):
			var wb := MeshInstance3D.new()
			var wbm := BoxMesh.new(); wbm.size = Vector3(0.15, 1.4, bd * 0.78)
			wb.mesh = wbm; wb.position = Vector3(bx + bw * 0.5 + 0.05, float(fy), bz)
			wb.material_override = mat_warm_win
			parent.add_child(wb)

	# Real Forgen E5 coconut palms & street lamps lining BOTH sides of the boulevard!
	var glb_cls = load("res://vibe_kit/vibe_glb.gd")
	for z in range(-110, 26, 16):
		if not palm_glb.is_empty():
			for px in [-10.0, 10.2]:
				var p: Node3D = glb_cls.load_glb(palm_glb)
				if p:
					p.position = Vector3(px, 0.25, float(z))
					p.rotation.y = rng.randf_range(0.0, TAU)
					parent.add_child(p)
		if not lamp_glb.is_empty():
			var l: Node3D = glb_cls.load_glb(lamp_glb)
			if l:
				l.position = Vector3(-8.5, 0.25, float(z) + 8.0)
				parent.add_child(l)
