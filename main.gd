extends Node3D
## THE CARUCAUS - first person snow survival.
## Survive until dawn: keep the fire alive, stay warm, and shoot what comes out of the fog.

const SH = preload("res://shaders.gd")
const GFX = preload("res://gfx.gd")
const SFX = preload("res://sfx.gd")
const WORLD = preload("res://world.gd")
const HUD = preload("res://hud.gd")
const VM = preload("res://viewmodel.gd")

const DAWN_TIME := 600.0
const PLAYER_START := Vector3(0, 0.1, -1.0)
const SETTINGS := "user://carucaus.cfg"
const QUALITY_NAMES := ["LOW", "MEDIUM", "HIGH"]

var state := HUD.S_LOADING
var quality := 1
var world: Node3D
var player: CharacterBody3D
var cam: Camera3D
var rig: Node3D
var gun: Node3D
var axe: Node3D
var muzzle_light: OmniLight3D
var muzzle_flash: MeshInstance3D
var snow_far: GPUParticles3D
var snow_near: GPUParticles3D
var snow_pm_far: ParticleProcessMaterial
var snow_pm_near: ParticleProcessMaterial
var snow_sh_far: ShaderMaterial
var snow_sh_near: ShaderMaterial
var hud: Control
var post_mat: ShaderMaterial
var sounds: Dictionary = {}
var sfx_players: Array = []
var sfx_i := 0
var wind_p: AudioStreamPlayer
var drone_p: AudioStreamPlayer
var fire_p: AudioStreamPlayer3D
var prints: Array = []
var print_i := 0
var pickups: Array = []

# game state
var ammo := 0
var wood := 0
var stash := 2
var crate_ammo := 36
var fuel := 100.0
var warmth := 100.0
var health := 100.0
var slot := 0
const MAG_SIZE := 10
const GUN_POS := Vector3(0.05, -0.17, -0.4)
var mag := 10
var reloading := false
var gun_ap: AnimationPlayer
var gun_seg_end := -1.0
const GUN_MODEL_SCALE := 0.0085
# segments of the single 'allanims' clip in assets/pistol.glb (seconds)
const GA_FIRE := Vector2(0.0, 0.45)
const GA_IDLE := 0.6
const GA_LOCKED := 0.85  # slide locked back, gun empty
const GA_RELOAD := Vector2(0.75, 2.75)
var kills := 0
var t_play := 0.0
var t_all := 0.0
var spawn_t := 40.0
var shoot_cd := 0.0
var hurt := 0.0
var shake := 0.0
var pitch := 0.0
var bob := 0.0
var step_dist := 0.0
var step_foot := 1.0
var heart_t := 0.0
var howl_t := 40.0
var msg_t := 0.0
var near_id := ""
var inter: Array = []
var fire_pos := Vector3(0, 0, 6)
var out_warned := false
var fade_tw: Tween

# input
var joy_id := -1
var look_id := -1
var joy_origin := Vector2.ZERO
var move_vec := Vector2.ZERO
var touch_btn := {}  # finger index -> button id
var mouse_look := false
var args_cam := ""
var args_time := -1.0
var args_spawn := 0

# walking / camera feel
const WALK_MAX := 2.35  # m/s at full stick: a steady, heavy walk (no sprint)
const STEP_LEN := 0.92  # metres per footstep
var real_speed := 0.0
var bob_u := 0.0  # footstep counter, 1.0 = one step
var bob_amp := 0.0
var last_step := 0
var sway := Vector2.ZERO  # weapon lag when turning

# render scale (adapts to the phone so it keeps a steady frame rate)
const RES_TARGET_H := [720.0, 864.0, 1000.0]
var res_max := 0.6
var res_min := 0.4
var res_cur := 0.6
var res_cd := 5.0
var fps_acc := 0.0
var fps_n := 0
var sky_t := 0.0


func _ready() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--cam="):
			args_cam = a.substr(6)
		elif a.begins_with("--time="):
			args_time = float(a.substr(7))
		elif a.begins_with("--spawn="):
			args_spawn = int(a.substr(8))
	quality = _load_quality()
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--quality="):
			quality = int(a.substr(10))
	_apply_render_settings()
	_make_layers()
	hud.quality_label = QUALITY_NAMES[quality]
	hud.loading_text = "Waking up"
	await get_tree().process_frame
	await get_tree().process_frame
	var th := Thread.new()
	th.start(SFX.make_all)
	world = WORLD.new()
	world.name = "World"
	add_child(world)
	world.progress.connect(func(t: String) -> void: hud.loading_text = t)
	world.setup(quality)
	await world.build_all()
	hud.loading_text = "Dressing for the cold"
	await get_tree().process_frame
	inter = world.inter
	_make_player()
	_make_snow()
	_make_prints()
	hud.loading_text = "Listening"
	while th.is_alive():
		await get_tree().process_frame
	sounds = th.wait_to_finish()
	_make_audio()
	await _warm_up()
	post_mat.set_shader_parameter("fade", 0.0)
	_enter_title()
	print("[Carucaus] ready in %.1f s (quality %d)" % [Time.get_ticks_msec() / 1000.0, quality])
	if args_cam != "" or args_time >= 0.0:
		_start_game(true)


