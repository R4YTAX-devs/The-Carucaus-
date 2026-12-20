extends Node3D
## Builds the whole snowy village valley from code.

const MB = preload("res://mesh_builder.gd")
const SH = preload("res://shaders.gd")
const GFX = preload("res://gfx.gd")

signal progress(text: String)

const CELL := 1.5
const GRID := 192  # cells, 288 m wide playable terrain
const CASTLE := Vector2(110.0, 520.0)

var quality := 1
var rng := RandomNumberGenerator.new()
var n_base := FastNoiseLite.new()
var n_det := FastNoiseLite.new()
var n_ridge := FastNoiseLite.new()
var zones: Array = []  # [Vector2 centre, r_in, r_out, height]
var path_pts := PackedVector2Array()
var no_tree: Array = []  # [Vector2 centre, radius]

var sun: DirectionalLight3D
var env: Environment
var sky_mat: ShaderMaterial
var terrain_mat: ShaderMaterial
var solid: StaticBody3D  # one body that holds every wall / fence / rock collider
var choppable: Array = []
var inter: Array = []
var fire_pos := Vector3(0, 0, 6)
var cabin_lamp: OmniLight3D
var chimney_top := Vector3.ZERO
var blood_mats: Array = []
var snow_blockers: Array = []  # [Transform3D, Vector3 size] boxes the snowfall must not enter (roofed buildings)


func _ready() -> void:
	pass


# ------------------------------------------------------------------ setup
func setup(q: int) -> void:
	quality = q
	rng.seed = 1010
	n_base.seed = 7
	n_base.frequency = 0.011
	n_base.fractal_octaves = 4
	n_det.seed = 31
	n_det.frequency = 0.07
	n_det.fractal_octaves = 2
	n_ridge.seed = 99
	n_ridge.frequency = 0.0030
	n_ridge.fractal_octaves = 4
	path_pts = PackedVector2Array([
		Vector2(0, 3), Vector2(0, 9), Vector2(-1, 15), Vector2(1, 21), Vector2(1, 27),
		Vector2(-1, 33), Vector2(-2, 40), Vector2(0, 47), Vector2(4, 54), Vector2(8, 62), Vector2(10, 72), Vector2(8, 90)])
	solid = StaticBody3D.new()
	solid.name = "Solid"
	add_child(solid)


func add_zone(c: Vector2, r_in: float, r_out: float, flat_to_centre := true) -> void:
	var h := 0.0 if c.length() < 12.0 else base_h(c.x, c.y)
	zones.append([c, r_in, r_out, h])


# ------------------------------------------------------------------ height field
func base_h(x: float, z: float) -> float:
	var d := sqrt(x * x + z * z)
	var f := smoothstep(10.0, 45.0, d)
	var near := 1.0 - smoothstep(70.0, 135.0, d)
	var h := n_base.get_noise_2d(x, z) * 3.4 * f + n_det.get_noise_2d(x, z) * 0.4 * f * near
	h += smoothstep(60.0, 190.0, d) * (n_base.get_noise_2d(x * 0.5 + 100.0, z * 0.5) * 0.5 + 0.5) * 11.0
	var m := smoothstep(170.0, 760.0, d)
	var ridge := 1.0 - absf(n_ridge.get_noise_2d(x, z))
	h += m * m * (30.0 + ridge * ridge * 230.0)
	var cd := Vector2(x - CASTLE.x, z - CASTLE.y).length()
	h += 135.0 * exp(-pow(cd / 105.0, 2.0)) * smoothstep(120.0, 320.0, d)
	return h


func path_dist(x: float, z: float) -> float:
	var p := Vector2(x, z)
	var best := 1e9
	for i in path_pts.size() - 1:
		var a := path_pts[i]
		var ab := path_pts[i + 1] - a
		var t := clampf((p - a).dot(ab) / ab.length_squared(), 0.0, 1.0)
		best = minf(best, p.distance_to(a + ab * t))
	return best


func hgt(x: float, z: float) -> float:
	var h := base_h(x, z)
	for zn in zones:
		var c: Vector2 = zn[0]
		var dd := Vector2(x - c.x, z - c.y).length()
		var w := 1.0 - smoothstep(zn[1], zn[2], dd)
		if w > 0.0:
			h = lerpf(h, zn[3], w)
	h -= (1.0 - smoothstep(0.6, 3.0, path_dist(x, z))) * 0.1
	return h


func mud_at(x: float, z: float) -> float:
	var m := 1.0 - smoothstep(1.0, 3.4, path_dist(x, z))
	var fd := Vector2(x - fire_pos.x, z - fire_pos.z).length()
	m = maxf(m, (1.0 - smoothstep(1.4, 4.6, fd)) * 0.95)
	for zn in zones:
		var c: Vector2 = zn[0]
		var dd := Vector2(x - c.x, z - c.y).length()
		m = maxf(m, (1.0 - smoothstep(zn[1] * 0.7, zn[2] * 0.95, dd)) * 0.45)
	return m


# Height used for the far mesh and for anything planted out there: sunk a little near the seam
func ground_h(x: float, z: float) -> float:
	var e := maxf(absf(x), absf(z))
	return hgt(x, z) - 0.9 * (1.0 - smoothstep(GRID * CELL * 0.5, GRID * CELL * 0.5 + 40.0, e))


func ground(x: float, z: float) -> Vector3:
	return Vector3(x, ground_h(x, z), z)


# ------------------------------------------------------------------ environment
func make_environment() -> void:
	sky_mat = SH.make(SH.SKY)
	sky_mat.set_shader_parameter("clouds", GFX.clouds())
	var sky := Sky.new()
	sky.sky_material = sky_mat
	sky.radiance_size = Sky.RADIANCE_SIZE_32
	sky.process_mode = Sky.PROCESS_MODE_INCREMENTAL
	env = Environment.new()
	env.background_mode = Environment.BG_SKY
	env.sky = sky
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.34, 0.42, 0.58)
	env.ambient_light_energy = 0.75
	env.reflected_light_source = Environment.REFLECTION_SOURCE_SKY
	env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	env.tonemap_exposure = 1.05
	env.tonemap_white = 5.0
	env.fog_enabled = true
	env.fog_light_color = Color(0.30, 0.36, 0.45)
	env.fog_light_energy = 1.0
	env.fog_density = 0.0075
	env.fog_sky_affect = 0.85
	env.fog_aerial_perspective = 0.35 if quality >= 2 else 0.0
	env.fog_height = 2.0
	env.fog_height_density = 0.06
	env.glow_enabled = quality >= 2  # glow is a heavy full-screen pass on phones
	env.glow_intensity = 0.55
	env.glow_strength = 0.9
	env.glow_bloom = 0.06
	env.glow_hdr_threshold = 1.0
	env.adjustment_enabled = true
	env.adjustment_brightness = 1.0
	env.adjustment_contrast = 1.12
	env.adjustment_saturation = 0.82
	var grad := Gradient.new()
	grad.offsets = PackedFloat32Array([0.0, 0.5, 1.0])
	grad.colors = PackedColorArray([Color(0.0, 0.03, 0.08), Color(0.5, 0.5, 0.5), Color(1.0, 0.95, 0.88)])
	var gt := GradientTexture1D.new()
	gt.gradient = grad
	env.adjustment_color_correction = gt
	var we := WorldEnvironment.new()
	we.environment = env
	add_child(we)
	sun = DirectionalLight3D.new()
	sun.light_color = Color(0.55, 0.66, 1.0)
	sun.light_energy = 0.85
	sun.rotation_degrees = Vector3(-30, -25, 0)
	sun.shadow_enabled = true
	sun.shadow_bias = 0.04
	sun.shadow_normal_bias = 1.2
	sun.directional_shadow_mode = DirectionalLight3D.SHADOW_ORTHOGONAL if quality == 0 else DirectionalLight3D.SHADOW_PARALLEL_2_SPLITS
	sun.directional_shadow_max_distance = [42.0, 58.0, 90.0][quality]
	sun.directional_shadow_split_1 = 0.22
	sun.light_angular_distance = 0.6 if quality >= 2 else 0.0
	add_child(sun)
	sky_mat.set_shader_parameter("moon_dir", Basis.from_euler(sun.rotation).z)


# ------------------------------------------------------------------ terrain meshes
func _grid_mesh(x0: float, z0: float, cell: float, nx: int, nz: int, skip_inner: float, colored: bool, far := false) -> ArrayMesh:
	var nvx := nx + 1
	var nvz := nz + 1
	var verts := PackedVector3Array()
	verts.resize(nvx * nvz)
	var hs := PackedFloat32Array()
	hs.resize(nvx * nvz)
	var cols := PackedColorArray()
	cols.resize(nvx * nvz)
	for j in nvz:
		for i in nvx:
			var x := x0 + i * cell
			var z := z0 + j * cell
			var h := ground_h(x, z) if far else hgt(x, z)
			hs[j * nvx + i] = h
			verts[j * nvx + i] = Vector3(x, h, z)
			cols[j * nvx + i] = Color(mud_at(x, z) if colored else 0.0, 0, 0, 1)
	var norms := PackedVector3Array()
	norms.resize(nvx * nvz)
	for j in nvz:
		for i in nvx:
			var hl := hs[j * nvx + maxi(i - 1, 0)]
			var hr := hs[j * nvx + mini(i + 1, nx)]
			var hd := hs[maxi(j - 1, 0) * nvx + i]
			var hu := hs[mini(j + 1, nz) * nvx + i]
			var sx := cell * (mini(i + 1, nx) - maxi(i - 1, 0))
			var sz := cell * (mini(j + 1, nz) - maxi(j - 1, 0))
			norms[j * nvx + i] = Vector3(-(hr - hl) / sx, 1.0, -(hu - hd) / sz).normalized()
	var idx := PackedInt32Array()
	for j in nz:
		for i in nx:
			if skip_inner > 0.0:
				var cx := x0 + (i + 0.5) * cell
				var cz := z0 + (j + 0.5) * cell
				if absf(cx) < skip_inner and absf(cz) < skip_inner:
					continue
			var a := j * nvx + i
			var b := a + 1
			var c := a + nvx
			var d := c + 1
			idx.append(a)
			idx.append(b)
			idx.append(c)
			idx.append(b)
			idx.append(d)
			idx.append(c)
	var arr := []
	arr.resize(Mesh.ARRAY_MAX)
	arr[Mesh.ARRAY_VERTEX] = verts
	arr[Mesh.ARRAY_NORMAL] = norms
	arr[Mesh.ARRAY_COLOR] = cols
	arr[Mesh.ARRAY_INDEX] = idx
	var m := ArrayMesh.new()
	m.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
	return m


func build_terrain() -> void:
	terrain_mat = SH.make(SH.TERRAIN)
	terrain_mat.set_shader_parameter("noise_a", GFX.fbm())
	terrain_mat.set_shader_parameter("noise_b", GFX.fine())
	var half := GRID * CELL * 0.5
	var mi := MeshInstance3D.new()
	mi.mesh = _grid_mesh(-half, -half, CELL, GRID, GRID, 0.0, true)
	mi.material_override = terrain_mat
	mi.name = "Terrain"
	add_child(mi)
	# collision: a height map is far cheaper than a triangle soup
	var nv := GRID + 1
	var data := PackedFloat32Array()
	data.resize(nv * nv)
	for j in nv:
		for i in nv:
			data[j * nv + i] = hgt(-half + i * CELL, -half + j * CELL)
	var hm := HeightMapShape3D.new()
	hm.map_width = nv
	hm.map_depth = nv
	hm.map_data = data
	var cs := CollisionShape3D.new()
	cs.shape = hm
	cs.scale = Vector3(CELL, 1.0, CELL)
	solid.add_child(cs)


