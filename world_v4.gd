extends "res://city.gd"
## NEON CITY 2099 v4 world: the terrain is authored in Blender as ONE
## piece (blender/build_terrain_v4.py -> assets/terrain/terrain_v4.glb:
## ground plates, NE terraces, canal, road ribbons with sidewalks,
## plaza, bridges, skyway) and the buildings/props are assembled HERE
## in Godot from the layout data (layout_v4.gd, generated from the
## same script). Exposes the contract main.gd / minimap.gd use
## (build, poi_kiosks/terminals/pickups, sidewalk_blocks) plus
## traffic_loops, deck_loop, race_points, road_lines, map_extent.
## Inherits city.gd's material/kit/sign machinery.

var traffic_loops: Array = []   # Array of Array[Vector3] (street tours)
var deck_loop: Array = []       # Array[Vector3] skyway two-way tour
var race_points: Array[Vector3] = []
var road_lines: Array = []      # Array of [Vector3, Vector3] for the map
var map_extent: float = 240.0
var plot_count: int = 0
var terrain_ok: bool = false
var _mega_screen_mat: StandardMaterial3D = null
var _beacon_mat: StandardMaterial3D = null
var _beacon_t: float = 0.0

var _layout: Dictionary = {}
# v4 optimization: roof caps + neon cornice strips are collected as
# transforms and emitted as TWO MultiMeshes (was ~5 MeshInstances
# per tower, ~800 nodes city-wide).
var _cap_xforms: Array[Transform3D] = []
var _strip_xforms: Array[Transform3D] = []
var _strip_colors: Array[Color] = []

func build(font: Font) -> void:
	_rng.seed = 4242
	_font = font
	_make_materials()
	_mat_pool.albedo_color = Color(0.35, 0.6, 0.85, 0.15)
	_make_bld_materials()
	_layout = LayoutV4.DATA
	_build_terrain()
	_build_plots()
	_build_heroes()
	_build_heroes_v55()
	_build_roof_multimeshes()
	_build_pois()
	_build_holo()
	_tone_holo()
	_build_skyline_v4()
	_build_sky()
	_build_boundary_v4()
	_compute_routes()
	_build_atmosphere()
	_build_plinth_v4()
	_build_plaza_marks()
	_build_air_traffic()
	_build_roadworks_v53()
	_build_shops()
	_build_casino()
	_build_footbridge()
	_build_beacons_v56()
	_build_greebles_v59()
	_build_skyline_v59()
	_build_ground_v59()

## Dawn sky override: at 3:52 AM there are no visible stars — the
## pale light-polluted sky swallows them. Keep only a faint moon.
func _build_sky() -> void:
	var moon_pos := Vector3(-430, 305, -690)
	var disc_mat := StandardMaterial3D.new()
	disc_mat.albedo_texture = _glow_tex
	disc_mat.albedo_color = Color(0.9, 1.0, 1.15, 0.55)
	disc_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	disc_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	disc_mat.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
	disc_mat.disable_fog = true
	var disc := MeshInstance3D.new()
	var dq := QuadMesh.new()
	dq.size = Vector2(70, 70)
	disc.mesh = dq
	disc.material_override = disc_mat
	disc.position = moon_pos
	add_child(disc)

# --- terrain ---------------------------------------------------------

var _terrain_mat_cache: Dictionary = {}

func _ground_tex(prefix: String, suffix: String) -> Texture2D:
	return TextureLoader.load_tex(
		"res://assets/textures/%s_%s.jpg" % [prefix, suffix],
		"res://assets/texture_data/%s_%s.tres" % [prefix, suffix])

## Full PBR ground material from an ambientCG set: every map the
## set ships is connected — albedo, normal, roughness, AO (when
## the set includes one) and displacement as parallax heightmap.
## World-space triplanar mapping (the terrain mesh has no usable
## UVs), tinted into the dawn grade.
func _pbr_ground(prefix: String, scale: Vector3, tint: Color,
		normal_scale: float, height_scale: float, has_ao: bool,
		rough_mult: float = 1.0) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	m.albedo_texture = _ground_tex(prefix, "color")
	m.albedo_color = tint
	m.texture_repeat = true
	m.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
	m.uv1_triplanar = true
	m.uv1_scale = scale
	m.normal_enabled = true
	m.normal_texture = _ground_tex(prefix, "normal")
	m.normal_scale = normal_scale
	m.roughness = rough_mult
	m.roughness_texture = _ground_tex(prefix, "rough")
	if has_ao:
		m.ao_enabled = true
		m.ao_texture = _ground_tex(prefix, "ao")
		m.ao_light_affect = 0.55
	m.heightmap_enabled = true
	m.heightmap_texture = _ground_tex(prefix, "disp")
	m.heightmap_scale = height_scale
	return m

func _terrain_mat(name: String) -> StandardMaterial3D:
	if _terrain_mat_cache.has(name):
		return _terrain_mat_cache[name]
	var m := StandardMaterial3D.new()
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	match name:
		"GroundMat":
			# Worn city floor: cracked asphalt (ambientCG Asphalt008).
			m = _pbr_ground("cracked", Vector3.ONE / 5.0, Color(0.52, 0.50, 0.44), 1.0, 1.0, true, 0.92)
		"ApronMat":
			m.albedo_color = Color(0.04, 0.04, 0.07)
			m.roughness = 1.0
		"RoadMat":
			# ambientCG Asphalt006, 4 m tiles. v5.5: rough_mult 0.55 —
			# rain-wet asphalt so the moon/lamp speculars streak.
			m = _pbr_ground("asphalt", Vector3.ONE * 0.25, Color(0.55, 0.53, 0.48), 0.9, 0.7, true, 0.55)
		"SideMat":
			# ambientCG Concrete034 (2:1 set, 5 m tiles).
			m = _pbr_ground("concrete", Vector3(0.2, 0.4, 0.4), Color(0.60, 0.59, 0.55), 0.7, 0.5, false)
		"PlazaMat":
			m = _pbr_ground("concrete", Vector3(1.0 / 6.0, 1.0 / 3.0, 1.0 / 3.0), Color(0.55, 0.54, 0.50), 0.7, 0.5, false)
		"WaterMat":
			m.albedo_color = Color(0.04, 0.22, 0.38)
			m.roughness = 0.18
			m.metallic = 0.65
			m.emission_enabled = true
			m.emission = Color(0.05, 0.3, 0.45)
			m.emission_energy_multiplier = 0.35
		"WallMat":
			m = _pbr_ground("concrete", Vector3(0.25, 0.5, 0.5), Color(0.55, 0.54, 0.50), 0.8, 0.6, false)
		"BankMat":
			m = _pbr_ground("cracked", Vector3.ONE / 3.5, Color(0.50, 0.49, 0.45), 1.25, 1.2, true)
		"DeckMat":
			m = _pbr_ground("asphalt", Vector3.ONE * 0.25, Color(0.46, 0.45, 0.42), 0.9, 0.7, true, 0.6)
		"LineMat":
			# v5.7: road paint, not a light beam — the old unshaded
			# near-white read as laser lines on device photos. Shaded
			# now, with a whisper of emission for the retroreflective
			# read real paint has at night.
			m.albedo_color = Color(0.62, 0.65, 0.70)
			m.roughness = 0.5
			m.emission_enabled = true
			m.emission = Color(0.45, 0.48, 0.53)
			m.emission_energy_multiplier = 0.35
		_:
			m.albedo_color = Color(0.15, 0.15, 0.18)
	_terrain_mat_cache[name] = m
	return m

func _apply_terrain_mats(n: Node) -> void:
	if n is MeshInstance3D:
		var mi := n as MeshInstance3D
		if mi.name == "PlazaDisc":
			# The holo plinth shipped with LineMat (pale) and read
			# as a white ellipse on device; a flat-black override
			# then read as a hole. Give it the plaza's own
			# concrete PBR (v4.3) — the cyan ring dressing is
			# added in _build_plinth_v4.
			mi.material_override = _terrain_mat("PlazaMat")
		elif mi.mesh != null:
			for i in range(mi.mesh.get_surface_count()):
				var sm: Material = mi.mesh.surface_get_material(i)
				if sm != null:
					mi.set_surface_override_material(i, _terrain_mat(sm.resource_name))
	for c in n.get_children():
		_apply_terrain_mats(c)

func _build_terrain() -> void:
	var inst: Node3D = ModelLoader.load_model(
		"res://assets/terrain/terrain_v4.glb",
		"res://assets/terrain_data/terrain_v4.tres")
	if inst == null:
		push_error("world_v4: terrain model failed to load")
		return
	_apply_terrain_mats(inst)
	add_child(inst)
	terrain_ok = true
	_build_collision()

## Collision is a heightfield sampled from the design functions, NOT
## the visual mesh: the authored terrain stacks coincident thin
## sheets (road ribbon + dashes + sidewalk + bank, all within ~15 cm)
## and CharacterBodies tunnel into the sandwich and wedge under a
## sheet (v24 climb debug). One sampled surface + solid boxes for
## the deck / bridges / pillars is robust everywhere.
func _build_collision() -> void:
	var body := StaticBody3D.new()
	body.name = "TerrainBody"
	add_child(body)
	var step: float = 4.0
	var ext: float = 244.0
	var n: int = int(ext * 2.0 / step) + 1
	var faces := PackedVector3Array()
	var grid: Array = []
	for j in range(n):
		var row: Array = []
		for i in range(n):
			var x: float = -ext + float(i) * step
			var z: float = -ext + float(j) * step
			row.append(Vector3(x, _terrain_height(x, z), z))
		grid.append(row)
	for j in range(n - 1):
		for i in range(n - 1):
			var cx: float = -ext + float(i) * step
			var cz: float = -ext + float(j) * step
			# The terrace quadrant is rebuilt finer below.
			if cx >= 44.0 and cx + step <= 244.0 and cz >= -244.0 \
					and cz + step <= -52.0:
				continue
			var a: Vector3 = grid[j][i]
			var b: Vector3 = grid[j][i + 1]
			var c: Vector3 = grid[j + 1][i + 1]
			var d2: Vector3 = grid[j + 1][i]
			_push_face(faces, a, b, c)
			_push_face(faces, a, c, d2)
	# v5.6: the bench risers are too steep for the 4 m grid (a cell
	# spanning the 18 m riser deviates ~1.7 m from the true profile),
	# so the terrace quadrant gets a 2 m patch. Its seam lies
	# entirely on flat height-0 ground, so no cracks open along the
	# boundary (checked by the v45 hole scan + v56 drive tests).
	var fstep: float = 2.0
	var fnx: int = int(200.0 / fstep) + 1
	var fnz: int = int(192.0 / fstep) + 1
	var fgrid: Array = []
	for j in range(fnz):
		var frow: Array = []
		for i in range(fnx):
			var fx: float = 44.0 + float(i) * fstep
			var fz: float = -244.0 + float(j) * fstep
			frow.append(Vector3(fx, _terrain_height(fx, fz), fz))
		fgrid.append(frow)
	for j in range(fnz - 1):
		for i in range(fnx - 1):
			var a: Vector3 = fgrid[j][i]
			var b: Vector3 = fgrid[j][i + 1]
			var c: Vector3 = fgrid[j + 1][i + 1]
			var d2: Vector3 = fgrid[j + 1][i]
			_push_face(faces, a, b, c)
			_push_face(faces, a, c, d2)
	var shape := ConcavePolygonShape3D.new()
	shape.set_faces(faces)
	var cs := CollisionShape3D.new()
	cs.shape = shape
	body.add_child(cs)
	# Skyway deck: one solid box per polyline segment.
	var dp: Array = _layout["deck"]
	for i in range(dp.size() - 1):
		var a := Vector2(float(dp[i][0]), float(dp[i][1]))
		var b := Vector2(float(dp[i + 1][0]), float(dp[i + 1][1]))
		var mid: Vector2 = (a + b) * 0.5
		var seg := CollisionShape3D.new()
		var bs := BoxShape3D.new()
		bs.size = Vector3(a.distance_to(b) + 1.0, 0.75, 11.0)
		seg.shape = bs
		seg.position = Vector3(mid.x, 9.675, mid.y)
		seg.rotation.y = -atan2(b.y - a.y, b.x - a.x)
		body.add_child(seg)
	# Deck pillars (exported from the Blender build).
	for p in _layout["pillars"]:
		var px: float = float(p[0])
		var pz: float = float(p[1])
		var g: float = _terrain_height(px, pz)
		var pil := CollisionShape3D.new()
		var cyl := CylinderShape3D.new()
		cyl.radius = 0.9
		cyl.height = 9.3 - g
		pil.shape = cyl
		pil.position = Vector3(px, g + (9.3 - g) * 0.5, pz)
		body.add_child(pil)

## v5.6 bench terraces: mirrors blender/build_terrain_v4.py
## height_smooth EXACTLY (cross-checked by tests/v56_test.gd against
## dumped samples). A 1 m flat lip + steep 3.5 m riser, except inside
## the climbing roads' corridors, where the legacy 20 m ramp survives
## so cars keep the v5.3-verified climb.
var _corr_roads: Array = []
var _corr_built: bool = false

## v5.7: the corridor set grew — the RING and the east streets also
## cross the terrace edges (the v5.6 benches left 60-degree risers
## across them; traffic ground into the banks and the ring's NE arc
## was undrivable). Built from the layout so builder and runtime
## can never drift apart on WHICH roads are corridors.
func _build_corr_roads() -> void:
	_corr_built = true
	_corr_roads.clear()
	for r in LayoutV4.DATA["roads"]:
		if String(r["name"]) in ["ave_a_ne", "switch", "ring", "e_st", "h1_e"]:
			var pts: Array = []
			for p in r["pts"]:
				pts.append(Vector2(float(p[0]), float(p[1])))
			_corr_roads.append(pts)

func _pt_seg_dist(x: float, z: float, a: Vector2, b: Vector2) -> float:
	var ab: Vector2 = b - a
	var tt: float = 0.0
	var l2: float = ab.length_squared()
	if l2 > 0.0:
		tt = clampf((Vector2(x, z) - a).dot(ab) / l2, 0.0, 1.0)
	return Vector2(x, z).distance_to(a + ab * tt)

func _smooth_f_gd(d: float, w: float) -> float:
	if d <= 0.0:
		return 1.0
	if d >= w:
		return 0.0
	var t: float = 1.0 - d / w
	return t * t * (3.0 - 2.0 * t)

func _bench_f_gd(d: float) -> float:
	if d <= 1.0:
		return 1.0
	if d >= 4.5:
		return 0.0
	var t: float = 1.0 - (d - 1.0) / 3.5
	return t * t * (3.0 - 2.0 * t)

func _corr_dist_gd(x: float, z: float) -> float:
	if not _corr_built:
		_build_corr_roads()
	var best: float = 1e9
	for pts in _corr_roads:
		for i in range(pts.size() - 1):
			best = minf(best, _pt_seg_dist(x, z, pts[i], pts[i + 1]))
	return best

func _height_smooth_gd(x: float, z: float) -> float:
	var bench: float = 0.0
	var smooth: float = 0.0
	for t in [[66.0, -219.0, 219.0, -76.0, 6.0],
			[104.0, -219.0, 219.0, -114.0, 12.0],
			[142.0, -219.0, 219.0, -152.0, 18.0]]:
		var dx: float = maxf(maxf(t[0] - x, 0.0), x - t[2])
		var dz: float = maxf(maxf(t[1] - z, 0.0), z - t[3])
		var d: float = Vector2(dx, dz).length()
		bench = maxf(bench, t[4] * _bench_f_gd(d))
		smooth = maxf(smooth, t[4] * _smooth_f_gd(d, 20.0))
	var cd: float = _corr_dist_gd(x, z)
	if cd <= 11.0:
		return smooth
	if cd >= 18.0:
		return bench
	var c: float = (cd - 11.0) / 7.0
	c = c * c * (3.0 - 2.0 * c)
	return bench * c + smooth * (1.0 - c)

func _canal_dist(x: float, z: float) -> float:
	var pts: Array = _layout["canal"]
	var best: float = 1e9
	for i in range(pts.size() - 1):
		var a := Vector2(float(pts[i][0]), float(pts[i][1]))
		var b := Vector2(float(pts[i + 1][0]), float(pts[i + 1][1]))
		var ab: Vector2 = b - a
		var tt: float = clampf((Vector2(x, z) - a).dot(ab) / ab.length_squared(), 0.0, 1.0)
		best = minf(best, Vector2(x, z).distance_to(a + ab * tt))
	return best

func _terrain_height(x: float, z: float) -> float:
	var h: float = _height_smooth_gd(x, z)
	if absf(x) <= 34.0 and absf(z) <= 34.0:
		h = maxf(h, 0.06)
	var dc: float = _canal_dist(x, z)
	if dc < 13.5:
		var t: float = clampf((dc - 8.5) / 5.0, 0.0, 1.0)
		var ch: float = lerpf(-2.7, h, t * t * (3.0 - 2.0 * t))
		h = minf(h, ch)
	# Bridges carry the road over the canal at deck height 0.16.
	for bx in [-146.0, 0.0, 121.0]:
		if absf(x - bx) < 5.5 and z > 160.0 and z < 199.0:
			h = maxf(h, 0.16)
	return h

## Append one collision triangle. Godot physics treats a triangle
## as front-facing when it winds CLOCKWISE seen from its outward
## side — i.e. the right-hand-rule normal (b-a)x(c-a) must point
## INWARD (down, for terrain tops). Faces wound the other way are
## ghosts: rays and bodies pass through them (proven by minimal
## repro, tests/v24_miniprobe.gd). So flip shallow faces until
## their RH normal points down.
func _push_face(faces: PackedVector3Array, a: Vector3, b: Vector3, c: Vector3) -> void:
	var n: Vector3 = (b - a).cross(c - a)
	if n.y > 0.0 and absf(n.y) > 0.5 * n.length():
		faces.append(a)
		faces.append(c)
		faces.append(b)
	else:
		faces.append(a)
		faces.append(b)
		faces.append(c)

func _ground_y(x: float, z: float) -> float:
	if x >= 142.0 and z <= -152.0:
		return 18.0
	if x >= 104.0 and z <= -114.0:
		return 12.0
	if x >= 66.0 and z <= -76.0:
		return 6.0
	if absf(x) <= 34.0 and absf(z) <= 34.0:
		return 0.06
	return 0.0

# --- Phase 2: Blender-modelled buildings ------------------------------

var _bld_mats: Dictionary = {}
var far_lod_count: int = 0
var model_building_count: int = 0
var skf_hero_count: int = 0