func _apply_render_settings() -> void:
	var vp := get_viewport()
	var win_h := float(DisplayServer.window_get_size().y)
	if win_h < 200.0:
		win_h = 1080.0
	res_max = clampf(RES_TARGET_H[quality] / win_h, 0.4, 1.0)
	res_min = clampf(res_max * 0.74, 0.55, res_max)
	res_cur = res_max
	vp.scaling_3d_scale = res_cur
	vp.msaa_3d = Viewport.MSAA_DISABLED
	vp.screen_space_aa = Viewport.SCREEN_SPACE_AA_FXAA if quality >= 1 else Viewport.SCREEN_SPACE_AA_DISABLED
	vp.use_debanding = true
	RenderingServer.directional_shadow_atlas_set_size(1024 if quality < 2 else 2048, true)
	RenderingServer.directional_soft_shadow_filter_set_quality(RenderingServer.SHADOW_QUALITY_HARD if quality == 0 else RenderingServer.SHADOW_QUALITY_SOFT_LOW)
	RenderingServer.positional_soft_shadow_filter_set_quality(RenderingServer.SHADOW_QUALITY_HARD if quality < 2 else RenderingServer.SHADOW_QUALITY_SOFT_LOW)
	vp.positional_shadow_atlas_size = 1024 if quality < 2 else 2048
	Engine.max_fps = 60


func _dyn_res(delta: float) -> void:
	fps_acc += delta
	fps_n += 1
	if fps_acc < 1.5:
		return
	var fps := float(fps_n) / fps_acc
	fps_acc = 0.0
	fps_n = 0
	res_cd -= 1.5
	if res_cd > 0.0:
		return
	var target := res_cur
	if fps < 28.0:
		target = maxf(res_min, res_cur - 0.06)
	elif fps > 54.0 and res_cur < res_max:
		target = minf(res_max, res_cur + 0.04)
	if absf(target - res_cur) > 0.001:
		res_cur = target
		get_viewport().scaling_3d_scale = res_cur
		res_cd = 3.0


## Draw every effect once while the loading screen still covers the view, so nothing hitches the first time it appears.
func _warm_up() -> void:
	rig.visible = true
	axe.visible = true
	muzzle_flash.visible = true
	muzzle_light.light_energy = 1.0
	var fwd := -player.global_transform.basis.z
	for i in mini(4, prints.size()):
		var p := prints[i] as MeshInstance3D
		p.position = player.global_position + fwd * (2.0 + i) + Vector3(0, 0.1, 0)
		p.rotation = Vector3(-PI * 0.5, 0, 0)
		p.visible = true
	_puff(player.global_position + fwd * 3.0 + Vector3(0, 1.2, 0), true)
	_puff(player.global_position + fwd * 3.5 + Vector3(0, 1.2, 0), false)
	for i in 4:
		await get_tree().process_frame
	for p in prints:
		(p as MeshInstance3D).visible = false
	muzzle_flash.visible = false
	muzzle_light.light_energy = 0.0
	axe.visible = false
	rig.visible = false


func _load_quality() -> int:
	var cf := ConfigFile.new()
	if cf.load(SETTINGS) == OK:
		return clampi(int(cf.get_value("gfx", "quality", 1)), 0, 2)
	return 1


func _save_quality() -> void:
	var cf := ConfigFile.new()
	cf.set_value("gfx", "quality", quality)
	cf.save(SETTINGS)


# ================================================================== set-up
func _make_layers() -> void:
	var post_layer := CanvasLayer.new()
	post_layer.layer = 1
	add_child(post_layer)
	var rect := ColorRect.new()
	rect.set_anchors_preset(Control.PRESET_FULL_RECT)
	rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	post_mat = SH.make(SH.POST)
	post_mat.set_shader_parameter("fade", 1.0)
	rect.material = post_mat
	post_layer.add_child(rect)
	var hud_layer := CanvasLayer.new()
	hud_layer.layer = 2
	add_child(hud_layer)
	hud = HUD.new()
	hud_layer.add_child(hud)
	hud.state = HUD.S_LOADING


func _make_player() -> void:
	player = CharacterBody3D.new()
	player.position = PLAYER_START
	player.rotation.y = PI
	player.collision_layer = 4
	player.collision_mask = 1
	player.floor_snap_length = 0.6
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
	cam.near = 0.04
	cam.far = 3000.0
	cam.current = true
	player.add_child(cam)
	add_child(player)
	rig = Node3D.new()
	cam.add_child(rig)
	gun = Node3D.new()
	gun.position = GUN_POS
	var gm: Node3D = (load("res://assets/pistol.glb") as PackedScene).instantiate()
	gm.scale = Vector3.ONE * GUN_MODEL_SCALE
	gm.rotation.y = PI  # the model faces +Z, the game looks down -Z
	gun.add_child(gm)
	for mi in gm.find_children("*", "MeshInstance3D", true, false):
		var g3 := mi as GeometryInstance3D
		g3.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		g3.extra_cull_margin = 4000.0  # skinned mesh is in model units; never cull the viewmodel
	gun_ap = gm.find_children("*", "AnimationPlayer", true, false)[0]
	gun_ap.play("allanims")
	_gun_pose(GA_IDLE)
	rig.add_child(gun)
	axe = VM.make_axe()
	axe.position = Vector3(0.3, -0.3, -0.5)
	axe.rotation_degrees = Vector3(10, 0, 0)
	axe.visible = false
	rig.add_child(axe)
	muzzle_light = OmniLight3D.new()
	muzzle_light.position = Vector3(0, 0.07, -0.24)
	muzzle_light.light_color = Color(1, 0.7, 0.35)
	muzzle_light.light_energy = 0.0
	muzzle_light.omni_range = 14.0
	gun.add_child(muzzle_light)
	muzzle_flash = MeshInstance3D.new()
	var q := QuadMesh.new()
	q.size = Vector2(0.22, 0.22)
	var fm := StandardMaterial3D.new()
	fm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	fm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	fm.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	fm.albedo_texture = GFX.soft_sprite("flash", 0.55)
	fm.albedo_color = Color(1.0, 0.8, 0.5, 1.0)
	fm.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
	fm.disable_fog = true
	q.material = fm
	muzzle_flash.mesh = q
	muzzle_flash.position = Vector3(0, 0.065, -0.21)
	muzzle_flash.visible = false
	muzzle_flash.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	gun.add_child(muzzle_flash)
	rig.visible = false