func build_far_terrain() -> void:
	var cell := 16.0
	var n := 160
	var half := n * cell * 0.5
	var mi := MeshInstance3D.new()
	mi.mesh = _grid_mesh(-half, -half, cell, n, n, GRID * CELL * 0.5 - cell, false, true)
	mi.material_override = terrain_mat
	mi.name = "FarTerrain"
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mi)


# ================================================================== building helpers
func bb(S: Dictionary, key: String) -> MB:
	if not S.has(key):
		S[key] = MB.new(rng.randi())
	return S[key]


func flush(S: Dictionary, xf := Transform3D.IDENTITY, shadows := true) -> void:
	for key in S.keys():
		var b: MB = S[key]
		if b.vert_count() == 0:
			continue
		var mi := MeshInstance3D.new()
		mi.mesh = b.build()
		mi.material_override = GFX.prop(key)
		mi.transform = xf
		if not shadows:
			mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(mi)
	S.clear()


func col_box(xf: Transform3D, pos: Vector3, size: Vector3, rot_deg := Vector3.ZERO) -> void:
	var cs := CollisionShape3D.new()
	var bs := BoxShape3D.new()
	bs.size = size
	cs.shape = bs
	cs.transform = xf * Transform3D(Basis.from_euler(rot_deg * (PI / 180.0)), pos)
	solid.add_child(cs)


func col_cyl(pos: Vector3, r: float, h: float) -> void:
	var cs := CollisionShape3D.new()
	var sh := CylinderShape3D.new()
	sh.radius = r
	sh.height = h
	cs.shape = sh
	cs.position = pos
	solid.add_child(cs)


func jit(a: float) -> float:
	return rng.randf_range(-a, a)


# A wall of horizontal planks from a to b (XZ plane, local space). openings = Rect2(u, v, w, h)
func wall(S: Dictionary, a: Vector2, b: Vector2, h: float, th: float, openings: Array, decay: float, mat := "wood") -> void:
	var dir2 := b - a
	var L := dir2.length()
	dir2 /= L
	var dir := Vector3(dir2.x, 0, dir2.y)
	var basis := Basis(dir, Vector3.UP, dir.cross(Vector3.UP))
	var mb := bb(S, mat)
	var origin := Vector3(a.x, 0, a.y)
	var row_h := 0.2
	var rows := int(ceil(h / row_h))
	for r in rows:
		var v0 := r * row_h
		var v1 := minf(v0 + row_h, h)
		var blocked: Array = []
		for o in openings:
			var rc: Rect2 = o
			if rc.position.y < v1 - 0.01 and rc.end.y > v0 + 0.01:
				blocked.append(Vector2(rc.position.x, rc.end.x))
		blocked.sort_custom(func(p, q): return p.x < q.x)
		var segs: Array = []
		var u := 0.0
		for bl in blocked:
			if bl.x > u:
				segs.append(Vector2(u, bl.x))
			u = maxf(u, bl.y)
		if u < L:
			segs.append(Vector2(u, L))
		var shade := 0.45 + 0.55 * clampf(v0 / 0.9, 0.0, 1.0)
		for sg in segs:
			var uu: float = sg.x
			while uu < sg.y - 0.02:
				var plen := minf(rng.randf_range(1.2, 3.1), sg.y - uu)
				if sg.y - uu - plen < 0.45:
					plen = sg.y - uu
				if rng.randf() > decay * (0.4 + 1.2 * (v0 / h)):
					var cu := uu + plen * 0.5
					var cv := (v0 + v1) * 0.5
					var pb := basis * Basis(Vector3.BACK, jit(0.02))
					var p := origin + dir * cu + Vector3.UP * cv + basis.z * jit(0.015)
					var col := mb.tint(Color(1, 1, 1, shade), 0.22)
					mb.add_box(p, Vector3(plen - 0.012, (v1 - v0) - 0.01 + jit(0.008), th + jit(0.02)), pb, col)
				uu += plen


func wall_collision(xf: Transform3D, a: Vector2, b: Vector2, h: float, th: float, openings: Array) -> void:
	var dir2 := b - a
	var L := dir2.length()
	dir2 /= L
	var yaw := atan2(-dir2.y, dir2.x)  # rotation about Y that maps +X onto the wall direction
	var rot := Vector3(0, rad_to_deg(yaw), 0)
	var cuts: Array = []
	for o in openings:
		cuts.append(o)
	cuts.sort_custom(func(p, q): return (p as Rect2).position.x < (q as Rect2).position.x)
	var u := 0.0
	var mid := func(u0: float, u1: float, y0: float, y1: float) -> void:
		if u1 - u0 < 0.05 or y1 - y0 < 0.05:
			return
		var c2 := a + dir2 * ((u0 + u1) * 0.5)
		col_box(xf, Vector3(c2.x, (y0 + y1) * 0.5, c2.y), Vector3(u1 - u0, y1 - y0, th), rot)
	for o in cuts:
		var rc: Rect2 = o
		mid.call(u, rc.position.x, 0.0, h)
		mid.call(rc.position.x, rc.end.x, 0.0, rc.position.y)
		mid.call(rc.position.x, rc.end.x, rc.end.y, h)
		u = rc.end.x
	mid.call(u, L, 0.0, h)


func opening_frame(S: Dictionary, a: Vector2, b: Vector2, rc: Rect2, th: float, shutters: bool, mat := "wood_dark") -> void:
	var dir2 := (b - a).normalized()
	var dir := Vector3(dir2.x, 0, dir2.y)
	var basis := Basis(dir, Vector3.UP, dir.cross(Vector3.UP))
	var mb := bb(S, mat)
	var o := Vector3(a.x, 0, a.y)
	var t := th + 0.1
	var fw := 0.09
	var c := o + dir * (rc.position.x + rc.size.x * 0.5) + Vector3.UP * (rc.position.y + rc.size.y * 0.5)
	mb.add_box(c + Vector3.UP * (rc.size.y * 0.5 + fw * 0.5), Vector3(rc.size.x + fw * 2.0, fw, t), basis, Color(1, 1, 1, 0.8))
	mb.add_box(c - Vector3.UP * (rc.size.y * 0.5 + fw * 0.5) , Vector3(rc.size.x + fw * 2.0, fw, t + 0.08), basis, Color(1, 1, 1, 0.8))
	mb.add_box(c - dir * (rc.size.x * 0.5 + fw * 0.5), Vector3(fw, rc.size.y, t), basis, Color(1, 1, 1, 0.8))
	mb.add_box(c + dir * (rc.size.x * 0.5 + fw * 0.5), Vector3(fw, rc.size.y, t), basis, Color(1, 1, 1, 0.8))
	if rc.position.y > 0.3:
		mb.add_box(c, Vector3(0.04, rc.size.y, 0.05), basis, Color(1, 1, 1, 0.7))
		mb.add_box(c, Vector3(rc.size.x, 0.04, 0.05), basis, Color(1, 1, 1, 0.7))
	if shutters:
		var ang := rng.randf_range(0.5, 1.3)
		for sd: float in [-1.0, 1.0]:
			if rng.randf() < 0.75:
				var hinge := c + dir * sd * (rc.size.x * 0.5 + fw)
				var swing := dir * cos(ang) * sd + basis.z * sin(ang) * (1.0 if sd > 0.0 else -1.0)
				var sb := Basis(swing.normalized(), Vector3.UP, swing.normalized().cross(Vector3.UP))
				mb.add_box(hinge + swing * rc.size.x * 0.25, Vector3(rc.size.x * 0.5, rc.size.y * 0.96, 0.05), sb * Basis(Vector3.BACK, jit(0.06)), Color(1, 1, 1, 0.9))


func gable_end(S: Dictionary, z: float, w: float, h: float, pitch_deg: float, th: float, decay: float) -> void:
	var t := tan(deg_to_rad(pitch_deg))
	var mb := bb(S, "wood")
	var y := h
	var shade := 0.8
	while y < h + w * 0.5 * t - 0.1:
		var hw := (h + w * 0.5 * t - (y + 0.1)) / t
		if hw > 0.2 and rng.randf() > decay * 0.8:
			mb.add_box(Vector3(jit(0.02), y + 0.1, z), Vector3(hw * 2.0, 0.19, th), Basis.IDENTITY, mb.tint(Color(1, 1, 1, shade), 0.2))
		y += 0.2


func roof(S: Dictionary, w: float, d: float, h: float, pitch_deg: float, over: float, state: String, decay: float) -> void:
	var p := deg_to_rad(pitch_deg)
	var t := tan(p)
	var ridge_y := h + w * 0.5 * t
	var half := w * 0.5 + over
	var slope_len := half / cos(p)
	var zlen := d + over * 2.0
	var mb := bb(S, "roof")
	var rf := bb(S, "wood_dark")
	var snow := bb(S, "snow")
	for s: float in [-1.0, 1.0]:
		var sd := Vector3(s * cos(p), -sin(p), 0)
		var un := Vector3(s * sin(p), cos(p), 0)
		var basis := Basis(sd, un, sd.cross(un))
		var ridge := Vector3(0, ridge_y, 0)
		# rafters
		var zr := -zlen * 0.5 + 0.1
		while zr <= zlen * 0.5:
			if rng.randf() > decay * 0.7 or state == "none":
				rf.add_box(ridge + sd * (slope_len * 0.5) - un * 0.06 + Vector3(0, 0, zr), Vector3(slope_len, 0.14, 0.13), basis * Basis(Vector3.BACK, jit(0.01)), Color(1, 1, 1, 0.8))
			zr += 0.85
		if state == "none":
			continue
		var x := 0.12
		var course := 0
		while x < slope_len:
			var zz := -zlen * 0.5
			while zz < zlen * 0.5 - 0.05:
				var seg := minf(rng.randf_range(1.6, 3.2), zlen * 0.5 - zz)
				var missing := rng.randf() < decay * 0.9
				if state == "half" and (zz + seg * 0.5) > 0.0:
					missing = true
				if state == "collapsed" and s < 0.0 and x > slope_len * 0.35 and (zz + seg * 0.5) > -zlen * 0.2:
					missing = true
				if not missing:
					var shade := 0.7 + 0.3 * (x / slope_len)
					var pos := ridge + sd * x + un * 0.045 + Vector3(0, 0, zz + seg * 0.5)
					mb.add_box(pos, Vector3(0.36, 0.07, seg - 0.01), basis * Basis(Vector3.BACK, jit(0.05)), mb.tint(Color(1, 1, 1, shade), 0.2))
				zz += seg
			x += 0.3
			course += 1
		# snow blanket in patches (thicker toward the middle, ragged at the eave)
		var zs := -zlen * 0.5
		while zs < zlen * 0.5 - 0.2:
			var seg := minf(rng.randf_range(1.2, 2.6), zlen * 0.5 - zs)
			var skip := rng.randf() < 0.1 + decay * 0.5 or (state == "half" and zs + seg * 0.5 > 0.0)
			if state == "collapsed" and s < 0.0:
				skip = skip or zs > -zlen * 0.3
			if not skip:
				var start := rng.randf_range(0.0, 0.25)
				var ln := slope_len * rng.randf_range(0.7, 0.96) - start
				var thick := rng.randf_range(0.12, 0.24)
				snow.add_box(ridge + sd * (start + ln * 0.5) + un * (0.1 + thick * 0.5) + Vector3(0, 0, zs + seg * 0.5), Vector3(ln, thick, seg - 0.04), basis * Basis(Vector3.BACK, jit(0.03)), Color(1, 1, 1, 1))
			zs += seg
	if state != "none":
		mb.add_box(Vector3(0, ridge_y + 0.06, 0), Vector3(0.3, 0.16, zlen), Basis.IDENTITY, Color(1, 1, 1, 0.9))
		snow.add_box(Vector3(0, ridge_y + 0.2, 0), Vector3(0.36, 0.14, zlen * 0.9), Basis.IDENTITY, Color(1, 1, 1, 1))
	else:
		rf.add_box(Vector3(0, ridge_y, 0), Vector3(0.18, 0.2, zlen), Basis.IDENTITY, Color(1, 1, 1, 0.9))
		snow.add_box(Vector3(0, ridge_y + 0.14, 0), Vector3(0.3, 0.12, zlen * 0.8), Basis.IDENTITY, Color(1, 1, 1, 1))
	# icicles under the eaves
	if state != "none":
		var ib := bb(S, "ice")
		for s: float in [-1.0, 1.0]:
			var ey := ridge_y - half * t
			var zi := -zlen * 0.5 + 0.2
			while zi < zlen * 0.5:
				if rng.randf() < 0.55:
					var ln := rng.randf_range(0.15, 0.55)
					ib.add_cyl(Vector3(s * (half - 0.1), ey - 0.02, zi), Vector3(s * (half - 0.1), ey - ln, zi), 0.035, 0.0, 4, Color(1, 1, 1, 1))
				zi += rng.randf_range(0.25, 0.6)


