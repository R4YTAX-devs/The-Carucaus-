extends Node3D

var player: CharacterBody3D
var cam: Camera3D
var pitch := 0.0
var noise := FastNoiseLite.new()
var rng := RandomNumberGenerator.new()
var ammo := 0
var wood := 0
var stash_wood := 2
var crate_ammo := 36
var fuel := 100.0
var warmth := 100.0
var slot := 0
var dead := false
var t := 0.0
var gun: Node3D
var axe: Node3D
var torch_light: OmniLight3D
var muzzle: OmniLight3D
var fire_light: OmniLight3D
var fire_flame: CPUParticles3D
var inter: Array = []
var near_id := ""
var hud: Label
var prompt: Label
var msg: Label
var msg_t := 0.0
var ui: CanvasLayer
var btns: Array = []
var joy_base: Panel
var joy_knob: Panel
var joy_id := -1
var look_id := -1
var joy_origin := Vector2.ZERO
var move_vec := Vector2.ZERO
var screen := Vector2(1280, 720)
var wood_mat: StandardMaterial3D
var bark_mat: StandardMaterial3D
var roof_mat: StandardMaterial3D
var snow_mat: StandardMaterial3D
var stone_mat: StandardMaterial3D
var cloth_mat: StandardMaterial3D

func _ready() -> void:
    rng.seed = 1010
    noise.seed = 7
    noise.frequency = 0.012
    noise.fractal_octaves = 4
    make_materials()
    make_environment()
    make_terrain()
    make_house()
    make_campfire()
    make_trees()
    make_props()
    make_player()
    make_ui()
    say("Take the ammo from the crate. The fire will not last.")

func mk(c: Color, rough := 0.9) -> StandardMaterial3D:
    var m := StandardMaterial3D.new()
    m.albedo_color = c
    m.roughness = rough
    return m

func make_materials() -> void:
    wood_mat = mk(Color(0.2, 0.13, 0.08))
    bark_mat = mk(Color(0.1, 0.085, 0.075))
    roof_mat = mk(Color(0.1, 0.08, 0.07))
    snow_mat = mk(Color(0.9, 0.94, 1.0))
    stone_mat = mk(Color(0.25, 0.25, 0.27))
    cloth_mat = mk(Color(0.25, 0.12, 0.12))

func make_environment() -> void:
    var sm := ProceduralSkyMaterial.new()
    sm.sky_top_color = Color(0.05, 0.07, 0.12)
    sm.sky_horizon_color = Color(0.22, 0.26, 0.33)
    sm.ground_horizon_color = Color(0.22, 0.26, 0.33)
    sm.ground_bottom_color = Color(0.1, 0.12, 0.16)
    var sky := Sky.new()
    sky.sky_material = sm
    var env := Environment.new()
    env.background_mode = Environment.BG_SKY
    env.sky = sky
    env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
    env.ambient_light_color = Color(0.16, 0.19, 0.27)
    env.ambient_light_energy = 0.8
    env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
    env.fog_enabled = true
    env.fog_light_color = Color(0.2, 0.24, 0.3)
    env.fog_density = 0.022
    env.fog_sky_affect = 1.0
    env.glow_enabled = true
    env.glow_intensity = 0.6
    env.adjustment_enabled = true
    env.adjustment_saturation = 0.65
    env.adjustment_contrast = 1.12
    var we := WorldEnvironment.new()
    we.environment = env
    add_child(we)
    var moon := DirectionalLight3D.new()
    moon.light_color = Color(0.55, 0.65, 0.95)
    moon.light_energy = 0.5
    moon.rotation_degrees = Vector3(-50, 30, 0)
    moon.shadow_enabled = true
    moon.directional_shadow_max_distance = 70.0
    add_child(moon)

func hgt(x: float, z: float) -> float:
    var d := Vector2(x, z).length()
    var f := smoothstep(14.0, 40.0, d)
    return (noise.get_noise_2d(x, z) * 5.0 + noise.get_noise_2d(x * 6.0, z * 6.0) * 0.25) * f

