extends RefCounted
## First-person hands, rifle, axe and torch (built from code).

const MB = preload("res://mesh_builder.gd")
const GFX = preload("res://gfx.gd")


static func _inst(parent: Node3D, mb: MB, mat: String) -> void:
	if mb.vert_count() == 0:
		return
	var mi := MeshInstance3D.new()
	mi.mesh = mb.build()
	mi.material_override = GFX.prop(mat)
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(mi)


static func _arm(parent: Node3D, hand: Vector3, elbow: Vector3, flip := 1.0) -> void:
	var cloth := MB.new(11)
	var glove := MB.new(12)
	var dirv := (elbow - hand).normalized()
	cloth.add_cyl(hand + dirv * 0.05, elbow, 0.045, 0.06, 8, Color(1, 1, 1, 1), false, true)
	# cuff + glove
	cloth.add_cyl(hand + dirv * 0.045, hand + dirv * 0.085, 0.05, 0.052, 8, Color(0.7, 0.7, 0.7, 1))
	glove.add_ellipsoid(hand, Vector3(0.04, 0.034, 0.05), 5, 8, Color(1, 1, 1, 1))
	for i in 4:
		var fx := (i - 1.5) * 0.017
		glove.add_cyl(hand + Vector3(fx, -0.02, -0.03), hand + Vector3(fx, -0.045, -0.075), 0.011, 0.009, 5, Color(1, 1, 1, 1))
	_inst(parent, cloth, "cloth")
	_inst(parent, glove, "leather")


static func make_rifle() -> Node3D:
	var root := Node3D.new()
	var metal := MB.new(1)
	var wood := MB.new(2)
	# barrel, magazine tube, receiver
	metal.add_cyl(Vector3(0, 0.02, -0.06), Vector3(0, 0.02, -0.66), 0.0155, 0.0135, 8, Color(1, 1, 1, 1), true)
	metal.add_cyl(Vector3(0, -0.018, -0.06), Vector3(0, -0.018, -0.56), 0.0115, 0.0115, 8, Color(1, 1, 1, 1), true)
	metal.add_box(Vector3(0, 0.0, 0.02), Vector3(0.05, 0.085, 0.24), Basis.IDENTITY, Color(1, 1, 1, 1))
	metal.add_box(Vector3(0, 0.048, 0.02), Vector3(0.036, 0.012, 0.22), Basis.IDENTITY, Color(0.8, 0.8, 0.8, 1))
	# sights
	metal.add_box(Vector3(0, 0.043, -0.65), Vector3(0.006, 0.02, 0.012), Basis.IDENTITY, Color(1, 1, 1, 1))
	metal.add_box(Vector3(0, 0.044, -0.14), Vector3(0.03, 0.014, 0.012), Basis.IDENTITY, Color(1, 1, 1, 1))
	# lever loop + hammer
	metal.add_box(Vector3(0, -0.075, 0.06), Vector3(0.012, 0.012, 0.13), Basis.IDENTITY, Color(1, 1, 1, 1))
	metal.add_box(Vector3(0, -0.11, 0.0), Vector3(0.012, 0.075, 0.012), Basis(Vector3.RIGHT, 0.0), Color(1, 1, 1, 1))
	metal.add_box(Vector3(0, -0.108, 0.125), Vector3(0.012, 0.07, 0.012), Basis.IDENTITY, Color(1, 1, 1, 1))
	metal.add_box(Vector3(0, -0.145, 0.06), Vector3(0.012, 0.012, 0.13), Basis.IDENTITY, Color(1, 1, 1, 1))
	metal.add_box(Vector3(0, 0.052, 0.14), Vector3(0.012, 0.03, 0.018), Basis(Vector3.RIGHT, 0.5), Color(1, 1, 1, 1))
	for z in [-0.2, -0.38, -0.55]:
		metal.add_cyl(Vector3(0, 0.0, z), Vector3(0, 0.0, z - 0.012), 0.03, 0.03, 8, Color(0.8, 0.8, 0.8, 1))
	# wood: forend, grip, stock
	wood.add_box(Vector3(0, -0.005, -0.31), Vector3(0.042, 0.062, 0.34), Basis.IDENTITY, Color(1, 1, 1, 1))
	wood.add_box(Vector3(0, -0.045, 0.19), Vector3(0.042, 0.075, 0.1), Basis(Vector3.RIGHT, -0.5), Color(1, 1, 1, 1))
	wood.add_box(Vector3(0, -0.02, 0.38), Vector3(0.046, 0.1, 0.26), Basis(Vector3.RIGHT, -0.12), Color(1, 1, 1, 1))
	wood.add_box(Vector3(0, -0.045, 0.52), Vector3(0.048, 0.13, 0.025), Basis(Vector3.RIGHT, -0.12), Color(0.4, 0.3, 0.2, 1))
	_inst(root, metal, "gun")
	_inst(root, wood, "gunwood")
	_arm(root, Vector3(0.0, -0.075, 0.19), Vector3(0.1, -0.3, 0.62))
	return root


static func make_axe() -> Node3D:
	var root := Node3D.new()
	var wood := MB.new(3)
	var metal := MB.new(4)
	wood.add_cyl(Vector3(0, -0.28, 0.02), Vector3(0, 0.42, -0.02), 0.024, 0.02, 7, Color(1, 1, 1, 1), true, true)
	metal.add_box(Vector3(0, 0.38, -0.1), Vector3(0.035, 0.12, 0.2), Basis.IDENTITY, Color(1, 1, 1, 1))
	metal.add_box(Vector3(0, 0.38, -0.22), Vector3(0.012, 0.19, 0.06), Basis.IDENTITY, Color(1.3, 1.3, 1.3, 1))
	metal.add_box(Vector3(0, 0.38, 0.04), Vector3(0.045, 0.09, 0.07), Basis.IDENTITY, Color(1, 1, 1, 1))
	_inst(root, wood, "gunwood")
	_inst(root, metal, "metal")
	_arm(root, Vector3(0.0, -0.12, 0.01), Vector3(0.08, -0.42, 0.42))
	return root


static func make_torch(flame_maker: Callable) -> Node3D:
	var root := Node3D.new()
	var wood := MB.new(5)
	var rag := MB.new(6)
	wood.add_cyl(Vector3(0, -0.2, 0), Vector3(0, 0.28, 0), 0.024, 0.03, 7, Color(1, 1, 1, 1), false, true)
	rag.add_cyl(Vector3(0, 0.22, 0), Vector3(0, 0.38, 0), 0.034, 0.046, 8, Color(1, 1, 1, 1), true)
	_inst(root, wood, "wood_dark")
	_inst(root, rag, "charred")
	_arm(root, Vector3(0, -0.06, 0.0), Vector3(-0.05, -0.3, 0.45))
	var fp := Node3D.new()
	fp.position = Vector3(0, 0.4, 0)
	root.add_child(fp)
	flame_maker.call(fp)
	return root