# ================================================================== small props (added into a batch set S, local space)
func add_barrel(S: Dictionary, pos: Vector3, basis: Basis, lid := true) -> void:
	var wd := bb(S, "wood_dark")
	var mt := bb(S, "metal")
	var col := Color(1, 1, 1, 0.9)
	wd.add_cyl(pos + basis * Vector3(0, 0, 0), pos + basis * Vector3(0, 0.45, 0), 0.27, 0.33, 9, wd.tint(col, 0.2), false, true)
	wd.add_cyl(pos + basis * Vector3(0, 0.45, 0), pos + basis * Vector3(0, 0.9, 0), 0.33, 0.27, 9, wd.tint(col, 0.2), lid)
	for y: float in [0.12, 0.45, 0.78]:
		var r := 0.27 + 0.06 * (1.0 - absf(y - 0.45) / 0.45) + 0.012
		mt.add_cyl(pos + basis * Vector3(0, y - 0.025, 0), pos + basis * Vector3(0, y + 0.025, 0), r, r, 9, Color(1, 1, 1, 1))


func add_crate(S: Dictionary, pos: Vector3, size: Vector3, basis: Basis, mat := "wood") -> void:
	var mb := bb(S, mat)
	var bd := bb(S, "wood_dark")
	mb.add_box(pos, size, basis, mb.tint(Color(1, 1, 1, 0.9), 0.2))
	var s := size * 0.5
	for sx: float in [-1.0, 1.0]:
		for sz: float in [-1.0, 1.0]:
			bd.add_box(pos + basis * Vector3(sx * (s.x - 0.03), 0, sz * (s.z - 0.03)), Vector3(0.07, size.y + 0.03, 0.07), basis, Color(1, 1, 1, 0.8))
	bd.add_box(pos + basis * Vector3(0, s.y - 0.04, 0), Vector3(size.x + 0.04, 0.06, size.z * 0.18), basis, Color(1, 1, 1, 0.8))


func add_tire(S: Dictionary, pos: Vector3, basis: Basis) -> void:
	bb(S, "charred").add_torus(pos, basis, 0.3, 0.12, 14, 7, Color(1, 1, 1, 0.8))


func add_log(S: Dictionary, p0: Vector3, p1: Vector3, r: float, mat := "bark") -> void:
	var mb := bb(S, mat)
	var cut := bb(S, "wood_grey")
	mb.add_cyl(p0, p1, r, r * 0.9, 7, mb.tint(Color(1, 1, 1, 0.9), 0.2))
	cut.add_cyl(p1, p1 + (p1 - p0).normalized() * 0.01, r * 0.9, r * 0.88, 7, Color(1, 1, 1, 0.9), true)
	cut.add_cyl(p0, p0 - (p1 - p0).normalized() * 0.01, r, r * 0.98, 7, Color(1, 1, 1, 0.9), false, true)


func add_wheel(S: Dictionary, pos: Vector3, basis: Basis, R := 0.5) -> void:
	var wd := bb(S, "wood_dark")
	var mt := bb(S, "metal")
	wd.add_torus(pos, basis, R, 0.045, 14, 5, Color(1, 1, 1, 0.9))
	for i in 8:
		var a := float(i) / 8.0 * TAU
		wd.add_cyl(pos, pos + basis * Vector3(cos(a), 0, sin(a)) * R, 0.035, 0.028, 4, Color(1, 1, 1, 0.9))
	mt.add_cyl(pos - basis.y * 0.07, pos + basis.y * 0.07, 0.07, 0.07, 7, Color(1, 1, 1, 1), true, true)


# ================================================================== a complete house (cabin, cottages, barn)
func build_house(xf: Transform3D, w: float, d: float, h: float, o: Dictionary) -> void:
	var S := {}
	var decay: float = o.get("decay", 0.0)
	var state: String = o.get("roof", "full")
	var cabin: bool = o.get("cabin", false)
	var hx := w * 0.5
	var hz := d * 0.5
	var th := 0.24
	var pitch := 30.0
	var sb := bb(S, "stone")
	var corners := [Vector2(-hx, -hz), Vector2(hx, -hz), Vector2(hx, hz), Vector2(-hx, hz)]
	for i in 4:
		var a: Vector2 = corners[i]
		var b: Vector2 = corners[(i + 1) % 4]
		var L := a.distance_to(b)
		var dir := (b - a) / L
		var yaw := atan2(-dir.y, dir.x)
		var u := 0.0
		while u < L - 0.1:
			var ln := minf(rng.randf_range(0.7, 1.3), L - u)
			var c := a + dir * (u + ln * 0.5)
			sb.add_box(Vector3(c.x, 0.15, c.y), Vector3(ln - 0.05, 0.36 + jit(0.06), th + 0.22), Basis(Vector3.UP, yaw), sb.tint(Color(1, 1, 1, 0.8), 0.3))
			u += ln
	# openings
	var back: Array = []
	var right: Array = []
	var front: Array = [Rect2(hx - 0.85, 0.0, 1.7, 2.2)]
	var left: Array = []
	back.append(Rect2(w * 0.7 - 0.4, 1.2, 0.8, 0.9))
	left.append(Rect2(hz + 0.3 - 0.5, 1.15, 1.0, 1.0))
	right.append(Rect2(hz + 0.2 - 0.5, 1.15, 1.0, 1.0))
	if d > 5.5:
		left.append(Rect2(hz - 1.8 - 0.5, 1.15, 1.0, 1.0))
		right.append(Rect2(hz - 2.0 - 0.5, 1.15, 1.0, 1.0))
	if w > 7.5:
		front.append(Rect2(hx - 2.9 - 0.5, 1.15, 1.0, 1.0))
	var holes: int = o.get("holes", 0)
	var sides := [back, right, front, left]
	for k in holes:
		var tgt: Array = sides[rng.randi() % 4]
		tgt.append(Rect2(rng.randf_range(0.6, 3.2), rng.randf_range(0.0, 1.2), rng.randf_range(0.9, 1.8), rng.randf_range(1.0, 1.8)))
	var wa := [
		[Vector2(-hx, -hz), Vector2(hx, -hz), back],
		[Vector2(hx, -hz), Vector2(hx, hz), right],
		[Vector2(hx, hz), Vector2(-hx, hz), front],
		[Vector2(-hx, hz), Vector2(-hx, -hz), left]]
	for wl in wa:
		var a: Vector2 = wl[0]
		var b: Vector2 = wl[1]
		var ops: Array = wl[2]
		# keep openings inside the wall
		var Lw := a.distance_to(b)
		var clean: Array = []
		for op in ops:
			var rc: Rect2 = op
			if rc.end.x < Lw - 0.2 and rc.position.x > 0.2:
				clean.append(rc)
		wall(S, a, b, h, th, clean, decay)
		wall_collision(xf, a, b, h, th, clean)
		for rc in clean:
			if (rc as Rect2).position.y > 0.3 or (rc as Rect2).size.y < 2.0:
				opening_frame(S, a, b, rc, th, rng.randf() < 0.7)
			else:
				opening_frame(S, a, b, rc, th, false)
		# corner post
		bb(S, "wood_dark").add_box(Vector3(a.x, h * 0.5 + 0.05, a.y), Vector3(0.34, h + 0.12, 0.34), Basis.IDENTITY, Color(1, 1, 1, 0.8))
	# door leaf
	var dl := bb(S, "wood_dark")
	var ang := rng.randf_range(1.0, 1.35)
	var hinge := Vector3(-0.85, 0, hz)
	var ddir := Vector3(cos(ang), 0, -sin(ang)) if cabin else Vector3(cos(ang), 0, sin(ang))
	var db := Basis(ddir, Vector3.UP, ddir.cross(Vector3.UP))
	dl.add_box(hinge + ddir * 0.43 + Vector3(0, 1.08, 0), Vector3(0.86, 2.12, 0.07), db, Color(1, 1, 1, 0.85))
	for yy: float in [0.45, 1.05, 1.65]:
		bb(S, "metal").add_box(hinge + ddir * 0.43 + Vector3(0, yy + 0.03, 0), Vector3(0.8, 0.05, 0.09), db, Color(1, 1, 1, 1))
	# floor boards
	var fl := bb(S, "floor")
	var zf := -hz + 0.25
	while zf < hz - 0.2:
		if rng.randf() > decay * 0.9:
			fl.add_box(Vector3(jit(0.02), 0.06 + jit(0.008), zf), Vector3(w - 0.16, 0.08, 0.46), Basis.IDENTITY, fl.tint(Color(1, 1, 1, 0.9), 0.25))
		zf += 0.5
	col_box(xf, Vector3(0, 0.0, 0), Vector3(w - 0.2, 0.2, d - 0.2))
	# roof + gables
	roof(S, w, d, h, pitch, 0.55, state, decay)
	for sz: float in [-1.0, 1.0]:
		gable_end(S, sz * hz, w, h, pitch, th * 0.8, decay)
	if cabin:
		cabin_interior(S, xf, w, d, h)
	elif o.get("clutter", true):
		for k in rng.randi_range(2, 4):
			var px := rng.randf_range(-hx + 0.8, hx - 0.8)
			var pz := rng.randf_range(-hz + 0.8, hz - 1.0)
			match rng.randi() % 4:
				0:
					add_barrel(S, Vector3(px, 0.1, pz), Basis(Vector3.UP, rng.randf() * TAU))
				1:
					add_crate(S, Vector3(px, 0.42, pz), Vector3(0.85, 0.7, 0.7), Basis(Vector3.UP, rng.randf() * TAU), "wood_grey")
				2:
					var ln := rng.randf_range(0.8, 2.2)
					var ya := rng.randf() * TAU
					var dv := Vector3(cos(ya), 0, sin(ya))
					add_log(S, Vector3(px, 0.2, pz), Vector3(px, 0.2, pz) + dv * ln, 0.16)
				3:
					var pb := bb(S, "wood_grey")
					for q in 4:
						pb.add_box(Vector3(px + jit(0.4), 0.1 + q * 0.03, pz + jit(0.4)), Vector3(rng.randf_range(0.8, 1.6), 0.04, 0.17), Basis(Vector3.UP, rng.randf() * TAU), Color(1, 1, 1, 0.9))
	flush(S, xf)