func tv(st: SurfaceTool, x: float, z: float) -> void:
    st.set_smooth_group(0)
    st.set_uv(Vector2(x, z) * 0.1)
    st.add_vertex(Vector3(x, hgt(x, z), z))

func make_terrain() -> void:
    var n := 120
    var cell := 2.5
    var half := n * cell * 0.5
    var st := SurfaceTool.new()
    st.begin(Mesh.PRIMITIVE_TRIANGLES)
    for i in n:
        for j in n:
            var x0 := i * cell - half
            var z0 := j * cell - half
            var x1 := x0 + cell
            var z1 := z0 + cell
            tv(st, x0, z0)
            tv(st, x1, z0)
            tv(st, x0, z1)
            tv(st, x1, z0)
            tv(st, x1, z1)
            tv(st, x0, z1)
    st.generate_normals()
    var mi := MeshInstance3D.new()
    mi.mesh = st.commit()
    var m := StandardMaterial3D.new()
    var nt := NoiseTexture2D.new()
    var fn := FastNoiseLite.new()
    fn.frequency = 0.04
    nt.noise = fn
    nt.seamless = true
    nt.width = 512
    nt.height = 512
    var g := Gradient.new()
    g.offsets = PackedFloat32Array([0.0, 1.0])
    g.colors = PackedColorArray([Color(0.72, 0.78, 0.88), Color(1, 1, 1)])
    nt.color_ramp = g
    m.albedo_texture = nt
    m.albedo_color = Color(0.85, 0.9, 1.0)
    m.roughness = 0.85
    m.cull_mode = BaseMaterial3D.CULL_DISABLED
    mi.material_override = m
    add_child(mi)
    mi.create_trimesh_collision()
    for c in mi.get_children():
        if c is StaticBody3D:
            for s in c.get_children():
                if s is CollisionShape3D:
                    s.shape.backface_collision = true

func box(parent: Node, pos: Vector3, size: Vector3, m: Material, rot := Vector3.ZERO, col := true) -> Node3D:
    var n: Node3D
    if col:
        n = StaticBody3D.new()
        var cs := CollisionShape3D.new()
        var bs := BoxShape3D.new()
        bs.size = size
        cs.shape = bs
        n.add_child(cs)
    else:
        n = Node3D.new()
    var mi := MeshInstance3D.new()
    var bm := BoxMesh.new()
    bm.size = size
    mi.mesh = bm
    mi.material_override = m
    n.add_child(mi)
    n.position = pos
    n.rotation_degrees = rot
    parent.add_child(n)
    return n

func cyl(parent: Node, pos: Vector3, r: float, h: float, m: Material, rot := Vector3.ZERO) -> MeshInstance3D:
    var mi := MeshInstance3D.new()
    var cm := CylinderMesh.new()
    cm.top_radius = r
    cm.bottom_radius = r
    cm.height = h
    cm.radial_segments = 8
    cm.rings = 1
    mi.mesh = cm
    mi.material_override = m
    mi.position = pos
    mi.rotation_degrees = rot
    parent.add_child(mi)
    return mi