func _snow_process(ext: Vector3, size_mul: float) -> ParticleProcessMaterial:
	var pm := ParticleProcessMaterial.new()
	pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_BOX
	pm.emission_box_extents = ext
	pm.direction = Vector3(0, -1, 0)
	pm.spread = 180.0
	pm.initial_velocity_min = 0.0
	pm.initial_velocity_max = 0.25
	pm.gravity = Vector3(0.9, -2.8, 0.3)  # with the damping below this is a drift of roughly 0.9 to 1.5 m/s
	pm.damping_min = 1.8
	pm.damping_max = 3.2
	pm.scale_min = 0.6 * size_mul
	pm.scale_max = 1.5 * size_mul
	pm.collision_mode = ParticleProcessMaterial.COLLISION_HIDE_ON_CONTACT
	return pm


func _snow_emitter(n: int, life: float, pm: ParticleProcessMaterial, mat: ShaderMaterial, pos: Vector3, box: AABB) -> GPUParticles3D:
	var p := GPUParticles3D.new()
	p.amount = n
	p.lifetime = life
	p.preprocess = life
	p.local_coords = false
	p.visibility_aabb = box
	p.process_material = pm
	var q := QuadMesh.new()
	q.size = Vector2(1, 1)
	q.material = mat
	p.draw_pass_1 = q
	p.position = pos
	p.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	player.add_child(p)
	return p


func _make_snow() -> void:
	var far_n: int = [1000, 1900, 3200][quality]
	var near_n: int = [220, 380, 600][quality]
	snow_sh_far = GFX.snow_mat(0.042, 0.85, 20.0, 34.0, 0.0036)
	snow_pm_far = _snow_process(Vector3(30, 0.5, 30), 1.0)
	snow_far = _snow_emitter(far_n, 9.5, snow_pm_far, snow_sh_far, Vector3(0, 10.5, 0), AABB(Vector3(-36, -14, -36), Vector3(72, 28, 72)))
	snow_sh_near = GFX.snow_mat(0.07, 0.92, 9.0, 15.0, 0.0030)
	snow_pm_near = _snow_process(Vector3(13, 0.5, 13), 1.25)
	snow_near = _snow_emitter(near_n, 6.5, snow_pm_near, snow_sh_near, Vector3(0, 7.5, 0), AABB(Vector3(-16, -10, -16), Vector3(32, 20, 32)))
	for sh in [snow_sh_far, snow_sh_near]:
		sh.set_shader_parameter("fire_pos", world.fire_pos + Vector3(0, 1.0, 0))
	# roofs stop the snow, so none falls through the cabin ceiling
	for bl in world.snow_blockers:
		var cb := GPUParticlesCollisionBox3D.new()
		cb.size = bl[1]
		cb.transform = bl[0]
		add_child(cb)


func _make_prints() -> void:
	var m := SH.make(SH.PRINT)
	var q := QuadMesh.new()
	q.size = Vector2(0.17, 0.36)
	for i in 36:
		var mi := MeshInstance3D.new()
		mi.mesh = q
		mi.material_override = m
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		mi.visible = false
		add_child(mi)
		prints.append(mi)


func _make_audio() -> void:
	for i in 8:
		var p := AudioStreamPlayer.new()
		add_child(p)
		sfx_players.append(p)
	wind_p = AudioStreamPlayer.new()
	wind_p.stream = sounds["wind"]
	wind_p.volume_db = -13.0
	add_child(wind_p)
	wind_p.play()
	drone_p = AudioStreamPlayer.new()
	drone_p.stream = sounds["drone"]
	drone_p.volume_db = -22.0
	add_child(drone_p)
	drone_p.play()
	fire_p = AudioStreamPlayer3D.new()
	fire_p.stream = sounds["crackle"]
	fire_p.unit_size = 4.0
	fire_p.max_distance = 50.0
	fire_p.volume_db = 2.0
	fire_p.position = fire_pos + Vector3(0, 0.5, 0)
	add_child(fire_p)
	fire_p.play()


func play(name: String, vol := 0.0, pitch := 1.0) -> void:
	if not sounds.has(name) or sfx_players.is_empty():
		return
	var p: AudioStreamPlayer = sfx_players[sfx_i]
	sfx_i = (sfx_i + 1) % sfx_players.size()
	p.stream = sounds[name]
	p.volume_db = vol
	p.pitch_scale = pitch
	p.play()


