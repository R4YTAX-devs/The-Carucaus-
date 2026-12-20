extends RefCounted
## Procedural textures + materials. Nothing here needs image files.

const SH = preload("res://shaders.gd")

static var _tex := {}
static var _mat := {}


static func noise(key: String, freq: float, seed_v: int, octaves: int, size := 512) -> NoiseTexture2D:
	if _tex.has(key):
		return _tex[key]
	var fn := FastNoiseLite.new()
	fn.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	fn.frequency = freq
	fn.seed = seed_v
	fn.fractal_type = FastNoiseLite.FRACTAL_FBM
	fn.fractal_octaves = octaves
	fn.fractal_gain = 0.55
	var t := NoiseTexture2D.new()
	t.noise = fn
	t.width = size
	t.height = size
	t.seamless = true
	_tex[key] = t
	return t


static func fbm() -> NoiseTexture2D:
	return noise("fbm", 0.012, 11, 5)


static func fine() -> NoiseTexture2D:
	return noise("fine", 0.07, 23, 4)


static func clouds() -> NoiseTexture2D:
	return noise("clouds", 0.009, 5, 6)


static func soft_sprite(key: String, hard := 0.35) -> GradientTexture2D:
	var k := key + str(hard)
	if _tex.has(k):
		return _tex[k]
	var g := Gradient.new()
	g.offsets = PackedFloat32Array([0.0, hard, 1.0])
	g.colors = PackedColorArray([Color(1, 1, 1, 1), Color(1, 1, 1, 0.55), Color(1, 1, 1, 0)])
	var t := GradientTexture2D.new()
	t.gradient = g
	t.fill = GradientTexture2D.FILL_RADIAL
	t.fill_from = Vector2(0.5, 0.5)
	t.fill_to = Vector2(0.5, 0.0)
	t.width = 128
	t.height = 128
	_tex[k] = t
	return t


static func sprite_mat(tex: Texture2D, additive: bool, fog := true) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.blend_mode = BaseMaterial3D.BLEND_MODE_ADD if additive else BaseMaterial3D.BLEND_MODE_MIX
	m.vertex_color_use_as_albedo = true
	m.albedo_texture = tex
	m.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	m.billboard_keep_scale = true
	m.particles_anim_h_frames = 1
	m.particles_anim_v_frames = 1
	m.particles_anim_loop = false
	m.disable_fog = not fog
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	return m


## Soft round snowflake with mip-maps (so far flakes fade smoothly instead of sparkling as hard pixels).
static func flake_texture() -> ImageTexture:
	if _tex.has("flake_img"):
		return _tex["flake_img"]
	var n := 64
	var img := Image.create(n, n, false, Image.FORMAT_RGBA8)
	for y in n:
		for x in n:
			var dx := (x + 0.5) / n * 2.0 - 1.0
			var dy := (y + 0.5) / n * 2.0 - 1.0
			var r := sqrt(dx * dx + dy * dy)
			var a := clampf(1.0 - r, 0.0, 1.0)
			a = a * a * (3.0 - 2.0 * a)
			a = pow(a, 1.35)
			img.set_pixel(x, y, Color(1, 1, 1, a))
	img.generate_mipmaps()
	var t := ImageTexture.create_from_image(img)
	_tex["flake_img"] = t
	return t


static func snow_mat(base_size: float, alpha: float, far0: float, far1: float, min_px: float) -> ShaderMaterial:
	var m := SH.make(SH.SNOW)
	m.set_shader_parameter("flake_tex", flake_texture())
	m.set_shader_parameter("base_size", base_size)
	m.set_shader_parameter("alpha", alpha)
	m.set_shader_parameter("fade_far0", far0)
	m.set_shader_parameter("fade_far1", far1)
	m.set_shader_parameter("min_px", min_px)
	return m


static func quad(size: float, mat: Material, aspect := 1.0) -> QuadMesh:
	var q := QuadMesh.new()
	q.size = Vector2(size, size * aspect)
	q.material = mat
	return q