func make_house() -> void:
    var h := 3.0
    box(self, Vector3(0, 0.02, 0), Vector3(8, 0.04, 6), wood_mat)
    box(self, Vector3(0, h / 2, -3), Vector3(8.25, h, 0.25), wood_mat)
    box(self, Vector3(-4, h / 2, 0), Vector3(0.25, h, 6), wood_mat)
    box(self, Vector3(4, h / 2, 0), Vector3(0.25, h, 6), wood_mat)
    box(self, Vector3(-2.4, h / 2, 3), Vector3(3.2, h, 0.25), wood_mat)
    box(self, Vector3(2.4, h / 2, 3), Vector3(3.2, h, 0.25), wood_mat)
    box(self, Vector3(0, 2.6, 3), Vector3(1.6, 0.8, 0.25), wood_mat)
    for s in [-1, 1]:
        box(self, Vector3(s * 2.1, 4.15, 0), Vector3(5.2, 0.2, 6.8), roof_mat, Vector3(0, 0, -30 * s))
        box(self, Vector3(s * 2.1, 4.3, 0), Vector3(5.3, 0.12, 6.9), snow_mat, Vector3(0, 0, -30 * s), false)
    var lamp := OmniLight3D.new()
    lamp.position = Vector3(0, 2.5, -0.5)
    lamp.light_color = Color(1, 0.7, 0.4)
    lamp.light_energy = 0.9
    lamp.omni_range = 8.0
    add_child(lamp)
    box(self, Vector3(-3.0, 0.38, -2.3), Vector3(1.0, 0.7, 0.7), mk(Color(0.25, 0.2, 0.1)))
    box(self, Vector3(-3.0, 0.4, 1.2), Vector3(1.0, 0.4, 2.0), cloth_mat)
    box(self, Vector3(0, 0.4, -2.4), Vector3(1.4, 0.8, 0.7), wood_mat)
    for i in 3:
        box(self, Vector3(-1.2 + i * 0.5, 1.7, -2.8), Vector3(0.08, 0.08, 1.0), mk(Color(0.05, 0.05, 0.06), 0.4), Vector3(80, i * 20, 0), false)
    box(self, Vector3(3.0, 0.35, -2.2), Vector3(1.2, 0.7, 1.2), wood_mat, Vector3.ZERO, true)
    for i in 3:
        cyl(self, Vector3(2.7 + i * 0.3, 0.15, -2.2), 0.14, 1.1, bark_mat, Vector3(90, 0, 0))
    for i in 2:
        cyl(self, Vector3(2.85 + i * 0.3, 0.42, -2.2), 0.14, 1.1, bark_mat, Vector3(90, 0, 0))
    inter.append({"id": "crate", "pos": Vector3(-3.0, 0.4, -2.3)})
    inter.append({"id": "pile", "pos": Vector3(3.0, 0.4, -2.2)})

func make_flame(parent: Node3D, s: float) -> CPUParticles3D:
    var p := CPUParticles3D.new()
    p.amount = 36
    p.lifetime = 0.8
    p.emission_shape = CPUParticles3D.EMISSION_SHAPE_SPHERE
    p.emission_sphere_radius = 0.18 * s
    p.direction = Vector3.UP
    p.spread = 12.0
    p.gravity = Vector3(0, 1.5, 0)
    p.initial_velocity_min = 0.3
    p.initial_velocity_max = 0.7
    p.scale_amount_min = 0.6 * s
    p.scale_amount_max = 1.3 * s
    var sm := SphereMesh.new()
    sm.radius = 0.1
    sm.height = 0.2
    sm.radial_segments = 6
    sm.rings = 3
    var m := StandardMaterial3D.new()
    m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
    m.vertex_color_use_as_albedo = true
    m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
    m.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
    sm.material = m
    p.mesh = sm
    var g := Gradient.new()
    g.offsets = PackedFloat32Array([0.0, 0.45, 1.0])
    g.colors = PackedColorArray([Color(1, 0.85, 0.3, 1), Color(1, 0.35, 0.05, 0.7), Color(0.2, 0.03, 0, 0)])
    p.color_ramp = g
    parent.add_child(p)
    return p

