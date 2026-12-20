extends CharacterBody3D
## A Carucaus: tall, starving, antlered. It hates a big fire but it will wait for it to die.
## Meshes are built once (3 variants, cached) so spawning one never causes a hitch.

const MB = preload("res://mesh_builder.gd")
const GFX = preload("res://gfx.gd")

static var _cache := {}  # variant -> Dictionary of ArrayMesh

var game: Node
var hp := 100.0
var phase := 0.0
var atk_t := -1.0
var atk_cd := 1.5
var stun := 0.0
var growl_t := 3.0
var stuck_t := 0.0
var side := 1.0
var dying := false
var t_alive := 0.0
var torso: Node3D
var head: Node3D
var arm_l: Node3D
var arm_r: Node3D
var leg_l: Node3D
var leg_r: Node3D
var voice: AudioStreamPlayer3D
var rng := RandomNumberGenerator.new()


static func _antler(b: MB, base: Vector3, dir: Vector3, L: float, r: float, depth: int) -> void:
	var tip := base + dir * L
	b.add_cyl(base, tip, r, r * 0.55, 4, Color(1, 1, 1, 1))
	if depth <= 0:
		return
	for k in 2:
		var o := Vector3(b.rng.randf_range(-0.6, 0.6), b.rng.randf_range(0.2, 0.8), b.rng.randf_range(-0.4, 0.4))
		var nd := (dir + o).normalized()
		_antler(b, base + dir * L * b.rng.randf_range(0.4, 0.9), nd, L * 0.62, r * 0.6, depth - 1)


static func _build_variant(v: int) -> Dictionary:
	var r := RandomNumberGenerator.new()
	r.seed = 4100 + v * 77
	var out := {}
	var body := MB.new(r.randi())
	body.add_cyl(Vector3(0, 0.9, 0), Vector3(0, 1.0, 0), 0.15, 0.15, 7, Color(1, 1, 1, 1))
	body.add_cyl(Vector3(0, 1.0, 0), Vector3(0, 1.78, 0.04), 0.14, 0.22, 8, Color(1, 1, 1, 1), true)
	for i in 6:
		var y := 1.12 + i * 0.1
		body.add_box(Vector3(0, y, 0.14 + 0.01 * i), Vector3(0.34 - i * 0.012, 0.022, 0.05), Basis(Vector3.RIGHT, 0.1), Color(1.3, 1.3, 1.3, 1))
	body.add_box(Vector3(0, 1.75, 0.0), Vector3(0.7, 0.08, 0.12), Basis.IDENTITY, Color(1, 1, 1, 1))
	body.add_cyl(Vector3(0, 1.78, 0.02), Vector3(0, 1.98, 0.12), 0.065, 0.05, 6, Color(1, 1, 1, 1))
	for i in 5:
		var a := float(i) / 5.0 * TAU
		body.add_box(Vector3(cos(a) * 0.14, 0.78, sin(a) * 0.14), Vector3(0.1, 0.4 + r.randf() * 0.2, 0.02), Basis(Vector3.UP, -a) * Basis(Vector3.RIGHT, r.randf_range(-0.2, 0.2)), Color(0.5, 0.5, 0.5, 0.8))
	out["body"] = body.build()
	var skull := MB.new(r.randi())
	skull.add_ellipsoid(Vector3(0, 0.08, 0.04), Vector3(0.1, 0.13, 0.17), 6, 9, Color(1, 1, 1, 1))
	skull.add_cyl(Vector3(0, 0.03, 0.14), Vector3(0, -0.02, 0.4), 0.06, 0.03, 7, Color(1, 1, 1, 1), true)
	skull.add_box(Vector3(0, -0.07, 0.3), Vector3(0.07, 0.02, 0.2), Basis(Vector3.RIGHT, 0.1), Color(0.9, 0.9, 0.9, 1))
	for sx: float in [-1.0, 1.0]:
		var base := Vector3(sx * 0.07, 0.2, 0.0)
		_antler(skull, base, Vector3(sx * 0.5, 0.9, -0.2).normalized(), 0.45, 0.022, 3)
	out["skull"] = skull.build()
	for sx: float in [-1.0, 1.0]:
		var b := MB.new(r.randi())
		b.add_cyl(Vector3.ZERO, Vector3(sx * 0.04, -0.6, 0.0), 0.055, 0.04, 6, Color(1, 1, 1, 1))
		b.add_cyl(Vector3(sx * 0.04, -0.6, 0.0), Vector3(sx * 0.02, -1.2, 0.12), 0.04, 0.024, 5, Color(1, 1, 1, 1))
		for i in 3:
			var fx := (i - 1) * 0.03
			b.add_cyl(Vector3(sx * 0.02 + fx, -1.2, 0.12), Vector3(sx * 0.02 + fx * 1.6, -1.52, 0.2), 0.014, 0.003, 4, Color(1.4, 1.4, 1.3, 1))
		out["arm%d" % int(sx)] = b.build()
		var l := MB.new(r.randi())
		l.add_cyl(Vector3.ZERO, Vector3(0, -0.5, -0.12), 0.08, 0.055, 6, Color(1, 1, 1, 1))
		l.add_cyl(Vector3(0, -0.5, -0.12), Vector3(0, -0.93, 0.06), 0.05, 0.03, 5, Color(1, 1, 1, 1))
		l.add_box(Vector3(0, -0.95, 0.14), Vector3(0.08, 0.04, 0.24), Basis.IDENTITY, Color(1.2, 1.2, 1.2, 1))
		out["leg%d" % int(sx)] = l.build()
	var sm := SphereMesh.new()
	sm.radius = 0.022
	sm.height = 0.044
	sm.radial_segments = 6
	sm.rings = 3
	var em := GFX.emissive(Color(0.85, 0.95, 1.0), 6.0)
	em.disable_fog = true
	sm.material = em
	out["eye"] = sm
	return out