func _make_bld_materials() -> void:
	# Window facades: UVs are in metres and the texture repeats, so
	# windows keep a constant real size. v5.9: the facades are now
	# SHADED with a painted normal map (1024 px tiles) — they used
	# to be unshaded ("the texture IS the lighting"), which read as
	# flat printed paper once the rest of the city got PBR ground
	# and real shadows. Real moon shading + frame/recess relief +
	# shadow receiving gives the mass its depth; the S/B variants
	# keep a mild tint on top of the real shading for variety.
	for pair in [["BldEntA", "win_ent_a"], ["BldEntB", "win_ent_b"],
			["BldKitA", "win_kit_a"], ["BldKitB", "win_kit_b"],
			["BldMilA", "win_mil_a"], ["BldMilB", "win_mil_b"]]:
		var m := StandardMaterial3D.new()
		m.albedo_texture = TextureLoader.load_tex(
			"res://assets/textures/" + pair[1] + ".jpg",
			"res://assets/texture_data/" + pair[1] + ".tres")
		m.normal_enabled = true
		m.normal_texture = TextureLoader.load_tex(
			"res://assets/textures/" + pair[1] + "_n.jpg",
			"res://assets/texture_data/" + pair[1] + "_n.tres")
		m.normal_scale = 1.1
		m.roughness = 0.62
		# The v5.5 grade was exposed for unshaded facades; under
		# real lighting the same albedo lands ~30% darker, so the
		# material itself carries the compensation (environment
		# lighting stays exactly as locked in v5.5).
		m.albedo_color = Color(1.30, 1.30, 1.36)
		m.texture_repeat = true  # Godot 4.6: bool (repeat sampling)
		m.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
		_bld_mats[pair[0]] = m
		# Per-face variants (generator assigns these to side / back
		# faces): same maps, mildly tinted albedo.
		for suffix in ["S", "B"]:
			var vm := StandardMaterial3D.new()
			vm.albedo_texture = m.albedo_texture
			vm.normal_enabled = true
			vm.normal_texture = m.normal_texture
			vm.normal_scale = 1.1
			vm.roughness = 0.62
			vm.texture_repeat = true
			vm.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
			vm.albedo_color = Color(1.14, 1.14, 1.20) if suffix == "S" else Color(0.91, 0.91, 0.99)
			_bld_mats[pair[0] + suffix] = vm
	var glass := StandardMaterial3D.new()
	glass.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	glass.albedo_color = Color(0.13, 0.20, 0.25)
	_bld_mats["BldGlass"] = glass
	# v5: lit shopfront glass — interiors glow warm, so the ground
	# floor reads as open businesses, not black voids (portrait
	# PDCA, v49_c).
	var glass_lit := StandardMaterial3D.new()
	glass_lit.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	glass_lit.albedo_color = Color(0.44, 0.34, 0.20)
	_bld_mats["BldGlassLit"] = glass_lit
	_bld_mats["BldDark"] = _mat_dark_metal
	_bld_mats["BldRoof"] = _mat_roof
	var conc := StandardMaterial3D.new()
	conc.albedo_color = Color(0.34, 0.35, 0.38)
	conc.roughness = 0.95
	_bld_mats["BldConc"] = conc
	var plas := StandardMaterial3D.new()
	plas.albedo_color = Color(0.05, 0.55, 0.59)
	plas.roughness = 0.5
	_bld_mats["BldPlas"] = plas
	var plas2 := StandardMaterial3D.new()
	plas2.albedo_color = Color(0.72, 0.38, 0.47)
	plas2.roughness = 0.5
	_bld_mats["BldPlas2"] = plas2
	var yel := StandardMaterial3D.new()
	yel.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	yel.albedo_color = Color(0.99, 0.93, 0.04)
	_bld_mats["BldYel"] = yel
	for pair in [["SignC", Color(0.1, 0.95, 1.0)], ["SignP", Color(1.0, 0.25, 0.65)],
			["SignY", Color(0.99, 0.93, 0.04)], ["SignW", Color(0.92, 0.96, 1.0)]]:
		var sm := StandardMaterial3D.new()
		sm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		sm.albedo_color = pair[1]
		_bld_mats[pair[0]] = sm

func _apply_bld_mats(n: Node) -> void:
	if n is MeshInstance3D:
		var mi := n as MeshInstance3D
		if mi.mesh != null:
			for i in range(mi.mesh.get_surface_count()):
				var m: Material = mi.mesh.surface_get_material(i)
				if m != null and _bld_mats.has(m.resource_name):
					mi.set_surface_override_material(i, _bld_mats[m.resource_name])
	for c in n.get_children():
		_apply_bld_mats(c)

func _set_vis(n: Node, begin: float, end: float) -> void:
	if n is GeometryInstance3D:
		var gi := n as GeometryInstance3D
		gi.visibility_range_begin = begin
		gi.visibility_range_end = end
	for c in n.get_children():
		_set_vis(c, begin, end)

# --- buildings on layout plots ---------------------------------------

func _build_plots() -> void:
	var claims := _skf_claims_v55()
	for p in _layout["plots"]:
		var plot: Dictionary = p
		if CasinoExterior.occupies_plot(plot):
			continue
		var center := Vector3(float(plot["x"]), float(plot["y"]), float(plot["z"]))
		# v5.5: plots claimed by a Sketchfab hero building are left
		# empty here; _build_heroes_v55 fills them.
		var claimed := false
		for c in claims:
			var cv := c as Vector4
			if absf(center.x - cv.x) < cv.z and absf(center.z - cv.y) < cv.w:
				claimed = true
				break
		if claimed:
			continue
		_place_building_v4(plot, center)
		plot_count += 1

# v5.5 hero claims: (x, z, half_w, half_d) of ground reserved for
# the Sketchfab landmark buildings.
func _skf_claims_v55() -> Array:
	return [
		Vector4(-52.0, -140.0, 18.0, 18.0),
		Vector4(146.0, -24.0, 21.0, 21.0),
		Vector4(-84.0, 152.0, 24.0, 15.0),
		Vector4(-186.0, 104.0, 23.0, 25.0),
		Vector4(58.0, 130.0, 11.0, 9.0),
	]

# v5.5: Sketchfab landmark buildings + street props (all CC-BY,
# credited in the title panel). Models were cleaned in Blender
# (joined, decimated, textures <=512, base at origin, metres).
# dims are the cleaned models' real sizes (w, h, d).
func _build_heroes_v55() -> void:
	var defs: Array = [
		# name, x, z, rot_y, scale, dims, dim_factor
		["sky_t_021", -52.0, -140.0, 0.0, 1.0, Vector3(25.0, 96.5, 24.7), 1.25],
		["revolving_tower", 146.0, -24.0, 0.4, 0.62, Vector3(49.0, 120.0, 49.5), 0.40],
		["bg_apartment", -84.0, 152.0, 0.0, 1.0, Vector3(36.3, 31.0, 18.7), 2.6],
		["iqinso_hotel", -186.0, 104.0, 0.3, 1.0, Vector3(33.3, 22.0, 33.5), 1.5],
		["milk_peach", 58.0, 130.0, 0.0, 1.15, Vector3(10.2, 11.0, 6.1), 1.5],
	]
	for d in defs:
		var inst: Node3D = ModelLoader.load_model(
			"res://assets/skf/" + String(d[0]) + ".glb",
			"res://assets/skf_data/" + String(d[0]) + ".tres")
		if inst == null:
			continue
		var sc: float = float(d[4])
		var dims := d[5] as Vector3
		inst.position = Vector3(float(d[1]), _terrain_height(float(d[1]), float(d[2])), float(d[2]))
		inst.rotation.y = float(d[3])
		inst.scale = Vector3.ONE * sc
		inst.name = "Skf_" + String(d[0])
		add_child(inst)
		if absf(float(d[6]) - 1.0) > 0.01:
			_dim_model_v55(inst, float(d[6]))
		_add_collider(inst, dims, Vector3(0, dims.y * 0.5, 0))
		_buildings.append({"center": inst.position,
			"fp": Vector2(dims.x * sc, dims.z * sc),
			"height": dims.y * sc, "rot": float(d[3])})
		skf_hero_count += 1
	# Street props: noodle vending booth + vending machine on the
	# market street, one more vending machine by the pharmacy.
	_place_prop_v55("noodle_vending", Vector3(-16.0, 0.0, 133.5), 0.5,
		Vector3(2.0, 2.0, 3.7), 1.0, Color.WHITE)
	_place_prop_v55("vending", Vector3(44.0, 0.0, 133.0), -0.3,
		Vector3(1.6, 1.9, 1.6), 1.0, Color(0.45, 0.55, 0.7))
	_place_prop_v55("vending", Vector3(38.5, 0.0, 10.5), 2.8,
		Vector3(1.6, 1.9, 1.6), 1.0, Color(0.7, 0.4, 0.45))

func _place_prop_v55(pname: String, pos: Vector3, rot_y: float,
		dims: Vector3, sc: float, tint: Color) -> void:
	var inst: Node3D = ModelLoader.load_model(
		"res://assets/skf/" + pname + ".glb",
		"res://assets/skf_data/" + pname + ".tres")
	if inst == null:
		return
	inst.position = Vector3(pos.x, _terrain_height(pos.x, pos.z), pos.z)
	inst.rotation.y = rot_y
	inst.scale = Vector3.ONE * sc
	inst.name = "SkfProp_" + pname
	add_child(inst)
	if tint != Color.WHITE:
		_paint_model_v55(inst, tint)
	_add_collider(inst, dims, Vector3(0, dims.y * 0.5, 0))
	skf_hero_count += 1

# Multiply every surface's albedo by f (keeps textures, darkens the
# whole model — used for the white revolving tower sculpture).
func _dim_model_v55(node: Node, f: float) -> void:
	if node is MeshInstance3D:
		var mi := node as MeshInstance3D
		if mi.mesh != null:
			for i in range(mi.mesh.get_surface_count()):
				var m: Material = mi.mesh.surface_get_material(i)
				if m is StandardMaterial3D:
					var dup := (m as StandardMaterial3D).duplicate() as StandardMaterial3D
					var c: Color = dup.albedo_color
					dup.albedo_color = Color(c.r * f, c.g * f, c.b * f, c.a)
					mi.set_surface_override_material(i, dup)
	for c in node.get_children():
		_dim_model_v55(c, f)

# Replace every surface with a flat material of one colour (the
# vending model ships untextured; a flat colour reads better).
func _paint_model_v55(node: Node, tint: Color) -> void:
	if node is MeshInstance3D:
		var mi := node as MeshInstance3D
		var pm := StandardMaterial3D.new()
		pm.albedo_color = tint
		pm.roughness = 0.6
		pm.metallic = 0.3
		mi.material_override = pm
	for c in node.get_children():
		_paint_model_v55(c, tint)

func _place_building_v4(plot: Dictionary, center: Vector3) -> void:
	var style: String = String(plot["style"])
	var target_h: float = float(plot["h"])
	# Pick the archetype whose authored height is closest (log
	# scale); much-taller-than-plot models are penalised so a low
	# plot never grows a tower. The a/b pick is a stable hash of
	# the plot position, so the city is identical every run.
	var best_score: float = 1.0e9
	var tie: Array[String] = []
	for key in BldManifest.DATA.keys():
		var e: Dictionary = BldManifest.DATA[key]
		if String(e["style"]) != style:
			continue
		var fh: float = float(e["h"])
		var score: float = absf(log(target_h / fh))
		if fh > target_h * 1.25:
			score += 2.0
		if score < best_score - 0.001:
			best_score = score
			tie = [String(key)]
		elif absf(score - best_score) <= 0.001:
			tie.append(String(key))
	if tie.is_empty():
		_add_tower_v4(plot, center)
		return
	var hv: int = int(absf(center.x * 131.0 + center.z * 17.0)) % tie.size()
	var bname: String = tie[hv]
	var entry: Dictionary = BldManifest.DATA[bname]
	var inst: Node3D = ModelLoader.load_model(
		"res://assets/bld/" + bname + ".glb",
		"res://assets/bld_data/" + bname + ".tres")
	if inst == null:
		_add_tower_v4(plot, center)
		return
	_apply_bld_mats(inst)
	var fw: float = float(entry["w"])
	var fd: float = float(entry["d"])
	var fh2: float = float(entry["h"])
	var sx: float = float(plot["w"]) / fw
	var sz: float = float(plot["d"]) / fd
	var sy: float = clampf(target_h / fh2, 0.9, 1.15)
	inst.position = center
	inst.rotation.y = float(plot["rot"])
	inst.scale = Vector3(sx, sy, sz)
	inst.name = bname
	add_child(inst)
	if bool(entry["far"]):
		_set_vis(inst, 0.0, 125.0)  # v5: richer near models; swap a bit sooner (fog hides it)
		var finst: Node3D = ModelLoader.load_model(
			"res://assets/bld/" + bname + "_far.glb",
			"res://assets/bld_data/" + bname + "_far.tres")
		if finst != null:
			_apply_bld_mats(finst)
			finst.position = center
			finst.rotation.y = float(plot["rot"])
			finst.scale = Vector3(sx, sy, sz)
			finst.name = bname + "_far"
			add_child(finst)
			_set_vis(finst, 120.0, 0.0)
			far_lod_count += 1
	# Local-space collider: the parent instance carries the scale.
	_add_collider(inst, Vector3(fw, fh2, fd), Vector3(0, fh2 * 0.5, 0))
	_buildings.append({"center": center, "fp": Vector2(float(plot["w"]), float(plot["d"])),
		"height": fh2 * sy, "rot": float(plot["rot"])})
	kit_building_count += 1
	model_building_count += 1
	# Register a wet-street reflection spot at the front face.
	var dir2 := Vector2(sin(float(plot["rot"])), cos(float(plot["rot"])))
	_sign_spots_v4.append({
		"pos": center + Vector3(dir2.x, 0, dir2.y) * (fd * sz * 0.5),
		"dir": dir2, "color": _district_neon_color(center, _rng)})

func _add_tower_v4(plot: Dictionary, center: Vector3) -> void:
	var w: float = float(plot["w"])
	var d: float = float(plot["d"])
	var height: float = float(plot["h"])
	var root := Node3D.new()
	root.position = center
	root.rotation.y = float(plot["rot"])
	root.name = "TowerV4"
	add_child(root)
	var wm: StandardMaterial3D = (_window_mats[_rng.randi() % _window_mats.size()] as StandardMaterial3D).duplicate() as StandardMaterial3D
	var bright: float = _rng.randf_range(0.72, 1.12)
	wm.albedo_color = Color(bright * _rng.randf_range(0.9, 1.06), bright, bright * _rng.randf_range(0.9, 1.1))
	var neon: Material = _district_neon_mat(center)
	var trim: Material = neon if _rng.randf() < 0.35 else _mat_dark_metal
	var photo: bool = not _photo_mats.is_empty() and height >= 19.0 and w <= 31.0 and d <= 31.0 and _rng.randf() < 0.42
	if photo:
		photo_building_count += 1
		var pm: Material = _photo_mats[_rng.randi() % _photo_mats.size()]
		var segs: int = int(ceil(height / 13.0))
		var seg_h: float = height / float(segs)
		for s in range(segs):
			var seg: MeshInstance3D = _box(root, Vector3(w, seg_h, d), Vector3(0, seg_h * (float(s) + 0.5), 0), pm)
			if s % 2 == 1:
				seg.rotation.y = PI
		_box(root, Vector3(w - 0.04, height, d - 0.04), Vector3(0, height * 0.5, 0), _mat_dark_metal, true)
	else:
		_box(root, Vector3(w, height, d), Vector3(0, height * 0.5, 0), wm, true)
	# Ground-floor storefront band on the +Z face (v3 discipline:
	# the street level is always lit, the mass above stays dark).
	_box(root, Vector3(w * 0.92, 3.1, 0.18), Vector3(0, 1.55, d * 0.5 + 0.06), _mat_dark_metal)
	_box(root, Vector3(w * 0.8, 2.2, 0.14), Vector3(0, 1.45, d * 0.5 + 0.16), neon)
	_roof_finish_local(root, Vector2(w, d), height, trim)
	if not photo and height > 34.0:
		var h2: float = height * _rng.randf_range(0.22, 0.4)
		var fp2 := Vector2(w, d) * _rng.randf_range(0.55, 0.72)
		_box(root, Vector3(fp2.x, h2, fp2.y), Vector3(0, height + h2 * 0.5, 0), wm, true)
		_roof_finish_local(root, fp2, height + h2, trim)
	# Detail nodes (antennas, billboards, wall signs, labels) get a
	# visibility range: past 170 m they are unreadable at night but
	# each still costs a draw call in long avenue/flight views.
	if height > 38.0:
		var ant := MeshInstance3D.new()
		var cyl := CylinderMesh.new()
		cyl.top_radius = 0.06
		cyl.bottom_radius = 0.14
		cyl.height = _rng.randf_range(3.5, 6.5)
		ant.mesh = cyl
		ant.position = Vector3(0, height + cyl.height * 0.5, 0)
		ant.material_override = _mat_dark_metal
		ant.visibility_range_end = 170.0
		root.add_child(ant)
		var bec := MeshInstance3D.new()
		var sph := SphereMesh.new()
		sph.radius = 0.3
		sph.height = 0.6
		bec.mesh = sph
		bec.position = Vector3(0, height + cyl.height + 0.3, 0)
		bec.material_override = _mat_beacon
		bec.visibility_range_end = 170.0
		root.add_child(bec)
	if height > 36.0 and _rng.randf() < 0.5:
		var bw: float = _rng.randf_range(9.0, 13.0)
		var bh: float = bw * 1.9
		var plane := MeshInstance3D.new()
		var qm := QuadMesh.new()
		qm.size = Vector2(bw, bh)
		plane.mesh = qm
		plane.position = Vector3(0, height * 0.58, d * 0.5 + 0.18)
		plane.material_override = _billboard_mats[billboard_count % _billboard_mats.size()]
		plane.visibility_range_end = 170.0
		root.add_child(plane)
		billboard_count += 1
		if _font != null:
			var blab := Label3D.new()
			blab.text = BILLBOARD_BRANDS[billboard_count % BILLBOARD_BRANDS.size()]
			blab.font = _font
			blab.font_size = 144
			blab.pixel_size = 0.016
			blab.modulate = Color(1, 1, 1)
			blab.outline_size = 10
			blab.position = Vector3(0, height * 0.58 + bh * 0.3, d * 0.5 + 0.33)
			blab.visibility_range_end = 170.0
			root.add_child(blab)
	if _rng.randf() < 0.35:
		var ssize := Vector3(1.6, _rng.randf_range(3.0, 5.5), 0.3)
		var spos := Vector3(w * 0.5 + 0.2, _rng.randf_range(6.0, maxf(7.0, height * 0.55)), 0)
		var sign_box: MeshInstance3D = _box(root, ssize, spos, neon)
		sign_box.visibility_range_end = 170.0
		if _font != null and _rng.randf() < 0.6:
			var lab := Label3D.new()
			lab.text = SIGN_WORDS[_rng.randi() % SIGN_WORDS.size()]
			lab.font = _font
			lab.font_size = 96
			lab.pixel_size = 0.011
			lab.modulate = Color(1, 1, 1)
			lab.outline_size = 8
			lab.position = spos + Vector3(0.25, 0, 0)
			lab.rotation.y = PI * 0.5
			lab.visibility_range_end = 170.0
			root.add_child(lab)
	_buildings.append({"center": center, "fp": Vector2(w, d), "height": height})

func _roof_finish_local(root: Node3D, fp: Vector2, top_y: float, neon: Material) -> void:
	# Collect into the roof MultiMeshes instead of spawning boxes:
	# instance transform = root transform * (scale=size, offset=pos).
	var rt := Transform3D(Basis.from_euler(Vector3(0, root.rotation.y, 0)), root.position)
	var col: Color = (neon as StandardMaterial3D).albedo_color
	_cap_xforms.append(rt * Transform3D(Basis.from_scale(Vector3(fp.x + 0.2, 0.12, fp.y + 0.2)), Vector3(0, top_y - 0.04, 0)))
	var t: float = 0.4
	var y: float = top_y + 0.05
	var locals: Array = [
		[Vector3(fp.x + 0.55, 0.16, t), Vector3(0, y, -fp.y * 0.5 - 0.05)],
		[Vector3(fp.x + 0.55, 0.16, t), Vector3(0, y, fp.y * 0.5 + 0.05)],
		[Vector3(t, 0.16, fp.y + 0.55), Vector3(-fp.x * 0.5 - 0.05, y, 0)],
		[Vector3(t, 0.16, fp.y + 0.55), Vector3(fp.x * 0.5 + 0.05, y, 0)],
	]
	for pair in locals:
		_strip_xforms.append(rt * Transform3D(Basis.from_scale(pair[0]), pair[1]))
		_strip_colors.append(col)

func _build_roof_multimeshes() -> void:
	var unit := BoxMesh.new()
	unit.size = Vector3.ONE
	if not _cap_xforms.is_empty():
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.mesh = unit
		mm.instance_count = _cap_xforms.size()
		for i in range(_cap_xforms.size()):
			mm.set_instance_transform(i, _cap_xforms[i])
		var mmi := MultiMeshInstance3D.new()
		mmi.name = "RoofCaps"
		mmi.multimesh = mm
		mmi.material_override = _mat_roof
		mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(mmi)
	if not _strip_xforms.is_empty():
		var smat := StandardMaterial3D.new()
		smat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		smat.vertex_color_use_as_albedo = true
		smat.albedo_color = Color(1, 1, 1)
		var mm2 := MultiMesh.new()
		mm2.transform_format = MultiMesh.TRANSFORM_3D
		mm2.use_colors = true
		mm2.mesh = unit
		mm2.instance_count = _strip_xforms.size()
		for i in range(_strip_xforms.size()):
			mm2.set_instance_transform(i, _strip_xforms[i])
			mm2.set_instance_color(i, _strip_colors[i])
		var mmi2 := MultiMeshInstance3D.new()
		mmi2.name = "RoofCornices"
		mmi2.multimesh = mm2
		mmi2.material_override = smat
		mmi2.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(mmi2)

## v4 skyline: same ring of backdrop mega-towers as city.gd's, but
## grouped into one MultiMesh per window material (was ~70 nodes,
## and the antennas/beacons are sub-pixel at 425 m+ — dropped).
var _skyline_dark: Dictionary = {}

