extends RefCounted
## MeshBuilder: merges lots of little primitives (planks, logs, rocks, branches...)
## into ONE ArrayMesh so the whole thing is a single draw call.
## Vertex colour: rgb = tint, alpha = baked "ambient occlusion" (1 = bright, 0 = dark).

var v := PackedVector3Array()
var n := PackedVector3Array()
var c := PackedColorArray()
var uv := PackedVector2Array()
var ix := PackedInt32Array()
var rng := RandomNumberGenerator.new()

# normal axis, tangent-u axis, tangent-v axis  (u x v = normal)
const FACES := [
	[Vector3(1, 0, 0), Vector3(0, 0, -1), Vector3(0, 1, 0)],
	[Vector3(-1, 0, 0), Vector3(0, 0, 1), Vector3(0, 1, 0)],
	[Vector3(0, 1, 0), Vector3(0, 0, 1), Vector3(1, 0, 0)],
	[Vector3(0, -1, 0), Vector3(1, 0, 0), Vector3(0, 0, 1)],
	[Vector3(0, 0, 1), Vector3(1, 0, 0), Vector3(0, 1, 0)],
	[Vector3(0, 0, -1), Vector3(-1, 0, 0), Vector3(0, 1, 0)],
]


func _init(seed_value: int = 1) -> void:
	rng.seed = seed_value


func vert_count() -> int:
	return v.size()


func _vtx(p: Vector3, nn: Vector3, col: Color, u: Vector2) -> int:
	v.append(p)
	n.append(nn)
	c.append(col)
	uv.append(u)
	return v.size() - 1


# Godot front faces are clockwise, so we fix the winding from the normal hint.
func _tri(a: int, b: int, d: int) -> void:
	var cr := (v[b] - v[a]).cross(v[d] - v[a])
	var hint := n[a] + n[b] + n[d]
	if cr.dot(hint) > 0.0:
		ix.append(a)
		ix.append(d)
		ix.append(b)
	else:
		ix.append(a)
		ix.append(b)
		ix.append(d)


func tint(col: Color, amount: float) -> Color:
	# random brightness variation, keeps alpha (AO)
	var k := 1.0 + (rng.randf() - 0.5) * 2.0 * amount
	return Color(col.r * k, col.g * k, col.b * k, col.a)


func add_box(center: Vector3, size: Vector3, basis := Basis.IDENTITY, col := Color.WHITE) -> void:
	var h := size * 0.5
	var off := Vector2(rng.randf() * 7.0, rng.randf() * 7.0)
	for f in FACES:
		var nn: Vector3 = f[0]
		var ua: Vector3 = f[1]
		var va: Vector3 = f[2]
		var hn := absf(nn.x) * h.x + absf(nn.y) * h.y + absf(nn.z) * h.z
		var hu := absf(ua.x) * h.x + absf(ua.y) * h.y + absf(ua.z) * h.z
		var hv := absf(va.x) * h.x + absf(va.y) * h.y + absf(va.z) * h.z
		var wn := (basis * nn).normalized()
		var ids := []
		for s in [[-1.0, -1.0], [-1.0, 1.0], [1.0, 1.0], [1.0, -1.0]]:
			var su: float = s[0]
			var sv: float = s[1]
			var p := center + basis * (nn * hn + ua * (su * hu) + va * (sv * hv))
			var uu := su * hu + hu
			var vv := sv * hv + hv
			var t := Vector2(uu, vv) if hu >= hv else Vector2(vv, uu)
			ids.append(_vtx(p, wn, col, t + off))
		_tri(ids[0], ids[1], ids[2])
		_tri(ids[0], ids[2], ids[3])