func cabin_interior(S: Dictionary, xf: Transform3D, w: float, d: float, h: float) -> void:
	var hx := w * 0.5
	var hz := d * 0.5
	var wd := bb(S, "wood_dark")
	var cl := bb(S, "blanket")
	var lt := bb(S, "leather")
	var mt := bb(S, "metal")
	var wg := bb(S, "wood_grey")
	# bed (left, front)
	wd.add_box(Vector3(-3.0, 0.3, 1.2), Vector3(1.0, 0.1, 2.0), Basis.IDENTITY, Color(1, 1, 1, 0.8))
	for sx: float in [-0.45, 0.45]:
		for sz: float in [0.2, 2.2]:
			wd.add_box(Vector3(-3.0 + sx, 0.15, sz), Vector3(0.1, 0.3, 0.1), Basis.IDENTITY, Color(1, 1, 1, 0.7))
	wd.add_box(Vector3(-3.0, 0.62, 0.15), Vector3(1.05, 0.7, 0.08), Basis.IDENTITY, Color(1, 1, 1, 0.8))
	cl.add_box(Vector3(-3.0, 0.42, 1.55), Vector3(0.94, 0.14, 1.3), Basis(Vector3.BACK, 0.03), Color(1, 1, 1, 1))
	cl.add_box(Vector3(-3.0, 0.43, 0.65), Vector3(0.9, 0.12, 0.55), Basis.IDENTITY, Color(0.9, 0.85, 0.8, 1))
	lt.add_box(Vector3(-3.05, 0.5, 0.42), Vector3(0.5, 0.12, 0.3), Basis(Vector3.UP, 0.1), Color(1, 1, 1, 1))
	# ammo crate (back-left) – this is the real "crate" interaction point
	add_crate(S, Vector3(-3.0, 0.4, -2.3), Vector3(1.0, 0.7, 0.7), Basis.IDENTITY, "wood")
	wd.add_box(Vector3(-3.15, 0.86, -2.55), Vector3(1.05, 0.05, 0.6), Basis(Vector3.RIGHT, -0.9), Color(1, 1, 1, 0.8))
	for i in 5:
		mt.add_box(Vector3(-3.3 + i * 0.16, 0.77, -2.3 + jit(0.12)), Vector3(0.12, 0.08, 0.2), Basis(Vector3.UP, jit(0.4)), Color(1.1, 0.8, 0.35, 1))
	# table + lantern
	wd.add_box(Vector3(0, 0.82, -2.4), Vector3(1.5, 0.07, 0.8), Basis.IDENTITY, Color(1, 1, 1, 0.9))
	for sx: float in [-0.65, 0.65]:
		for sz: float in [-2.7, -2.1]:
			wd.add_box(Vector3(sx, 0.4, sz), Vector3(0.08, 0.8, 0.08), Basis.IDENTITY, Color(1, 1, 1, 0.7))
	mt.add_cyl(Vector3(0.35, 0.86, -2.35), Vector3(0.35, 1.02, -2.35), 0.07, 0.06, 7, Color(1, 1, 1, 1), true)
	mt.add_cyl(Vector3(-0.3, 0.86, -2.5), Vector3(-0.3, 1.0, -2.5), 0.045, 0.045, 7, Color(0.8, 1.0, 0.8, 1), true)
	# stools
	for st in [Vector2(0.3, -1.4), Vector2(-0.9, -1.7)]:
		wd.add_cyl(Vector3(st.x, 0.0, st.y), Vector3(st.x, 0.42, st.y), 0.17, 0.2, 8, Color(1, 1, 1, 0.8), true)
	# wood stash (right, back) – "pile" interaction point
	for layer in 3:
		var n := 5 - layer
		for i in n:
			var zc := -2.2 - 0.4 + (i - (n - 1) * 0.5) * 0.3
			var p0 := Vector3(2.45, 0.15 + layer * 0.26, -2.2 + (i - (n - 1) * 0.5) * 0.3)
			add_log(S, p0, p0 + Vector3(1.1, 0.0, jit(0.04)), 0.14)
	# shelf on the back wall with things on it
	wd.add_box(Vector3(1.9, 1.65, -2.8), Vector3(1.6, 0.05, 0.3), Basis.IDENTITY, Color(1, 1, 1, 0.8))
	for i in 4:
		mt.add_cyl(Vector3(1.4 + i * 0.35, 1.68, -2.8), Vector3(1.4 + i * 0.35, 1.68 + rng.randf_range(0.1, 0.22), -2.8), 0.045, 0.045, 7, mt.tint(Color(0.8, 0.75, 0.6, 1), 0.3), true)
	# rug
	cl.add_box(Vector3(0.0, 0.1, 0.3), Vector3(2.2, 0.02, 1.4), Basis(Vector3.UP, 0.08), Color(0.8, 0.7, 0.6, 1))
	# coat hanging by the door
	lt.add_box(Vector3(2.0, 1.55, 2.82), Vector3(0.5, 0.9, 0.1), Basis(Vector3.BACK, 0.05), Color(0.7, 0.7, 0.7, 1))
	# hanging lantern
	mt.add_cyl(Vector3(0, h + 1.1, -0.5), Vector3(0, 2.72, -0.5), 0.012, 0.012, 4, Color(1, 1, 1, 1))
	var lan := bb(S, "lantern")
	lan.add_ellipsoid(Vector3(0, 2.55, -0.5), Vector3(0.11, 0.15, 0.11), 5, 8, Color(1, 1, 1, 1))
	mt.add_cyl(Vector3(0, 2.7, -0.5), Vector3(0, 2.73, -0.5), 0.09, 0.05, 8, Color(1, 1, 1, 1), true)
	mt.add_cyl(Vector3(0, 2.38, -0.5), Vector3(0, 2.4, -0.5), 0.09, 0.07, 8, Color(1, 1, 1, 1), true)
	# chimney
	var sto := bb(S, "stone")
	var cx := 2.9
	var cz := -1.2
	var top := h + 2.0
	var y := 0.0
	while y < top:
		sto.add_box(Vector3(cx + jit(0.02), y + 0.2, cz + jit(0.02)), Vector3(0.9 + jit(0.04), 0.4, 0.9 + jit(0.04)), Basis(Vector3.UP, jit(0.04)), sto.tint(Color(1, 1, 1, 0.85), 0.3))
		y += 0.4
	bb(S, "snow").add_box(Vector3(cx, top + 0.3, cz), Vector3(1.0, 0.16, 1.0), Basis.IDENTITY, Color(1, 1, 1, 1))
	# lamp light
	var lamp := OmniLight3D.new()
	lamp.position = Vector3(0, 2.45, -0.5)
	lamp.light_color = Color(1.0, 0.68, 0.38)
	lamp.light_energy = 1.1
	lamp.omni_range = 7.5
	lamp.shadow_enabled = quality >= 2
	lamp.name = "CabinLamp"
	add_child(lamp)
	cabin_lamp = lamp
	chimney_top = xf * Vector3(cx, top + 0.4, cz)
	inter.append({"id": "crate", "pos": Vector3(-3.0, 0.4, -2.3)})
	inter.append({"id": "pile", "pos": Vector3(3.0, 0.4, -2.2)})
	solid_boxes_cabin(xf)


func solid_boxes_cabin(xf: Transform3D) -> void:
	col_box(xf, Vector3(-3.0, 0.4, -2.3), Vector3(1.0, 0.8, 0.7))
	col_box(xf, Vector3(0, 0.45, -2.4), Vector3(1.5, 0.9, 0.8))
	col_box(xf, Vector3(-3.0, 0.3, 1.2), Vector3(1.0, 0.6, 2.0))
	col_box(xf, Vector3(3.0, 0.4, -2.2), Vector3(1.3, 0.8, 1.3))


# ================================================================== lean-to shed, fences, well, wagon, graves
func build_shed(xf: Transform3D, L: float, depth: float) -> void:
	var S := {}
	var wg := bb(S, "wood_grey")
	var wd := bb(S, "wood_dark")
	var rf := bb(S, "roof")
	var sn := bb(S, "snow")
	var back_h := 2.7
	var front_h := 1.95
	# back wall of upright boards
	var x := -L * 0.5
	while x < L * 0.5:
		var bw := rng.randf_range(0.16, 0.26)
		if rng.randf() > 0.1:
			var hh := back_h + jit(0.12)
			wg.add_box(Vector3(x + bw * 0.5, hh * 0.5, -depth * 0.5), Vector3(bw - 0.02, hh, 0.07), Basis(Vector3.BACK, jit(0.03)), wg.tint(Color(1, 1, 1, 0.8), 0.25))
		x += bw
	col_box(xf, Vector3(0, back_h * 0.5, -depth * 0.5), Vector3(L, back_h, 0.2))
	# posts
	for i in 4:
		var px := -L * 0.5 + 0.2 + i * (L - 0.4) / 3.0
		var lean := jit(0.05)
		var ph := front_h
		if i == 2:
			lean = 0.28  # one post has given way
			ph -= 0.15
		wd.add_box(Vector3(px, ph * 0.5, depth * 0.5), Vector3(0.16, ph, 0.16), Basis(Vector3.BACK, lean), Color(1, 1, 1, 0.8))
		col_cyl_local(xf, Vector3(px, ph * 0.5, depth * 0.5), 0.12, ph)
	# slanted roof
	var a := atan2(back_h - front_h + 0.3, depth + 0.6)
	var sdir := Vector3(0, -sin(a), cos(a))
	var upn := Vector3(0, cos(a), sin(a))
	var basis := Basis(Vector3.RIGHT, upn, sdir)
	var start := Vector3(0, back_h + 0.25, -depth * 0.5 - 0.25)
	var slope_len := (depth + 0.6) / cos(a)
	var t := 0.0
	while t < slope_len:
		var xx := -L * 0.5 - 0.3
		while xx < L * 0.5 + 0.3:
			var sg := minf(rng.randf_range(1.6, 3.0), L * 0.5 + 0.3 - xx)
			if rng.randf() > 0.07:
				rf.add_box(start + sdir * (t + 0.18) + upn * 0.04 + Vector3(xx + sg * 0.5, 0, 0), Vector3(sg - 0.01, 0.06, 0.38), basis * Basis(Vector3.RIGHT, jit(0.05)), rf.tint(Color(1, 1, 1, 0.8), 0.2))
			xx += sg
		t += 0.34
	var xs := -L * 0.5 - 0.3
	while xs < L * 0.5:
		var sg := minf(rng.randf_range(1.2, 2.4), L * 0.5 + 0.3 - xs)
		if rng.randf() > 0.12:
			var ln := slope_len * rng.randf_range(0.75, 0.97)
			var thick := rng.randf_range(0.12, 0.22)
			sn.add_box(start + sdir * (ln * 0.5) + upn * (0.08 + thick * 0.5) + Vector3(xs + sg * 0.5, 0, 0), Vector3(sg - 0.03, thick, ln), basis * Basis(Vector3.RIGHT, jit(0.03)), Color(1, 1, 1, 1))
		xs += sg
	# stuff under the roof
	add_barrel(S, Vector3(-L * 0.5 + 0.7, 0.0, -depth * 0.5 + 0.55), Basis(Vector3.UP, 0.3))
	add_barrel(S, Vector3(-L * 0.5 + 1.4, 0.0, -depth * 0.5 + 0.5), Basis(Vector3.UP, 1.1))
	add_barrel(S, Vector3(L * 0.5 - 0.8, 0.25, -depth * 0.5 + 0.6), Basis(Vector3.RIGHT, PI * 0.5) * Basis(Vector3.UP, 0.4))
	add_crate(S, Vector3(0.6, 0.3, -depth * 0.5 + 0.5), Vector3(0.9, 0.6, 0.7), Basis(Vector3.UP, 0.2), "wood_grey")
	add_crate(S, Vector3(0.7, 0.9, -depth * 0.5 + 0.5), Vector3(0.7, 0.5, 0.6), Basis(Vector3.UP, 0.6), "wood_grey")
	add_tire(S, Vector3(L * 0.5 - 1.6, 0.12, -depth * 0.5 + 0.8), Basis(Vector3.BACK, 0.05))
	add_tire(S, Vector3(L * 0.5 - 1.6, 0.36, -depth * 0.5 + 0.8), Basis(Vector3.BACK, -0.05))
	add_tire(S, Vector3(L * 0.5 + 0.3, 0.3, depth * 0.5 + 0.2), Basis(Vector3.RIGHT, 1.2))
	# broken planks leaning on the back wall / against the front
	for i in 9:
		var px := rng.randf_range(-L * 0.5 + 0.3, L * 0.5 - 0.3)
		var lean := rng.randf_range(0.18, 0.5)
		var pl := rng.randf_range(1.0, 2.1)
		var b := Basis(Vector3.RIGHT, -lean) * Basis(Vector3.UP, jit(0.4))
		wg.add_box(Vector3(px, pl * 0.5 * cos(lean), -depth * 0.5 + 0.2 + pl * 0.5 * sin(lean)), Vector3(0.17, pl, 0.04), b, wg.tint(Color(1, 1, 1, 0.9), 0.25))
	for i in 5:
		var p := Vector3(rng.randf_range(-L * 0.5, L * 0.5), 0.05, rng.randf_range(0.0, depth * 0.5 + 1.2))
		wg.add_box(p, Vector3(rng.randf_range(0.8, 1.6), 0.04, 0.16), Basis(Vector3.UP, rng.randf() * TAU), Color(1, 1, 1, 0.9))
	# hanging lantern with a real light
	var lp := Vector3(-L * 0.5 + 0.2, front_h - 0.25, depth * 0.5 - 0.1)
	bb(S, "metal").add_cyl(lp + Vector3(0, 0.25, 0), lp + Vector3(0, 0.12, 0), 0.01, 0.01, 4, Color(1, 1, 1, 1))
	bb(S, "lantern").add_ellipsoid(lp, Vector3(0.09, 0.13, 0.09), 5, 8, Color(1, 1, 1, 1))
	var lamp := OmniLight3D.new()
	lamp.transform = xf * Transform3D(Basis(), lp)
	lamp.light_color = Color(1.0, 0.62, 0.3)
	lamp.light_energy = 1.3
	lamp.omni_range = 9.0
	add_child(lamp)
	flush(S, xf)