static func warm() -> void:
	for v in 3:
		if not _cache.has(v):
			_cache[v] = _build_variant(v)


func _part(parent: Node3D, mesh: Mesh, mat: String) -> void:
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.material_override = GFX.prop(mat)
	parent.add_child(mi)


func _ready() -> void:
	rng.randomize()
	phase = rng.randf() * 10.0
	side = 1.0 if rng.randf() < 0.5 else -1.0
	add_to_group("enemy")
	collision_layer = 2
	collision_mask = 1
	var cs := CollisionShape3D.new()
	var cap := CapsuleShape3D.new()
	cap.radius = 0.42
	cap.height = 2.2
	cs.shape = cap
	cs.position = Vector3(0, 1.1, 0)
	add_child(cs)
	var v := rng.randi() % 3
	if not _cache.has(v):
		_cache[v] = _build_variant(v)
	var M: Dictionary = _cache[v]
	torso = Node3D.new()
	add_child(torso)
	_part(torso, M["body"], "creature")
	head = Node3D.new()
	head.position = Vector3(0, 1.98, 0.1)
	torso.add_child(head)
	_part(head, M["skull"], "bone")
	for sx: float in [-1.0, 1.0]:
		var eye := MeshInstance3D.new()
		eye.mesh = M["eye"]
		eye.position = Vector3(sx * 0.055, 0.1, 0.17)
		head.add_child(eye)
	arm_l = _make_arm(-1.0, M)
	arm_r = _make_arm(1.0, M)
	leg_l = _make_leg(-1.0, M)
	leg_r = _make_leg(1.0, M)
	voice = AudioStreamPlayer3D.new()
	voice.max_distance = 80.0
	voice.unit_size = 9.0
	voice.volume_db = 5.0
	add_child(voice)
	growl_t = rng.randf_range(2.0, 5.0)


func _make_arm(sx: float, M: Dictionary) -> Node3D:
	var n := Node3D.new()
	n.position = Vector3(sx * 0.36, 1.72, 0.0)
	torso.add_child(n)
	_part(n, M["arm%d" % int(sx)], "creature")
	return n


func _make_leg(sx: float, M: Dictionary) -> Node3D:
	var n := Node3D.new()
	n.position = Vector3(sx * 0.13, 0.95, 0.0)
	add_child(n)
	_part(n, M["leg%d" % int(sx)], "creature")
	return n


func _say(name: String, vol := 0.0) -> void:
	if voice == null or not game.sounds.has(name):
		return
	voice.stream = game.sounds[name]
	voice.pitch_scale = rng.randf_range(0.8, 1.1)
	voice.volume_db = 5.0 + vol
	voice.play()


func take_hit(dmg: float, headshot: bool) -> void:
	if dying:
		return
	hp -= dmg * (3.0 if headshot else 1.0)
	stun = 0.35
	atk_t = -1.0
	game.on_creature_hit(self, headshot)
	if hp <= 0.0:
		die()