## Tapered cylinder between two points (logs, posts, branches, barrels...)
func add_cyl(p0: Vector3, p1: Vector3, r0: float, r1: float, seg := 6, col := Color.WHITE, cap_top := false, cap_bot := false) -> void:
	var axis := p1 - p0
	var L := axis.length()
	if L < 0.0001:
		return
	var ay := axis / L
	var ax := ay.cross(Vector3.UP if absf(ay.y) < 0.95 else Vector3.RIGHT).normalized()
	var az := ax.cross(ay)
	var circ := TAU * (r0 + r1) * 0.5
	var slope := (r0 - r1) / L
	var uo := rng.randf() * 5.0
	var start := v.size()
	for i in seg + 1:
		var a := float(i) / seg * TAU
		var rd := ax * cos(a) + az * sin(a)
		var nn := (rd + ay * slope).normalized()
		var u := float(i) / seg * circ
		_vtx(p0 + rd * r0, nn, col, Vector2(uo, u))
		_vtx(p1 + rd * r1, nn, col, Vector2(uo + L, u))
	for i in seg:
		var b0 := start + i * 2
		var t0 := b0 + 1
		var b1 := b0 + 2
		var t1 := b0 + 3
		_tri(b0, b1, t1)
		_tri(b0, t1, t0)
	if cap_top and r1 > 0.0:
		_cap(p1, ay, ax, az, r1, seg, col)
	if cap_bot and r0 > 0.0:
		_cap(p0, -ay, ax, az, r0, seg, col)


func _cap(center: Vector3, nn: Vector3, ax: Vector3, az: Vector3, r: float, seg: int, col: Color) -> void:
	var ci := _vtx(center, nn, col, Vector2(0, 0))
	var first := v.size()
	for i in seg + 1:
		var a := float(i) / seg * TAU
		_vtx(center + (ax * cos(a) + az * sin(a)) * r, nn, col, Vector2(cos(a), sin(a)) * r)
	for i in seg:
		_tri(ci, first + i, first + i + 1)


## One drooping pine tier (cone with a ragged skirt and a dark underside)
func add_tier(base: Vector3, height: float, radius: float, seg: int, col: Color, jitter := 0.25, droop := 0.2) -> void:
	var tip := base + Vector3(0, height, 0)
	var ring_up := []
	var ring_lo := []
	var slope := radius / height
	for i in seg:
		var a := float(i) / seg * TAU + rng.randf() * 0.1
		var rr := radius * (1.0 - jitter + rng.randf() * jitter * 1.6)
		var rd := Vector3(cos(a), 0, sin(a))
		ring_up.append([base + rd * rr * 0.55 + Vector3(0, height * 0.08, 0), rd])
		ring_lo.append([base + rd * rr + Vector3(0, -droop * height * (0.5 + rng.randf() * 0.7), 0), rd])
	var dark := Color(col.r * 0.55, col.g * 0.55, col.b * 0.6, col.a * 0.55)
	var cen_i := _vtx(base + Vector3(0, -droop * height * 0.3, 0), Vector3.DOWN, dark, Vector2(0.5, 0.5))
	var ci_ids := []
	var cu_ids := []
	var tip_ids := []
	var lo_dark := []
	for i in seg:
		var rd: Vector3 = ring_lo[i][1]
		var nn := (rd + Vector3(0, slope * 0.9, 0)).normalized()
		var pu: Vector3 = ring_up[i][0]
		var pl: Vector3 = ring_lo[i][0]
		var u := float(i) / seg * radius * TAU
		tip_ids.append(_vtx(tip, Vector3(0, 1, 0), col, Vector2(0, 0)))
		cu_ids.append(_vtx(pu, nn, col, Vector2(u, height * 0.5)))
		ci_ids.append(_vtx(pl, nn, Color(col.r, col.g, col.b, col.a * 0.8), Vector2(u, height)))
		lo_dark.append(_vtx(pl, Vector3.DOWN, dark, Vector2(u, 1.0)))
	for i in seg:
		var j := (i + 1) % seg
		_tri(tip_ids[i], ci_ids[i], ci_ids[j])
		_tri(cen_i, lo_dark[j], lo_dark[i])