func make_campfire() -> void:
    var c := Node3D.new()
    c.position = Vector3(0, 0, 6)
    add_child(c)
    for i in 3:
        cyl(c, Vector3(0, 0.25, 0), 0.09, 1.0, bark_mat, Vector3(65, i * 120.0, 0))
    for i in 9:
        var a := i * TAU / 9.0
        var sp := MeshInstance3D.new()
        var sm := SphereMesh.new()
        sm.radius = 0.14
        sm.height = 0.24
        sp.mesh = sm
        sp.material_override = stone_mat
        sp.position = Vector3(cos(a) * 0.75, 0.08, sin(a) * 0.75)
        c.add_child(sp)
    var fp := Node3D.new()
    fp.position = Vector3(0, 0.3, 0)
    c.add_child(fp)
    fire_flame = make_flame(fp, 1.0)
    fire_light = OmniLight3D.new()
    fire_light.position = Vector3(0, 1.0, 0)
    fire_light.light_color = Color(1, 0.55, 0.2)
    fire_light.omni_range = 24.0
    fire_light.shadow_enabled = true
    c.add_child(fire_light)
    inter.append({"id": "fire", "pos": Vector3(0, 0.3, 6)})

func tree_mesh() -> ArrayMesh:
    var st := SurfaceTool.new()
    st.begin(Mesh.PRIMITIVE_TRIANGLES)
    var tr := CylinderMesh.new()
    tr.top_radius = 0.1
    tr.bottom_radius = 0.32
    tr.height = 6.0
    tr.radial_segments = 7
    tr.rings = 1
    st.append_from(tr, 0, Transform3D(Basis(), Vector3(0, 3.0, 0)))
    for i in 8:
        var br := CylinderMesh.new()
        br.top_radius = 0.02
        br.bottom_radius = 0.09
        br.height = 2.2
        br.radial_segments = 5
        br.rings = 1
        var yaw := i * 2.4 + rng.randf()
        var b := Basis(Vector3.UP, yaw) * Basis(Vector3(0, 0, 1), deg_to_rad(50.0 + rng.randf() * 20.0))
        var base := Vector3(0, 2.2 + i * 0.5, 0)
        st.append_from(br, 0, Transform3D(b, base + b * Vector3(0, 1.1, 0)))
    return st.commit()

func make_trees() -> void:
    var meshes: Array = [tree_mesh(), tree_mesh(), tree_mesh()]
    for i in 38:
        var a := rng.randf() * TAU
        var d := rng.randf_range(20.0, 65.0)
        var x := cos(a) * d
        var z := sin(a) * d
        var s := rng.randf_range(0.9, 1.4)
        var tb := StaticBody3D.new()
        tb.add_to_group("tree")
        tb.set_meta("hp", 5)
        var cs := CollisionShape3D.new()
        var sh := CylinderShape3D.new()
        sh.radius = 0.35
        sh.height = 6.0 * s
        cs.shape = sh
        cs.position = Vector3(0, 3.0 * s, 0)
        tb.add_child(cs)
        var mi := MeshInstance3D.new()
        mi.mesh = meshes[i % 3]
        mi.material_override = bark_mat
        mi.scale = Vector3(s, s, s)
        tb.add_child(mi)
        tb.position = Vector3(x, hgt(x, z), z)
        tb.rotation.y = rng.randf() * TAU
        add_child(tb)
    for k in 2:
        var mm := MultiMesh.new()
        mm.transform_format = MultiMesh.TRANSFORM_3D
        mm.mesh = meshes[k]
        mm.instance_count = 130
        for i in 130:
            var a := rng.randf() * TAU
            var d := rng.randf_range(30.0, 140.0)
            var x := cos(a) * d
            var z := sin(a) * d
            var s := rng.randf_range(0.8, 1.5)
            var bs := Basis(Vector3.UP, rng.randf() * TAU).scaled(Vector3(s, s, s))
            mm.set_instance_transform(i, Transform3D(bs, Vector3(x, hgt(x, z), z)))
        var mmi := MultiMeshInstance3D.new()
        mmi.multimesh = mm
        mmi.material_override = bark_mat
        add_child(mmi)

func barrel(x: float, z: float) -> void:
    var b := StaticBody3D.new()
    var cs := CollisionShape3D.new()
    var sh := CylinderShape3D.new()
    sh.radius = 0.4
    sh.height = 0.9
    cs.shape = sh
    b.add_child(cs)
    cyl(b, Vector3.ZERO, 0.4, 0.9, wood_mat)
    b.position = Vector3(x, hgt(x, z) + 0.45, z)
    b.rotation_degrees = Vector3(rng.randf_range(-6, 6), rng.randf() * 360.0, 0)
    add_child(b)