func col_cyl_local(xf: Transform3D, pos: Vector3, r: float, h: float) -> void:
	var g := xf * pos
	col_cyl(g, r, h)


func build_fence(pts: Array, broken := 0.25) -> void:
	var S := {}
	var wg := bb(S, "wood_grey")
	var wd := bb(S, "wood_dark")
	for i in pts.size() - 1:
		var a: Vector2 = pts[i]
		var b: Vector2 = pts[i + 1]
		var L := a.distance_to(b)
		var dir := (b - a) / L
		var yaw := atan2(-dir.y, dir.x)
		var n := maxi(1, int(L / 2.0))
		var step := L / n
		var gone := rng.randf() < broken * 0.6
		for k in n + 1:
			var c := a + dir * (k * step)
			var gy := hgt(c.x, c.y)
			var lean := Basis(Vector3.BACK, jit(0.16)) * Basis(Vector3.RIGHT, jit(0.14))
			wd.add_box(Vector3(c.x, gy + 0.62, c.y), Vector3(0.14, 1.5, 0.14), lean, wd.tint(Color(1, 1, 1, 0.8), 0.25))
		# vertical slats
		var u := 0.1
		while u < L - 0.1:
			if rng.randf() > broken:
				var c := a + dir * u
				var gy := hgt(c.x, c.y)
				var hh := rng.randf_range(0.8, 1.35)
				var tilt := Basis(Vector3.BACK, jit(0.22)) * Basis(Vector3.RIGHT, jit(0.12))
				wg.add_box(Vector3(c.x, gy + hh * 0.5 - 0.02, c.y), Vector3(0.12, hh, 0.035), Basis(Vector3.UP, yaw) * tilt, wg.tint(Color(1, 1, 1, 0.85), 0.3))
			elif rng.randf() < 0.6:
				var c := a + dir * u + Vector2(jit(0.5), jit(0.5))
				var gy := hgt(c.x, c.y)
				wg.add_box(Vector3(c.x, gy + 0.04, c.y), Vector3(0.12, rng.randf_range(0.5, 1.2), 0.035), Basis(Vector3.UP, rng.randf() * TAU) * Basis(Vector3.RIGHT, PI * 0.5 + jit(0.1)), Color(1, 1, 1, 0.9))
			u += rng.randf_range(0.14, 0.2)
		# rails (some dropped at one end)
		for ry: float in [0.45, 1.0]:
			var m0 := a
			var m1 := b
			var y0 := hgt(m0.x, m0.y) + ry
			var y1 := hgt(m1.x, m1.y) + ry
			if rng.randf() < broken:
				y1 = hgt(m1.x, m1.y) + 0.1
			elif rng.randf() < 0.15:
				continue
			var pa := Vector3(m0.x, y0, m0.y)
			var pb := Vector3(m1.x, y1, m1.y)
			var dv := (pb - pa)
			var rl := dv.length()
			var bx := dv / rl
			var by := Vector3.UP
			var bz := bx.cross(by).normalized()
			by = bz.cross(bx)
			wd.add_box((pa + pb) * 0.5 + Vector3(0, 0, 0), Vector3(rl, 0.09, 0.05), Basis(bx, by, bz), wd.tint(Color(1, 1, 1, 0.85), 0.2))
		if not gone:
			var mid := (a + b) * 0.5
			col_box(Transform3D.IDENTITY, Vector3(mid.x, hgt(mid.x, mid.y) + 0.6, mid.y), Vector3(L, 1.2, 0.12), Vector3(0, rad_to_deg(yaw), 0))
	flush(S)


func build_well(c: Vector2) -> void:
	var S := {}
	var st := bb(S, "stone")
	var wd := bb(S, "wood_dark")
	var y0 := hgt(c.x, c.y)
	for i in 12:
		var a := float(i) / 12.0 * TAU
		var p := Vector3(c.x + cos(a) * 0.85, y0 + 0.45, c.y + sin(a) * 0.85)
		st.add_box(p, Vector3(0.5, 0.9 + jit(0.08), 0.42), Basis(Vector3.UP, -a + PI * 0.5), st.tint(Color(1, 1, 1, 0.85), 0.3))
	bb(S, "charred").add_cyl(Vector3(c.x, y0 + 0.6, c.y), Vector3(c.x, y0 + 0.62, c.y), 0.7, 0.7, 10, Color(0.3, 0.3, 0.3, 1), true)
	for sx: float in [-1.0, 1.0]:
		wd.add_box(Vector3(c.x + sx * 0.95, y0 + 1.5, c.y), Vector3(0.14, 3.0, 0.14), Basis(Vector3.BACK, sx * 0.03), Color(1, 1, 1, 0.8))
	wd.add_cyl(Vector3(c.x - 1.0, y0 + 2.5, c.y), Vector3(c.x + 1.0, y0 + 2.5, c.y), 0.07, 0.07, 6, Color(1, 1, 1, 0.8))
	for s2: float in [-1.0, 1.0]:
		bb(S, "roof").add_box(Vector3(c.x + s2 * 0.55, y0 + 3.05, c.y), Vector3(1.5, 0.07, 1.7), Basis(Vector3.BACK, -s2 * 0.5), Color(1, 1, 1, 0.9))
		bb(S, "snow").add_box(Vector3(c.x + s2 * 0.55, y0 + 3.15, c.y), Vector3(1.4, 0.16, 1.6), Basis(Vector3.BACK, -s2 * 0.5), Color(1, 1, 1, 1))
	wd.add_cyl(Vector3(c.x, y0 + 1.6, c.y), Vector3(c.x, y0 + 2.4, c.y), 0.01, 0.01, 3, Color(1, 1, 1, 1))
	wd.add_cyl(Vector3(c.x + 0.1, y0 + 1.3, c.y), Vector3(c.x + 0.1, y0 + 1.6, c.y), 0.14, 0.17, 7, Color(1, 1, 1, 1), false, true)
	col_cyl(Vector3(c.x, y0 + 0.5, c.y), 1.1, 1.0)
	flush(S)


func build_wagon(c: Vector2, yaw: float) -> void:
	var S := {}
	var xf := Transform3D(Basis(Vector3.UP, yaw), Vector3(c.x, hgt(c.x, c.y), c.y))
	var wd := bb(S, "wood_dark")
	var wg := bb(S, "wood_grey")
	var tilt := Basis(Vector3.BACK, 0.16)
	for i in 8:
		wg.add_box(tilt * Vector3(0, 0.78, -0.8 + i * 0.23), Vector3(2.4, 0.06, 0.21), tilt, wg.tint(Color(1, 1, 1, 0.9), 0.25))
	for sz: float in [-0.9, 0.9]:
		wd.add_box(tilt * Vector3(0, 0.68, sz), Vector3(2.5, 0.08, 0.1), tilt, Color(1, 1, 1, 0.8))
		wd.add_box(tilt * Vector3(0, 1.0, sz), Vector3(2.4, 0.3, 0.05), tilt, Color(1, 1, 1, 0.8))
	add_wheel(S, Vector3(0.9, 0.5, 1.0), Basis(Vector3.RIGHT, PI * 0.5))
	add_wheel(S, Vector3(0.9, 0.5, -1.0), Basis(Vector3.RIGHT, PI * 0.5))
	add_wheel(S, Vector3(-1.9, 0.12, 0.6), Basis(Vector3.RIGHT, 0.2))
	wd.add_cyl(Vector3(1.2, 0.7, 0.3), Vector3(3.6, 0.3, 0.9), 0.06, 0.05, 6, Color(1, 1, 1, 0.8))
	wd.add_cyl(Vector3(1.2, 0.7, -0.3), Vector3(3.4, 0.05, -1.4), 0.06, 0.05, 6, Color(1, 1, 1, 0.8))
	flush(S, xf)
	col_box(xf, Vector3(0, 0.7, 0), Vector3(2.6, 1.0, 2.0))


func build_graves(c: Vector2) -> void:
	var S := {}
	var wg := bb(S, "wood_grey")
	var st := bb(S, "stone")
	var sn := bb(S, "snow")
	for i in 14:
		var gx := c.x + (i % 5) * 3.0 - 6.0 + jit(0.5)
		var gz := c.y + (i / 5) * 3.6 - 3.6 + jit(0.6)
		var gy := hgt(gx, gz)
		var yaw := jit(0.4)
		var lean := Basis(Vector3.UP, yaw) * Basis(Vector3.BACK, jit(0.25)) * Basis(Vector3.RIGHT, jit(0.2))
		sn.add_ellipsoid(Vector3(gx, gy + 0.05, gz + 1.1), Vector3(0.55, 0.22, 1.0), 4, 8, Color(1, 1, 1, 1))
		if rng.randf() < 0.55:
			wg.add_box(lean * Vector3(0, 0.0, 0) + Vector3(gx, gy + 0.6, gz), Vector3(0.1, 1.3, 0.08), lean, Color(1, 1, 1, 0.9))
			wg.add_box(Vector3(gx, gy + 0.95, gz) + lean * Vector3(0, 0.15, 0), Vector3(0.6, 0.09, 0.08), lean, Color(1, 1, 1, 0.9))
		else:
			st.add_box(Vector3(gx, gy + 0.45, gz), Vector3(0.62, 0.95, 0.14), lean, st.tint(Color(1, 1, 1, 0.9), 0.25))
			st.add_box(Vector3(gx, gy + 0.98, gz), Vector3(0.5, 0.12, 0.12), lean, Color(1, 1, 1, 0.9))
	flush(S)