## Cached prop materials. Each one is the same "snow aware" shader with other settings.
static func prop(name: String) -> ShaderMaterial:
	if _mat.has(name):
		return _mat[name]
	var src := SH.PROP
	if name in ["grass", "needles", "twigs"]:
		src = SH.double_sided(SH.PROP)
	var m := SH.make(src)
	m.set_shader_parameter("tex", fbm())
	m.set_shader_parameter("tex2", fine())
	match name:
		"floor":
			m.set_shader_parameter("base_col", Color(0.20, 0.15, 0.115))
			m.set_shader_parameter("col2", Color(0.06, 0.045, 0.035))
			m.set_shader_parameter("uv_scale", Vector2(0.35, 3.2))
			m.set_shader_parameter("snow", 0.0)
			m.set_shader_parameter("bump", 0.05)
		"wood":  # dark rotten planks
			m.set_shader_parameter("snow", 0.0)
			m.set_shader_parameter("base_col", Color(0.24, 0.155, 0.10))
			m.set_shader_parameter("col2", Color(0.07, 0.045, 0.03))
			m.set_shader_parameter("uv_scale", Vector2(0.35, 3.2))
			m.set_shader_parameter("bump", 0.06)
		"wood_grey":  # bleached, weathered
			m.set_shader_parameter("base_col", Color(0.33, 0.29, 0.26))
			m.set_shader_parameter("col2", Color(0.12, 0.10, 0.09))
			m.set_shader_parameter("uv_scale", Vector2(0.3, 3.5))
			m.set_shader_parameter("bump", 0.07)
		"wood_dark":
			m.set_shader_parameter("snow", 0.4)
			m.set_shader_parameter("snow_min", 0.8)
			m.set_shader_parameter("base_col", Color(0.14, 0.09, 0.065))
			m.set_shader_parameter("col2", Color(0.04, 0.025, 0.02))
			m.set_shader_parameter("uv_scale", Vector2(0.35, 3.0))
			m.set_shader_parameter("bump", 0.05)
		"roof":
			m.set_shader_parameter("base_col", Color(0.17, 0.13, 0.11))
			m.set_shader_parameter("col2", Color(0.05, 0.04, 0.035))
			m.set_shader_parameter("uv_scale", Vector2(0.3, 3.0))
			m.set_shader_parameter("snow", 0.9)
			m.set_shader_parameter("snow_min", 0.62)
		"bark":
			m.set_shader_parameter("base_col", Color(0.19, 0.16, 0.14))
			m.set_shader_parameter("col2", Color(0.045, 0.04, 0.04))
			m.set_shader_parameter("uv_scale", Vector2(0.45, 2.2))
			m.set_shader_parameter("snow", 0.7)
			m.set_shader_parameter("snow_min", 0.7)
			m.set_shader_parameter("bump", 0.09)
		"bark_dead":
			m.set_shader_parameter("base_col", Color(0.16, 0.14, 0.135))
			m.set_shader_parameter("col2", Color(0.03, 0.028, 0.03))
			m.set_shader_parameter("uv_scale", Vector2(0.5, 2.4))
			m.set_shader_parameter("snow", 0.75)
			m.set_shader_parameter("snow_min", 0.62)
			m.set_shader_parameter("bump", 0.1)
		"needles":
			m.set_shader_parameter("base_col", Color(0.12, 0.2, 0.15))
			m.set_shader_parameter("col2", Color(0.025, 0.06, 0.045))
			m.set_shader_parameter("uv_scale", Vector2(0.9, 0.9))
			m.set_shader_parameter("snow", 1.0)
			m.set_shader_parameter("snow_min", 0.34)
			m.set_shader_parameter("rough", 0.8)
			m.set_shader_parameter("bump", 0.04)
			m.set_shader_parameter("sway", 0.35)
		"rock":
			m.set_shader_parameter("base_col", Color(0.27, 0.28, 0.31))
			m.set_shader_parameter("col2", Color(0.09, 0.095, 0.11))
			m.set_shader_parameter("tri", 1.0)
			m.set_shader_parameter("tri_scale", 0.55)
			m.set_shader_parameter("snow", 1.0)
			m.set_shader_parameter("snow_min", 0.5)
			m.set_shader_parameter("rough", 0.9)
			m.set_shader_parameter("bump", 0.18)
		"stone":  # cut masonry
			m.set_shader_parameter("base_col", Color(0.30, 0.30, 0.31))
			m.set_shader_parameter("col2", Color(0.11, 0.11, 0.12))
			m.set_shader_parameter("uv_scale", Vector2(0.9, 0.9))
			m.set_shader_parameter("snow", 0.9)
			m.set_shader_parameter("snow_min", 0.6)
			m.set_shader_parameter("bump", 0.1)
		"castle":
			m.set_shader_parameter("base_col", Color(0.16, 0.17, 0.2))
			m.set_shader_parameter("col2", Color(0.06, 0.065, 0.08))
			m.set_shader_parameter("uv_scale", Vector2(0.06, 0.06))
			m.set_shader_parameter("snow", 0.9)
			m.set_shader_parameter("snow_min", 0.55)
			m.set_shader_parameter("bump", 0.0)
		"metal":
			m.set_shader_parameter("base_col", Color(0.20, 0.17, 0.15))
			m.set_shader_parameter("col2", Color(0.08, 0.055, 0.04))
			m.set_shader_parameter("uv_scale", Vector2(0.8, 0.8))
			m.set_shader_parameter("metal", 0.75)
			m.set_shader_parameter("rough", 0.5)
			m.set_shader_parameter("snow", 0.5)
			m.set_shader_parameter("snow_min", 0.8)
			m.set_shader_parameter("bump", 0.03)
		"gun":
			m.set_shader_parameter("base_col", Color(0.10, 0.10, 0.115))
			m.set_shader_parameter("col2", Color(0.05, 0.05, 0.06))
			m.set_shader_parameter("uv_scale", Vector2(0.8, 0.8))
			m.set_shader_parameter("metal", 0.85)
			m.set_shader_parameter("rough", 0.38)
			m.set_shader_parameter("snow", 0.0)
			m.set_shader_parameter("bump", 0.0)
		"gunpoly":
			m.set_shader_parameter("base_col", Color(0.075, 0.078, 0.085))
			m.set_shader_parameter("col2", Color(0.035, 0.036, 0.04))
			m.set_shader_parameter("uv_scale", Vector2(6.0, 6.0))
			m.set_shader_parameter("rough", 0.62)
			m.set_shader_parameter("snow", 0.0)
			m.set_shader_parameter("bump", 0.0)
		"gunwood":
			m.set_shader_parameter("base_col", Color(0.30, 0.17, 0.09))
			m.set_shader_parameter("col2", Color(0.12, 0.06, 0.03))
			m.set_shader_parameter("uv_scale", Vector2(0.9, 5.0))
			m.set_shader_parameter("rough", 0.5)
			m.set_shader_parameter("snow", 0.0)
			m.set_shader_parameter("bump", 0.0)
		"cloth":  # coat sleeves
			m.set_shader_parameter("base_col", Color(0.14, 0.11, 0.09))
			m.set_shader_parameter("col2", Color(0.05, 0.04, 0.035))
			m.set_shader_parameter("uv_scale", Vector2(6.0, 6.0))
			m.set_shader_parameter("rough", 0.95)
			m.set_shader_parameter("snow", 0.0)
			m.set_shader_parameter("bump", 0.4)
		"leather":
			m.set_shader_parameter("base_col", Color(0.10, 0.065, 0.045))
			m.set_shader_parameter("col2", Color(0.03, 0.02, 0.015))
			m.set_shader_parameter("uv_scale", Vector2(5.0, 5.0))
			m.set_shader_parameter("rough", 0.6)
			m.set_shader_parameter("snow", 0.0)
			m.set_shader_parameter("bump", 0.3)
		"blanket":
			m.set_shader_parameter("base_col", Color(0.30, 0.09, 0.08))
			m.set_shader_parameter("col2", Color(0.10, 0.03, 0.03))
			m.set_shader_parameter("uv_scale", Vector2(3.0, 3.0))
			m.set_shader_parameter("rough", 0.95)
			m.set_shader_parameter("snow", 0.0)
			m.set_shader_parameter("bump", 0.25)
		"grass":  # dead winter reeds
			m.set_shader_parameter("base_col", Color(0.62, 0.52, 0.34))
			m.set_shader_parameter("col2", Color(0.30, 0.24, 0.14))
			m.set_shader_parameter("uv_scale", Vector2(1.0, 1.0))
			m.set_shader_parameter("snow", 0.35)
			m.set_shader_parameter("snow_min", 0.7)
			m.set_shader_parameter("rough", 0.9)
			m.set_shader_parameter("sway", 1.0)
			m.set_shader_parameter("bump", 0.0)
		"twigs":
			m.set_shader_parameter("base_col", Color(0.13, 0.10, 0.09))
			m.set_shader_parameter("col2", Color(0.03, 0.025, 0.025))
			m.set_shader_parameter("uv_scale", Vector2(0.5, 2.0))
			m.set_shader_parameter("snow", 0.5)
			m.set_shader_parameter("snow_min", 0.7)
			m.set_shader_parameter("bump", 0.0)
		"snow":  # heaped snow slabs / drifts built from geometry
			m.set_shader_parameter("base_col", Color(0.80, 0.86, 0.96))
			m.set_shader_parameter("col2", Color(0.55, 0.63, 0.80))
			m.set_shader_parameter("uv_scale", Vector2(0.5, 0.5))
			m.set_shader_parameter("snow", 1.0)
			m.set_shader_parameter("snow_min", -2.0)
			m.set_shader_parameter("rough", 0.75)
			m.set_shader_parameter("bump", 0.12)
			m.set_shader_parameter("vcol_mix", 0.4)
		"ice":
			m.set_shader_parameter("base_col", Color(0.70, 0.82, 0.95))
			m.set_shader_parameter("col2", Color(0.5, 0.65, 0.85))
			m.set_shader_parameter("snow", 0.0)
			m.set_shader_parameter("rough", 0.08)
			m.set_shader_parameter("metal", 0.0)
			m.set_shader_parameter("emit", 0.25)
			m.set_shader_parameter("bump", 0.0)
		"charred":
			m.set_shader_parameter("base_col", Color(0.07, 0.06, 0.055))
			m.set_shader_parameter("col2", Color(0.015, 0.012, 0.012))
			m.set_shader_parameter("uv_scale", Vector2(0.5, 3.0))
			m.set_shader_parameter("snow", 0.0)
			m.set_shader_parameter("bump", 0.08)
		"creature":
			m.set_shader_parameter("base_col", Color(0.20, 0.19, 0.19))
			m.set_shader_parameter("col2", Color(0.03, 0.03, 0.035))
			m.set_shader_parameter("uv_scale", Vector2(1.5, 1.5))
			m.set_shader_parameter("rough", 0.7)
			m.set_shader_parameter("snow", 0.0)
			m.set_shader_parameter("bump", 0.2)
		"bone":
			m.set_shader_parameter("base_col", Color(0.62, 0.58, 0.5))
			m.set_shader_parameter("col2", Color(0.28, 0.24, 0.2))
			m.set_shader_parameter("uv_scale", Vector2(1.5, 1.5))
			m.set_shader_parameter("rough", 0.6)
			m.set_shader_parameter("snow", 0.0)
			m.set_shader_parameter("bump", 0.1)
		"lantern":
			m.set_shader_parameter("base_col", Color(1.0, 0.62, 0.28))
			m.set_shader_parameter("col2", Color(0.9, 0.5, 0.2))
			m.set_shader_parameter("snow", 0.0)
			m.set_shader_parameter("emit", 3.0)
			m.set_shader_parameter("bump", 0.0)
	_mat[name] = m
	return m


static func emissive(col: Color, energy := 2.0) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = col
	m.emission_enabled = true
	m.emission = col
	m.emission_energy_multiplier = energy
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	return m