func ruin(c: Vector3) -> void:
    var y := hgt(c.x, c.z)
    var offs := [Vector3(0, 0, -3), Vector3(-3, 0, 0), Vector3(3, 0, 1)]
    for k in 3:
        var h := rng.randf_range(1.2, 3.2)
        var o: Vector3 = offs[k]
        var sz := Vector3(5.0, h, 0.25) if k == 0 else Vector3(0.25, h, rng.randf_range(3.0, 5.0))
        box(self, Vector3(c.x + o.x, y + h * 0.5, c.z + o.z), sz, wood_mat, Vector3(0, rng.randf_range(-6, 6), 0))
    box(self, Vector3(c.x, y + 2.2, c.z - 1.0), Vector3(3.5, 0.15, 2.5), roof_mat, Vector3(rng.randf_range(10, 25), 0, rng.randf_range(-15, 15)))

func make_props() -> void:
    for i in 70:
        var a := rng.randf() * TAU
        var d := rng.randf_range(8.0, 45.0)
        var x := cos(a) * d
        var z := sin(a) * d
        box(self, Vector3(x, hgt(x, z) + 0.05, z), Vector3(rng.randf_range(1.0, 2.2), 0.06, 0.18), wood_mat, Vector3(rng.randf_range(-12, 12), rng.randf_range(0, 180), rng.randf_range(-12, 12)), false)
    for i in 8:
        barrel(rng.randf_range(-30, 30), rng.randf_range(-30, 30) - 12.0)
    var x := -35.0
    while x < -6.0:
        if rng.randf() > 0.2:
            box(self, Vector3(x, hgt(x, -18.0) + 0.8, -18.0), Vector3(0.15, 1.6, 0.15), wood_mat, Vector3(rng.randf_range(-10, 10), 0, rng.randf_range(-10, 10)))
        x += 2.2
    for c in [Vector3(-40, 0, -30), Vector3(45, 0, -25), Vector3(30, 0, 45), Vector3(-45, 0, 40)]:
        ruin(c)