# ================================================================== state changes
func _enter_title() -> void:
	state = HUD.S_TITLE
	hud.state = HUD.S_TITLE
	hud.title_t = 0.0
	rig.visible = false
	player.position = Vector3(-4.2, 0.1, 4.8)
	player.rotation.y = PI + 0.3
	cam.rotation = Vector3(-0.02, 0, 0)
	if fade_tw:
		fade_tw.kill()
	fade_tw = create_tween()
	fade_tw.tween_method(func(v: float) -> void: post_mat.set_shader_parameter("fade", v), 1.0, 0.0, 2.0)


func _start_game(debug := false) -> void:
	if state != HUD.S_TITLE:
		return
	if fade_tw:
		fade_tw.kill()
	fade_tw = create_tween()
	var dur := 0.01 if debug else 0.5
	fade_tw.tween_method(func(v: float) -> void: post_mat.set_shader_parameter("fade", v), 0.0, 1.0, dur)
	fade_tw.tween_callback(_begin_play)
	fade_tw.tween_method(func(v: float) -> void: post_mat.set_shader_parameter("fade", v), 1.0, 0.0, 0.01 if debug else 1.8)


func _begin_play() -> void:
	ammo = 0
	mag = MAG_SIZE
	reloading = false
	_gun_pose(GA_IDLE)
	wood = 0
	stash = 2
	crate_ammo = 36
	fuel = 100.0
	warmth = 100.0
	health = 100.0
	slot = 0
	kills = 0
	t_play = 0.0
	spawn_t = 40.0
	hurt = 0.0
	player.position = PLAYER_START
	player.rotation.y = PI
	player.velocity = Vector3.ZERO
	real_speed = 0.0
	bob_u = 0.0
	bob_amp = 0.0
	last_step = 0
	sway = Vector2.ZERO
	pitch = 0.0
	cam.rotation = Vector3.ZERO
	cam.position = Vector3(0, 1.6, 0)
	rig.visible = true
	gun.visible = true
	axe.visible = false
	state = HUD.S_PLAY
	hud.state = HUD.S_PLAY
	hud.overlay_a = 0.0
	_say("Take spare ammo from the crate. The fire will not last.")
	if args_cam != "":
		var f := args_cam.split(",")
		player.position = Vector3(float(f[0]), float(f[1]) - 1.6, float(f[2]))
		player.rotation.y = deg_to_rad(float(f[3]))
		pitch = deg_to_rad(float(f[4]))
		cam.rotation.x = pitch
		ammo = 12
	if args_time >= 0.0:
		t_play = args_time


func _die(reason: String) -> void:
	if state != HUD.S_PLAY:
		return
	state = HUD.S_DEAD
	hud.state = HUD.S_DEAD
	hud.reason = reason
	hud.overlay_a = 0.0
	move_vec = Vector2.ZERO
	var tw := create_tween()
	tw.set_parallel(true)
	tw.tween_property(cam, "position:y", 0.35, 0.9).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
	tw.tween_property(cam, "rotation:z", 1.2, 0.9)
	tw.tween_method(func(v: float) -> void: hud.overlay_a = v, 0.0, 1.0, 2.5).set_delay(0.8)
	play("heart", 0.0, 0.7)


func _win() -> void:
	if state != HUD.S_PLAY:
		return
	state = HUD.S_WON
	hud.state = HUD.S_WON
	hud.overlay_a = 0.0
	var tw := create_tween()
	tw.tween_method(func(v: float) -> void: hud.overlay_a = v, 0.0, 1.0, 3.0)
	for c in get_tree().get_nodes_in_group("enemy"):
		c.queue_free()


func _restart() -> void:
	get_tree().reload_current_scene()


func _cycle_quality() -> void:
	quality = (quality + 1) % 3
	_save_quality()
	hud.quality_label = QUALITY_NAMES[quality]
	get_tree().reload_current_scene()


# ================================================================== input
func _input(e: InputEvent) -> void:
	if state == HUD.S_LOADING:
		return
	if e is InputEventScreenTouch:
		var te: InputEventScreenTouch = e
		_on_touch(te.index, te.position, te.pressed)
	elif e is InputEventScreenDrag:
		var de: InputEventScreenDrag = e
		_on_drag(de.index, de.position, de.relative)
	elif e is InputEventMouseButton:
		var mb: InputEventMouseButton = e
		if mb.button_index == MOUSE_BUTTON_RIGHT:
			mouse_look = mb.pressed
		elif mb.button_index == MOUSE_BUTTON_LEFT and mb.pressed and not DisplayServer.is_touchscreen_available():
			_on_touch(99, mb.position, true)
			_on_touch(99, mb.position, false)
	elif e is InputEventMouseMotion and mouse_look:
		var mm: InputEventMouseMotion = e
		_look(mm.relative)
	elif e is InputEventKey and e.pressed and not e.echo:
		var k: InputEventKey = e
		if k.keycode == KEY_E:
			_press("use")
		elif k.keycode == KEY_Q:
			_press("swap")
		elif k.keycode == KEY_SPACE:
			_press("act")