func _build_searchlights() -> void:
	# v4.2: the v2.3 searchlight cones read as geometry errors on
	# the authored terrain (a bright wedge/disc where the tilted
	# additive cone crosses the view — his iPhone photo 4 and the
	# v47 bisect). Cut for v4; the city's light comes from signs,
	# lamps and screens instead.
	pass

func _build_skyline_v4() -> void:
	var by_mat: Dictionary = {}
	var cornice_xf: Array[Transform3D] = []
	var cornice_col: Array[Color] = []
	var idx: int = 0
	var ang: float = 0.0
	while ang < TAU:
		var r: float = _rng.randf_range(425.0, 540.0)
		var pos := Vector3(cos(ang) * r, 0, sin(ang) * r)
		var w: float = _rng.randf_range(28.0, 58.0)
		var h: float = _rng.randf_range(55.0, 165.0)
		if idx % 9 == 4:
			h = _rng.randf_range(180.0, 235.0)
		var src_wm: StandardMaterial3D = _window_mats[_rng.randi() % _window_mats.size()]
		if not _skyline_dark.has(src_wm):
			var dm: StandardMaterial3D = src_wm.duplicate()
			dm.albedo_color = Color(0.30, 0.34, 0.42)
			_skyline_dark[src_wm] = dm
		var wm: StandardMaterial3D = _skyline_dark[src_wm]
		var rot: float = _rng.randf() * PI
		var xf := Transform3D(Basis.from_euler(Vector3(0, rot, 0)) * Basis.from_scale(Vector3(w, h, w)), Vector3(pos.x, h * 0.5, pos.z))
		if not by_mat.has(wm):
			by_mat[wm] = []
		(by_mat[wm] as Array).append(xf)
		if _rng.randf() < 0.22:
			var nm: StandardMaterial3D = _neon_mats[_rng.randi() % _neon_mats.size()]
			cornice_xf.append(Transform3D(Basis.from_euler(Vector3(0, rot, 0)) * Basis.from_scale(Vector3(w + 0.6, 0.5, w + 0.6)), Vector3(pos.x, h + 0.3, pos.z)))
			var nc: Color = nm.albedo_color
			cornice_col.append(Color(nc.r * 0.65, nc.g * 0.65, nc.b * 0.65))
		ang += _rng.randf_range(0.10, 0.17)
		idx += 1
	var unit := BoxMesh.new()
	unit.size = Vector3.ONE
	for wm in by_mat.keys():
		var arr: Array = by_mat[wm]
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.mesh = unit
		mm.instance_count = arr.size()
		for i in range(arr.size()):
			mm.set_instance_transform(i, arr[i])
		var mmi := MultiMeshInstance3D.new()
		mmi.name = "Skyline"
		mmi.multimesh = mm
		mmi.material_override = wm
		mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(mmi)
	if not cornice_xf.is_empty():
		var smat := StandardMaterial3D.new()
		smat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		smat.vertex_color_use_as_albedo = true
		smat.albedo_color = Color(1, 1, 1)
		var mm2 := MultiMesh.new()
		mm2.transform_format = MultiMesh.TRANSFORM_3D
		mm2.use_colors = true
		mm2.mesh = unit
		mm2.instance_count = cornice_xf.size()
		for i in range(cornice_xf.size()):
			mm2.set_instance_transform(i, cornice_xf[i])
			mm2.set_instance_color(i, cornice_col[i])
		var mmi2 := MultiMeshInstance3D.new()
		mmi2.name = "SkylineCornices"
		mmi2.multimesh = mm2
		mmi2.material_override = smat
		mmi2.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(mmi2)

# --- hero buildings ----------------------------------------------------

func _solid(parent: Node3D, size: Vector3, pos: Vector3) -> void:
	# Collider-only box (no mesh): hero visuals come from Blender.
	var body := StaticBody3D.new()
	var cs := CollisionShape3D.new()
	var shape := BoxShape3D.new()
	shape.size = size
	cs.shape = shape
	cs.position = pos
	body.add_child(cs)
	parent.add_child(body)

func _hero_model(parent: Node3D, bname: String) -> void:
	var inst: Node3D = ModelLoader.load_model(
		"res://assets/bld/" + bname + ".glb",
		"res://assets/bld_data/" + bname + ".tres")
	if inst != null:
		_apply_bld_mats(inst)
		inst.name = bname
		parent.add_child(inst)

func _build_heroes() -> void:
	var heroes: Dictionary = _layout["heroes"]
	# 1) Megabuilding north of the plaza (Blender hero_mega: three
	# stepped mil-glass tiers, courtyard glow frame, yellow cornice).
	var mg: Dictionary = heroes["mega"]
	var mroot := Node3D.new()
	mroot.position = Vector3(float(mg["x"]), 0, float(mg["z"]))
	mroot.name = "Megabuilding"
	add_child(mroot)
	_hero_model(mroot, "hero_mega")
	_solid(mroot, Vector3(104, 38, 56), Vector3(0, 19, 0))
	_solid(mroot, Vector3(84, 34, 44), Vector3(0, 38 + 17, 0))
	_solid(mroot, Vector3(60, 38, 32), Vector3(0, 72 + 19, 0))
	if _font != null:
		var lab := Label3D.new()
		lab.text = "キバラ・ワン"
		lab.font = _font
		lab.font_size = 200
		lab.pixel_size = 0.02
		lab.modulate = Color(1.0, 0.93, 0.25)
		lab.outline_size = 12
		lab.position = Vector3(0, 34.2, 28.45)
		mroot.add_child(lab)
	# The mega's "face": a big ad screen + vertical sign strips on
	# the spawn-facing front, with a light pool spilling onto the
	# plaza — in the reference, screens are the landmarks, not
	# window grids.
	# v5.6: the screen gets its OWN material instance so _process
	# can slowly rotate its tint (ad campaigns cycling) without
	# dragging every other billboard using mats[1] along.
	_mega_screen_mat = (_billboard_mats[1] as StandardMaterial3D).duplicate() as StandardMaterial3D
	_box(mroot, Vector3(27, 11.5, 0.3), Vector3(17, 20, 28.25), _mega_screen_mat)
	_box(mroot, Vector3(1.15, 17, 0.3), Vector3(-33, 22, 28.25), _bld_mats["SignP"])
	_box(mroot, Vector3(1.15, 12.5, 0.3), Vector3(-38.5, 19.5, 28.25), _bld_mats["SignC"])
	var pool := MeshInstance3D.new()
	var pq := PlaneMesh.new()
	pq.size = Vector2(34, 12)
	pool.mesh = pq
	pool.position = Vector3(17, 0.16, 35)
	pool.material_override = _mat_pool
	mroot.add_child(pool)
	_buildings.append({"center": mroot.position, "fp": Vector2(104, 56), "height": 110.0, "fixed": true})
	# 2) Arch building straddling the SW diagonal avenue (Blender
	# hero_arch: entropism legs + slab, cyan under-glow).
	var ar: Dictionary = heroes["arch"]
	var aroot := Node3D.new()
	aroot.position = Vector3(float(ar["x"]), 0, float(ar["z"]))
	aroot.rotation.y = float(ar["rot"])
	aroot.name = "ArchBuilding"
	add_child(aroot)
	_hero_model(aroot, "hero_arch")
	_solid(aroot, Vector3(26, 26, 9), Vector3(0, 13, -13.5))
	_solid(aroot, Vector3(26, 26, 9), Vector3(0, 13, 13.5))
	_solid(aroot, Vector3(30, 8, 36), Vector3(0, 30, 0))
	_solid(aroot, Vector3(24, 6, 28), Vector3(0, 37, 0))
	_buildings.append({"center": aroot.position, "fp": Vector2(30, 36), "height": 40.0, "fixed": true})
	# 3) Cylinder tower east of the plaza (Blender hero_cyl: wrapped
	# mil-glass drum, balcony rings, one cyan).
	var cy: Dictionary = heroes["cylinder"]
	var croot := Node3D.new()
	croot.position = Vector3(float(cy["x"]), 0, float(cy["z"]))
	croot.name = "CylinderTower"
	add_child(croot)
	_hero_model(croot, "hero_cyl")
	var cbody := StaticBody3D.new()
	var ccs := CollisionShape3D.new()
	var csh := CylinderShape3D.new()
	csh.radius = float(cy["r"])
	csh.height = float(cy["h"])
	ccs.shape = csh
	ccs.position.y = float(cy["h"]) * 0.5
	cbody.add_child(ccs)
	croot.add_child(cbody)
	_buildings.append({"center": croot.position, "fp": Vector2(28, 28), "height": float(cy["h"])})

# --- POIs ---------------------------------------------------------------

func _build_pois() -> void:
	var pois: Dictionary = _layout["pois"]
	for k in pois["kiosks"]:
		_add_kiosk(Vector3(float(k[0]), _ground_y(float(k[0]), float(k[2])), float(k[2])))
	for t in pois["terminals"]:
		var tp := Vector3(float(t[0]), _terrain_height(float(t[0]), float(t[2])), float(t[2]))
		poi_terminals.append(tp)
		_add_terminal(tp)
	for p in pois["pickups"]:
		poi_pickups.append(Vector3(float(p[0]), _ground_y(float(p[0]), float(p[2])) + 0.05, float(p[2])))
	for wb in _layout["walk_blocks"]:
		sidewalk_blocks.append({
			"center": Vector3(float(wb["cx"]), float(wb["y"]) - 0.27, float(wb["cz"])),
			"half": float(wb["half"]),
		})
	# Clinic visual (respawn point): low white block + red cross,
	# east of the plaza.
	var clinic := Node3D.new()
	clinic.position = Vector3(46, 0, 16)
	clinic.name = "Clinic"
	add_child(clinic)
	_box(clinic, Vector3(10, 5, 8), Vector3(0, 2.5, 0), _mat(Color(0.55, 0.58, 0.62), 0.0, 0.6), true)
	_box(clinic, Vector3(0.5, 2.4, 0.5), Vector3(-5.2, 6.2, 0), _mat(Color(1, 0.15, 0.2), 2.2, 0.4))
	_box(clinic, Vector3(0.5, 0.5, 2.4), Vector3(-5.2, 6.2, 0), _mat(Color(1, 0.15, 0.2), 2.2, 0.4))
	var frontage := ModelLoader.load_model("res://assets/models/clinic_front.glb")
	if frontage != null:
		frontage.position.x = -5.06
		frontage.rotation.y = -PI * 0.5
		clinic.add_child(frontage)
	if _font != null:
		var lab := Label3D.new()
		lab.text = "クリニック"
		lab.font = _font
		lab.font_size = 72
		lab.pixel_size = 0.01
		lab.modulate = Color(1, 1, 1)
		lab.position = Vector3(-5.4, 3.4, 0)
		lab.rotation.y = -PI * 0.5
		clinic.add_child(lab)

func _build_boundary_v4() -> void:
	var body := StaticBody3D.new()
	body.name = "BoundaryV4"
	add_child(body)
	for spec in [
		[Vector3(4, 150, 496), Vector3(237, 62, 0)],
		[Vector3(4, 150, 496), Vector3(-237, 62, 0)],
		[Vector3(496, 150, 4), Vector3(0, 62, 237)],
		[Vector3(496, 150, 4), Vector3(0, 62, -237)],
	]:
		var cs := CollisionShape3D.new()
		var sh := BoxShape3D.new()
		sh.size = spec[0]
		cs.shape = sh
		cs.position = spec[1]
		body.add_child(cs)

# --- routes for traffic / minimap / races -------------------------------

## One direction of the ring as a driving lane: the centre-line loop
## shifted 3.4 m to the left of travel (left-hand traffic).
func _lane_loop(pts: Array, reversed_dir: bool) -> Array:
	var seq: Array = []
	for p in pts:
		seq.append(Vector2(float(p[0]), float(p[1])))
	if reversed_dir:
		seq.reverse()
	var out: Array = []
	var n: int = seq.size()
	for i in range(n):
		var a: Vector2 = seq[(i - 1 + n) % n]
		var b: Vector2 = seq[(i + 1) % n]
		var dir: Vector2 = (b - a).normalized()
		var left := Vector2(dir.y, -dir.x)
		var p: Vector2 = seq[i] + left * 3.4
		out.append(Vector3(p.x, 0, p.y))
	return out

func _compute_routes() -> void:
	var by_name: Dictionary = {}
	for r in _layout["roads"]:
		var pts: Array = r["pts"]
		by_name[String(r["name"])] = pts
		for i in range(pts.size() - 1):
			road_lines.append([Vector3(float(pts[i][0]), 0, float(pts[i][1])),
				Vector3(float(pts[i + 1][0]), 0, float(pts[i + 1][1]))])
	# canal + deck read as routes on the map too
	var canal: Array = _layout["canal"]
	for i in range(canal.size() - 1):
		road_lines.append([Vector3(float(canal[i][0]), 0, float(canal[i][1])),
			Vector3(float(canal[i + 1][0]), 0, float(canal[i + 1][1]))])
	var ring: Array = by_name["ring"]
	# v5.7: traffic drives LANES, not the centre line — each tour is
	# offset to the LEFT of its travel direction (left-hand traffic),
	# so the two directions pass side by side instead of head-on.
	traffic_loops = [_lane_loop(ring, false), _lane_loop(ring, true)]
	# Skyway: two-way tour, offset to each side of the deck centreline.
	var dp: Array = _layout["deck"]
	var fwd: Array = []
	var back: Array = []
	for i in range(dp.size()):
		var a: Array = dp[maxi(0, i - 1)]
		var b: Array = dp[mini(dp.size() - 1, i + 1)]
		var dir := Vector2(float(b[0]) - float(a[0]), float(b[1]) - float(a[1])).normalized()
		var perp := Vector2(-dir.y, dir.x)
		fwd.append(Vector3(float(dp[i][0]) + perp.x * 2.9, 0, float(dp[i][1]) + perp.y * 2.9))
		back.append(Vector3(float(dp[i][0]) - perp.x * 2.9, 0, float(dp[i][1]) - perp.y * 2.9))
	back.reverse()
	deck_loop = fwd + back
	for rp in _layout["race_points"]:
		race_points.append(Vector3(float(rp[0]), _ground_y(float(rp[0]), float(rp[1])) + 0.5, float(rp[1])))

# --- Phase 2.5: atmosphere (light, haze, reflections) ----------------
# The reference look: buildings are dark masses, the LIGHT comes
# from signs, screens and street lamps — and wet asphalt stretches
# that light toward the viewer. All of it is faked cheaply:
# additive streak/pool MultiMeshes, sprite steam, no real lights.

var _sign_spots_v4: Array = []
var lamp_count: int = 0
var gantry_count: int = 0
var streak_count_v4: int = 0
var steam_count_v4: int = 0

func _streak_texture() -> ImageTexture:
	var img := Image.create(16, 128, false, Image.FORMAT_RGBA8)
	for y in range(128):
		var a: float = pow(1.0 - float(y) / 127.0, 1.6)
		for x in range(16):
			var edge: float = 1.0 - absf(float(x) / 15.0 - 0.5) * 1.7
			img.set_pixel(x, y, Color(1, 1, 1, a * clampf(edge, 0.0, 1.0)))
	return ImageTexture.create_from_image(img)

func _build_atmosphere() -> void:
	# The mega's ad screen spills cyan light across the plaza.
	for sx in [4.0, 17.0, 30.0]:
		_sign_spots_v4.append({"pos": Vector3(sx, 0, 28.6),
			"dir": Vector2(0, 1), "color": Color(0.35, 0.8, 1.0)})
	_build_streaks_v4()
	_build_lamps_v4()
	_build_steam_v4()
	_build_gantries_v4()
	_build_blade_signs_v4()
	_build_rooftops_v4()
	_build_cables_v4()

func _build_streaks_v4() -> void:
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.albedo_texture = _streak_texture()
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	mat.vertex_color_use_as_albedo = true
	mat.albedo_color = Color(1, 1, 1)
	var plane := PlaneMesh.new()
	plane.size = Vector2(1, 1)
	var xforms: Array[Transform3D] = []
	var colors: Array[Color] = []
	var srng := RandomNumberGenerator.new()
	srng.seed = 909
	for spot in _sign_spots_v4:
		var dir2: Vector2 = spot["dir"]
		var base: Vector3 = spot["pos"]
		var len_: float = srng.randf_range(6.0, 11.0)
		var wid: float = srng.randf_range(0.9, 1.9)
		var c: Vector3 = base + Vector3(dir2.x, 0, dir2.y) * (1.6 + len_ * 0.34)
		if _terrain_height(c.x, c.z) < -1.0:
			continue  # front faces the canal: no road to reflect on
		c.y = _terrain_height(c.x, c.z) + 0.13
		var yaw: float = atan2(dir2.x, dir2.y)
		var basis := Basis(Vector3.UP, yaw) * Basis.from_scale(Vector3(wid, 1, len_))
		xforms.append(Transform3D(basis, c))
		var col: Color = spot["color"]
		colors.append(Color(col.r * 0.36, col.g * 0.36, col.b * 0.36))
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_colors = true
	mm.mesh = plane
	mm.instance_count = xforms.size()
	for i in range(xforms.size()):
		mm.set_instance_transform(i, xforms[i])
		mm.set_instance_color(i, colors[i])
	var mmi := MultiMeshInstance3D.new()
	mmi.name = "WetStreaksV4"
	mmi.multimesh = mm
	mmi.material_override = mat
	mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mmi)
	streak_count_v4 = xforms.size()

func _build_lamps_v4() -> void:
	var pole_xf: Array[Transform3D] = []
	var bulb_xf: Array[Transform3D] = []
	var pool_xf: Array[Transform3D] = []
	for road in _layout["roads"]:
		var kind: String = String(road["kind"])
		if kind == "deck":
			continue
		var pts: Array = road["pts"]
		var w: float = float(road["w"])
		var step: float = 26.0 if kind == "market" else 31.0
		var side: float = 1.0
		for i in range(pts.size() - 1):
			var a := Vector2(float(pts[i][0]), float(pts[i][1]))
			var b := Vector2(float(pts[i + 1][0]), float(pts[i + 1][1]))
			var seg: Vector2 = b - a
			var seglen: float = seg.length()
			if seglen < 1.0:
				continue
			var dirv: Vector2 = seg / seglen
			var perp := Vector2(-dirv.y, dirv.x)
			var t: float = step * 0.5
			while t < seglen:
				side = -side
				var p: Vector2 = a + dirv * t + perp * (side * (w * 0.5 + 1.3))
				t += step
				if absf(p.x) > 233.0 or absf(p.y) > 233.0:
					continue
				var gy: float = _terrain_height(p.x, p.y)
				if gy < -1.0:
					continue
				var top := Vector3(p.x, gy + 5.3, p.y)
				pole_xf.append(Transform3D(Basis.from_scale(Vector3(1, 5.4, 1)),
					Vector3(p.x, gy + 2.7, p.y)))
				var inward := Vector3(-perp.x * side, 0, -perp.y * side)
				bulb_xf.append(Transform3D(Basis.from_scale(Vector3(1.7, 0.75, 1.7)),
					top + inward * 0.85))
				pool_xf.append(Transform3D(Basis.IDENTITY,
					Vector3(p.x, gy + 0.14, p.y) + inward * 1.6))
	# Plaza perimeter lamps: the spawn square must not be a black
	# void — in the reference, open spaces are lamp-lit mid-grey.
	for t in range(-24, 25, 16):
		for pp in [Vector2(37, t), Vector2(-37, t), Vector2(t, 37), Vector2(t, -37)]:
			var gy2: float = _terrain_height(pp.x, pp.y)
			pole_xf.append(Transform3D(Basis.from_scale(Vector3(1, 5.4, 1)),
				Vector3(pp.x, gy2 + 2.7, pp.y)))
			var inw: Vector3 = -Vector3(pp.x, 0, pp.y).normalized()
			bulb_xf.append(Transform3D(Basis.from_scale(Vector3(1.7, 0.75, 1.7)),
				Vector3(pp.x, gy2 + 5.3, pp.y) + inw * 0.85))
			pool_xf.append(Transform3D(Basis.IDENTITY,
				Vector3(pp.x, gy2 + 0.14, pp.y) + inw * 1.6))
	for pp in [Vector2(19, 19), Vector2(-19, 19), Vector2(19, -19), Vector2(-19, -19)]:
		var gy3: float = _terrain_height(pp.x, pp.y)
		pole_xf.append(Transform3D(Basis.from_scale(Vector3(1, 5.4, 1)),
			Vector3(pp.x, gy3 + 2.7, pp.y)))
		var inw3: Vector3 = -Vector3(pp.x, 0, pp.y).normalized()
		bulb_xf.append(Transform3D(Basis.from_scale(Vector3(1.7, 0.75, 1.7)),
			Vector3(pp.x, gy3 + 5.3, pp.y) + inw3 * 0.85))
		pool_xf.append(Transform3D(Basis.IDENTITY,
			Vector3(pp.x, gy3 + 0.14, pp.y) + inw3 * 1.6))
	lamp_count = pole_xf.size()
	var pole_mesh := CylinderMesh.new()
	pole_mesh.top_radius = 0.09
	pole_mesh.bottom_radius = 0.12
	pole_mesh.height = 1.0
	_scatter_mm("LampPoles", pole_xf, [], pole_mesh, _mat_dark_metal)
	var bulb_mat := StandardMaterial3D.new()
	bulb_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	bulb_mat.albedo_color = Color(1.0, 0.72, 0.42)
	var sm := SphereMesh.new()
	sm.radius = 0.32
	sm.height = 0.64
	_scatter_mm("LampBulbs", bulb_xf, [], sm, bulb_mat)
	var pm := PlaneMesh.new()
	pm.size = Vector2(10.5, 10.5)
	var warm_pool := StandardMaterial3D.new()
	warm_pool.albedo_texture = _soft_pool_texture()
	warm_pool.albedo_color = Color(1.0, 0.62, 0.30, 0.13)
	warm_pool.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	warm_pool.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	warm_pool.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	_scatter_mm("LampPools", pool_xf, [], pm, warm_pool)