func add_ellipsoid(center: Vector3, radii: Vector3, rings := 6, seg := 8, col := Color.WHITE) -> void:
	var start := v.size()
	for r in rings + 1:
		var phi := float(r) / rings * PI
		for s in seg + 1:
			var th := float(s) / seg * TAU
			var d := Vector3(sin(phi) * cos(th), cos(phi), sin(phi) * sin(th))
			var nn := Vector3(d.x / radii.x, d.y / radii.y, d.z / radii.z).normalized()
			_vtx(center + d * radii, nn, col, Vector2(th * radii.x, phi * radii.y))
	for r in rings:
		for s in seg:
			var a := start + r * (seg + 1) + s
			var b := a + 1
			var cc := a + seg + 1
			var dd := cc + 1
			_tri(a, cc, b)
			_tri(b, cc, dd)


func add_torus(center: Vector3, basis: Basis, R: float, r: float, seg_big := 14, seg_small := 6, col := Color.WHITE) -> void:
	var start := v.size()
	for i in seg_big + 1:
		var a := float(i) / seg_big * TAU
		var ring_c := Vector3(cos(a), 0, sin(a)) * R
		var out := Vector3(cos(a), 0, sin(a))
		for j in seg_small + 1:
			var b := float(j) / seg_small * TAU
			var nn := out * cos(b) + Vector3(0, 1, 0) * sin(b)
			_vtx(center + basis * (ring_c + nn * r), (basis * nn).normalized(), col, Vector2(a * R, b * r))
	for i in seg_big:
		for j in seg_small:
			var a0 := start + i * (seg_small + 1) + j
			var b0 := a0 + 1
			var c0 := a0 + seg_small + 1
			var d0 := c0 + 1
			_tri(a0, c0, b0)
			_tri(b0, c0, d0)


## Quad from 4 corner points (any order that goes around the quad)
func add_quad(p0: Vector3, p1: Vector3, p2: Vector3, p3: Vector3, col := Color.WHITE, double_sided := false) -> void:
	var nn := (p1 - p0).cross(p3 - p0).normalized()
	var w := p0.distance_to(p1)
	var h := p0.distance_to(p3)
	var a := _vtx(p0, nn, col, Vector2(0, 0))
	var b := _vtx(p1, nn, col, Vector2(w, 0))
	var cc := _vtx(p2, nn, col, Vector2(w, h))
	var d := _vtx(p3, nn, col, Vector2(0, h))
	_tri(a, b, cc)
	_tri(a, cc, d)
	if double_sided:
		var a2 := _vtx(p0, -nn, col, Vector2(0, 0))
		var b2 := _vtx(p1, -nn, col, Vector2(w, 0))
		var c2 := _vtx(p2, -nn, col, Vector2(w, h))
		var d2 := _vtx(p3, -nn, col, Vector2(0, h))
		_tri(a2, b2, c2)
		_tri(a2, c2, d2)


## Blade of grass / reed (single bent tapered strip)
func add_blade(base: Vector3, height: float, width: float, lean: Vector3, col := Color.WHITE) -> void:
	var side := Vector3(lean.z, 0, -lean.x)
	if side.length() < 0.001:
		side = Vector3(1, 0, 0)
	side = side.normalized() * width * 0.5
	var mid := base + Vector3(0, height * 0.55, 0) + lean * 0.35
	var tip := base + Vector3(0, height, 0) + lean
	var nn := Vector3(lean.x, 0.4, lean.z).normalized()
	var a := _vtx(base - side, nn, Color(col.r, col.g, col.b, 0.5), Vector2(0, 0))
	var b := _vtx(base + side, nn, Color(col.r, col.g, col.b, 0.5), Vector2(1, 0))
	var cc := _vtx(mid - side * 0.6, nn, col, Vector2(0, 0.5))
	var d := _vtx(mid + side * 0.6, nn, col, Vector2(1, 0.5))
	var e := _vtx(tip, nn, col, Vector2(0.5, 1))
	_tri(a, b, d)
	_tri(a, d, cc)
	_tri(cc, d, e)