# ================================================================== trees
func _limb(b: MB, p: Vector3, dir: Vector3, L: float, rad: float, depth: int, col: Color) -> void:
	var p1 := p + dir * L
	var seg := 5 if depth >= 2 else 4
	b.add_cyl(p, p1, rad, maxf(rad * 0.5, 0.012), seg, col)
	if depth <= 0:
		return
	var kids := 2 + (b.rng.randi() % 2)
	for k in kids:
		var rd := Vector3(b.rng.randf_range(-1, 1), b.rng.randf_range(-0.3, 0.9), b.rng.randf_range(-1, 1))
		var nd := (dir * 0.9 + rd * 0.8 + Vector3.UP * 0.25).normalized()
		var at := p + dir * L * b.rng.randf_range(0.45, 1.0)
		_limb(b, at, nd, L * b.rng.randf_range(0.5, 0.72), rad * 0.5, depth - 1, col)


func dead_tree_mesh(seed_v: int) -> ArrayMesh:
	var b := MB.new(seed_v)
	var col := Color(1, 1, 1, 1)
	var H := b.rng.randf_range(6.5, 9.5)
	var r0 := b.rng.randf_range(0.24, 0.34)
	b.add_cyl(Vector3(0, -0.3, 0), Vector3(0, 0.9, 0), r0 * 1.45, r0, 6, Color(1, 1, 1, 0.6))
	var segs := 5
	var sl := H / segs
	var p := Vector3(0, 0.5, 0)
	var dir := Vector3.UP
	var rad := r0
	for i in segs:
		var nd := (dir + Vector3(b.rng.randf_range(-0.14, 0.14), 0, b.rng.randf_range(-0.14, 0.14))).normalized()
		var p1 := p + nd * sl
		var r1 := rad * 0.8
		b.add_cyl(p, p1, rad, r1, 6, col)
		if i >= 1:
			var limbs := 1 + b.rng.randi() % 2
			for k in limbs:
				var yaw := b.rng.randf() * TAU
				var out := Vector3(cos(yaw), b.rng.randf_range(0.15, 0.75), sin(yaw)).normalized()
				_limb(b, p1 - nd * sl * 0.3, out, b.rng.randf_range(1.6, 2.8) * (1.0 - float(i) * 0.1), rad * 0.55, 2, col)
		p = p1
		dir = nd
		rad = r1
	b.add_cyl(p, p + dir * 1.6, rad, 0.015, 4, col)
	var m := b.build()
	m.surface_set_material(0, GFX.prop("bark_dead"))
	return m


func pine_mesh(seed_v: int) -> ArrayMesh:
	var tb := MB.new(seed_v)
	var nb := MB.new(seed_v + 7)
	var H := tb.rng.randf_range(7.5, 12.0)
	var R := tb.rng.randf_range(1.8, 2.6)
	tb.add_cyl(Vector3(0, -0.3, 0), Vector3(0, H, 0), 0.32, 0.04, 7, Color(1, 1, 1, 1))
	var tiers := 9
	for i in tiers:
		var t := float(i) / (tiers - 1)
		var y := lerpf(1.7, H * 0.88, t)
		var rad := R * pow(1.0 - t, 0.9) + 0.28
		var hh := lerpf(2.5, 1.5, t)
		var shade := lerpf(0.75, 1.0, t)
		nb.add_tier(Vector3(0, y, 0), hh, rad, 11, nb.tint(Color(shade, shade, shade, 1.0), 0.18), 0.28, 0.24)
	var m := ArrayMesh.new()
	var ta := tb.build()
	var na := nb.build()
	m.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, ta.surface_get_arrays(0))
	m.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, na.surface_get_arrays(0))
	m.surface_set_material(0, GFX.prop("bark"))
	m.surface_set_material(1, GFX.prop("needles"))
	return m


func tree_ok(x: float, z: float, margin := 0.0) -> bool:
	for nt in no_tree:
		var c: Vector2 = nt[0]
		if Vector2(x - c.x, z - c.y).length() < float(nt[1]) + margin:
			return false
	return path_dist(x, z) > 3.8 + margin


func scatter(mesh: Mesh, mat: Material, xfs: Array, sectors := 8, shadows := true, vis_end := 0.0) -> void:
	var groups := {}
	for t in xfs:
		var tf: Transform3D = t
		var k := Vector2i(int(floor(tf.origin.x / 36.0)), int(floor(tf.origin.z / 36.0)))  # small map cells: the GPU skips everything outside the view
		if not groups.has(k):
			groups[k] = []
		groups[k].append(tf)
	for k in groups.keys():
		var arr: Array = groups[k]
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.mesh = mesh
		mm.instance_count = arr.size()
		for i in arr.size():
			mm.set_instance_transform(i, arr[i])
		var mi := MultiMeshInstance3D.new()
		mi.multimesh = mm
		if mat != null:
			mi.material_override = mat
		if not shadows:
			mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		if true:
			mi.visibility_range_end = vis_end if vis_end > 0.0 else 330.0
			mi.visibility_range_end_margin = 10.0
			mi.visibility_range_fade_mode = GeometryInstance3D.VISIBILITY_RANGE_FADE_DISABLED
		add_child(mi)


func rand_xf(x: float, z: float, s_min: float, s_max: float, sink := 0.0, tilt := 0.0, uniform := true) -> Transform3D:
	var s := rng.randf_range(s_min, s_max)
	var sv := Vector3(s, s, s) if uniform else Vector3(s * rng.randf_range(0.85, 1.15), s, s * rng.randf_range(0.85, 1.15))
	var b := Basis(Vector3.UP, rng.randf() * TAU)
	if tilt > 0.0:
		b = b * Basis(Vector3.RIGHT, jit(tilt)) * Basis(Vector3.BACK, jit(tilt))
	b = b.scaled(sv)
	return Transform3D(b, Vector3(x, ground_h(x, z) - sink, z))


func build_trees() -> void:
	var dead: Array = []
	var pines: Array = []
	for i in 4:
		dead.append(dead_tree_mesh(100 + i * 13))
	for i in 3:
		pines.append(pine_mesh(300 + i * 17))
	# near trees: individual bodies so they can be chopped down
	var near_n: int = [22, 32, 42][quality]
	var tries := 0
	var placed := 0
	while placed < near_n and tries < 800:
		tries += 1
		var a := rng.randf() * TAU
		var d := rng.randf_range(16.0, 78.0)
		var x := cos(a) * d
		var z := sin(a) * d
		if not tree_ok(x, z, 1.0):
			continue
		placed += 1
		var is_dead := rng.randf() < 0.55
		var s := rng.randf_range(0.85, 1.3)
		var tb := StaticBody3D.new()
		tb.add_to_group("tree")
		tb.set_meta("hp", 5)
		var cs := CollisionShape3D.new()
		var sh := CylinderShape3D.new()
		sh.radius = 0.38
		sh.height = 6.0 * s
		cs.shape = sh
		cs.position = Vector3(0, 3.0 * s, 0)
		tb.add_child(cs)
		var mi := MeshInstance3D.new()
		mi.mesh = dead[rng.randi() % dead.size()] if is_dead else pines[rng.randi() % pines.size()]
		mi.scale = Vector3(s, s, s)
		mi.rotation.y = rng.randf() * TAU
		tb.add_child(mi)
		tb.position = Vector3(x, hgt(x, z) - 0.05, z)
		add_child(tb)
		choppable.append(tb)
	# far forest in multimeshes
	var far_n: int = [260, 420, 640][quality]
	var d_xf: Array = []
	var p_xf: Array = [[], [], []]
	var dead_xf: Array = [[], [], [], []]
	var cnt := 0
	tries = 0
	while cnt < far_n and tries < far_n * 6:
		tries += 1
		var a := rng.randf() * TAU
		var d := lerpf(18.0, 270.0, pow(rng.randf(), 0.8))
		var x := cos(a) * d
		var z := sin(a) * d
		if not tree_ok(x, z):
			continue
		if ground_h(x, z) > 45.0:
			continue
		cnt += 1
		if rng.randf() < 0.5:
			dead_xf[rng.randi() % 4].append(rand_xf(x, z, 0.9, 1.5, 0.05, 0.03))
		else:
			p_xf[rng.randi() % 3].append(rand_xf(x, z, 0.9, 1.6, 0.05, 0.02))
	for i in 4:
		if dead_xf[i].size() > 0:
			scatter(dead[i], null, dead_xf[i])
	for i in 3:
		if p_xf[i].size() > 0:
			scatter(pines[i], null, p_xf[i])


func make_stump(pos: Vector3) -> void:
	var S := {}
	var b := bb(S, "bark")
	b.add_cyl(pos + Vector3(0, -0.1, 0), pos + Vector3(0, 0.45, 0), 0.38, 0.3, 8, Color(1, 1, 1, 0.9))
	bb(S, "wood_grey").add_cyl(pos + Vector3(0, 0.44, 0), pos + Vector3(0, 0.45, 0), 0.3, 0.29, 8, Color(1, 1, 1, 1), true)
	flush(S)


# ================================================================== rocks, grass, debris, logs
func build_rocks() -> void:
	var meshes: Array = []
	for i in 5:
		var b := MB.new(500 + i * 11)
		var r := Vector3(b.rng.randf_range(0.7, 1.2), b.rng.randf_range(0.5, 0.9), b.rng.randf_range(0.7, 1.2))
		b.add_rock(Vector3.ZERO, r, Color(1, 1, 1, 1), 1, 0.35, 0.5)
		if i % 2 == 0:
			b.add_rock(Vector3(r.x * 0.9, -0.05, r.z * 0.4), r * 0.55, Color(1, 1, 1, 1), 1, 0.35, 0.5)
		meshes.append(b.build())
	var n: int = [160, 260, 380][quality]
	var xf: Array = [[], [], [], [], []]
	var tries := 0
	var cnt := 0
	while cnt < n and tries < n * 5:
		tries += 1
		var a := rng.randf() * TAU
		var d := lerpf(8.0, 230.0, pow(rng.randf(), 0.9))
		var x := cos(a) * d
		var z := sin(a) * d
		if path_dist(x, z) < 2.0 or Vector2(x, z).length() < 8.0:
			continue
		var big := rng.randf() < 0.12
		cnt += 1
		xf[rng.randi() % 5].append(rand_xf(x, z, 1.8 if big else 0.4, 3.4 if big else 1.3, 0.25, 0.25, false))
	for i in 5:
		if xf[i].size() > 0:
			scatter(meshes[i], GFX.prop("rock"), xf[i], 6, true, 160.0)


func tuft_mesh() -> ArrayMesh:
	var b := MB.new(77)
	for i in 14:
		var a := rng_f(b) * TAU
		var r := rng_f(b) * 0.25
		var lean := Vector3(cos(a), 0, sin(a)) * (0.06 + rng_f(b) * 0.22)
		b.add_blade(Vector3(cos(a + 1.0) * r, 0, sin(a + 1.0) * r), 0.3 + rng_f(b) * 0.55, 0.09 + rng_f(b) * 0.06, lean, b.tint(Color(1, 1, 1, 1), 0.3))
	return b.build()


func rng_f(b: MB) -> float:
	return b.rng.randf()


func build_grass() -> void:
	var n: int = [700, 1400, 2200][quality]
	var xfs: Array = []
	var tries := 0
	while xfs.size() < n and tries < n * 6:
		tries += 1
		var a := rng.randf() * TAU
		var d := lerpf(4.0, 80.0, pow(rng.randf(), 0.85))
		var x := cos(a) * d
		var z := sin(a) * d
		var pd := path_dist(x, z)
		if pd < 1.8 or Vector2(x - fire_pos.x, z - fire_pos.z).length() < 3.0:
			continue
		if absf(x) < 5.0 and absf(z) < 4.0:
			continue
		# clumps near the path edge, fences and ruins
		var near_edge := pd < 7.0
		if not near_edge and rng.randf() < 0.5:
			continue
		var t := rand_xf(x, z, 0.8, 1.5, 0.02, 0.0)
		xfs.append(t)
	scatter(tuft_mesh(), GFX.prop("grass"), xfs, 6, false, 70.0)