func _scatter_mm(mname: String, xforms: Array, colors: Array, mesh: Mesh, mat: Material, range_end: float = 0.0) -> void:
	if xforms.is_empty():
		return
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	if not colors.is_empty():
		mm.use_colors = true
	mm.mesh = mesh
	mm.instance_count = xforms.size()
	for i in range(xforms.size()):
		mm.set_instance_transform(i, xforms[i])
		if not colors.is_empty():
			mm.set_instance_color(i, colors[i])
	var mmi := MultiMeshInstance3D.new()
	mmi.name = mname
	mmi.multimesh = mm
	mmi.material_override = mat
	mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	if range_end > 0.0:
		mmi.visibility_range_end = range_end
	add_child(mmi)

func _build_steam_v4() -> void:
	var srng := RandomNumberGenerator.new()
	srng.seed = 555
	var spots: Array[Vector2] = []
	var x: float = -130.0
	while x < 130.0:
		spots.append(Vector2(x, 131.0))
		spots.append(Vector2(x + 13.0, 145.0))
		x += 27.0
	x = -120.0
	while x < 130.0:
		spots.append(Vector2(x, 171.0))
		x += 43.0
	for c in [Vector2(30, 30), Vector2(-30, 30), Vector2(30, -30), Vector2(-30, -30),
			Vector2(62, -60), Vector2(-96, -52), Vector2(120, 40), Vector2(-140, 96)]:
		spots.append(c)
	var holder := Node3D.new()
	holder.name = "SteamV4"
	add_child(holder)
	for p in spots:
		var gy: float = _terrain_height(p.x, p.y)
		if gy < -1.0:
			continue
		var vent := Node3D.new()
		vent.position = Vector3(p.x, gy + 0.05, p.y)
		holder.add_child(vent)
		var tint: Color = _district_neon_color(vent.position, srng).lerp(
			Color(0.72, 0.76, 0.84), 0.62)
		var sprites: Array = []
		for s in range(3):
			var sp := Sprite3D.new()
			sp.texture = _glow_tex
			sp.modulate = Color(tint.r, tint.g, tint.b, 0.11 - float(s) * 0.022)
			sp.pixel_size = 0.021
			sp.visibility_range_end = 95.0
			sp.position = Vector3(0, 0.8 + float(s) * 1.15, 0)
			vent.add_child(sp)
			sprites.append(sp)
		_steam.append({"phase": srng.randf() * 10.0, "sprites": sprites})
		steam_count_v4 += 1

func _build_gantries_v4() -> void:
	# Overhead sign bridges across the avenues — the reference's
	# strongest "street canyon" cue (MARMUR BANK gantry).
	var picks: Array = []
	for road in _layout["roads"]:
		if String(road["kind"]) == "avenue":
			picks.append([road, 0.5])
		if String(road["name"]) == "ns_main":
			picks.append([road, 0.32])
	for pick in picks:
		var road: Dictionary = pick[0]
		var frac: float = float(pick[1])
		var pts: Array = road["pts"]
		# Point + direction at the polyline fraction.
		var total: float = 0.0
		var lens: Array[float] = []
		for i in range(pts.size() - 1):
			var l: float = Vector2(float(pts[i + 1][0]) - float(pts[i][0]),
				float(pts[i + 1][1]) - float(pts[i][1])).length()
			lens.append(l)
			total += l
		var target: float = total * frac
		var pos := Vector2(float(pts[0][0]), float(pts[0][1]))
		var dirv := Vector2.RIGHT
		for i in range(lens.size()):
			if target <= lens[i]:
				var a := Vector2(float(pts[i][0]), float(pts[i][1]))
				var b := Vector2(float(pts[i + 1][0]), float(pts[i + 1][1]))
				dirv = (b - a).normalized()
				pos = a + dirv * target
				break
			target -= lens[i]
		var w: float = float(road["w"])
		var span: float = w + 8.0
		var perp := Vector2(-dirv.y, dirv.x)
		var gy: float = _terrain_height(pos.x, pos.y)
		var root := Node3D.new()
		root.position = Vector3(pos.x, gy, pos.y)
		root.rotation.y = atan2(dirv.x, dirv.y)
		root.name = "Gantry"
		add_child(root)
		# Local frame: road runs along +Z, span across X.
		for sx in [-1.0, 1.0]:
			_box(root, Vector3(0.55, 8.6, 0.55), Vector3(sx * span * 0.5, 4.3, 0), _mat_dark_metal)
			_add_collider(root, Vector3(0.55, 8.6, 0.55), Vector3(sx * span * 0.5, 4.3, 0))
		_box(root, Vector3(span + 1.0, 0.8, 0.7), Vector3(0, 8.3, 0), _mat_dark_metal)
		var bmat: Material = _billboard_mats[gantry_count % _billboard_mats.size()]
		_box(root, Vector3(span * 0.74, 2.9, 0.35), Vector3(0, 6.4, 0), bmat)
		var sign_names: Array = ["SignC", "SignP", "SignY", "SignW"]
		_box(root, Vector3(span * 0.7, 0.22, 0.5), Vector3(0, 4.75, 0),
			_bld_mats[sign_names[gantry_count % sign_names.size()]])
		if _font != null:
			for sz in [0.35, -0.35]:
				var lab := Label3D.new()
				lab.text = BILLBOARD_BRANDS[gantry_count % BILLBOARD_BRANDS.size()]
				lab.font = _font
				lab.font_size = 160
				lab.pixel_size = 0.02
				lab.modulate = Color(1, 1, 1)
				lab.outline_size = 10
				lab.position = Vector3(0, 6.5, sz * 1.6)
				if sz < 0.0:
					lab.rotation.y = PI
				root.add_child(lab)
		for ch in root.get_children():
			if ch is GeometryInstance3D:
				(ch as GeometryInstance3D).visibility_range_end = 260.0
		gantry_count += 1

# --- Phase 2.6: the density finish -----------------------------------
# What the reference has that a clean model city lacks: signs
# jutting at every height, junk on every roof, wires across every
# street. All MultiMesh-scattered from the placed-building data.

var blade_sign_count: int = 0
var roof_prop_count: int = 0
var cable_count: int = 0

func _tone_holo() -> void:
	if holo == null:
		return
	var ring_mat := StandardMaterial3D.new()
	ring_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	ring_mat.albedo_color = Color(0.55, 0.85, 1.0)
	for ch in holo.get_children():
		if ch is MeshInstance3D and (ch as MeshInstance3D).mesh is TorusMesh:
			(ch as MeshInstance3D).material_override = ring_mat
		elif ch is Label3D:
			(ch as Label3D).modulate = Color(0.72, 0.93, 1.0)

func _sign_groups() -> Array:
	var mats: Dictionary = {}
	var cols: Dictionary = {}
	var sign_names: Array = ["SignC", "SignP", "SignY", "SignW"]
	var sign_cols: Array = [Color(0.1, 0.95, 1.0), Color(1.0, 0.25, 0.65),
		Color(0.99, 0.93, 0.04), Color(0.92, 0.96, 1.0)]
	for i in range(sign_names.size()):
		mats["s%d" % i] = _bld_mats[sign_names[i]]
		cols["s%d" % i] = sign_cols[i]
	for i in range(_billboard_mats.size()):
		mats["b%d" % i] = _billboard_mats[i]
		cols["b%d" % i] = Color(0.85, 0.8, 0.7)
	return [mats, cols]

func _build_blade_signs_v4() -> void:
	var pair: Array = _sign_groups()
	var mats: Dictionary = pair[0]
	var cols: Dictionary = pair[1]
	var groups: Dictionary = {}
	var pool_xf: Array[Transform3D] = []
	var pool_col: Array[Color] = []
	var srng := RandomNumberGenerator.new()
	srng.seed = 2026
	for b in _buildings:
		if bool(b.get("fixed", false)):
			continue
		var h: float = float(b["height"])
		if h < 10.0:
			continue
		var center: Vector3 = b["center"]
		var fp: Vector2 = b["fp"]
		var rot: float = float(b.get("rot", 0.0))
		var dir3 := Vector3(sin(rot), 0, cos(rot))
		var tan3 := Vector3(cos(rot), 0, -sin(rot))
		var front: Vector3 = center + dir3 * (fp.y * 0.5)
		var n: int = 0
		var r: float = srng.randf()
		if r < 0.55:
			n = 1
		elif r < 0.78:
			n = 2
		for k in range(n):
			var along: float = srng.randf_range(-0.32, 0.32) * fp.x
			var sy: float = minf(srng.randf_range(4.2, 7.6), h - 2.0)
			if sy < 3.5:
				continue
			var key: String
			var basis: Basis
			var pos: Vector3
			if srng.randf() < 0.62:
				# Blade sign jutting perpendicular from the facade.
				if srng.randf() < 0.7:
					key = "s%d" % (srng.randi() % 4)
				else:
					key = "b%d" % (srng.randi() % _billboard_mats.size())
				var ws: float = srng.randf_range(0.95, 1.5)
				var hs: float = srng.randf_range(2.2, 3.4)
				basis = Basis(tan3 * 0.30, Vector3(0, hs, 0), dir3 * ws)
				pos = front + dir3 * (ws * 0.5 - 0.05) + tan3 * along
			else:
				# Flat sign panel on the facade.
				key = "s%d" % (srng.randi() % 4)
				var ws2: float = srng.randf_range(2.6, 4.2)
				basis = Basis(tan3 * ws2, Vector3(0, 1.05, 0), dir3 * 0.20)
				pos = front + dir3 * 0.16 + tan3 * along
			pos.y = center.y + sy
			if not groups.has(key):
				groups[key] = []
			(groups[key] as Array).append(Transform3D(basis, pos))
			blade_sign_count += 1
			if srng.randf() < 0.45:
				var pp: Vector3 = front + dir3 * 1.9 + tan3 * along
				pp.y = _terrain_height(pp.x, pp.z) + 0.13
				pool_xf.append(Transform3D(Basis.from_scale(Vector3(5.5, 1, 5.5)), pp))
				var cc: Color = cols[key]
				pool_col.append(Color(cc.r, cc.g, cc.b, 0.11))
	var unit_box := BoxMesh.new()
	for key in groups.keys():
		_scatter_mm("BladeSigns_" + key, groups[key], [], unit_box, mats[key], 175.0)
	if not pool_xf.is_empty():
		var pmat := StandardMaterial3D.new()
		pmat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		pmat.albedo_texture = _soft_pool_texture()
		pmat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		pmat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
		pmat.vertex_color_use_as_albedo = true
		var pm := PlaneMesh.new()
		pm.size = Vector2(1, 1)
		_scatter_mm("SignPools", pool_xf, pool_col, pm, pmat, 175.0)

func _build_rooftops_v4() -> void:
	var ac_xf: Array[Transform3D] = []
	var ant_xf: Array[Transform3D] = []
	var bec_xf: Array[Transform3D] = []
	var tank_xf: Array[Transform3D] = []
	var pyl_xf: Array[Transform3D] = []
	var pair: Array = _sign_groups()
	var mats: Dictionary = pair[0]
	var bb_groups: Dictionary = {}
	var srng := RandomNumberGenerator.new()
	srng.seed = 777
	for b in _buildings:
		if bool(b.get("fixed", false)):
			continue
		var center: Vector3 = b["center"]
		var fp: Vector2 = b["fp"]
		var h: float = float(b["height"])
		var rot: float = float(b.get("rot", 0.0))
		var brot := Basis(Vector3.UP, rot)
		var roof_y: float = center.y + h
		if srng.randf() < 0.62:
			for k in range(srng.randi_range(1, 3)):
				var off := Vector3(srng.randf_range(-0.28, 0.28) * fp.x, 0,
					srng.randf_range(-0.28, 0.28) * fp.y)
				var pos: Vector3 = center + brot * off
				pos.y = roof_y + 0.45
				ac_xf.append(Transform3D(brot * Basis.from_scale(Vector3(
					srng.randf_range(1.2, 2.6), 0.9, srng.randf_range(1.0, 1.9))), pos))
		if srng.randf() < 0.30:
			var off2 := Vector3(srng.randf_range(-0.4, 0.4) * fp.x, 0,
				srng.randf_range(-0.4, 0.4) * fp.y)
			var pos2: Vector3 = center + brot * off2
			var ah: float = srng.randf_range(4.5, 9.0)
			ant_xf.append(Transform3D(Basis.from_scale(Vector3(1, ah, 1)),
				pos2 + Vector3(0, roof_y + ah * 0.5, 0)))
			bec_xf.append(Transform3D(Basis.IDENTITY,
				pos2 + Vector3(0, roof_y + ah + 0.3, 0)))
		if srng.randf() < 0.10:
			var off3 := Vector3(srng.randf_range(-0.25, 0.25) * fp.x, 0,
				srng.randf_range(-0.25, 0.25) * fp.y)
			var pos3: Vector3 = center + brot * off3
			var th: float = srng.randf_range(2.2, 3.0)
			tank_xf.append(Transform3D(Basis.from_scale(Vector3(1, th, 1)),
				pos3 + Vector3(0, roof_y + th * 0.5, 0)))
		if h > 26.0 and srng.randf() < 0.16:
			var off4 := Vector3(0, 0, fp.y * 0.30)
			var pos4: Vector3 = center + brot * off4
			pyl_xf.append(Transform3D(brot * Basis.from_scale(Vector3(0.35, 7.0, 0.35)),
				pos4 + Vector3(0, roof_y + 3.5, 0)))
			var key: String = "b%d" % (srng.randi() % _billboard_mats.size())
			if not bb_groups.has(key):
				bb_groups[key] = []
			(bb_groups[key] as Array).append(Transform3D(
				brot * Basis.from_scale(Vector3(3.4, 1.9, 0.25)),
				pos4 + Vector3(0, roof_y + 6.6, 0)))
	roof_prop_count = ac_xf.size() + ant_xf.size() + tank_xf.size() + pyl_xf.size()
	var unit_box := BoxMesh.new()
	_scatter_mm("RoofAC", ac_xf, [], unit_box, _bld_mats["BldConc"], 260.0)
	var ant_mesh := CylinderMesh.new()
	ant_mesh.top_radius = 0.07
	ant_mesh.bottom_radius = 0.07
	ant_mesh.height = 1.0
	_scatter_mm("RoofAntennas", ant_xf, [], ant_mesh, _mat_dark_metal, 260.0)
	var bec_mesh := SphereMesh.new()
	bec_mesh.radius = 0.22
	bec_mesh.height = 0.44
	_scatter_mm("RoofBeacons", bec_xf, [], bec_mesh, _mat_beacon, 260.0)
	var tank_mesh := CylinderMesh.new()
	tank_mesh.top_radius = 1.35
	tank_mesh.bottom_radius = 1.35
	tank_mesh.height = 1.0
	_scatter_mm("RoofTanks", tank_xf, [], tank_mesh, _mat_dark_metal, 260.0)
	_scatter_mm("RoofPylons", pyl_xf, [], unit_box, _mat_dark_metal, 260.0)
	for key in bb_groups.keys():
		_scatter_mm("RoofSigns_" + key, bb_groups[key], [], unit_box, mats[key], 260.0)

func _cable_seg(xf: Array, a: Vector3, b: Vector3) -> void:
	var d: Vector3 = b - a
	var len_: float = d.length()
	if len_ < 0.5:
		return
	var basis := Basis.looking_at(d / len_, Vector3.UP) * Basis.from_scale(Vector3(0.06, 0.06, len_))
	xf.append(Transform3D(basis, (a + b) * 0.5))

func _build_cables_v4() -> void:
	var xf: Array[Transform3D] = []
	var srng := RandomNumberGenerator.new()
	srng.seed = 31337
	for road in _layout["roads"]:
		var kind: String = String(road["kind"])
		if kind != "avenue" and kind != "street":
			continue
		var pts: Array = road["pts"]
		var w: float = float(road["w"])
		for i in range(pts.size() - 1):
			var a := Vector2(float(pts[i][0]), float(pts[i][1]))
			var b := Vector2(float(pts[i + 1][0]), float(pts[i + 1][1]))
			var seg: Vector2 = b - a
			var seglen: float = seg.length()
			if seglen < 20.0:
				continue
			var dirv: Vector2 = seg / seglen
			var perp := Vector2(-dirv.y, dirv.x)
			var t: float = 19.0
			while t < seglen:
				var p: Vector2 = a + dirv * t
				t += 38.0
				var gy: float = _terrain_height(p.x, p.y)
				if gy < -1.0:
					continue
				var hgt: float = gy + srng.randf_range(9.0, 13.5)
				var pa: Vector2 = p + perp * (w * 0.5 + 3.5)
				var pb: Vector2 = p - perp * (w * 0.5 + 3.5)
				var va := Vector3(pa.x, hgt + srng.randf_range(-0.8, 0.8), pa.y)
				var vb := Vector3(pb.x, hgt + srng.randf_range(-0.8, 0.8), pb.y)
				var vm: Vector3 = (va + vb) * 0.5 - Vector3(0, 1.0, 0)
				_cable_seg(xf, va, vm)
				_cable_seg(xf, vm, vb)
	# Plaza diagonals (under the holo, over the square).
	for pair2 in [[Vector2(-33, -33), Vector2(33, 33)], [Vector2(-33, 33), Vector2(33, -33)]]:
		var va2 := Vector3(pair2[0].x, 12.5, pair2[0].y)
		var vb2 := Vector3(pair2[1].x, 12.5, pair2[1].y)
		var vm2: Vector3 = (va2 + vb2) * 0.5 - Vector3(0, 1.3, 0)
		_cable_seg(xf, va2, vm2)
		_cable_seg(xf, vm2, vb2)
	cable_count = xf.size()
	var cmat := StandardMaterial3D.new()
	cmat.albedo_color = Color(0.03, 0.03, 0.045)
	cmat.roughness = 0.9
	_scatter_mm("Cables", xf, [], BoxMesh.new(), cmat, 200.0)

# ------------------------------------------------------------------
# v4.3: device-photo PDCA — softer pools, a designed plaza plinth,
# painted plaza markings, and air traffic for the aerial view.
# ------------------------------------------------------------------

var _soft_pool_tex: ImageTexture

## Steeper falloff than the shared glow texture: on device, pools
## rendered as hard-edged discs; pow 3 keeps a visible core but the
## rim melts into the ground.
func _soft_pool_texture() -> ImageTexture:
	if _soft_pool_tex != null:
		return _soft_pool_tex
	var s: int = 128
	var img := Image.create(s, s, false, Image.FORMAT_RGBA8)
	var center: float = (s - 1) * 0.5
	for y in range(s):
		for x in range(s):
			var d: float = Vector2(x - center, y - center).length() / center
			var a: float = pow(clampf(1.0 - d, 0.0, 1.0), 3.0)
			img.set_pixel(x, y, Color(1, 1, 1, a))
	_soft_pool_tex = ImageTexture.create_from_image(img)
	return _soft_pool_tex