func make_player() -> void:
    player = CharacterBody3D.new()
    player.position = Vector3(0, 0.15, -1)
    player.rotation.y = PI
    var cs := CollisionShape3D.new()
    var cap := CapsuleShape3D.new()
    cap.radius = 0.35
    cap.height = 1.7
    cs.shape = cap
    cs.position = Vector3(0, 0.85, 0)
    player.add_child(cs)
    cam = Camera3D.new()
    cam.position = Vector3(0, 1.6, 0)
    cam.fov = 75.0
    cam.near = 0.05
    cam.far = 350.0
    player.add_child(cam)
    add_child(player)
    var metal := mk(Color(0.05, 0.05, 0.06), 0.4)
    metal.metallic = 0.8
    gun = Node3D.new()
    gun.position = Vector3(0.26, -0.24, -0.5)
    cam.add_child(gun)
    box(gun, Vector3.ZERO, Vector3(0.06, 0.09, 0.5), metal, Vector3.ZERO, false)
    box(gun, Vector3(0, -0.1, 0.12), Vector3(0.05, 0.14, 0.07), wood_mat, Vector3(15, 0, 0), false)
    box(gun, Vector3(0, 0.02, -0.35), Vector3(0.03, 0.03, 0.25), metal, Vector3.ZERO, false)
    muzzle = OmniLight3D.new()
    muzzle.position = Vector3(0, 0.02, -0.5)
    muzzle.light_color = Color(1, 0.7, 0.3)
    muzzle.light_energy = 0.0
    muzzle.omni_range = 12.0
    gun.add_child(muzzle)
    axe = Node3D.new()
    axe.position = Vector3(0.3, -0.3, -0.55)
    axe.rotation_degrees = Vector3(10, 0, 0)
    axe.visible = false
    cam.add_child(axe)
    cyl(axe, Vector3(0, 0.1, 0), 0.025, 0.7, wood_mat)
    box(axe, Vector3(0, 0.4, -0.06), Vector3(0.04, 0.13, 0.2), metal, Vector3.ZERO, false)
    var torch := Node3D.new()
    torch.position = Vector3(-0.3, -0.3, -0.55)
    torch.rotation_degrees = Vector3(-15, 0, 0)
    cam.add_child(torch)
    cyl(torch, Vector3.ZERO, 0.03, 0.45, wood_mat)
    var tf := Node3D.new()
    tf.position = Vector3(0, 0.27, 0)
    torch.add_child(tf)
    make_flame(tf, 0.5)
    torch_light = OmniLight3D.new()
    torch_light.position = Vector3(0, 0.35, 0)
    torch_light.light_color = Color(1, 0.6, 0.25)
    torch_light.light_energy = 2.2
    torch_light.omni_range = 16.0
    torch.add_child(torch_light)
    var sp := GPUParticles3D.new()
    sp.amount = 1200
    sp.lifetime = 7.0
    sp.preprocess = 7.0
    sp.local_coords = false
    sp.visibility_aabb = AABB(Vector3(-25, -12, -25), Vector3(50, 24, 50))
    var pm := ParticleProcessMaterial.new()
    pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_BOX
    pm.emission_box_extents = Vector3(22, 0.5, 22)
    pm.direction = Vector3(0.3, -1, 0.1)
    pm.spread = 12.0
    pm.gravity = Vector3(0.6, -0.4, 0.2)
    pm.initial_velocity_min = 1.0
    pm.initial_velocity_max = 2.0
    pm.scale_min = 0.5
    pm.scale_max = 1.2
    sp.process_material = pm
    var q := SphereMesh.new()
    q.radius = 0.025
    q.height = 0.05
    q.radial_segments = 4
    q.rings = 2
    var qm := StandardMaterial3D.new()
    qm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
    qm.albedo_color = Color(0.9, 0.95, 1.0)
    q.material = qm
    sp.draw_pass_1 = q
    sp.position = Vector3(0, 9, 0)
    player.add_child(sp)

func circle(c: Vector2, r: float, col: Color) -> Panel:
    var p := Panel.new()
    var sb := StyleBoxFlat.new()
    sb.bg_color = col
    sb.set_corner_radius_all(int(r))
    sb.border_color = Color(1, 1, 1, 0.35)
    sb.set_border_width_all(2)
    p.add_theme_stylebox_override("panel", sb)
    p.size = Vector2(r * 2, r * 2)
    p.position = c - Vector2(r, r)
    p.mouse_filter = Control.MOUSE_FILTER_IGNORE
    ui.add_child(p)
    return p

func add_btn(text: String, c: Vector2, r: float, id: String) -> void:
    var p := circle(c, r, Color(0.1, 0.1, 0.12, 0.45))
    var l := Label.new()
    l.text = text
    l.size = Vector2(r * 2, r * 2)
    l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
    l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
    l.add_theme_font_size_override("font_size", 24)
    l.mouse_filter = Control.MOUSE_FILTER_IGNORE
    p.add_child(l)
    btns.append({"pos": c, "r": r, "id": id})

func mk_label(pos: Vector2, size: Vector2, fs: int, center: bool) -> Label:
    var l := Label.new()
    l.position = pos
    l.custom_minimum_size = size
    l.size = size
    l.add_theme_font_size_override("font_size", fs)
    l.add_theme_color_override("font_outline_color", Color.BLACK)
    l.add_theme_constant_override("outline_size", 6)
    if center:
        l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
    l.mouse_filter = Control.MOUSE_FILTER_IGNORE
    ui.add_child(l)
    return l