func _on_touch(idx: int, pos: Vector2, pressed: bool) -> void:
	if state == HUD.S_TITLE:
		if pressed:
			if hud.quality_rect.has_point(pos):
				_cycle_quality()
			else:
				_start_game()
		return
	if state == HUD.S_DEAD or state == HUD.S_WON:
		if pressed and hud.overlay_a > 0.95:
			_restart()
		return
	if state != HUD.S_PLAY:
		return
	var vs := get_viewport().get_visible_rect().size
	if pressed:
		for id in hud.buttons.keys():
			var b: Array = hud.buttons[id]
			if pos.distance_to(b[0]) <= float(b[1]) * 1.15:
				touch_btn[idx] = id
				hud.held[id] = true
				_press(id)
				return
		if pos.x < vs.x * 0.45:
			if joy_id == -1:
				joy_id = idx
				joy_origin = pos
				hud.joy_vis = true
				hud.joy_base = pos
				hud.joy_knob = pos
		elif look_id == -1:
			look_id = idx
	else:
		if touch_btn.has(idx):
			hud.held.erase(touch_btn[idx])
			touch_btn.erase(idx)
		if idx == joy_id:
			joy_id = -1
			move_vec = Vector2.ZERO
			hud.joy_vis = false
		if idx == look_id:
			look_id = -1


func _on_drag(idx: int, pos: Vector2, rel: Vector2) -> void:
	if state != HUD.S_PLAY:
		return
	if idx == joy_id:
		move_vec = ((pos - joy_origin) / 80.0).limit_length(1.0)
		hud.joy_knob = joy_origin + move_vec * 80.0
	elif idx == look_id:
		_look(rel)


func _look(rel: Vector2) -> void:
	sway = Vector2(clampf(sway.x + rel.x * 0.0010, -0.07, 0.07), clampf(sway.y + rel.y * 0.0010, -0.05, 0.05))
	player.rotate_y(-rel.x * 0.0042)
	pitch = clampf(pitch - rel.y * 0.0042, -1.35, 1.35)
	cam.rotation.x = pitch


func _press(id: String) -> void:
	if state != HUD.S_PLAY:
		return
	if id == "reload":
		_reload()
	elif id == "swap":
		if reloading:
			return
		slot = 1 - slot
		gun.visible = slot == 0
		axe.visible = slot == 1
		var n: Node3D = gun if slot == 0 else axe
		var y: float = n.position.y
		n.position.y = y - 0.35
		create_tween().tween_property(n, "position:y", y, 0.25).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	elif id == "act":
		if slot == 0:
			_shoot()
		else:
			_chop()
	elif id == "use":
		_use_item()


# ================================================================== actions
func _say(s: String) -> void:
	hud.msg = s
	msg_t = 4.5


func _ray(dist: float) -> Dictionary:
	var from := cam.global_position
	var to := from - cam.global_transform.basis.z * dist
	var q := PhysicsRayQueryParameters3D.create(from, to)
	q.exclude = [player.get_rid()]
	return get_world_3d().direct_space_state.intersect_ray(q)


func _gun_pose(t: float) -> void:
	gun_seg_end = -1.0
	gun_ap.seek(t, true)
	gun_ap.pause()


func _gun_play(seg: Vector2) -> void:
	gun_ap.play("allanims")
	gun_ap.seek(seg.x, true)
	gun_seg_end = seg.y


func _gun_tick() -> void:
	if gun_seg_end >= 0.0 and gun_ap.current_animation_position >= gun_seg_end:
		_gun_pose(GA_IDLE if mag > 0 else GA_LOCKED)


func _shoot() -> void:
	if shoot_cd > 0.0 or reloading:
		return
	if mag <= 0:
		if ammo > 0:
			_reload()
		else:
			play("click", -4.0)
			_say("Out of ammo")
			shoot_cd = 0.4
		return
	mag -= 1
	shoot_cd = 0.26
	play("shot", 0.0, randf_range(1.0, 1.1))
	muzzle_flash.visible = true
	muzzle_flash.rotation.z = randf() * TAU
	muzzle_light.light_energy = 7.0
	get_tree().create_timer(0.05).timeout.connect(func() -> void: muzzle_flash.visible = false)
	var tw := create_tween()
	tw.tween_property(muzzle_light, "light_energy", 0.0, 0.08)
	gun.position = GUN_POS + Vector3(0.0, 0.015, 0.075)
	gun.rotation = Vector3(0.24, randf_range(-0.03, 0.03), randf_range(-0.04, 0.04))
	var tw2 := create_tween()
	tw2.set_parallel(true)
	tw2.tween_property(gun, "position", GUN_POS, 0.3).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	tw2.tween_property(gun, "rotation", Vector3.ZERO, 0.34).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	_gun_play(GA_FIRE)
	pitch = clampf(pitch + 0.03 + randf() * 0.008, -1.35, 1.35)
	cam.rotation.x = pitch
	shake = maxf(shake, 0.12)
	var r := _ray(160.0)
	if r.is_empty():
		return
	_puff(r["position"], false)


## Reload: plays the reload part of the model's own animation (hands, magazine, slide release).
func _reload() -> void:
	if reloading or slot != 0 or mag >= MAG_SIZE or ammo <= 0 or state != HUD.S_PLAY:
		return
	reloading = true
	_gun_play(GA_RELOAD)
	await get_tree().create_timer(0.35).timeout
	play("click", -3.0, 0.7)  # magazine out
	await get_tree().create_timer(0.55).timeout
	play("pickup", -6.0, 1.1)
	await get_tree().create_timer(0.35).timeout
	play("click", 0.0, 1.15)  # magazine in
	var take := mini(MAG_SIZE - mag, ammo)
	mag += take
	ammo -= take
	await get_tree().create_timer(0.7).timeout
	play("click", -1.0, 0.9)  # slide release
	await get_tree().create_timer(0.35).timeout
	_gun_pose(GA_IDLE)
	reloading = false