func _build_plinth_v4() -> void:
	var holder := Node3D.new()
	holder.name = "PlazaPlinth"
	add_child(holder)
	var cyan := StandardMaterial3D.new()
	cyan.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	cyan.albedo_color = Color(0.25, 0.85, 1.0)
	var ring := MeshInstance3D.new()
	var tor := TorusMesh.new()
	tor.inner_radius = 6.8
	tor.outer_radius = 7.25
	ring.mesh = tor
	ring.material_override = cyan
	ring.position = Vector3(0, 0.21, 0)
	holder.add_child(ring)
	var plate := MeshInstance3D.new()
	var cyl := CylinderMesh.new()
	cyl.top_radius = 5.5
	cyl.bottom_radius = 5.5
	cyl.height = 0.12
	plate.mesh = cyl
	plate.material_override = _mat_dark_metal
	plate.position = Vector3(0, 0.17, 0)
	holder.add_child(plate)
	var ring2 := MeshInstance3D.new()
	var tor2 := TorusMesh.new()
	tor2.inner_radius = 5.3
	tor2.outer_radius = 5.55
	ring2.mesh = tor2
	var cyan_dim := StandardMaterial3D.new()
	cyan_dim.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	cyan_dim.albedo_color = Color(0.12, 0.45, 0.58)
	ring2.material_override = cyan_dim
	ring2.position = Vector3(0, 0.24, 0)
	holder.add_child(ring2)
	# Bollard lights around the plinth.
	var bol_xf: Array[Transform3D] = []
	var bulb_xf: Array[Transform3D] = []
	for i in range(6):
		var a: float = float(i) * TAU / 6.0 + 0.26
		var p := Vector3(cos(a) * 9.6, 0.06, sin(a) * 9.6)
		bol_xf.append(Transform3D(Basis.from_scale(Vector3(1, 0.85, 1)),
			p + Vector3(0, 0.43, 0)))
		bulb_xf.append(Transform3D(Basis.from_scale(Vector3(0.55, 0.4, 0.55)),
			p + Vector3(0, 0.92, 0)))
	var bol_mesh := CylinderMesh.new()
	bol_mesh.top_radius = 0.09
	bol_mesh.bottom_radius = 0.11
	bol_mesh.height = 1.0
	_scatter_mm("PlinthBollards", bol_xf, [], bol_mesh, _mat_dark_metal, 130.0)
	var sm := SphereMesh.new()
	sm.radius = 0.32
	sm.height = 0.64
	_scatter_mm("PlinthBulbs", bulb_xf, [], sm, cyan, 130.0)
	# Benches + planters on the plaza rim fill the empty square.
	var bench_xf: Array[Transform3D] = []
	for i in range(8):
		var a2: float = float(i) * TAU / 8.0 + 0.39
		var bp := Vector3(cos(a2) * 25.5, 0.06, sin(a2) * 25.5)
		var rot := Basis(Vector3.UP, -a2 + PI * 0.5)
		bench_xf.append(Transform3D(rot.scaled(Vector3(2.2, 0.4, 0.5)),
			bp + Vector3(0, 0.2, 0)))
		bench_xf.append(Transform3D(rot.scaled(Vector3(2.3, 0.1, 0.62)),
			bp + Vector3(0, 0.45, 0)))
		var back_off: Vector3 = (rot * Vector3(0, 0, 0.28))
		bench_xf.append(Transform3D(rot.scaled(Vector3(2.3, 0.55, 0.1)),
			bp + Vector3(0, 0.72, 0) + back_off))
	# Concrete, not near-black metal: in the cycle-2 shot the dark
	# metal benches read as featureless black cubes.
	var bench_mat := StandardMaterial3D.new()
	bench_mat.albedo_color = Color(0.32, 0.33, 0.36)
	bench_mat.roughness = 0.9
	_scatter_mm("PlazaBenches", bench_xf, [], BoxMesh.new(), bench_mat, 130.0)
	var plant_xf: Array[Transform3D] = []
	var leaf_xf: Array[Transform3D] = []
	for i in range(4):
		var a3: float = float(i) * TAU / 4.0
		var pp := Vector3(cos(a3) * 23.0, 0.06, sin(a3) * 23.0)
		var rot3 := Basis(Vector3.UP, -a3 + PI * 0.5)
		plant_xf.append(Transform3D(rot3.scaled(Vector3(3.4, 0.8, 1.1)),
			pp + Vector3(0, 0.4, 0)))
		leaf_xf.append(Transform3D(rot3.scaled(Vector3(3.1, 0.4, 0.85)),
			pp + Vector3(0, 0.95, 0)))
	_scatter_mm("PlazaPlanters", plant_xf, [], BoxMesh.new(), _mat_dark_metal, 130.0)
	var leaf_mat := StandardMaterial3D.new()
	leaf_mat.albedo_color = Color(0.05, 0.15, 0.11)
	leaf_mat.roughness = 1.0
	_scatter_mm("PlazaLeaves", leaf_xf, [], BoxMesh.new(), leaf_mat, 130.0)

func _build_plaza_marks() -> void:
	var tex: Texture2D = TextureLoader.load_tex(
		"res://assets/textures/plaza_marks.jpg",
		"res://assets/texture_data/plaza_marks.tres")
	if tex == null:
		return
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.albedo_texture = tex
	# v5.7: dimmed hard — at 0.78 additive the medallion's ticks and
	# spokes read as scattered road paint on device photos.
	m.albedo_color = Color(0.34, 0.35, 0.38, 1.0)
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	var mi := MeshInstance3D.new()
	var pm := PlaneMesh.new()
	pm.size = Vector2(67, 67)
	mi.mesh = pm
	mi.material_override = m
	mi.position = Vector3(0, 0.085, 0)
	mi.name = "PlazaMarks"
	add_child(mi)

var _air: Array = []

func _build_air_traffic() -> void:
	var body_mat := StandardMaterial3D.new()
	body_mat.albedo_color = Color(0.05, 0.06, 0.09)
	body_mat.metallic = 0.6
	body_mat.roughness = 0.4
	var strip_mat := StandardMaterial3D.new()
	strip_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	strip_mat.albedo_color = Color(0.45, 0.9, 1.0)
	var tail_mat := StandardMaterial3D.new()
	tail_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	tail_mat.albedo_color = Color(1.0, 0.25, 0.3)
	var trail_mat := StandardMaterial3D.new()
	trail_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	trail_mat.albedo_color = Color(0.2, 0.7, 0.9, 0.17)
	trail_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	trail_mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	var lanes: Array = [
		[Vector3(-275, 37, -58), Vector3(275, 37, -58), 26.0],
		[Vector3(86, 45, 275), Vector3(86, 45, -275), 31.0],
		[Vector3(275, 30, 148), Vector3(-275, 30, 148), 22.0],
	]
	for li in range(lanes.size()):
		var from: Vector3 = lanes[li][0]
		var to: Vector3 = lanes[li][1]
		var dir: Vector3 = (to - from).normalized()
		var span: float = (to - from).length()
		for k in range(3):
			var root := Node3D.new()
			root.name = "AirAV"
			# v5.5: real flying-car model (Mitya Petrov, CC-BY) with
			# the light trail kept; box body is the fallback. The
			# model's nose is +Z, the AV frame flies toward -Z.
			var av_model: Node3D = ModelLoader.load_model(
				"res://assets/skf/flying_car2.glb",
				"res://assets/skf_data/flying_car2.tres")
			if av_model != null:
				av_model.rotation.y = PI
				av_model.position.y = -0.4
				root.add_child(av_model)
			else:
				var body := MeshInstance3D.new()
				var bm := BoxMesh.new()
				bm.size = Vector3(2.1, 1.0, 4.8)
				body.mesh = bm
				body.material_override = body_mat
				root.add_child(body)
				var strip := MeshInstance3D.new()
				var sm2 := BoxMesh.new()
				sm2.size = Vector3(2.14, 0.32, 2.2)
				strip.mesh = sm2
				strip.material_override = strip_mat
				strip.position = Vector3(0, 0.12, -0.9)
				root.add_child(strip)
			var tail := MeshInstance3D.new()
			var tm := BoxMesh.new()
			tm.size = Vector3(2.14, 0.22, 0.3)
			tail.mesh = tm
			tail.material_override = tail_mat
			tail.position = Vector3(0, 0.1, 2.4)
			root.add_child(tail)
			var trail := MeshInstance3D.new()
			var trm := BoxMesh.new()
			trm.size = Vector3(0.55, 0.05, 14.0)
			trail.mesh = trm
			trail.material_override = trail_mat
			trail.position = Vector3(0, 0, 9.7)
			root.add_child(trail)
			add_child(root)
			root.global_position = from
			root.look_at(from + dir, Vector3.UP)
			_air.append({
				"n": root, "from": from, "dir": dir, "span": span,
				"speed": float(lanes[li][2]) * (0.9 + 0.2 * float(k)),
				"d": span * (float(k) * 0.34 + 0.13 * float(li)),
				"ph": randf() * TAU,
			})

## v5.6: red aviation beacons on every silhouette >= 55 m, all
## pulsing off ONE shared material (real tower beacons sync the
## same way, and it costs a single material update per frame).
func _build_beacons_v56() -> void:
	_beacon_mat = StandardMaterial3D.new()
	_beacon_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_beacon_mat.albedo_color = Color(0.3, 0.03, 0.05)
	var sm := SphereMesh.new()
	sm.radius = 0.5
	sm.height = 1.0
	sm.radial_segments = 10
	sm.rings = 6
	var count: int = 0
	for b in _buildings:
		var h: float = float(b.get("height", 0.0))
		if h < 55.0 or count >= 20:
			continue
		var c: Vector3 = b["center"]
		var mi := MeshInstance3D.new()
		mi.mesh = sm
		mi.material_override = _beacon_mat
		mi.position = Vector3(c.x, c.y + h + 0.6, c.z)
		add_child(mi)
		count += 1

func _process(delta: float) -> void:
	super._process(delta)
	_beacon_t += delta
	if _beacon_mat != null:
		var ph: float = fmod(_beacon_t, 2.6)
		var k: float = clampf(1.0 - absf(ph - 0.3) / 0.3, 0.0, 1.0)
		k *= k
		_beacon_mat.albedo_color = Color(0.28 + 2.8 * k,
				0.03 + 0.12 * k, 0.05 + 0.05 * k)
	if _mega_screen_mat != null:
		var hue: float = fmod(_beacon_t * 0.025, 1.0)
		_mega_screen_mat.albedo_color = Color.from_hsv(hue, 0.22, 1.0)
	for e in _air:
		e["d"] = fmod(float(e["d"]) + float(e["speed"]) * delta,
			float(e["span"]))
		var n := e["n"] as Node3D
		var p: Vector3 = (e["from"] as Vector3) + (e["dir"] as Vector3) * float(e["d"])
		p.y += sin(Time.get_ticks_msec() * 0.001 + float(e["ph"])) * 0.35
		n.global_position = p

# --- v5.3 roadworks ---------------------------------------------------
## His 2026-11-16 report: the roads feel incomplete and the cars feel
## wrong on them. Three dressings, all derived from the layout data:
## 1) Retaining walls with a pale cap wherever a road's edge drops
##    more than ~1 m (terrace switchbacks, avenue climbs, bridge
##    parapets) — roads read as carved into the hill, not painted on.
## 2) Center dashes across the three canal bridges (the road entries
##    stop at the banks, so the baked dashes stopped too).
## 3) An asphalt apron under the skyway deck, with its own dashes —
##    the deck's underside was bare cracked lot.
## Walls are visual only; the collision heightfield is unchanged.

func _quad(st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, d: Vector3) -> void:
	st.add_vertex(a)
	st.add_vertex(b)
	st.add_vertex(c)
	st.add_vertex(a)
	st.add_vertex(c)
	st.add_vertex(d)

func _dash(st: SurfaceTool, center: Vector2, dirv: Vector2, y: float) -> void:
	var fwd := Vector3(dirv.x, 0, dirv.y) * 1.5
	var rgt := Vector3(-dirv.y, 0, dirv.x) * 0.18
	var c := Vector3(center.x, y, center.y)
	_quad(st, c - fwd - rgt, c - fwd + rgt, c + fwd + rgt, c + fwd - rgt)

func _build_roadworks_v53() -> void:
	var wall_st := SurfaceTool.new()
	wall_st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var trim_st := SurfaceTool.new()
	trim_st.begin(Mesh.PRIMITIVE_TRIANGLES)
	# 1) Retaining walls + caps along dropping road edges.
	for road in _layout["roads"]:
		if String(road["kind"]) == "deck":
			continue
		var pts: Array = road["pts"]
		var w: float = float(road["w"])
		for i in range(pts.size() - 1):
			var a := Vector2(float(pts[i][0]), float(pts[i][1]))
			var b := Vector2(float(pts[i + 1][0]), float(pts[i + 1][1]))
			var seg: Vector2 = b - a
			var seglen: float = seg.length()
			if seglen < 2.0:
				continue
			var dirv: Vector2 = seg / seglen
			var perp := Vector2(-dirv.y, dirv.x)
			var steps: int = maxi(1, int(seglen / 3.0))
			for side in [-1.0, 1.0]:
				var p_top := Vector3.ZERO
				var p_bot := Vector3.ZERO
				var p_ok: bool = false
				for k in range(steps + 1):
					var t: float = seglen * float(k) / float(steps)
					var c: Vector2 = a + dirv * t
					var e: Vector2 = c + perp * (side * (w * 0.5 + 0.15))
					var o: Vector2 = c + perp * (side * (w * 0.5 + 3.4))
					var o2: Vector2 = c + perp * (side * (w * 0.5 + 6.5))
					var h_e: float = _terrain_height(e.x, e.y)
					var h_o: float = _terrain_height(o.x, o.y)
					var ok: bool = h_e - h_o > 1.1
					var top := Vector3(e.x, h_e + 0.30, e.y)
					# The wall plane stands at the road edge but reaches
					# down to the height 6.5 m out: on a smooth bank the
					# lower part is buried in the slope and the exposed
					# face reads twice as tall (v5.3 PDCA round 1).
					var bot := Vector3(e.x, _terrain_height(o2.x, o2.y) - 0.4, e.y)
					if ok and p_ok:
						_quad(wall_st, p_top, top, bot, p_bot)
						var po := Vector3(perp.x * side * 0.45, 0, perp.y * side * 0.45)
						_quad(trim_st, p_top, p_top + po, top + po, top)
					p_top = top
					p_bot = bot
					p_ok = ok
	# 2) Dashes across the canal bridges.
	var connectors: Array = [["ns_main", "ns_south"], ["e_st", "e_south"], ["w_st", "w_south"]]
	var by_name: Dictionary = {}
	for road in _layout["roads"]:
		by_name[String(road["name"])] = road
	for pair in connectors:
		if not by_name.has(pair[0]) or not by_name.has(pair[1]):
			continue
		var npts: Array = by_name[pair[0]]["pts"]
		var spts: Array = by_name[pair[1]]["pts"]
		var a := Vector2(float(npts[npts.size() - 1][0]), float(npts[npts.size() - 1][1]))
		var b := Vector2(float(spts[0][0]), float(spts[0][1]))
		var seg: Vector2 = b - a
		var seglen: float = seg.length()
		if seglen < 4.0:
			continue
		var dirv: Vector2 = seg / seglen
		var t: float = 2.0
		while t < seglen - 1.0:
			var c: Vector2 = a + dirv * t
			_dash(trim_st, c, dirv, _terrain_height(c.x, c.y) + 0.09)
			t += 5.5
	# 3) Apron + dashes under the skyway deck.
	var ap_st := SurfaceTool.new()
	ap_st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var dp: Array = _layout["deck"]
	for i in range(dp.size() - 1):
		var a := Vector2(float(dp[i][0]), float(dp[i][1]))
		var b := Vector2(float(dp[i + 1][0]), float(dp[i + 1][1]))
		var seg: Vector2 = b - a
		var seglen: float = seg.length()
		if seglen < 2.0:
			continue
		var dirv: Vector2 = seg / seglen
		var perp := Vector2(-dirv.y, dirv.x)
		var steps: int = maxi(1, int(seglen / 6.0))
		var pl := Vector3.ZERO
		var pr := Vector3.ZERO
		for k in range(steps + 1):
			var t: float = seglen * float(k) / float(steps)
			var c: Vector2 = a + dirv * t
			var lp: Vector2 = c + perp * 13.0
			var rp: Vector2 = c - perp * 13.0
			var lv := Vector3(lp.x, _terrain_height(lp.x, lp.y) + 0.06, lp.y)
			var rv := Vector3(rp.x, _terrain_height(rp.x, rp.y) + 0.06, rp.y)
			if k > 0:
				_quad(ap_st, pl, lv, rv, pr)
			pl = lv
			pr = rv
		var td: float = 5.0
		while td < seglen - 2.0:
			var c2: Vector2 = a + dirv * td
			_dash(trim_st, c2, dirv, _terrain_height(c2.x, c2.y) + 0.12)
			td += 11.0
	var wall_mesh := MeshInstance3D.new()
	wall_mesh.name = "V53Walls"
	wall_st.generate_normals()
	wall_mesh.mesh = wall_st.commit()
	wall_mesh.material_override = _terrain_mat("WallMat")
	add_child(wall_mesh)
	var trim_mesh := MeshInstance3D.new()
	trim_mesh.name = "V53Trim"
	trim_st.generate_normals()
	trim_mesh.mesh = trim_st.commit()
	trim_mesh.material_override = _terrain_mat("LineMat")
	add_child(trim_mesh)
	var apron := MeshInstance3D.new()
	apron.name = "V53Apron"
	ap_st.generate_normals()
	apron.mesh = ap_st.commit()
	apron.material_override = _terrain_mat("RoadMat")
	add_child(apron)

# --- v5.4 shops -------------------------------------------------------
## His 2026-11-16 asks: buyable medicine, shop interiors (lots of
## them), more jobs, a pedestrian bridge with climbable stairs.
## Shops: a storefront panel on the street (door + neon sign) and a
## full interior room built 40 m below the same spot (minimap stays
## truthful; the fall-rescue is exempt while inside — see main.gd).
## main.gd reads `shop_sites` for doors, buy spots and job targets.
var shop_sites: Array = []

const SHOP_DEFS: Array = [
	{"name": "薬局ヒール堂", "kind": "pharmacy", "door": [35.5, 2.0], "face": [-1.0, 0.0],
		"color": Color(0.25, 0.95, 0.55), "clerk": "Suit",
		"items": [{"id": "medkit", "label": "医療キット", "price": 80, "heal": 60.0},
			{"id": "drink", "label": "栄養ドリンク", "price": 30, "heal": 25.0}]},
	{"name": "コンビニ ネオンマート", "kind": "mart", "door": [-35.5, -6.0], "face": [1.0, 0.0],
		"color": Color(0.25, 0.85, 1.0), "clerk": "Casual",
		"items": [{"id": "onigiri", "label": "おにぎり", "price": 15, "heal": 15.0},
			{"id": "drink", "label": "栄養ドリンク", "price": 30, "heal": 25.0}]},
	{"name": "麺屋サイバー", "kind": "ramen", "door": [-40.0, 131.5], "face": [0.0, 1.0],
		"color": Color(1.0, 0.45, 0.2), "clerk": "Worker",
		"items": [{"id": "ramen", "label": "ラーメン", "price": 50, "heal": 40.0}]},
	{"name": "カフェ ドリップ", "kind": "cafe", "door": [30.0, 131.5], "face": [0.0, 1.0],
		"color": Color(1.0, 0.8, 0.35), "clerk": "AnimatedWoman",
		"items": [{"id": "coffee", "label": "コーヒー", "price": 20, "heal": 10.0},
			{"id": "drink", "label": "栄養ドリンク", "price": 30, "heal": 25.0}]},
	# Retail frontage moves ahead of the new casino podium, keeping
	# the existing shop and delivery/errand destinations accessible.
	{"name": "電脳店デンキバ", "kind": "denki", "door": [17.0, 32.8], "face": [0.0, -1.0],
		"color": Color(0.55, 0.5, 1.0), "clerk": "SciFi", "items": []},
	{"name": "ブティック 2099", "kind": "boutique", "door": [116.5, 60.0], "face": [-1.0, 0.0],
		"color": Color(1.0, 0.4, 0.75), "clerk": "WomanCasual", "items": []},
]