func debris_mesh(seed_v: int) -> ArrayMesh:
	var S := {}
	var save := rng
	rng = RandomNumberGenerator.new()
	rng.seed = seed_v
	var wg := bb(S, "wood_grey")
	var wd := bb(S, "wood_dark")
	var n := 4 + rng.randi() % 4
	for i in n:
		var p := Vector3(jit(1.1), 0.0, jit(1.1))
		var ln := rng.randf_range(0.6, 2.0)
		var lean := rng.randf_range(0.0, 0.5) if rng.randf() < 0.4 else 0.0
		var b := Basis(Vector3.UP, rng.randf() * TAU) * Basis(Vector3.RIGHT, lean) * Basis(Vector3.BACK, jit(0.12))
		(wg if rng.randf() < 0.6 else wd).add_box(p + Vector3(0, 0.06 + lean * 0.4, 0), Vector3(rng.randf_range(0.11, 0.2), 0.035, ln), b, Color(1, 1, 1, 0.9))
	for i in 4:
		var p := Vector3(jit(1.2), 0.04, jit(1.2))
		var a := rng.randf() * TAU
		wd.add_cyl(p, p + Vector3(cos(a), 0.05, sin(a)) * rng.randf_range(0.4, 1.1), 0.025, 0.012, 4, Color(1, 1, 1, 0.9))
	if rng.randf() < 0.5:
		var p := Vector3(jit(0.6), 0.0, jit(0.6))
		for k in 3:
			var a := rng.randf() * TAU
			bb(S, "rock").add_rock(p + Vector3(cos(a), 0, sin(a)) * 0.3, Vector3(0.16, 0.11, 0.16), Color(1, 1, 1, 1), 0, 0.3, 0.5)
	var out := ArrayMesh.new()
	for key in S.keys():
		var mb: MB = S[key]
		if mb.vert_count() == 0:
			continue
		var m := mb.build()
		out.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, m.surface_get_arrays(0))
		out.surface_set_material(out.get_surface_count() - 1, GFX.prop(key))
	rng = save
	return out


func build_debris() -> void:
	var meshes: Array = []
	for i in 6:
		meshes.append(debris_mesh(900 + i * 7))
	var centers: Array = [Vector2(0, 6), Vector2(0, 24), Vector2(7, 24), Vector2(-1, 40), Vector2(-19, 32), Vector2(17, 40), Vector2(-26, 60), Vector2(22, 64), Vector2(3, 55)]
	var n: int = [90, 150, 230][quality]
	var xf: Array = [[], [], [], [], [], []]
	for i in n:
		var x: float
		var z: float
		if rng.randf() < 0.55:
			var c: Vector2 = centers[rng.randi() % centers.size()]
			x = c.x + jit(11.0)
			z = c.y + jit(11.0)
		else:
			var a := rng.randf() * TAU
			var d := rng.randf_range(5.0, 70.0)
			x = cos(a) * d
			z = sin(a) * d
		if Vector2(x - fire_pos.x, z - fire_pos.z).length() < 1.8 or (absf(x) < 4.6 and absf(z) < 3.6):
			continue
		var t := rand_xf(x, z, 0.8, 1.4, 0.01, 0.05)
		xf[i % 6].append(t)
	for i in 6:
		if xf[i].size() > 0:
			scatter(meshes[i], null, xf[i], 6, true, 90.0)
	# lying logs, stumps and fallen branches
	var S := {}
	for i in [26, 40, 60][quality]:
		var a := rng.randf() * TAU
		var d := rng.randf_range(7.0, 70.0)
		var x := cos(a) * d
		var z := sin(a) * d
		if path_dist(x, z) < 2.0 or Vector2(x - fire_pos.x, z - fire_pos.z).length() < 2.5 or (absf(x) < 5.0 and absf(z) < 4.0):
			continue
		var y := hgt(x, z)
		var ya := rng.randf() * TAU
		var dv := Vector3(cos(ya), rng.randf_range(0.0, 0.08), sin(ya))
		var ln := rng.randf_range(1.2, 4.2)
		if rng.randf() < 0.6:
			add_log(S, Vector3(x, y + 0.14, z), Vector3(x, y + 0.14, z) + dv * ln, rng.randf_range(0.1, 0.2), "bark_dead")
		else:
			var bq := bb(S, "bark_dead")
			bq.add_cyl(Vector3(x, y + 0.04, z), Vector3(x, y + 0.2, z) + dv * ln, 0.06, 0.015, 4, Color(1, 1, 1, 0.9))
			for k in 3:
				var o := dv * ln * rng.randf_range(0.2, 0.8)
				var ang := ya + rng.randf_range(0.5, 1.5) * (1.0 if k % 2 == 0 else -1.0)
				bq.add_cyl(Vector3(x, y + 0.1, z) + o, Vector3(x, y + 0.2, z) + o + Vector3(cos(ang), 0.1, sin(ang)) * rng.randf_range(0.3, 0.8), 0.025, 0.008, 3, Color(1, 1, 1, 0.9))
	# benches / seats around the fire
	for k in 3:
		var a := 0.9 + k * 2.2
		var c := Vector3(fire_pos.x + cos(a) * 2.9, 0, fire_pos.z + sin(a) * 2.9)
		var y := hgt(c.x, c.z)
		var tangent := Vector3(-sin(a), 0, cos(a)) * 1.2
		add_log(S, Vector3(c.x, y + 0.22, c.z) - tangent, Vector3(c.x, y + 0.22, c.z) + tangent, 0.2)
	flush(S)


# ================================================================== blood
func build_blood() -> void:
	var tex := GFX.fbm()
	var mats: Array = []
	for i in 4:
		var m := SH.make(SH.BLOOD)
		m.set_shader_parameter("tex", tex)
		m.set_shader_parameter("seed", float(i) * 3.7)
		m.set_shader_parameter("stretch", [1.0, 1.0, 1.6, 0.7][i])
		mats.append(m)
	blood_mats = mats
	var spots: Array = []
	# drag marks leading into the ruined cottage, splashes by the shed and doors
	for i in 9:
		spots.append([Vector2(-2.5 - i * 1.7, 31.0 + i * 0.12 + jit(0.3)), rng.randf_range(0.5, 1.0), 1.57 + jit(0.15)])
	for p in [Vector2(5.5, 22.5), Vector2(6.8, 25.0), Vector2(-3.5, 18.0), Vector2(1.0, 36.0), Vector2(-1.8, 45.5), Vector2(14.5, 40.5), Vector2(-24.0, 59.0), Vector2(8.0, 62.0), Vector2(0.4, 12.5), Vector2(-5.5, 26.0), Vector2(-22.5, 5.0)]:
		spots.append([p + Vector2(jit(0.6), jit(0.6)), rng.randf_range(1.2, 2.4), rng.randf() * TAU])
	for s in spots:
		var p: Vector2 = s[0]
		var mi := MeshInstance3D.new()
		var q := QuadMesh.new()
		var sz: float = s[1]
		q.size = Vector2(sz, sz)
		mi.mesh = q
		mi.material_override = mats[rng.randi() % 4]
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		mi.position = Vector3(p.x, hgt(p.x, p.y) + 0.035, p.y)
		mi.rotation = Vector3(-PI * 0.5, 0, s[2])
		add_child(mi)


# ================================================================== castle on the far crag
func build_castle() -> void:
	var S := {}
	var c := bb(S, "castle")
	var gy := hgt(CASTLE.x, CASTLE.y)
	var sc := 1.7
	var o := Vector3(CASTLE.x, gy - 4.0, CASTLE.y)
	var wall_r := 30.0
	for i in 16:
		var a0 := float(i) / 16.0 * TAU
		var a1 := float(i + 1) / 16.0 * TAU
		var p0 := Vector3(cos(a0), 0, sin(a0)) * wall_r
		var p1 := Vector3(cos(a1), 0, sin(a1)) * wall_r
		var mid := (p0 + p1) * 0.5
		var yaw := atan2(-(p1 - p0).z, (p1 - p0).x)
		c.add_box(o + mid * sc + Vector3(0, 7.0 * sc, 0), Vector3(p0.distance_to(p1) * sc + 1.0, 14.0 * sc, 2.4 * sc), Basis(Vector3.UP, yaw), Color(1, 1, 1, 1))
		for k in 4:
			var q := mid + (p1 - p0).normalized() * (k - 1.5) * 4.0
			c.add_box(o + q * sc + Vector3(0, 14.8 * sc, 0), Vector3(2.0 * sc, 1.8 * sc, 2.6 * sc), Basis(Vector3.UP, yaw), Color(1, 1, 1, 1))
	for i in 5:
		var a := float(i) / 5.0 * TAU + 0.3
		var p := Vector3(cos(a), 0, sin(a)) * wall_r
		var th := rng_f(c) * 8.0 + 22.0
		c.add_cyl(o + p * sc + Vector3(0, -2, 0), o + p * sc + Vector3(0, th * sc, 0), 5.0 * sc, 4.6 * sc, 10, Color(1, 1, 1, 1))
		c.add_cyl(o + p * sc + Vector3(0, th * sc, 0), o + p * sc + Vector3(0, (th + 11.0) * sc, 0), 6.0 * sc, 0.0, 10, Color(0.5, 0.5, 0.6, 1))
	# central keep with a tall gothic spire
	c.add_box(o + Vector3(0, 20.0 * sc, 0), Vector3(15 * sc, 40 * sc, 15 * sc), Basis.IDENTITY, Color(1, 1, 1, 1))
	for sx: float in [-1.0, 1.0]:
		for sz: float in [-1.0, 1.0]:
			c.add_cyl(o + Vector3(sx * 8.0, 0, sz * 8.0) * sc, o + Vector3(sx * 8.0, 46, sz * 8.0) * sc, 2.4 * sc, 2.0 * sc, 8, Color(1, 1, 1, 1))
			c.add_cyl(o + Vector3(sx * 8.0, 46, sz * 8.0) * sc, o + Vector3(sx * 8.0, 58, sz * 8.0) * sc, 2.8 * sc, 0.0, 8, Color(0.5, 0.5, 0.6, 1))
	c.add_cyl(o + Vector3(0, 40, 0) * sc, o + Vector3(0, 62, 0) * sc, 4.5 * sc, 3.5 * sc, 8, Color(1, 1, 1, 1))
	c.add_cyl(o + Vector3(0, 62, 0) * sc, o + Vector3(0, 90, 0) * sc, 5.5 * sc, 0.0, 8, Color(0.5, 0.5, 0.6, 1))
	# a few lit windows – the only warmth up there
	var lt := bb(S, "lantern")
	for i in 8:
		var a := rng_f(c) * TAU
		var hy := rng_f(c) * 22.0 + 12.0
		lt.add_box(o + Vector3(cos(a) * 7.8, hy, sin(a) * 7.8) * sc, Vector3(0.9 * sc, 2.0 * sc, 0.2 * sc), Basis(Vector3.UP, -a + PI * 0.5), Color(1, 1, 1, 1))
	flush(S, Transform3D.IDENTITY, false)


# ================================================================== campfire (fire + embers + smoke + light)
var fire_emitters: Array = []
var fire_smoke: CPUParticles3D
var fire_light: OmniLight3D
var fire_sparks: CPUParticles3D


func _curve(a: float, b: float) -> Curve:
	var c := Curve.new()
	c.add_point(Vector2(0, a))
	c.add_point(Vector2(1, b))
	return c