func _chop() -> void:
	if shoot_cd > 0.0:
		return
	shoot_cd = 0.55
	var tw := create_tween()
	tw.tween_property(axe, "rotation_degrees:x", -85.0, 0.14)
	tw.tween_callback(_chop_hit)
	tw.tween_property(axe, "rotation_degrees:x", 10.0, 0.3)


func _chop_hit() -> void:
	var r := _ray(2.7)
	if r.is_empty():
		return
	var c: Node = r["collider"]
	if c.is_in_group("tree"):
		play("chop", 0.0, randf_range(0.9, 1.1))
		_puff(r["position"], false)
		shake = maxf(shake, 0.12)
		var hp := int(c.get_meta("hp")) - 1
		c.set_meta("hp", hp)
		if hp <= 0:
			_fell(c as StaticBody3D)
		else:
			_say("Chop... (%d)" % hp)


func _fell(tree: StaticBody3D) -> void:
	wood += 3
	_say("Tree down! +3 wood")
	tree.remove_from_group("tree")
	tree.collision_layer = 0
	var away := tree.global_position - player.global_position
	away.y = 0.0
	away = away.normalized()
	var axis := Vector3.UP.cross(away).normalized()
	var tw := create_tween()
	tw.tween_method(func(a: float) -> void: tree.basis = Basis(axis, a), 0.0, 1.5, 1.3).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
	tw.tween_callback(func() -> void: play("thud", 2.0, 0.7))
	tw.tween_interval(1.5)
	tw.tween_callback(tree.queue_free)
	world.make_stump(tree.position)


func _use_item() -> void:
	if near_id == "crate":
		if crate_ammo > 0:
			ammo += crate_ammo
			play("pickup")
			_say("Took %d ammo" % crate_ammo)
			crate_ammo = 0
		else:
			_say("The crate is empty")
	elif near_id == "pile":
		if wood > 0:
			stash += wood
			_say("Stored %d wood" % wood)
			wood = 0
		elif stash > 0:
			wood += stash
			_say("Took %d wood" % stash)
			stash = 0
		play("pickup", -6.0, 0.7)
	elif near_id == "fire":
		if wood > 0:
			wood -= 1
			fuel = minf(100.0, fuel + 30.0)
			play("thud", -6.0, 1.4)
			_say("You feed the fire")
		else:
			_say("You need wood")


func _puff(pos: Vector3, blood: bool) -> void:
	var p := CPUParticles3D.new()
	p.one_shot = true
	p.emitting = true
	p.amount = 10 if blood else 14
	p.lifetime = 0.8
	p.explosiveness = 1.0
	p.direction = Vector3.UP
	p.spread = 75.0
	p.initial_velocity_min = 0.8
	p.initial_velocity_max = 3.2
	p.gravity = Vector3(0, -6.0 if blood else -2.0, 0)
	p.scale_amount_min = 0.5
	p.scale_amount_max = 1.4
	p.local_coords = false
	p.mesh = GFX.quad(0.14 if blood else 0.2, GFX.sprite_mat(GFX.soft_sprite("puff", 0.3), false, true))
	var g := Gradient.new()
	if blood:
		g.colors = PackedColorArray([Color(0.45, 0.02, 0.02, 1.0), Color(0.25, 0.0, 0.0, 0.0)])
	else:
		g.colors = PackedColorArray([Color(0.85, 0.9, 1.0, 0.85), Color(0.85, 0.9, 1.0, 0.0)])
	p.color_ramp = g
	add_child(p)
	p.global_position = pos
	get_tree().create_timer(1.4).timeout.connect(p.queue_free)


func damage_player(amount: float, _from: Vector3) -> void:
	if state != HUD.S_PLAY:
		return
	health -= amount
	hurt = 1.0
	shake = 0.4
	play("thud", 4.0, 0.6)
	if health <= 0.0:
		_die("The Carucaus tore you apart.")


# ================================================================== per-frame
func _process(delta: float) -> void:
	t_all += delta
	if state == HUD.S_LOADING:
		return
	_update_fire(delta)
	_gun_tick()
	sky_t -= delta
	if sky_t <= 0.0:
		sky_t = 0.2
		_update_sky()
	_update_hud(delta)
	_dyn_res(delta)
	if state == HUD.S_TITLE:
		player.rotation.y = PI + 0.3 + sin(t_all * 0.12) * 0.22
		cam.position = Vector3(0, 1.62 + sin(t_all * 0.5) * 0.02, 0)
		return
	if state == HUD.S_PLAY:
		_play_frame(delta)
	hurt = maxf(0.0, hurt - delta * 1.1)
	shake = maxf(0.0, shake - delta * 0.9)
	var cold := clampf((38.0 - warmth) / 38.0, 0.0, 1.0)
	post_mat.set_shader_parameter("cold", cold)
	post_mat.set_shader_parameter("hurt", maxf(hurt, clampf((30.0 - health) / 60.0, 0.0, 0.5) * (0.6 + 0.4 * sin(t_all * 3.0))))
	var gust := Vector3(0.9 + sin(t_all * 0.23) * 0.8 + sin(t_all * 0.071) * 0.5, -2.8, 0.3 + cos(t_all * 0.17) * 0.45)
	snow_pm_far.gravity = gust
	snow_pm_near.gravity = gust
	if wind_p:
		wind_p.volume_db = -14.0 + sin(t_all * 0.4) * 3.0 + (4.0 if player.position.length() > 20.0 else 0.0)
	howl_t -= delta
	if howl_t <= 0.0 and state == HUD.S_PLAY:
		howl_t = randf_range(35.0, 70.0)
		play("howl", -11.0, randf_range(0.85, 1.1))