func make_ui() -> void:
    ui = CanvasLayer.new()
    add_child(ui)
    screen = get_viewport().get_visible_rect().size
    hud = mk_label(Vector2(24, 16), Vector2(600, 100), 26, false)
    prompt = mk_label(Vector2(screen.x * 0.5 - 250, screen.y - 160), Vector2(500, 40), 28, true)
    msg = mk_label(Vector2(screen.x * 0.5 - 400, 90), Vector2(800, 40), 28, true)
    var ch := mk_label(Vector2(screen.x * 0.5 - 20, screen.y * 0.5 - 24), Vector2(40, 40), 32, true)
    ch.text = "+"
    joy_base = circle(Vector2.ZERO, 80, Color(1, 1, 1, 0.12))
    joy_knob = circle(Vector2.ZERO, 34, Color(1, 1, 1, 0.3))
    joy_base.visible = false
    joy_knob.visible = false
    add_btn("SHOOT", Vector2(screen.x - 150, screen.y - 170), 75, "act")
    add_btn("USE", Vector2(screen.x - 330, screen.y - 110), 55, "use")
    add_btn("SWAP", Vector2(screen.x - 110, screen.y - 350), 48, "swap")

func say(s: String) -> void:
    msg.text = s
    msg_t = 4.0

func _input(e: InputEvent) -> void:
    if e is InputEventScreenTouch:
        var te: InputEventScreenTouch = e
        if te.pressed:
            for b in btns:
                if te.position.distance_to(b["pos"]) <= b["r"]:
                    press(b["id"])
                    return
            if te.position.x < screen.x * 0.45:
                if joy_id == -1:
                    joy_id = te.index
                    joy_origin = te.position
                    joy_base.position = te.position - Vector2(80, 80)
                    joy_knob.position = te.position - Vector2(34, 34)
                    joy_base.visible = true
                    joy_knob.visible = true
            elif look_id == -1:
                look_id = te.index
        else:
            if te.index == joy_id:
                joy_id = -1
                move_vec = Vector2.ZERO
                joy_base.visible = false
                joy_knob.visible = false
            if te.index == look_id:
                look_id = -1
    elif e is InputEventScreenDrag:
        var de: InputEventScreenDrag = e
        if de.index == joy_id:
            move_vec = ((de.position - joy_origin) / 80.0).limit_length(1.0)
            joy_knob.position = joy_origin + move_vec * 80.0 - Vector2(34, 34)
        elif de.index == look_id:
            player.rotate_y(-de.relative.x * 0.004)
            pitch = clampf(pitch - de.relative.y * 0.004, -1.3, 1.3)
            cam.rotation.x = pitch

func press(id: String) -> void:
    if dead:
        return
    if id == "swap":
        slot = 1 - slot
        gun.visible = slot == 0
        axe.visible = slot == 1
    elif id == "act":
        if slot == 0:
            shoot()
        else:
            chop()
    elif id == "use":
        use_item()

func shoot() -> void:
    if ammo <= 0:
        say("Out of ammo")
        return
    ammo -= 1
    muzzle.light_energy = 6.0
    var tw := create_tween()
    tw.tween_property(muzzle, "light_energy", 0.0, 0.08)
    gun.position.z = -0.42
    tw.parallel().tween_property(gun, "position:z", -0.5, 0.15)
    pitch = clampf(pitch + 0.025, -1.3, 1.3)
    cam.rotation.x = pitch

func ray(dist: float) -> Dictionary:
    var from := cam.global_position
    var to := from - cam.global_transform.basis.z * dist
    var q := PhysicsRayQueryParameters3D.create(from, to)
    q.exclude = [player.get_rid()]
    return get_world_3d().direct_space_state.intersect_ray(q)

func chop() -> void:
    var tw := create_tween()
    tw.tween_property(axe, "rotation_degrees:x", -75.0, 0.12)
    tw.tween_property(axe, "rotation_degrees:x", 10.0, 0.25)
    var r := ray(2.6)
    if r.is_empty():
        return
    var c: Node = r["collider"]
    if c.is_in_group("tree"):
        var hp: int = int(c.get_meta("hp")) - 1
        c.set_meta("hp", hp)
        if hp <= 0:
            fell(c)
        else:
            say("Chop... (%d)" % hp)