const ITEM_COLORS: Dictionary = {
	"medkit": Color(0.95, 0.25, 0.3), "drink": Color(0.3, 0.85, 1.0),
	"onigiri": Color(0.9, 0.92, 0.95), "ramen": Color(1.0, 0.55, 0.2),
	"coffee": Color(0.65, 0.42, 0.25),
}

const CLERKS: Dictionary = {
	"Suit": ["res://assets/people_q/opt/Suit.glb", "res://assets/people_data/Suit.tres"],
	"Casual": ["res://assets/people_q/opt/Casual.glb", "res://assets/people_data/Casual.tres"],
	"Worker": ["res://assets/people_q/opt/Worker.glb", "res://assets/people_data/Worker.tres"],
	"AnimatedWoman": ["res://assets/people_q/opt/AnimatedWoman.glb", "res://assets/people_data/AnimatedWoman.tres"],
	"SciFi": ["res://assets/people_q/opt/SciFi.glb", "res://assets/people_data/SciFi.tres"],
	"WomanCasual": ["res://assets/people_q/opt/WomanCasual.glb", "res://assets/people_data/WomanCasual.tres"],
}

func _label3d(text: String, pos: Vector3, size: int, color: Color, parent: Node) -> Label3D:
	var l := Label3D.new()
	l.text = text
	l.font = _font
	l.font_size = size
	l.modulate = color
	l.outline_size = 8
	l.outline_modulate = Color(0, 0, 0, 0.85)
	l.billboard = BaseMaterial3D.BILLBOARD_DISABLED
	l.position = pos
	parent.add_child(l)
	return l

func _build_shops() -> void:
	shop_sites.clear()
	var wall_mat := _mat(Color(0.10, 0.11, 0.14), 0.0, 0.9)
	var floor_mat := _mat(Color(0.16, 0.17, 0.20), 0.0, 0.6)
	var dark_mat := _mat(Color(0.05, 0.05, 0.08), 0.0, 0.9)
	var shelf_mat := _mat(Color(0.13, 0.14, 0.18), 0.0, 0.8)
	for def in SHOP_DEFS:
		var color: Color = def["color"]
		var face := Vector2(float(def["face"][0]), float(def["face"][1]))
		var door_xz := Vector2(float(def["door"][0]), float(def["door"][1]))
		var gy: float = _terrain_height(door_xz.x, door_xz.y)
		var accent := _mat(color, 1.6, 0.5)
		# --- street storefront panel ---
		var panel := Node3D.new()
		panel.position = Vector3(door_xz.x, gy, door_xz.y)
		panel.rotation.y = atan2(face.x, face.y)
		add_child(panel)
		var denki_front: Node3D = null
		if def["kind"] == "denki":
			denki_front = ModelLoader.load_model("res://assets/models/denki_front.glb")
		if denki_front != null:
			denki_front.name = "DenkiFront"
			panel.add_child(denki_front)
			var body := StaticBody3D.new()
			var collision := CollisionShape3D.new()
			var shape := BoxShape3D.new()
			shape.size = Vector3(7.5, 4.6, 0.5)
			collision.shape = shape
			collision.position.y = 2.3
			body.add_child(collision)
			panel.add_child(body)
			var light := OmniLight3D.new()
			light.position = Vector3(0, 3.25, 0.95)
			light.light_color = Color(1, 0.73, 0.48)
			light.light_energy = 1.2
			light.omni_range = 5.5
			light.distance_fade_enabled = true
			light.distance_fade_begin = 22.0
			panel.add_child(light)
		else:
			_box(panel, Vector3(7.5, 4.6, 0.5), Vector3(0, 2.3, 0), _mat(Color(0.22, 0.24, 0.30), 0.0, 0.8), true)
			_box(panel, Vector3(7.5, 0.9, 0.56), Vector3(0, 4.15, 0), accent)
			_box(panel, Vector3(1.7, 2.7, 0.14), Vector3(0, 1.35, 0.28), _mat(Color(0.30, 0.45, 0.60), 0.35, 0.25))
			_box(panel, Vector3(2.3, 2.9, 0.1), Vector3(-2.2, 1.45, 0.27), _mat(Color(0.38, 0.55, 0.72), 0.3, 0.2))
			_box(panel, Vector3(2.3, 2.9, 0.1), Vector3(2.2, 1.45, 0.27), _mat(Color(0.38, 0.55, 0.72), 0.3, 0.2))
		var sign_l := _label3d(String(def["name"]), Vector3(0, 4.15, 0.5), 110, Color(1, 1, 1), panel)
		sign_l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		# --- interior room, 40 m below the shop ---
		var c := Vector3(door_xz.x, -40.0, door_xz.y)
		var W: float = 18.0
		var D: float = 12.0
		var H: float = 4.0
		_box(self, Vector3(W, 0.3, D), c + Vector3(0, -0.15, 0), floor_mat, true)
		_box(self, Vector3(W, 0.3, D), c + Vector3(0, H + 0.15, 0), dark_mat, true)
		_box(self, Vector3(W, H, 0.4), c + Vector3(0, H * 0.5, -D * 0.5), wall_mat, true)
		_box(self, Vector3(W, H, 0.4), c + Vector3(0, H * 0.5, D * 0.5), wall_mat, true)
		_box(self, Vector3(0.4, H, D), c + Vector3(-W * 0.5, H * 0.5, 0), wall_mat, true)
		_box(self, Vector3(0.4, H, D), c + Vector3(W * 0.5, H * 0.5, 0), wall_mat, true)
		# colour stripe + ceiling light panels + one warm light
		_box(self, Vector3(W - 0.8, 0.28, 0.1), c + Vector3(0, 2.7, -D * 0.5 + 0.26), accent)
		_box(self, Vector3(W - 0.8, 0.28, 0.1), c + Vector3(0, 2.7, D * 0.5 - 0.26), accent)
		var lamp_mat := _mat(Color(0.95, 0.97, 1.0), 2.2, 0.4)
		_box(self, Vector3(3.2, 0.08, 1.4), c + Vector3(-4, H - 0.05, 0), lamp_mat)
		_box(self, Vector3(3.2, 0.08, 1.4), c + Vector3(4, H - 0.05, 0), lamp_mat)
		var omni := OmniLight3D.new()
		omni.position = c + Vector3(0, H - 0.6, 0)
		omni.light_color = Color(1.0, 0.92, 0.8)
		omni.light_energy = 1.35
		omni.omni_range = 11.0
		add_child(omni)
		# name plate over the counter wall
		var plate := _label3d(String(def["name"]), c + Vector3(0, 3.1, -D * 0.5 + 0.45), 72, color, self)
		plate.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		# --- furniture by kind ---
		var kind: String = String(def["kind"])
		if kind == "ramen" or kind == "cafe":
			for tx in [-5.5, 0.0, 5.5]:
				for tz in [-1.5, 2.2]:
					_box(self, Vector3(1.5, 0.09, 1.5), c + Vector3(tx, 0.78, tz), _mat(Color(0.3, 0.22, 0.16), 0.0, 0.6), true)
					_box(self, Vector3(0.18, 0.75, 0.18), c + Vector3(tx, 0.38, tz), dark_mat)
					_box(self, Vector3(0.45, 0.5, 0.45), c + Vector3(tx - 1.15, 0.25, tz), shelf_mat)
					_box(self, Vector3(0.45, 0.5, 0.45), c + Vector3(tx + 1.15, 0.25, tz), shelf_mat)
		else:
			for row in range(2):
				for sx in range(3):
					var sp := c + Vector3(-5.6 + float(sx) * 5.6, 0, -1.2 + float(row) * 3.4)
					_box(self, Vector3(3.4, 1.7, 0.7), sp + Vector3(0, 0.85, 0), shelf_mat, true)
					for lvl in range(3):
						for bxi in range(4):
							var tint: Color = color.lerp(Color(0.9, 0.9, 0.95), _rng.randf() * 0.45)
							_box(self, Vector3(0.55, 0.34, 0.4),
								sp + Vector3(-1.25 + float(bxi) * 0.82, 0.45 + float(lvl) * 0.52, 0.42),
								_mat(tint, 0.25, 0.7))
		# --- counter + clerk ---
		var counter_pos := c + Vector3(0, 0, -D * 0.5 + 1.6)
		_box(self, Vector3(6.0, 1.05, 0.9), counter_pos + Vector3(0, 0.52, 0), _mat(Color(0.2, 0.21, 0.26), 0.0, 0.5), true)
		_box(self, Vector3(6.2, 0.09, 1.05), counter_pos + Vector3(0, 1.09, 0), accent)
		var clerk_def: Array = CLERKS[String(def["clerk"])]
		var clerk: Node3D = ModelLoader.load_model(String(clerk_def[0]), String(clerk_def[1]))
		if clerk != null:
			clerk.position = counter_pos + Vector3(0, 0, -1.05)
			clerk.rotation.y = 0.0
			add_child(clerk)
			var ap: AnimationPlayer = _find_ap(clerk)
			if ap != null:
				for an in ap.get_animation_list():
					if "Idle" in String(an):
						ap.play(an)
						break
		# --- buy displays ---
		var buys: Array = []
		var items: Array = def["items"]
		for ii in range(items.size()):
			var it: Dictionary = items[ii]
			var bp := c + Vector3(-1.6 + float(ii) * 3.2, 0, -D * 0.5 + 3.1)
			_box(self, Vector3(0.6, 0.95, 0.6), bp + Vector3(0, 0.47, 0), shelf_mat, true)
			var icol: Color = ITEM_COLORS[String(it["id"])]
			_box(self, Vector3(0.36, 0.36, 0.36), bp + Vector3(0, 1.2, 0), _mat(icol, 0.9, 0.4))
			var bl := _label3d("%s €$%d" % [String(it["label"]), int(it["price"])], bp + Vector3(0, 1.75, 0), 44, Color(1, 1, 1), self)
			bl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
			var bd: Dictionary = it.duplicate()
			bd["pos"] = bp
			buys.append(bd)
		# --- exit door (entry wall, +z side) ---
		var exit_pos := c + Vector3(0, 0, D * 0.5 - 1.1)
		_box(self, Vector3(1.9, 2.8, 0.12), c + Vector3(0, 1.4, D * 0.5 - 0.22), _mat(Color(0.4, 0.7, 0.9), 0.8, 0.3))
		var el := _label3d("出口 EXIT", exit_pos + Vector3(0, 2.6, -0.4), 48, Color(0.7, 0.95, 1.0), self)
		el.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		shop_sites.append({
			"name": String(def["name"]), "kind": kind,
			"door_pos": Vector3(door_xz.x, gy, door_xz.y) + Vector3(face.x, 0, face.y) * 2.2,
			"street_pos": Vector3(door_xz.x, gy, door_xz.y),
			"enter_pos": c + Vector3(0, 0.35, D * 0.5 - 2.2),
			"exit_pos": exit_pos,
			"counter_pos": counter_pos + Vector3(0, 0, 1.2),
			"buys": buys,
		})

func _find_ap(n: Node) -> AnimationPlayer:
	if n is AnimationPlayer:
		return n
	for ch in n.get_children():
		var r: AnimationPlayer = _find_ap(ch)
		if r != null:
			return r
	return null

# --- v5.4 pedestrian bridge -------------------------------------------
## A footbridge over the canal at x = -60: ramped stairs (step visuals
## over a walkable ramp slope), a flat span at +3.2 m, light-strip
## railings. All collision is simple boxes in one static body.
func _build_footbridge() -> void:
	var body := StaticBody3D.new()
	body.name = "FootbridgeBody"
	add_child(body)
	# NOTE: the terrain's DeckMat/LineMat sample white on plain boxes
	# (they are tuned for the terrain mesh) — the bridge uses its own
	# dark materials (v54 photo PDCA).
	var deck_mat := _mat(Color(0.16, 0.18, 0.22), 0.0, 0.85)
	var trim_mat := _mat(Color(0.35, 0.38, 0.44), 0.0, 0.7)
	var rail_mat := _mat(Color(0.3, 0.85, 1.0), 1.4, 0.4)
	var X: float = -60.0
	var TOP: float = 3.2
	# span (z 167..191) + ramps. The ramps are lengthened and sunk so
	# their top surface lands exactly at span height UNDER the span
	# end: the first build left a 14 cm lip at the junction whose end
	# edge wedged the walking capsule (v54 bridge probe).
	_add_span(body, Vector3(X, TOP - 0.18, 179), Vector3(3.4, 0.36, 24.5), deck_mat)
	var ang: float = atan2(TOP, 13.0)
	_add_span(body, Vector3(X, 1.25, 159.67), Vector3(3.4, 0.36, 14.6), deck_mat, -ang)
	_add_span(body, Vector3(X, 1.25, 198.33), Vector3(3.4, 0.36, 14.6), deck_mat, ang)
	# step visuals on the ramps (collision is the ramp beneath)
	for s in range(11):
		var zk: float = 155.0 + float(s) * 1.06
		_box(self, Vector3(3.4, 0.14, 1.16), Vector3(X, 3.23 - (166.75 - zk) * 0.2462, zk), trim_mat)
		var zk2: float = 192.2 + float(s) * 1.06
		_box(self, Vector3(3.4, 0.14, 1.16), Vector3(X, 3.23 - (zk2 - 191.25) * 0.2462, zk2), trim_mat)
	# railings: posts + glowing top rail, span and ramps
	for side in [-1.0, 1.0]:
		_add_span(body, Vector3(X + side * 1.62, TOP + 0.5, 179), Vector3(0.09, 1.0, 24.5), rail_mat)
		_add_span(body, Vector3(X + side * 1.62, 1.77, 159.67), Vector3(0.09, 1.0, 14.6), rail_mat, -ang)
		_add_span(body, Vector3(X + side * 1.62, 1.77, 198.33), Vector3(0.09, 1.0, 14.6), rail_mat, ang)
		for pz in [156.0, 164.0, 172.0, 179.0, 186.0, 194.0, 202.0]:
		# (posts are visual only)
			pass
		for pz2 in [158.0, 166.0, 174.0, 182.0, 190.0, 198.0]:
			var gy2: float = TOP * clampf((pz2 - 154.0) / 13.0, 0.0, 1.0) if pz2 < 179.0 else TOP * clampf((204.0 - pz2) / 13.0, 0.0, 1.0)
			_box(self, Vector3(0.09, 1.0, 0.09), Vector3(X + side * 1.62, gy2 + 0.5, pz2), rail_mat)
	# walking-surface slabs in the road PBR material: plain _mat top
	# faces blow out to white on the software-GL check pipeline (the
	# v5.3 apron proved RoadMat renders true on flat boxes).
	var road_mat := _terrain_mat("RoadMat")
	_box(self, Vector3(3.4, 0.05, 24.5), Vector3(X, TOP + 0.02, 179), road_mat)
	var slab1 := _box(self, Vector3(3.4, 0.05, 14.6), Vector3(X, 1.28, 159.67), road_mat)
	slab1.rotation.x = -ang
	slab1.position.y += 0.21
	var slab2 := _box(self, Vector3(3.4, 0.05, 14.6), Vector3(X, 1.28, 198.33), road_mat)
	slab2.rotation.x = ang
	slab2.position.y += 0.21
	# lamps at both span ends + a name sign
	for lz in [168.0, 190.0]:
		_box(self, Vector3(0.12, 2.6, 0.12), Vector3(X - 1.45, TOP + 1.3, lz), _mat(Color(0.1, 0.1, 0.12), 0.0, 0.7))
		_box(self, Vector3(0.4, 0.18, 0.4), Vector3(X - 1.45, TOP + 2.65, lz), _mat(Color(1.0, 0.95, 0.8), 2.0, 0.4))
	var sl := _label3d("歩道橋", Vector3(X, TOP + 1.7, 166.2), 56, Color(0.65, 0.95, 1.0), self)
	sl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER

func _add_span(body: StaticBody3D, center: Vector3, size: Vector3, mat: Material, rot_x: float = 0.0) -> void:
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = size
	mi.mesh = bm
	mi.material_override = mat
	mi.position = center
	mi.rotation.x = rot_x
	add_child(mi)
	var cs := CollisionShape3D.new()
	var shape := BoxShape3D.new()
	shape.size = size
	cs.shape = shape
	cs.position = center
	cs.rotation.x = rot_x
	body.add_child(cs)

# ------------------------------------------------------------------
# v5.9: facade greebles (AC units + drain pipes as MultiMeshes),
# a second, farther skyline ring textured with the new window
# tiles, and ground variation (soft grime blotches + rain
# puddles) to break the PBR tiling monotony.
# ------------------------------------------------------------------

var greeble_count_v59: int = 0
var skyline59_count: int = 0
var puddle_count_v59: int = 0
var blotch_count_v59: int = 0

func _mm_emit(name: String, mesh: Mesh, mat: Material,
		xforms: Array[Transform3D], colors: Array[Color] = [],
		shadow_off: bool = false) -> void:
	if xforms.is_empty():
		return
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	if not colors.is_empty():
		mm.use_colors = true
	mm.mesh = mesh
	mm.instance_count = xforms.size()
	for i in range(xforms.size()):
		mm.set_instance_transform(i, xforms[i])
		if not colors.is_empty():
			mm.set_instance_color(i, colors[i])
	var mmi := MultiMeshInstance3D.new()
	mmi.name = name
	mmi.multimesh = mm
	mmi.material_override = mat
	if shadow_off:
		mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mmi)

func _build_greebles_v59() -> void:
	var ac_xf: Array[Transform3D] = []
	var fan_xf: Array[Transform3D] = []
	var pipe_xf: Array[Transform3D] = []
	var grng := RandomNumberGenerator.new()
	grng.seed = 5901
	# Face table: [yaw offset, is_z_face, sign]
	var faces: Array = [
		[0.0, true, 1.0], [PI, true, -1.0],
		[PI * 0.5, false, 1.0], [-PI * 0.5, false, -1.0]]
	for b in _buildings:
		if ac_xf.size() + fan_xf.size() + pipe_xf.size() >= 348:
			break
		if not b.has("rot") or bool(b.get("fixed", false)):
			continue
		var c: Vector3 = b["center"]
		var fp: Vector2 = b["fp"]
		var h: float = float(b["height"])
		if h < 9.0 or h > 70.0 or fp.x < 8.0 or fp.y < 8.0:
			continue
		if grng.randf() < 0.30:
			continue
		var rot: float = float(b["rot"])
		var rb := Basis(Vector3.UP, rot)
		var n_ac: int = 1 + (1 if grng.randf() < 0.5 else 0)
		var used: Array = []
		for k in range(n_ac):
			var fi: int = grng.randi() % 4
			if fi in used:
				continue
			used.append(fi)
			var f: Array = faces[fi]
			var yaw: float = rot + float(f[0])
			var is_z: bool = f[1]
			var sgn: float = f[2]
			var half_face: float = (fp.y if is_z else fp.x) * 0.5
			var along_half: float = (fp.x if is_z else fp.y) * 0.5
			var along: float = grng.randf_range(-along_half + 1.3, along_half - 1.3)
			var ay: float = grng.randf_range(3.2, minf(h - 1.6, 26.0))
			var lp: Vector3 = (Vector3(along, ay, sgn * half_face) if is_z
				else Vector3(sgn * half_face, ay, along))
			var nrm: Vector3 = Vector3(0, 0, sgn) if is_z else Vector3(sgn, 0, 0)
			var ac_pos: Vector3 = c + rb * (lp + nrm * 0.19)
			ac_xf.append(Transform3D(
				Basis(Vector3.UP, yaw) * Basis.from_scale(Vector3(0.95, 0.7, 0.42)),
				ac_pos))
			var fan_pos: Vector3 = c + rb * (lp + nrm * 0.43)
			fan_xf.append(Transform3D(
				Basis(Vector3.UP, yaw) * Basis(Vector3.RIGHT, PI * 0.5) * Basis.from_scale(Vector3(0.56, 0.05, 0.56)),
				fan_pos))
		if grng.randf() < 0.45:
			var f2: Array = faces[grng.randi() % 4]
			var is_z2: bool = f2[1]
			var sgn2: float = f2[2]
			var half_face2: float = (fp.y if is_z2 else fp.x) * 0.5
			var along_half2: float = (fp.x if is_z2 else fp.y) * 0.5
			var along2: float = (along_half2 - 0.9) * (1.0 if grng.randf() < 0.5 else -1.0)
			var len: float = h * grng.randf_range(0.5, 0.85)
			var lp2: Vector3 = (Vector3(along2, 0, sgn2 * half_face2) if is_z2
				else Vector3(sgn2 * half_face2, 0, along2))
			var nrm2: Vector3 = Vector3(0, 0, sgn2) if is_z2 else Vector3(sgn2, 0, 0)
			var pp: Vector3 = c + rb * (lp2 + nrm2 * 0.15)
			pp.y = c.y + len * 0.5
			pipe_xf.append(Transform3D(
				Basis.from_scale(Vector3(0.17, len, 0.17)), pp))
	greeble_count_v59 = ac_xf.size() + fan_xf.size() + pipe_xf.size()
	var ac_mesh := BoxMesh.new()
	ac_mesh.size = Vector3.ONE
	var ac_mat := StandardMaterial3D.new()
	ac_mat.albedo_color = Color(0.40, 0.42, 0.46)
	ac_mat.roughness = 0.55
	ac_mat.metallic = 0.3
	_mm_emit("GreebleAC", ac_mesh, ac_mat, ac_xf)
	var fan_mesh := CylinderMesh.new()
	fan_mesh.top_radius = 0.5
	fan_mesh.bottom_radius = 0.5
	fan_mesh.height = 1.0
	fan_mesh.radial_segments = 12
	var fan_mat := StandardMaterial3D.new()
	fan_mat.albedo_color = Color(0.15, 0.16, 0.18)
	fan_mat.roughness = 0.75
	_mm_emit("GreebleFan", fan_mesh, fan_mat, fan_xf)
	var pipe_mesh := CylinderMesh.new()
	pipe_mesh.top_radius = 0.5
	pipe_mesh.bottom_radius = 0.5
	pipe_mesh.height = 1.0
	pipe_mesh.radial_segments = 8
	var pipe_mat := StandardMaterial3D.new()
	pipe_mat.albedo_color = Color(0.22, 0.23, 0.26)
	pipe_mat.roughness = 0.5
	pipe_mat.metallic = 0.45
	_mm_emit("GreeblePipe", pipe_mesh, pipe_mat, pipe_xf)