func _play_frame(delta: float) -> void:
	t_play += delta
	shoot_cd = maxf(0.0, shoot_cd - delta)
	msg_t -= delta
	# --- survival rules
	if fuel > 0.0:
		fuel = maxf(0.0, fuel - delta * 0.55)
	var fd := Vector2(player.position.x - fire_pos.x, player.position.z - fire_pos.z).length()
	var inside := absf(player.position.x) < 3.9 and absf(player.position.z) < 2.9
	if fuel > 0.0 and fd < 9.0:
		warmth = minf(100.0, warmth + delta * 5.0)
	elif inside:
		warmth = maxf(0.0, warmth - delta * 0.15)
	else:
		warmth = maxf(0.0, warmth - delta * 0.5)
	if warmth <= 0.0:
		health -= delta * 4.0
		hurt = maxf(hurt, 0.25)
		if health <= 0.0:
			_die("You froze to death.")
			return
	elif warmth > 55.0 and health < 100.0:
		health = minf(100.0, health + delta * 1.2)
	if t_play >= DAWN_TIME:
		_win()
		return
	# --- ammo pickups
	for i in range(pickups.size() - 1, -1, -1):
		var pk: Node3D = pickups[i]
		if not is_instance_valid(pk):
			pickups.remove_at(i)
			continue
		if player.global_position.distance_to(pk.global_position) < 1.7:
			ammo += 3
			play("pickup")
			_say("+3 ammo")
			pk.queue_free()
			pickups.remove_at(i)
	if hud.held.has("act") and shoot_cd <= 0.0:
		_press("act")
	# --- interaction prompt
	near_id = ""
	var best := 2.8
	for it in inter:
		var dd: float = player.global_position.distance_to(it["pos"])
		if dd < best:
			best = dd
			near_id = it["id"]
	var pr := ""
	if near_id == "crate":
		pr = "USE: take ammo" if crate_ammo > 0 else "The crate is empty"
	elif near_id == "pile":
		pr = "USE: store wood" if wood > 0 else "USE: take stored wood (%d)" % stash
	elif near_id == "fire":
		pr = "USE: add wood to fire" if wood > 0 else "The fire needs wood"
	hud.prompt = pr
	if warmth < 25.0 or health < 35.0:
		heart_t -= delta
		if heart_t <= 0.0:
			heart_t = 1.0
			play("heart", -2.0)
	# --- keyboard (desktop testing)
	var kv := Vector2.ZERO
	if Input.is_key_pressed(KEY_W):
		kv.y -= 1.0
	if Input.is_key_pressed(KEY_S):
		kv.y += 1.0
	if Input.is_key_pressed(KEY_A):
		kv.x -= 1.0
	if Input.is_key_pressed(KEY_D):
		kv.x += 1.0
	if kv != Vector2.ZERO:
		move_vec = kv.normalized()
	elif joy_id == -1:
		move_vec = Vector2.ZERO
	# --- camera feel: the bob is driven by distance walked, one cycle per footstep
	var sp := clampf(real_speed / WALK_MAX, 0.0, 1.0)
	bob_amp = lerpf(bob_amp, sp, minf(delta * 7.0, 1.0))
	bob_u += real_speed * delta / STEP_LEN
	var vert := pow(0.5 + 0.5 * cos(TAU * bob_u), 1.5)  # lowest when a foot lands
	var bx := sin(PI * bob_u) * 0.022 * bob_amp
	var by := -vert * 0.034 * bob_amp
	var breath := sin(t_all * 1.5) * 0.0035
	cam.position = Vector3(bx, 1.6 + by + breath, 0) + Vector3(randf_range(-1, 1), randf_range(-1, 1), 0) * shake * 0.03
	cam.rotation.x = pitch + sin(TAU * bob_u) * 0.004 * bob_amp
	cam.rotation.z = sin(PI * bob_u) * 0.007 * bob_amp
	sway = sway.lerp(Vector2.ZERO, minf(delta * 6.0, 1.0))
	rig.position = Vector3(bx * 0.6, by * 0.7 - breath * 0.6, sin(TAU * bob_u) * 0.006 * bob_amp)
	rig.rotation = Vector3(sway.y, sway.x, -bx * 0.8)
	var si := int(floor(bob_u))
	if si != last_step:
		last_step = si
		if real_speed > 0.3:
			step_foot = -step_foot
			play("step%d" % (randi() % 3), -9.0 + sp * 5.0, randf_range(0.9, 1.1))
			_stamp()
	# --- keep the player in the valley
	var flat := Vector2(player.position.x, player.position.z)
	if flat.length() > 126.0:
		var p2 := flat.normalized() * 126.0
		player.position.x = p2.x
		player.position.z = p2.y
		if not out_warned:
			out_warned = true
			_say("Something is out there. Go back to the fire.")
	elif flat.length() < 110.0:
		out_warned = false