func die() -> void:
	dying = true
	collision_layer = 0
	collision_mask = 0
	remove_from_group("enemy")
	game.creature_died(global_position)
	_say("screech", 3.0)
	var tw := create_tween()
	tw.tween_property(self, "rotation:x", -PI * 0.5, 0.55).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
	tw.tween_interval(7.0)
	tw.tween_property(self, "position:y", position.y - 1.2, 3.0)
	tw.tween_callback(queue_free)


func _physics_process(delta: float) -> void:
	if dying or game == null:
		return
	t_alive += delta
	atk_cd -= delta
	stun -= delta
	growl_t -= delta
	var pp: Vector3 = game.player.global_position
	var to_p := pp - global_position
	to_p.y = 0.0
	var dist := to_p.length()
	if dist > 150.0:
		queue_free()
		return
	var dir := to_p / maxf(dist, 0.001)
	var fire: Vector3 = game.world.fire_pos
	var fuel: float = game.fuel
	var safe_r := 4.5 + fuel * 0.085
	var repelled := fuel > 8.0
	var fd := Vector2(global_position.x - fire.x, global_position.z - fire.z)
	var fdist := maxf(fd.length(), 0.01)
	var want := Vector3(dir.x, 0.0, dir.z)
	var spd := 2.3 if dist > 22.0 else 3.9
	var held_back := false
	if repelled and fdist < safe_r + 1.5:
		var radial := fd / fdist
		var tangent := Vector2(-radial.y, radial.x) * side
		var push := 1.1 if fdist < safe_r else 0.15
		var w2 := radial * push + tangent * 0.9
		want = Vector3(w2.x, 0.0, w2.y).normalized()
		spd = 2.4
		held_back = true
	if growl_t <= 0.0:
		growl_t = rng.randf_range(5.0, 11.0)
		_say("growl")
	# attack
	if atk_t >= 0.0:
		atk_t += delta
		want = Vector3.ZERO
		if atk_t > 0.5:
			if dist < 2.5:
				game.damage_player(rng.randf_range(12.0, 22.0), global_position)
			atk_t = -1.0
			atk_cd = 1.3
	elif dist < 1.9 and atk_cd <= 0.0 and not held_back and stun <= 0.0:
		atk_t = 0.0
		_say("screech", -4.0)
	if stun > 0.0:
		want = Vector3.ZERO
	velocity.x = lerpf(velocity.x, want.x * spd, minf(delta * 6.0, 1.0))
	velocity.z = lerpf(velocity.z, want.z * spd, minf(delta * 6.0, 1.0))
	velocity.y -= 18.0 * delta
	move_and_slide()
	# unstick from walls / trees
	if want.length() > 0.1 and Vector2(velocity.x, velocity.z).length() < spd * 0.25:
		stuck_t += delta
		if stuck_t > 1.2:
			side = -side
			velocity += Vector3(-dir.z, 0, dir.x) * side * 6.0
			stuck_t = 0.0
	else:
		stuck_t = 0.0
	var face := atan2(dir.x, dir.z) if (held_back or dist < 30.0) else atan2(want.x, want.z)
	if want.length() > 0.1 or held_back or atk_t >= 0.0:
		rotation.y = lerp_angle(rotation.y, face, minf(delta * 5.0, 1.0))


func _process(delta: float) -> void:
	if dying or torso == null:
		return
	var sp := Vector2(velocity.x, velocity.z).length()
	phase += delta * (1.2 + sp * 1.5)
	var sw := sin(phase)
	var k := clampf(sp / 2.5, 0.0, 1.2)
	leg_l.rotation.x = sw * 0.6 * k
	leg_r.rotation.x = -sw * 0.6 * k
	torso.position.y = absf(sin(phase)) * 0.05 * k
	torso.rotation.z = sin(phase * 0.5) * 0.06 * k
	torso.rotation.x = 0.1 + 0.08 * k
	var twitch := sin(t_alive * 0.9) * 0.3 + sin(t_alive * 7.3) * 0.05
	head.rotation.y = twitch
	head.rotation.x = -0.1 + sin(t_alive * 1.7) * 0.08
	if atk_t >= 0.0:
		var a := clampf(atk_t / 0.5, 0.0, 1.0)
		arm_l.rotation.x = -2.0 * a
		arm_r.rotation.x = -2.0 * a
		torso.rotation.x = 0.25 + a * 0.4
	else:
		arm_l.rotation.x = -sw * 0.35 * k + sin(t_alive * 1.3) * 0.05
		arm_r.rotation.x = sw * 0.35 * k + sin(t_alive * 1.1) * 0.05