func fell(tree: StaticBody3D) -> void:
    wood += 3
    say("Tree down! +3 wood")
    tree.remove_from_group("tree")
    tree.collision_layer = 0
    var tw := create_tween()
    tw.tween_property(tree, "rotation_degrees:x", 85.0, 1.2)
    tw.tween_interval(1.5)
    tw.tween_callback(tree.queue_free)

func use_item() -> void:
    if near_id == "crate":
        if crate_ammo > 0:
            ammo += crate_ammo
            say("Took %d ammo" % crate_ammo)
            crate_ammo = 0
        else:
            say("The crate is empty")
    elif near_id == "pile":
        if wood > 0:
            stash_wood += wood
            say("Stored %d wood" % wood)
            wood = 0
        elif stash_wood > 0:
            wood += stash_wood
            say("Took %d wood" % stash_wood)
            stash_wood = 0
    elif near_id == "fire":
        if wood > 0:
            wood -= 1
            fuel = minf(100.0, fuel + 30.0)
            say("You feed the fire")
        else:
            say("You need wood")

func die() -> void:
    dead = true
    msg.text = "You froze to death..."
    msg_t = 99.0
    get_tree().create_timer(3.0).timeout.connect(func(): get_tree().reload_current_scene())

func _process(delta: float) -> void:
    t += delta
    if dead:
        return
    if fuel > 0.0:
        fuel = maxf(0.0, fuel - delta * 0.55)
    var ff := clampf(fuel / 15.0, 0.0, 1.0)
    fire_flame.emitting = fuel > 0.0
    fire_flame.scale_amount_max = 0.5 + fuel / 100.0 * 0.9
    fire_light.light_energy = ff * (0.5 + fuel / 100.0 * 2.2) * (1.0 + 0.12 * sin(t * 19.0) + randf() * 0.12)
    torch_light.light_energy = 2.2 + sin(t * 23.0) * 0.25 + randf() * 0.2
    var dist := player.global_position.distance_to(Vector3(0, 0, 6))
    if fuel > 0.0 and dist < 9.0:
        warmth = minf(100.0, warmth + delta * 5.0)
    else:
        warmth = maxf(0.0, warmth - delta * 0.5)
    if warmth <= 0.0:
        die()
        return
    near_id = ""
    var best := 2.8
    for it in inter:
        var d: float = player.global_position.distance_to(it["pos"])
        if d < best:
            best = d
            near_id = it["id"]
    prompt.text = ""
    if near_id == "crate":
        prompt.text = "USE: take ammo" if crate_ammo > 0 else "The crate is empty"
    elif near_id == "pile":
        prompt.text = "USE: store wood" if wood > 0 else "USE: take stored wood (%d)" % stash_wood
    elif near_id == "fire":
        prompt.text = "USE: add wood to fire" if wood > 0 else "The fire needs wood"
    hud.text = "AMMO %d    WOOD %d    STORED %d\nFIRE %d%%    WARMTH %d%%    [%s]" % [ammo, wood, stash_wood, int(fuel), int(warmth), "GUN" if slot == 0 else "AXE"]
    msg_t -= delta
    msg.modulate.a = clampf(msg_t, 0.0, 1.0)

func _physics_process(delta: float) -> void:
    if dead:
        return
    var spd := 3.2
    if move_vec.length() > 0.9:
        spd = 5.0
    var dir := player.global_transform.basis * Vector3(move_vec.x, 0.0, move_vec.y)
    player.velocity.x = dir.x * spd
    player.velocity.z = dir.z * spd
    player.velocity.y -= 18.0 * delta
    player.move_and_slide()
    var p := player.position
    p.x = clampf(p.x, -140.0, 140.0)
    p.z = clampf(p.z, -140.0, 140.0)
    player.position = p