func _physics_process(delta: float) -> void:
	if state != HUD.S_PLAY:
		if state == HUD.S_TITLE or state == HUD.S_DEAD:
			if player:
				player.velocity = Vector3(0, player.velocity.y - 18.0 * delta, 0)
				player.move_and_slide()
		return
	var mag := move_vec.length()
	var target := Vector2.ZERO
	if mag > 0.1:
		var shaped := pow(clampf((mag - 0.1) / 0.9, 0.0, 1.0), 1.25)  # a light push on the stick = a slow, careful step
		var tspeed := WALK_MAX * shaped
		if move_vec.y > 0.25:
			tspeed *= 0.72  # backing up
		elif absf(move_vec.x) > absf(move_vec.y):
			tspeed *= 0.88  # side-stepping
		if warmth < 20.0:
			tspeed *= 0.8
		tspeed *= lerpf(0.86, 1.0, world.mud_at(player.position.x, player.position.z))  # untrodden snow drags
		var dir := player.global_transform.basis * Vector3(move_vec.x, 0.0, move_vec.y).normalized()
		target = Vector2(dir.x, dir.z) * tspeed
	var hv := Vector2(player.velocity.x, player.velocity.z)
	hv = hv.move_toward(target, (7.0 if mag > 0.1 else 11.0) * delta)
	player.velocity.x = hv.x
	player.velocity.z = hv.y
	player.velocity.y -= 18.0 * delta
	var step_motion := Vector3(player.velocity.x, 0.0, player.velocity.z) * delta
	if step_motion.length() > 0.0005 and player.is_on_floor():
		var ptf := player.global_transform
		if player.test_move(ptf, step_motion) and not player.test_move(ptf.translated(Vector3(0, 0.34, 0)), step_motion):
			player.global_position.y += 0.3  # climb a low step such as the cabin door sill
	var before := player.global_position
	player.move_and_slide()
	var moved := Vector2(player.global_position.x - before.x, player.global_position.z - before.z).length()
	real_speed = lerpf(real_speed, moved / maxf(delta, 0.0001) if player.is_on_floor() else 0.0, minf(delta * 12.0, 1.0))


func _stamp() -> void:
	var p := prints[print_i] as MeshInstance3D
	print_i = (print_i + 1) % prints.size()
	var right := player.global_transform.basis.x
	var pos := player.global_position + right * 0.13 * step_foot
	if absf(pos.x) < 3.9 and absf(pos.z) < 2.9:
		return
	p.position = Vector3(pos.x, world.hgt(pos.x, pos.z) + 0.03, pos.z)
	p.rotation = Vector3(-PI * 0.5, 0, player.rotation.y + PI)
	p.visible = true


func _update_fire(_delta: float) -> void:
	var k := fuel / 100.0
	var on := fuel > 0.0
	var i := 0
	for e: CPUParticles3D in world.fire_emitters:
		e.emitting = on
		e.scale_amount_min = (0.3 + 0.5 * k) * (1.0 if i == 0 else 1.2)
		e.scale_amount_max = (0.55 + 0.95 * k) * (1.0 if i == 0 else 1.2)
		i += 1
	world.fire_sparks.emitting = on and k > 0.15
	world.fire_smoke.emitting = on or t_all < 1.0
	var ff := clampf(fuel / 15.0, 0.0, 1.0)
	world.fire_light.light_energy = ff * (0.6 + k * 2.6) * (1.0 + 0.14 * sin(t_all * 19.0) + randf() * 0.14)
	world.fire_light.omni_range = 12.0 + 16.0 * k
	var fk := ff * (0.4 + 0.6 * k)
	snow_sh_far.set_shader_parameter("fire_k", fk)
	snow_sh_near.set_shader_parameter("fire_k", fk)
	if world.cabin_lamp:
		world.cabin_lamp.light_energy = 1.0 + sin(t_all * 7.0) * 0.04 + randf() * 0.05
	if fire_p:
		fire_p.volume_db = linear_to_db(clampf(0.05 + k * 1.0, 0.01, 1.2)) + 3.0


func _update_sky() -> void:
	var prog := clampf(t_play / DAWN_TIME, 0.0, 1.0)
	var d := smoothstep(0.55, 1.0, prog)
	world.sky_mat.set_shader_parameter("dawn", d)
	var env: Environment = world.env
	env.fog_light_color = Color(0.30, 0.36, 0.45).lerp(Color(0.66, 0.58, 0.56), d)
	env.fog_density = lerpf(0.0075, 0.0055, d)
	env.ambient_light_energy = lerpf(0.75, 1.1, d)
	env.ambient_light_color = Color(0.34, 0.42, 0.58).lerp(Color(0.6, 0.55, 0.58), d)
	world.sun.light_color = Color(0.55, 0.66, 1.0).lerp(Color(1.0, 0.72, 0.5), d)
	world.sun.light_energy = lerpf(0.85, 1.25, d)
	world.sun.rotation_degrees.x = lerpf(-30.0, -9.0, d)
	world.sky_mat.set_shader_parameter("moon_dir", Basis.from_euler(world.sun.rotation).z)


func _update_hud(_delta: float) -> void:
	hud.ammo = ammo
	hud.mag = mag
	hud.wood = wood
	hud.stash = stash
	hud.fuel = fuel
	hud.warmth = warmth
	hud.health = health
	hud.slot = slot
	hud.kills = kills
	hud.time_left = DAWN_TIME - t_play
	hud.msg_a = clampf(msg_t, 0.0, 1.0) if state == HUD.S_PLAY else 0.0
	if state != HUD.S_PLAY:
		hud.prompt = ""