## Box ArrayMesh whose UVs are pre-scaled (ru x rv repeats baked
## in) so the shared unit-box MultiMesh trick keeps real-world
## window sizes without touching uv1_scale (llvmpipe trap).
func _skyline_box_mesh(ru: float, rv: float) -> ArrayMesh:
	var bm := BoxMesh.new()
	bm.size = Vector3.ONE
	var arrays: Array = bm.surface_get_arrays(0)
	var uvs: PackedVector2Array = arrays[Mesh.ARRAY_TEX_UV]
	for i in range(uvs.size()):
		uvs[i] = Vector2(uvs[i].x * ru, uvs[i].y * rv)
	arrays[Mesh.ARRAY_TEX_UV] = uvs
	var am := ArrayMesh.new()
	am.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return am

func _build_skyline_v59() -> void:
	# Second backdrop ring, FARTHER and taller than the v4 ring,
	# textured with the new window tiles (darkened to silhouettes).
	# Three size classes, one MultiMesh each; no collision, no
	# shadow casting — fog does the depth cueing.
	var classes: Array = [
		# [uv repeats, dark material source]
		[Vector2(5.0, 7.0), "BldEntA"],
		[Vector2(7.5, 12.0), "BldKitA"],
		[Vector2(9.5, 21.0), "BldMilA"]]
	var srng := RandomNumberGenerator.new()
	srng.seed = 5902
	var per_class: Array = [[], [], []]
	var ang: float = 0.0
	var idx: int = 0
	while ang < TAU and idx < 56:
		var r: float = srng.randf_range(380.0, 650.0)
		var pos := Vector3(cos(ang) * r, 0, sin(ang) * r)
		var ci: int = idx % 3
		var w: float = srng.randf_range(30.0, 68.0)
		var h: float = srng.randf_range(60.0, 210.0)
		if idx % 8 == 3:
			h = srng.randf_range(230.0, 300.0)
			ci = 2
		var rot: float = srng.randf() * PI
		var xf := Transform3D(
			Basis.from_euler(Vector3(0, rot, 0)) * Basis.from_scale(Vector3(w, h, w)),
			Vector3(pos.x, h * 0.5 - 2.0, pos.z))
		(per_class[ci] as Array).append(xf)
		ang += srng.randf_range(0.09, 0.16)
		idx += 1
	skyline59_count = idx
	for ci in range(3):
		var src: StandardMaterial3D = _bld_mats[String(classes[ci][1])]
		var dm := StandardMaterial3D.new()
		dm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		dm.albedo_texture = src.albedo_texture
		dm.albedo_color = Color(0.30, 0.33, 0.40)
		dm.texture_repeat = true
		dm.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
		var reps: Vector2 = classes[ci][0]
		var mmi := MultiMeshInstance3D.new()
		mmi.name = "Skyline59_%d" % ci
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.mesh = _skyline_box_mesh(reps.x, reps.y)
		var arr: Array = per_class[ci]
		mm.instance_count = arr.size()
		for i in range(arr.size()):
			mm.set_instance_transform(i, arr[i])
		mmi.multimesh = mm
		mmi.material_override = dm
		mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(mmi)

var _blotch_tex: ImageTexture

func _blotch_texture() -> ImageTexture:
	if _blotch_tex != null:
		return _blotch_tex
	var s: int = 256
	var img := Image.create(s, s, false, Image.FORMAT_RGBA8)
	img.fill(Color(1, 1, 1, 0))
	var brng := RandomNumberGenerator.new()
	brng.seed = 5904
	for b in range(24):
		var cx: float = brng.randf_range(30.0, s - 30.0)
		var cy: float = brng.randf_range(30.0, s - 30.0)
		var rad: float = brng.randf_range(16.0, 58.0)
		var peak: float = brng.randf_range(0.25, 0.55)
		var x0: int = maxi(0, int(cx - rad))
		var x1: int = mini(s - 1, int(cx + rad))
		var y0: int = maxi(0, int(cy - rad))
		var y1: int = mini(s - 1, int(cy + rad))
		for y in range(y0, y1 + 1):
			for x in range(x0, x1 + 1):
				var d: float = Vector2(x - cx, y - cy).length() / rad
				if d >= 1.0:
					continue
				var a: float = pow(1.0 - d, 2.0) * peak
				var px: Color = img.get_pixel(x, y)
				px.a = minf(1.0, px.a + a)
				img.set_pixel(x, y, px)
	_blotch_tex = ImageTexture.create_from_image(img)
	return _blotch_tex

# Keep generic city decals off the casino approach and its road edge.
const CASINO_APPROACH := Rect2(9, 22, 37, 13)

func _build_ground_v59() -> void:
	var grng := RandomNumberGenerator.new()
	grng.seed = 5903
	# --- grime blotches: large soft dark patches that break the
	# 4-5 m PBR tiling rhythm at street distance.
	var bmat := StandardMaterial3D.new()
	bmat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	bmat.albedo_texture = _blotch_texture()
	bmat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	bmat.vertex_color_use_as_albedo = true
	bmat.albedo_color = Color(1, 1, 1)
	var plane := PlaneMesh.new()
	plane.size = Vector2(1, 1)
	var bxf: Array[Transform3D] = []
	var bcol: Array[Color] = []
	var tries: int = 0
	while bxf.size() < 16 and tries < 60:
		tries += 1
		var px: float = grng.randf_range(-205.0, 205.0)
		var pz: float = grng.randf_range(-205.0, 205.0)
		var h0: float = _terrain_height(px, pz)
		if h0 < -1.0:
			continue  # canal
		var sc: float = grng.randf_range(17.0, 40.0)
		if CASINO_APPROACH.grow(sc * 0.75).has_point(Vector2(px, pz)):
			continue
		var flat_ok: bool = true
		for o in [Vector2(sc * 0.3, 0), Vector2(-sc * 0.3, 0),
				Vector2(0, sc * 0.3), Vector2(0, -sc * 0.3)]:
			if absf(_terrain_height(px + o.x, pz + o.y) - h0) > 0.9:
				flat_ok = false
				break
		if not flat_ok:
			continue
		var yaw: float = grng.randf() * TAU
		bxf.append(Transform3D(
			Basis(Vector3.UP, yaw) * Basis.from_scale(
				Vector3(sc, 1, sc * grng.randf_range(0.6, 1.0))),
			Vector3(px, h0 + 0.055, pz)))
		bcol.append(Color(0.04, 0.04, 0.05, grng.randf_range(0.30, 0.5)))
	blotch_count_v59 = bxf.size()
	_mm_emit("GrimeBlotches", plane, bmat, bxf, bcol, true)
	# --- rain puddles: smooth dark ellipses on flat road segments
	# and the plaza; roughness ~0 catches the moon as a sheen.
	var pmat := StandardMaterial3D.new()
	pmat.albedo_texture = _soft_pool_texture()
	pmat.albedo_color = Color(0.06, 0.08, 0.11, 0.88)
	pmat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	pmat.roughness = 0.06
	var pxf: Array[Transform3D] = []
	for r in _layout["roads"]:
		if pxf.size() >= 36:
			break
		var pts: Array = r["pts"]
		var w: float = float(r["w"])
		for i in range(pts.size() - 1):
			if pxf.size() >= 36:
				break
			if grng.randf() < 0.45:
				continue
			var a := Vector2(float(pts[i][0]), float(pts[i][1]))
			var b2 := Vector2(float(pts[i + 1][0]), float(pts[i + 1][1]))
			var ha: float = _terrain_height(a.x, a.y)
			var hb: float = _terrain_height(b2.x, b2.y)
			if ha > 1.2 or hb > 1.2 or absf(ha - hb) > 0.8:
				continue  # climbing / terrace roads stay dry
			var t: float = grng.randf_range(0.25, 0.75)
			var mid: Vector2 = a.lerp(b2, t)
			var dir: Vector2 = (b2 - a).normalized()
			var side := Vector2(-dir.y, dir.x) * grng.randf_range(-w * 0.22, w * 0.22)
			var pp := Vector3(mid.x + side.x, 0, mid.y + side.y)
			if CASINO_APPROACH.grow(4.0).has_point(Vector2(pp.x, pp.z)):
				continue
			pp.y = _terrain_height(pp.x, pp.z) + 0.10
			var yaw2: float = atan2(dir.x, dir.y) + grng.randf_range(-0.4, 0.4)
			pxf.append(Transform3D(
				Basis(Vector3.UP, yaw2) * Basis.from_scale(Vector3(
					grng.randf_range(2.4, 5.5), 1, grng.randf_range(1.2, 2.8))),
				pp))
	for k in range(8):
		if pxf.size() >= 44:
			break
		var ang: float = grng.randf() * TAU
		var rad: float = grng.randf_range(9.0, 30.0)
		var pp := Vector3(cos(ang) * rad, 0.10, sin(ang) * rad)
		if CASINO_APPROACH.grow(4.0).has_point(Vector2(pp.x, pp.z)):
			continue
		pxf.append(Transform3D(
			Basis(Vector3.UP, grng.randf() * TAU) * Basis.from_scale(Vector3(
				grng.randf_range(2.5, 6.0), 1, grng.randf_range(1.4, 3.0))),
			pp))
	puddle_count_v59 = pxf.size()
	_mm_emit("RainPuddles", plane, pmat, pxf, [], true)

# --- v6.0 casino: CASINO NEON PEARL ------------------------------------
## His 2026-11-21 ask: an Okada-Manila-style casino — real poker,
## roulette and blackjack, bodyguards, an information desk and a
## cashier cage. Plan: design/casino_plan.md. The casino rides the
## shop system (a shop_sites entry with kind "casino") but the room
## is 88x58 m at y=-60 (the six small shops sit at y=-40), entered
## through a grand facade on the plaza's south row. All game logic
## lives in casino/*_logic.gd; the panels live in casino/casino_ui.gd.
const CasinoExterior := preload("res://casino/casino_exterior.gd")
const CASINO_DOOR := Vector2(28.0, 35.5)
const CASINO_FACE := Vector2(0.0, -1.0)

func _casino_repeated_boxes(size: Vector3, positions: Array[Vector3], material: Material) -> void:
	var mesh := BoxMesh.new()
	mesh.size = size
	mesh.material = material
	var batch := MultiMesh.new()
	batch.transform_format = MultiMesh.TRANSFORM_3D
	batch.mesh = mesh
	batch.instance_count = positions.size()
	for i in positions.size():
		batch.set_instance_transform(i, Transform3D(Basis.IDENTITY, positions[i]))
	var instance := MultiMeshInstance3D.new()
	instance.multimesh = batch
	add_child(instance)

func _build_lift_landing(at: Vector3, floor_name: String, metal: Material, signal_mat: Material) -> Dictionary:
	var landing := Node3D.new()
	landing.position = at
	add_child(landing)
	var backing := _mat(Color(0.095, 0.085, 0.11), 0.06)
	_box(landing, Vector3(3.1, 3.0, 0.18), Vector3(0, 1.5, 1.45), backing, true)
	_box(landing, Vector3(3.3, 0.18, 1.65), Vector3(0, 2.95, 0.72), metal)
	for side in [-1.0, 1.0]:
		_box(landing, Vector3(0.22, 3.0, 1.65), Vector3(side * 1.47, 1.5, 0.72), metal, true)
		_box(landing, Vector3(0.10, 0.33, 0.18), Vector3(side * 1.55, 1.2, -0.16), signal_mat)
	var leaves: Array[Node3D] = []
	for side in [-1.0, 1.0]:
		leaves.append(_box(landing, Vector3(1.29, 2.78, 0.13), Vector3(side * 0.65, 1.4, 0), metal))
	var sign := _label3d(floor_name, Vector3(0, 3.15, -0.12), 55, Color(1.0, 0.82, 0.5), landing)
	sign.rotation.y = PI
	return {"doors": leaves, "arrival": landing.to_global(Vector3(0, 0.35, -1.75))}