## Chunky, faceted rock (displaced icosphere, flat shaded)
func add_rock(center: Vector3, radii: Vector3, col := Color.WHITE, subdiv := 1, lumpy := 0.3, flat_bottom := 0.55) -> void:
	var t := (1.0 + sqrt(5.0)) / 2.0
	var pts: Array = [
		Vector3(-1, t, 0), Vector3(1, t, 0), Vector3(-1, -t, 0), Vector3(1, -t, 0),
		Vector3(0, -1, t), Vector3(0, 1, t), Vector3(0, -1, -t), Vector3(0, 1, -t),
		Vector3(t, 0, -1), Vector3(t, 0, 1), Vector3(-t, 0, -1), Vector3(-t, 0, 1)]
	for i in pts.size():
		pts[i] = (pts[i] as Vector3).normalized()
	var tris: Array = [
		[0, 11, 5], [0, 5, 1], [0, 1, 7], [0, 7, 10], [0, 10, 11],
		[1, 5, 9], [5, 11, 4], [11, 10, 2], [10, 7, 6], [7, 1, 8],
		[3, 9, 4], [3, 4, 2], [3, 2, 6], [3, 6, 8], [3, 8, 9],
		[4, 9, 5], [2, 4, 11], [6, 2, 10], [8, 6, 7], [9, 8, 1]]
	for _s in subdiv:
		var cache := {}
		var nt: Array = []
		for tr in tris:
			var m: Array = []
			for k in 3:
				var a: int = tr[k]
				var b: int = tr[(k + 1) % 3]
				var key := Vector2i(mini(a, b), maxi(a, b))
				if not cache.has(key):
					pts.append(((pts[a] as Vector3) + (pts[b] as Vector3)).normalized())
					cache[key] = pts.size() - 1
				m.append(cache[key])
			nt.append([tr[0], m[0], m[2]])
			nt.append([tr[1], m[1], m[0]])
			nt.append([tr[2], m[2], m[1]])
			nt.append([m[0], m[1], m[2]])
		tris = nt
	var out: Array = []
	var ph := rng.randf() * 100.0
	for p in pts:
		var d: Vector3 = p
		var k := 1.0 + lumpy * (sin(d.x * 3.1 + ph) * cos(d.z * 2.7 + ph * 0.7) + sin(d.y * 4.3 + ph * 1.3) * 0.6) * 0.5 + (rng.randf() - 0.5) * lumpy * 0.5
		var q := d * radii * k
		q.y = maxf(q.y, -radii.y * flat_bottom)
		out.append(q)
	for tr in tris:
		var pa: Vector3 = out[tr[0]]
		var pb: Vector3 = out[tr[1]]
		var pc: Vector3 = out[tr[2]]
		var nn := (pb - pa).cross(pc - pa).normalized()
		if nn.dot(pa + pb + pc) < 0.0:
			nn = -nn
		var cl := tint(col, 0.15)
		var ia := _vtx(center + pa, nn, cl, Vector2.ZERO)
		var ib := _vtx(center + pb, nn, cl, Vector2.ZERO)
		var ic := _vtx(center + pc, nn, cl, Vector2.ZERO)
		_tri(ia, ib, ic)


func build() -> ArrayMesh:
	var m := ArrayMesh.new()
	if v.size() == 0:
		return m
	var a := []
	a.resize(Mesh.ARRAY_MAX)
	a[Mesh.ARRAY_VERTEX] = v
	a[Mesh.ARRAY_NORMAL] = n
	a[Mesh.ARRAY_COLOR] = c
	a[Mesh.ARRAY_TEX_UV] = uv
	a[Mesh.ARRAY_INDEX] = ix
	m.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, a)
	return m
