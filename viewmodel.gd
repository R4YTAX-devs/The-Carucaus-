extends RefCounted
## First-person hands, rifle and axe (built from code).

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