func _build_casino() -> void:
	var C := Vector3(CASINO_DOOR.x, -60.0, CASINO_DOOR.y)
	var gy: float = _terrain_height(CASINO_DOOR.x, CASINO_DOOR.y)
	# --- materials ---
	var wall_mat := _mat(Color(0.23, 0.105, 0.17), 0.0, 0.83)        # deep plum
	var wall2_mat := _mat(Color(0.15, 0.09, 0.22), 0.0, 0.95)
	var gold_mat := _mat(Color(0.86, 0.62, 0.29), 0.12, 0.36)
	gold_mat.metallic = 0.47
	gold_mat.metallic_specular = 0.7
	var pink_glow := _mat(Color(1.0, 0.25, 0.65), 1.5, 0.5)
	var cyan_glow := _mat(Color(0.3, 0.9, 1.0), 1.3, 0.5)
	var dark_mat := _mat(Color(0.04, 0.03, 0.06), 0.0, 0.95)
	var ceil_mat := _mat(Color(0.23, 0.16, 0.19), 0.0, 0.8)
	var lamp_mat := _mat(Color(1.0, 0.9, 0.7), 1.9, 0.4)
	var glass_mat := StandardMaterial3D.new()
	glass_mat.albedo_color = Color(0.55, 0.75, 0.9, 0.16)
	glass_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	glass_mat.metallic = 0.4
	glass_mat.roughness = 0.15
	var carpet_tex: Texture2D = TextureLoader.load_tex(
		"res://assets/textures/casino_carpet.jpg", "res://assets/texture_data/casino_carpet.tres")
	var carpet_mat := StandardMaterial3D.new()
	carpet_mat.albedo_color = Color(1.34, 1.21, 1.3)
	carpet_mat.roughness = 0.96
	if carpet_tex != null:
		carpet_mat.albedo_texture = carpet_tex
		carpet_mat.uv1_triplanar = true
		carpet_mat.uv1_scale = Vector3(0.16, 0.16, 0.16)
	var pit_mat := _mat(Color(0.31, 0.12, 0.2), 0.0, 0.95)
	# local -> world helper (interior local origin = C, x east, z south)
	var L := func(lx: float, ly: float, lz: float) -> Vector3:
		return C + Vector3(lx, ly, lz)
	# A dedicated landmark replaces the shallow frontage. Its footprint is
	# reserved above in _build_plots so old towers cannot intersect it.
	var exterior := CasinoExterior.new()
	exterior.position = Vector3(CASINO_DOOR.x, gy, CASINO_DOOR.y - 2.1)
	add_child(exterior)
	exterior.build(_font)
	# --- interior shell: floor / ceiling / walls (88 x 58, h 8) ---
	_box(self, Vector3(88.0, 0.3, 58.0), L.call(0, -0.15, 0), carpet_mat, true)
	_box(self, Vector3(64.0, 0.06, 30.0), L.call(-4, 0.03, 0), pit_mat)  # pit inlay
	_box(self, Vector3(88.0, 0.3, 58.0), L.call(0, 8.15, 0), ceil_mat, true)
	_box(self, Vector3(88.0, 8.0, 0.4), L.call(0, 4.0, -29.0), wall_mat, true)
	_box(self, Vector3(88.0, 8.0, 0.4), L.call(0, 4.0, 29.0), wall_mat, true)
	_box(self, Vector3(0.4, 8.0, 58.0), L.call(-44.0, 4.0, 0), wall_mat, true)
	_box(self, Vector3(0.4, 8.0, 58.0), L.call(44.0, 4.0, 0), wall_mat, true)
	# gold trim line + pink vertical light strips on the long walls
	for wz in [-28.75, 28.75]:
		_box(self, Vector3(87.6, 0.22, 0.1), L.call(0, 3.1, wz), gold_mat)
		_box(self, Vector3(87.6, 0.18, 0.1), L.call(0, 6.4, wz), pink_glow)
		for wx in range(-40, 41, 8):
			_box(self, Vector3(0.3, 5.6, 0.1), L.call(float(wx), 3.4, wz), _mat(Color(0.9, 0.3, 0.6), 0.9, 0.5))
	for wx2 in [-43.75, 43.75]:
		_box(self, Vector3(0.1, 0.22, 57.6), L.call(wx2, 3.1, 0), gold_mat)
	# Stone thresholds, brass bands and a carpet runner anchor the entrance.
	var stone := _mat(Color(0.59, 0.47, 0.39), 0.0, 0.34)
	var runner := _mat(Color(0.32, 0.115, 0.18), 0.0, 0.94)
	_box(self, Vector3(87.0, 0.025, 4.3), L.call(0, 0.014, 25.9), stone)
	_box(self, Vector3(8.0, 0.035, 12.6), L.call(0, 0.021, 20.85), runner)
	for x in [-4.02, 4.02]:
		_box(self, Vector3(0.08, 0.04, 12.6), L.call(x, 0.024, 20.85), gold_mat)
	for z in [-15.15, 15.15]:
		_box(self, Vector3(65.0, 0.028, 0.12), L.call(-4, 0.022, z), gold_mat)
	# Recessed framing catches the warm light and divides the ceiling into bays.
	var coffer := _mat(Color(0.35, 0.25, 0.21), 0.0, 0.8)
	var ivory := _mat(Color(0.57, 0.48, 0.38), 0.0, 0.78)
	var ceiling_bays: Array[Vector3] = []
	for cx in range(-30, 31, 15):
		for cz in [-17.0, 0.0, 17.0]:
			ceiling_bays.append(L.call(float(cx), 0.0, cz))
	for layer in [
		[Vector3(13.8, 0.2, 15.2), 7.84, coffer],
		[Vector3(12.9, 0.10, 14.25), 7.73, gold_mat],
		[Vector3(12.5, 0.06, 13.85), 7.67, ivory],
		[Vector3(4.7, 0.055, 0.7), 7.62, lamp_mat],
	]:
		var positions: Array[Vector3] = []
		for bay in ceiling_bays:
			positions.append(bay + Vector3.UP * float(layer[1]))
		_casino_repeated_boxes(layer[0], positions, layer[2])
	for z in [-28.6, 28.6]:
		_box(self, Vector3(87.0, 0.15, 0.15), L.call(0, 7.4, z), gold_mat)
	# Upholstered wall panels visibly break up the perimeter without obstructing paths.
	var velvet := _mat(Color(0.33, 0.12, 0.22), 0.0, 0.94)
	var wall_panels: Array[Vector3] = []
	for z in [-28.65, 28.65]:
		for x in [-40.0, -32.0, -24.0, 8.0, 16.0, 32.0, 40.0]:
			wall_panels.append(L.call(x, 1.55, z))
	_casino_repeated_boxes(Vector3(6.1, 2.35, 0.14), wall_panels, gold_mat)
	_casino_repeated_boxes(Vector3(5.9, 2.15, 0.20), wall_panels, velvet)
	# gold columns x6
	for cp in [[-36.0, -2.0], [-36.0, 20.0], [20.0, 16.0], [33.0, 2.0], [18.0, -20.0], [-2.0, -20.0]]:
		var col := MeshInstance3D.new()
		var cm := CylinderMesh.new()
		cm.top_radius = 0.55
		cm.bottom_radius = 0.55
		cm.height = 8.0
		col.mesh = cm
		col.material_override = gold_mat
		col.position = L.call(cp[0], 4.0, cp[1])
		add_child(col)
		_box(self, Vector3(1.5, 0.35, 1.5), L.call(cp[0], 7.8, cp[1]), gold_mat)
		_box(self, Vector3(1.5, 0.3, 1.5), L.call(cp[0], 0.15, cp[1]), gold_mat, true)
	# interior lighting: a few warm omnis (plan §8: keep them few)
	for lp in [[0.0, 22.0], [0.0, -1.0], [-20.0, 0.0], [10.0, -24.0], [33.0, -20.0], [-25.0, -21.0], [-34.0, 16.0], [34.0, 16.0]]:
		var omni := OmniLight3D.new()
		omni.position = L.call(lp[0], 4.8, lp[1])
		omni.light_color = Color(1.0, 0.87, 0.72)
		omni.light_energy = 2.9
		omni.omni_range = 19.0
		omni.shadow_enabled = false
		add_child(omni)
	# Exit doors open toward side pockets as the player approaches.
	var exit_doors: Array[Node3D] = []
	for side in [-1.0, 1.0]:
		var leaf := Node3D.new()
		leaf.position = L.call(side * 1.32, 0, 27.9)
		add_child(leaf)
		_box(leaf, Vector3(2.5, 3.3, 0.11), Vector3(0, 1.7, 0), glass_mat)
		for y in [0.12, 3.3]:
			_box(leaf, Vector3(2.5, 0.12, 0.14), Vector3(0, y, 0), gold_mat)
		_box(leaf, Vector3(0.08, 0.75, 0.21), Vector3(-side * 1.05, 1.45, 0), gold_mat)
		exit_doors.append(leaf)
	for x in [-2.7, 2.7]:
		_box(self, Vector3(0.17, 3.5, 0.25), L.call(x, 1.75, 27.9), gold_mat)
	_box(self, Vector3(5.6, 0.18, 0.26), L.call(0, 3.5, 27.9), gold_mat)
	var exit_sign := _label3d("EXIT", L.call(0, 3.9, 27.7), 90, Color(0.55, 1.0, 0.86), self)
	exit_sign.rotation.y = PI
	# signs inside
	var isign := _label3d("CASINO NEON PEARL", L.call(0, 5.6, 28.55), 150, Color(1.0, 0.5, 0.78), self)
	isign.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	isign.rotation.y = PI
	var sign21 := _label3d("21+", L.call(0, 4.65, 28.5), 120, Color(1.0, 0.35, 0.6), self)
	sign21.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	sign21.rotation.y = PI

	# --- furniture / NPC helpers (casino-local) ---
	var place := func(path: String, lx: float, lz: float, rot_y: float = 0.0, scl: float = 1.0, ly: float = 0.0) -> Node3D:
		var inst: Node3D = ModelLoader.load_model(path)
		if inst == null:
			return null
		inst.position = L.call(lx, ly, lz)
		inst.rotation.y = rot_y
		if not is_equal_approx(scl, 1.0):
			inst.scale = Vector3.ONE * scl
		add_child(inst)
		return inst
	var collide := func(lx: float, lz: float, size: Vector3) -> void:
		var body := StaticBody3D.new()
		var cs := CollisionShape3D.new()
		var shape := BoxShape3D.new()
		shape.size = size
		cs.shape = shape
		body.add_child(cs)
		body.position = L.call(lx, size.y * 0.5, lz)
		add_child(body)
	var npc := func(cast: String, lx: float, lz: float, rot_y: float) -> Node3D:
		var inst: Node3D = People.spawn(cast)
		if inst == null:
			return null
		inst.position = L.call(lx, 0.0, lz)
		inst.rotation.y = rot_y
		add_child(inst)
		People.play(People.find_ap(inst), "Idle")
		return inst
	# --- entrance: detector gates + guards + info desk ---
	place.call("res://assets/models/casino_gate.glb", -2.2, 23.5)
	place.call("res://assets/models/casino_gate.glb", 2.2, 23.5)
	npc.call("SciFi", -4.2, 21.8, 0.0)
	npc.call("SciFi", 4.2, 21.8, 0.0)
	_box(self, Vector3(5.0, 1.05, 0.9), L.call(-13, 0.52, 24.8), _mat(Color(0.16, 0.10, 0.22), 0.0, 0.6), true)
	_box(self, Vector3(5.2, 0.08, 1.0), L.call(-13, 1.08, 24.8), gold_mat)
	var il := _label3d("INFORMATION", L.call(-13, 2.2, 24.2), 64, Color(0.6, 0.95, 1.0), self)
	il.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	il.rotation.y = PI
	npc.call("AnimatedWoman", -13, 26.1, PI)
	# --- main cashier cage (south-east) + NEON CIRCLE counter (west) ---
	place.call("res://assets/models/casino_cage.glb", 24, 27.3, PI)
	collide.call(24, 27.6, Vector3(8.2, 3.0, 1.6))
	var cl := _label3d("CASHIER", L.call(24, 3.6, 26.6), 84, Color(1.0, 0.85, 0.4), self)
	cl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	cl.rotation.y = PI
	npc.call("Suit", 22, 28.35, PI)
	npc.call("Casual", 26, 28.35, PI)
	_box(self, Vector3(0.9, 1.05, 5.0), L.call(-42.6, 0.52, 8), _mat(Color(0.16, 0.10, 0.22), 0.0, 0.6), true)
	_box(self, Vector3(0.1, 1.5, 3.4), L.call(-43.6, 2.2, 8), cyan_glow)
	var nl := _label3d("NEON CIRCLE", L.call(-42.4, 2.3, 8), 60, Color(0.6, 0.95, 1.0), self)
	# The counter faces into the room (+X); -PI/2 exposes the mirrored back.
	nl.rotation.y = PI * 0.5
	# --- chandeliers (casino_ui rotates them slowly) ---
	var chandeliers: Array = []
	var ch0: Node3D = place.call("res://assets/models/casino_chandelier.glb", 0, 0, 0.0, 1.0, 8.0)
	if ch0 != null:
		chandeliers.append(ch0)
	for chp in [[-20.0, -1.0], [14.0, -1.0]]:
		var chx: Node3D = place.call("res://assets/models/casino_chandelier.glb", chp[0], chp[1], 0.0, 0.55, 8.0)
		if chx != null:
			chandeliers.append(chx)
	# --- tables ---
	var tables: Array = []
	var add_table := func(kind: String, tname: String, lx: float, lz: float, min_bet: int, vip: bool) -> Dictionary:
		var seat_l := Vector3(lx, 0, lz + (1.5 if kind == "poker" else 1.32))
		var t: Dictionary = {"kind": kind, "name": tname, "min_bet": min_bet, "vip": vip,
			"table_pos": L.call(lx, 0, lz), "seat_pos": L.call(seat_l.x, 0, seat_l.z), "seat_yaw": 0.0}
		tables.append(t)
		return t
	var bj_path := "res://assets/models/casino_bj_table.glb"
	var rt_path := "res://assets/models/casino_roulette_table.glb"
	var wheel_path := "res://assets/models/casino_roulette_wheel.glb"
	var stool_path := "res://assets/models/casino_stool.glb"
	var dealer_casts: Array = ["Suit", "WomanCasual"]
	var di: int = 0
	for bp in [[-26.0, -7.0], [-14.0, -7.0], [14.0, -7.0], [-26.0, 6.0], [-14.0, 6.0], [14.0, 6.0]]:
		place.call(bj_path, bp[0], bp[1])
		collide.call(bp[0], bp[1], Vector3(2.5, 1.0, 1.4))
		add_table.call("bj", "ブラックジャック", bp[0], bp[1], 25, false)
		npc.call(dealer_casts[di % 2], bp[0], bp[1] - 1.05, 0.0)
		di += 1
		for sx in [-0.75, 0.0, 0.75]:
			place.call(stool_path, bp[0] + sx, bp[1] + 1.32)
		place.call("res://assets/models/casino_shoe.glb", bp[0] + 0.85, bp[1] - 0.25)
	var roulette_wheels: Array = []
	for rp in [[0.0, -8.0], [0.0, 5.0]]:
		place.call(rt_path, rp[0], rp[1])
		collide.call(rp[0], rp[1], Vector3(3.1, 1.0, 1.7))
		var t2: Dictionary = add_table.call("roulette", "ルーレット", rp[0], rp[1], 25, false)
		var wheel: Node3D = place.call(wheel_path, rp[0] - 1.04, rp[1], 0.0, 1.0, 0.85)
		if wheel != null:
			var winfo: Dictionary = {"pivot": wheel, "center": L.call(rp[0] - 1.04, 1.02, rp[1])}
			roulette_wheels.append(winfo)
			t2["wheel"] = winfo
		npc.call(dealer_casts[di % 2], rp[0] + 0.3, rp[1] - 1.15, 0.0)
		di += 1
		for sx in [-0.5, 0.5]:
			place.call(stool_path, rp[0] + sx, rp[1] + 1.32)
	# pit boss podium between the roulette tables
	place.call("res://assets/models/casino_pitboss.glb", 0, -1.5)
	collide.call(0, -1.5, Vector3(1.5, 1.3, 0.8))
	npc.call("Suit", 0, -2.3, 0.0)
	# --- poker room (glass partition, NW) ---
	_box(self, Vector3(26.0, 3.2, 0.15), L.call(-31, 1.6, -13), glass_mat, true)
	_box(self, Vector3(9.0, 3.2, 0.15), L.call(-10.5, 1.6, -13), glass_mat, true)
	_box(self, Vector3(3.0, 0.5, 0.18), L.call(-16.5, 3.45, -13), gold_mat)
	_box(self, Vector3(0.18, 3.2, 16.0), L.call(-6, 1.6, -21), glass_mat, true)
	var pl := _label3d("POKER ROOM", L.call(-16.5, 3.9, -12.6), 72, Color(0.6, 0.95, 1.0), self)
	pl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	place.call("res://assets/models/casino_poker_table.glb", -28, -21)
	collide.call(-28, -21, Vector3(2.7, 1.0, 1.3))
	add_table.call("poker", "ポーカー", -28, -21, 25, false)
	npc.call("Suit", -28, -22.4, 0.0)
	for sa in [[-29.2, -19.5], [-26.8, -19.5], [-29.9, -21.0], [-26.1, -21.0], [-29.2, -22.6], [-26.8, -22.6]]:
		place.call(stool_path, sa[0], sa[1])
	place.call("res://assets/models/casino_poker_table.glb", -13, -21)
	collide.call(-13, -21, Vector3(2.7, 1.0, 1.3))
	npc.call("WomanCasual", -13, -22.4, 0.0)
	# --- VIP salon (NE): partitions, guard, high-limit tables, cage ---
	_box(self, Vector3(0.15, 4.0, 12.0), L.call(22, 2.0, -23), wall2_mat, true)
	_box(self, Vector3(0.15, 4.0, 3.5), L.call(22, 2.0, -12.75), wall2_mat, true)
	_box(self, Vector3(0.15, 1.0, 2.5), L.call(22, 3.5, -15.75), gold_mat)
	_box(self, Vector3(22.0, 4.0, 0.15), L.call(33, 2.0, -11), wall2_mat, true)
	_box(self, Vector3(0.2, 0.2, 12.0), L.call(22, 4.05, -23), gold_mat)
	_box(self, Vector3(22.0, 0.2, 0.2), L.call(33, 4.05, -11), gold_mat)
	var vl := _label3d("VIP SALON", L.call(21.6, 3.2, -15.75), 68, Color(1.0, 0.85, 0.4), self)
	vl.rotation.y = -PI * 0.5
	npc.call("SciFi", 20.7, -15.7, -PI * 0.5)
	place.call(bj_path, 30, -22)
	collide.call(30, -22, Vector3(2.5, 1.0, 1.4))
	add_table.call("bj", "VIP ブラックジャック", 30, -22, 500, true)
	npc.call("Suit", 30, -23.05, 0.0)
	for sx in [-0.75, 0.0, 0.75]:
		place.call(stool_path, 30 + sx, -20.68)
	place.call(rt_path, 37, -16)
	collide.call(37, -16, Vector3(3.1, 1.0, 1.7))
	var tv: Dictionary = add_table.call("roulette", "VIP ルーレット", 37, -16, 500, true)
	var wheel_v: Node3D = place.call(wheel_path, 35.96, -16, 0.0, 1.0, 0.85)
	if wheel_v != null:
		var wv: Dictionary = {"pivot": wheel_v, "center": L.call(35.96, 1.02, -16)}
		roulette_wheels.append(wv)
		tv["wheel"] = wv
	npc.call("WomanCasual", 37.3, -17.15, 0.0)
	place.call(stool_path, 36.5, -14.68)
	place.call(stool_path, 37.5, -14.68)
	place.call("res://assets/models/casino_cage.glb", 42.8, -27.5, -PI * 0.5, 0.55)
	place.call("res://assets/models/casino_sofa.glb", 26, -27.2, 0.0)
	place.call("res://assets/models/casino_sofa.glb", 33.5, -27.6, PI * 0.5)
	# --- bar (north wall, between poker room and VIP) ---
	place.call("res://assets/models/casino_bar.glb", 11, -26.4)
	collide.call(11, -26.6, Vector3(6.4, 1.2, 2.2))
	npc.call("Worker", 11, -27.9, 0.0)
	var bl2 := _label3d("BAR", L.call(11, 3.4, -25.2), 76, Color(1.0, 0.7, 0.4), self)
	bl2.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	var buys: Array = []
	var bar_items: Array = [
		{"id": "drink", "label": "栄養ドリンク", "price": 30, "heal": 25.0, "lx": 8.5},
		{"id": "coffee", "label": "コーヒー", "price": 20, "heal": 10.0, "lx": 13.5},
	]
	for bit in bar_items:
		var bp2: Vector3 = L.call(float(bit["lx"]), 0, -25.3)
		_box(self, Vector3(0.5, 0.95, 0.5), bp2 + Vector3(0, 0.47, 0), _mat(Color(0.16, 0.10, 0.22), 0.0, 0.6), true)
		_box(self, Vector3(0.32, 0.32, 0.32), bp2 + Vector3(0, 1.15, 0), _mat(ITEM_COLORS[String(bit["id"])], 0.9, 0.4))
		var bl3 := _label3d("%s €$%d" % [String(bit["label"]), int(bit["price"])], bp2 + Vector3(0, 1.7, 0), 44, Color(1, 1, 1), self)
		bl3.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		var bd2: Dictionary = {"id": bit["id"], "label": bit["label"], "price": bit["price"], "heal": bit["heal"], "pos": bp2}
		buys.append(bd2)
	for sx in [7.6, 10.1, 13.9, 16.4]:
		place.call(stool_path, sx, -24.9)
	# --- slot machines: east wall x6 + island x4 (first wall unit playable) ---
	var slot_path := "res://assets/models/casino_slot.glb"
	var slot_spots: Array = []
	for sz in [-2.0, 2.5, 7.0, 11.5, 16.0, 20.5]:
		place.call(slot_path, 42.8, sz, -PI * 0.5)
		collide.call(42.8, sz, Vector3(0.8, 1.8, 0.9))
		place.call(stool_path, 41.9, sz)
		slot_spots.append(L.call(41.6, 0, sz))
	for isp in [[36.0, 6.0, PI * 0.5], [36.0, 10.5, -PI * 0.5], [36.0, 15.0, PI * 0.5], [36.0, 19.5, -PI * 0.5]]:
		place.call(slot_path, isp[0], isp[1], isp[2])
		collide.call(isp[0], isp[1], Vector3(0.9, 1.8, 0.8))
		place.call(stool_path, isp[0] + (0.9 if isp[2] > 0.0 else -0.9), isp[1])
	# --- guests + patrols ---
	npc.call("Casual", 41.9, 2.5, -PI * 0.5)
	npc.call("SciFi", 41.9, 11.5, -PI * 0.5)
	npc.call("AnimatedWoman", 35.1, 6.0, PI * 0.5)
	npc.call("CasualCharacter", 36.9, 19.5, -PI * 0.5)
	npc.call("Suit", -15.1, -5.6, PI)
	npc.call("WomanCasual", 1.7, -6.3, PI)
	npc.call("Casual", 9.0, -25.0, PI)
	npc.call("SciFi", -13, -19.3, PI)
	npc.call("Casual", -11.4, -21, PI * 0.5)
	npc.call("AnimatedWoman", -14.6, -22.7, 0.0)
	var guard_patrol: Node3D = npc.call("SciFi", -38, 20, 0.0)
	var server: Node3D = npc.call("WomanCasual", -20, 12, 0.0)
	var patrol_defs: Array = []
	if guard_patrol != null:
		patrol_defs.append({"node": guard_patrol, "speed": 1.6, "points": [
			L.call(-38, 0, 20), L.call(38, 0, 20), L.call(38, 0, -9), L.call(-38, 0, -9)]})
	if server != null:
		patrol_defs.append({"node": server, "speed": 1.3, "points": [
			L.call(-20, 0, 12), L.call(8, 0, 12), L.call(8, 0, -12), L.call(-20, 0, -12)]})
	# Terrace occupies the low podium roof, ahead of the hotel towers.
	var terrace := exterior.to_global(Vector3(11.25, 10.1, 4.5))
	_box(self, Vector3(12.0, 0.2, 8.5), terrace, stone, true)
	for side in [-1.0, 1.0]:
		_box(self, Vector3(0.2, 1.05, 8.5), terrace + Vector3(side * 5.94, 0.62, 0), gold_mat, true)
		_box(self, Vector3(12.0, 1.05, 0.2), terrace + Vector3(0, 0.62, side * 4.18), gold_mat, true)
	var lift_floors := [
		_build_lift_landing(exterior.to_global(Vector3(6, 0, -3.9)), "1F  LOBBY", gold_mat, cyan_glow),
		_build_lift_landing(L.call(11.0, 0, 22.0), "B1  GAMING FLOOR", gold_mat, cyan_glow),
		_build_lift_landing(terrace + Vector3(0.8, 0.10, 2.5), "RF  ROOF TERRACE", gold_mat, cyan_glow),
	]
	var roof_delivery := terrace + Vector3(-4.25, 0.14, -2.6)
	var delivery_sign := _label3d("DELIVERIES", roof_delivery + Vector3(0, 1.0, 0), 36, Color(0.55, 0.95, 1), self)
	delivery_sign.rotation.y = PI
	# --- register the site ---
	shop_sites.append({
		"name": "カジノ NEON PEARL", "kind": "casino",
		"door_pos": Vector3(CASINO_DOOR.x, gy, CASINO_DOOR.y - 3.6),
		"street_pos": Vector3(CASINO_DOOR.x, gy, CASINO_DOOR.y),
		"enter_pos": L.call(0, 0.35, 24.5),
		"exit_pos": L.call(0, 0, 26.8),
		"auto_exit_pos": L.call(0, 0, 28.1),
		"auto_entry_pos": exterior.to_global(Vector3(0, 0, 7.25)),
		"exit_doors": exit_doors,
		"lift_floors": lift_floors,
		"roof_delivery": roof_delivery,
		"counter_pos": L.call(24, 0, 26.2),
		"cam_dist": 3.4,
		"buys": buys,
		"casino": {
			"center": C,
			"cage_pos": [L.call(20.5, 0, 26.2), L.call(24, 0, 26.2), L.call(27.5, 0, 26.2)],
			"vip_cage_pos": L.call(41.3, 0, -27.5),
			"info_pos": L.call(-13, 0, 23.4),
			"circle_pos": L.call(-41.3, 0, 8),
			"tables": tables,
			"roulette_wheels": roulette_wheels,
			"slot_pos": slot_spots[0],
			"vip_rect": Rect2(22.0, -29.0, 22.0, 18.0),
			"vip_door_out": L.call(20.4, 0, -15.7),
			"patrols": patrol_defs,
			"chandeliers": chandeliers,
		},
	})