func make_flame(parent: Node3D, scale_f: float, amount: int, col_a: Color, col_b: Color, size: float, life: float) -> CPUParticles3D:
	var p := CPUParticles3D.new()
	p.amount = amount
	p.lifetime = life
	p.emission_shape = CPUParticles3D.EMISSION_SHAPE_SPHERE
	p.emission_sphere_radius = 0.2 * scale_f
	p.direction = Vector3.UP
	p.spread = 14.0
	p.gravity = Vector3(0, 1.6, 0)
	p.initial_velocity_min = 0.35
	p.initial_velocity_max = 0.9
	p.scale_amount_min = 0.8
	p.scale_amount_max = 1.3
	p.scale_amount_curve = _curve(1.0, 0.08)
	p.mesh = GFX.quad(size * scale_f, GFX.sprite_mat(GFX.soft_sprite("flame", 0.25), true, false), 1.7)
	var g := Gradient.new()
	g.offsets = PackedFloat32Array([0.0, 0.35, 1.0])
	g.colors = PackedColorArray([col_a, col_b, Color(0.25, 0.04, 0.0, 0.0)])
	p.color_ramp = g
	parent.add_child(p)
	return p


func make_smoke(parent: Node3D, amount: int, life: float, size: float, dark: float) -> CPUParticles3D:
	var p := CPUParticles3D.new()
	p.amount = amount
	p.lifetime = life
	p.emission_shape = CPUParticles3D.EMISSION_SHAPE_SPHERE
	p.emission_sphere_radius = 0.25
	p.direction = Vector3.UP
	p.spread = 10.0
	p.gravity = Vector3(0.35, 0.55, 0.1)
	p.initial_velocity_min = 0.4
	p.initial_velocity_max = 0.9
	p.scale_amount_min = 0.7
	p.scale_amount_max = 1.2
	p.scale_amount_curve = _curve(0.3, 1.7)
	p.angle_min = -180.0
	p.angle_max = 180.0
	p.local_coords = false
	p.mesh = GFX.quad(size, GFX.sprite_mat(GFX.soft_sprite("smoke", 0.1), false, true))
	var g := Gradient.new()
	g.offsets = PackedFloat32Array([0.0, 0.2, 1.0])
	g.colors = PackedColorArray([Color(dark, dark, dark * 1.1, 0.0), Color(dark * 1.2, dark * 1.25, dark * 1.4, 0.32), Color(dark * 1.4, dark * 1.45, dark * 1.6, 0.0)])
	p.color_ramp = g
	parent.add_child(p)
	return p


func build_campfire() -> void:
	var root := Node3D.new()
	root.name = "Campfire"
	root.position = Vector3(fire_pos.x, hgt(fire_pos.x, fire_pos.z), fire_pos.z)
	add_child(root)
	var S := {}
	var ch := bb(S, "charred")
	for i in 5:
		var a := i * TAU / 5.0 + 0.3
		var dirv := Vector3(cos(a), 0.0, sin(a))
		ch.add_cyl(dirv * 0.75 + Vector3(0, 0.1, 0), dirv * 0.08 + Vector3(0, 0.5, 0), 0.1, 0.09, 6, ch.tint(Color(1, 1, 1, 0.9), 0.3), false, true)
	for i in 3:
		var a := i * TAU / 3.0 + 1.0
		ch.add_cyl(Vector3(cos(a), 0.06, sin(a)) * 0.55, Vector3(cos(a + 3.1), 0.12, sin(a + 3.1)) * 0.45, 0.07, 0.06, 6, Color(1, 1, 1, 0.8))
	for i in 10:
		var a := float(i) / 10.0 * TAU
		bb(S, "rock").add_rock(Vector3(cos(a), 0.06, sin(a)) * (0.95 + jit(0.08)), Vector3(0.2 + jit(0.04), 0.14, 0.2 + jit(0.04)), Color(0.8, 0.8, 0.85, 1), 0, 0.3, 0.4)
	bb(S, "charred").add_cyl(Vector3(0, 0.0, 0), Vector3(0, 0.03, 0), 1.25, 1.2, 12, Color(0.4, 0.4, 0.4, 1), true)
	flush(S, Transform3D(Basis(), root.position), true)
	var emb := bb(S, "lantern")
	for i in 14:
		var a := rng.randf() * TAU
		var r := rng.randf_range(0.05, 0.6)
		emb.add_box(Vector3(cos(a) * r, 0.07 + rng.randf() * 0.1, sin(a) * r), Vector3(0.07, 0.03, 0.06), Basis(Vector3.UP, rng.randf() * TAU), Color(1, 1, 1, 1))
	flush(S, Transform3D(Basis(), root.position), false)
	var fp := Node3D.new()
	fp.position = Vector3(0, 0.35, 0)
	root.add_child(fp)
	fire_emitters.append(make_flame(fp, 1.0, 22, Color(1.0, 0.9, 0.55, 0.95), Color(1.0, 0.42, 0.08, 0.65), 0.75, 0.75))
	fire_emitters.append(make_flame(fp, 1.5, 12, Color(1.0, 0.5, 0.15, 0.5), Color(0.8, 0.2, 0.03, 0.35), 1.0, 1.0))
	fire_sparks = CPUParticles3D.new()
	fire_sparks.amount = 16
	fire_sparks.lifetime = 1.8
	fire_sparks.emission_shape = CPUParticles3D.EMISSION_SHAPE_SPHERE
	fire_sparks.emission_sphere_radius = 0.25
	fire_sparks.direction = Vector3.UP
	fire_sparks.spread = 28.0
	fire_sparks.gravity = Vector3(0.3, 0.3, 0.0)
	fire_sparks.initial_velocity_min = 0.8
	fire_sparks.initial_velocity_max = 2.6
	fire_sparks.scale_amount_min = 0.4
	fire_sparks.scale_amount_max = 1.0
	fire_sparks.local_coords = false
	fire_sparks.mesh = GFX.quad(0.05, GFX.sprite_mat(GFX.soft_sprite("spark", 0.7), true, false))
	var sg := Gradient.new()
	sg.offsets = PackedFloat32Array([0.0, 0.6, 1.0])
	sg.colors = PackedColorArray([Color(1, 0.9, 0.5, 1), Color(1, 0.4, 0.1, 0.9), Color(0.6, 0.1, 0.0, 0.0)])
	fire_sparks.color_ramp = sg
	fp.add_child(fire_sparks)
	fire_smoke = make_smoke(fp, 18, 5.0, 1.6, 0.2)
	fire_smoke.position = Vector3(0, 0.6, 0)
	inter.append({"id": "fire", "pos": fire_pos})
	fire_light = OmniLight3D.new()
	fire_light.position = Vector3(0, 1.1, 0)
	fire_light.light_color = Color(1.0, 0.52, 0.2)
	fire_light.omni_range = 26.0
	fire_light.omni_attenuation = 1.3
	fire_light.shadow_enabled = quality >= 2  # omni shadows re-draw the whole village every frame
	fire_light.omni_shadow_mode = OmniLight3D.SHADOW_DUAL_PARABOLOID
	fire_light.shadow_bias = 0.05
	root.add_child(fire_light)


func add_chimney_smoke() -> void:
	var holder := Node3D.new()
	holder.position = chimney_top
	add_child(holder)
	var sm := make_smoke(holder, 12, 6.0, 1.3, 0.22)
	sm.emission_sphere_radius = 0.2


func add_window_glow(pos: Vector3, energy := 0.9) -> void:
	var l := OmniLight3D.new()
	l.position = pos
	l.light_color = Color(1.0, 0.66, 0.36)
	l.light_energy = energy
	l.omni_range = 8.0
	add_child(l)


# ================================================================== everything, in order
func _step(msg: String) -> void:
	progress.emit(msg)
	await get_tree().process_frame


func build_all() -> void:
	var houses: Array = [
		{"pos": Vector2(-19, 32), "yaw": PI * 0.5, "w": 7.0, "d": 5.0, "h": 2.8, "roof": "collapsed", "decay": 0.12, "holes": 2},
		{"pos": Vector2(17, 41), "yaw": -PI * 0.5, "w": 8.0, "d": 6.0, "h": 3.0, "roof": "full", "decay": 0.05, "holes": 1},
		{"pos": Vector2(-28, 62), "yaw": PI * 0.5 + 0.15, "w": 10.0, "d": 7.0, "h": 3.4, "roof": "none", "decay": 0.25, "holes": 3},
		{"pos": Vector2(22, 67), "yaw": -PI * 0.5 - 0.4, "w": 6.0, "d": 5.0, "h": 2.7, "roof": "half", "decay": 0.15, "holes": 2},
		{"pos": Vector2(-12, 82), "yaw": PI * 0.5 + 0.6, "w": 6.0, "d": 5.0, "h": 2.7, "roof": "full", "decay": 0.1, "holes": 1},
	]
	await _step("Carving the valley...")
	add_zone(Vector2(0, 0), 10.0, 20.0)
	for hs in houses:
		var r: float = maxf(hs["w"], hs["d"]) * 0.5 + 3.0
		add_zone(hs["pos"], r, r + 8.0)
		no_tree.append([hs["pos"], r + 3.0])
	add_zone(Vector2(6.4, 24), 6.0, 11.0)
	add_zone(Vector2(5.5, 33), 3.0, 7.0)
	add_zone(Vector2(-42, 6), 9.0, 16.0)
	add_zone(CASTLE, 50.0, 90.0)
	no_tree.append([Vector2(0, 0), 17.0])
	no_tree.append([Vector2(6.4, 24), 9.0])
	no_tree.append([Vector2(5.5, 33), 5.0])
	no_tree.append([Vector2(-42, 6), 11.0])
	make_environment()
	build_terrain()
	await _step("Raising the mountains...")
	build_far_terrain()
	build_castle()
	await _step("Building the cabin...")
	var ground0 := Vector3(0, hgt(0, 0), 0)
	build_house(Transform3D(Basis(), ground0), 8.0, 6.0, 3.0, {"cabin": true, "roof": "full", "decay": 0.0})
	add_chimney_smoke()
	snow_blockers.append([Transform3D(Basis(), Vector3(0, 1.6, 0)), Vector3(8.3, 3.3, 6.3)])
	await _step("Abandoning the village...")
	for hs in houses:
		var p: Vector2 = hs["pos"]
		build_house(Transform3D(Basis(Vector3.UP, hs["yaw"]), Vector3(p.x, hgt(p.x, p.y), p.y)), hs["w"], hs["d"], hs["h"], hs)
		if hs["roof"] == "full":
			snow_blockers.append([Transform3D(Basis(Vector3.UP, hs["yaw"]), Vector3(p.x, hgt(p.x, p.y) + float(hs["h"]) * 0.5, p.y)), Vector3(float(hs["w"]) - 0.3, float(hs["h"]), float(hs["d"]) - 0.3)])
	add_window_glow(Vector3(17, hgt(17, 41) + 1.8, 41), 1.0)
	build_shed(Transform3D(Basis(Vector3.UP, -PI * 0.5), Vector3(6.4, hgt(6.4, 24), 24)), 7.0, 3.2)
	build_fence([Vector2(-4.8, 10), Vector2(-4.4, 18), Vector2(-4.0, 26), Vector2(-5.0, 34), Vector2(-6.2, 42)], 0.3)
	build_fence([Vector2(4.0, 10), Vector2(4.6, 15)], 0.4)
	build_fence([Vector2(-36, -2), Vector2(-36, 14), Vector2(-48, 14), Vector2(-48, -2), Vector2(-40, -2)], 0.4)
	build_well(Vector2(5.5, 33))
	build_wagon(Vector2(-5.5, 50), 0.5)
	build_graves(Vector2(-42, 6))
	await _step("Lighting the fire...")
	build_campfire()
	await _step("Planting the dead forest...")
	build_trees()
	await _step("Scattering rocks and reeds...")
	build_rocks()
	build_grass()
	await _step("Dropping the debris...")
	build_debris()
	build_blood()
