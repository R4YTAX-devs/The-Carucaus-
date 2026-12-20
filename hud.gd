extends Control
## Everything on top of the 3D view is drawn here: bars, prompts, touch buttons, title and end screens.

const S_LOADING := 0
const S_TITLE := 1
const S_PLAY := 2
const S_DEAD := 3
const S_WON := 4

var font: Font
var state := S_LOADING
var ammo := 0
var wood := 0
var stash := 0
var fuel := 100.0
var warmth := 100.0
var health := 100.0
var slot := 0
var prompt := ""
var msg := ""
var msg_a := 0.0
var time_left := 600.0
var loading_text := ""
var load_t := 0.0
var title_t := 0.0
var quality_label := "MEDIUM"
var reason := ""
var overlay_a := 0.0
var buttons := {}  # id -> [Vector2 pos, float radius]
var held := {}  # id -> true while a finger is on it
var joy_vis := false
var joy_base := Vector2.ZERO
var joy_knob := Vector2.ZERO
var kills := 0
var show_ui := true
var quality_rect := Rect2()
var redraw_t := 0.0


func _ready() -> void:
	font = ThemeDB.fallback_font
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	position = Vector2.ZERO


func _process(delta: float) -> void:
	var vs := get_viewport_rect().size
	size = vs
	load_t += delta
	title_t += delta
	var sx := vs.x
	var sy := vs.y
	buttons = {
		"act": [Vector2(sx - 150, sy - 170), 78.0],
		"use": [Vector2(sx - 335, sy - 105), 56.0],
		"swap": [Vector2(sx - 108, sy - 350), 48.0]}
	quality_rect = Rect2(40, sy - 104, 330, 62)
	redraw_t += delta
	if redraw_t >= 0.032:  # ~30 fps is plenty for the HUD and saves a lot of text drawing
		redraw_t = 0.0
		queue_redraw()


func _txt(text: String, pos: Vector2, fs: int, col: Color, align := HORIZONTAL_ALIGNMENT_LEFT, w := -1.0, outline := 6, ocol := Color(0, 0, 0, 0.85)) -> void:
	if outline > 0:
		draw_string_outline(font, pos, text, align, w, fs, outline, Color(ocol.r, ocol.g, ocol.b, ocol.a * col.a))
	draw_string(font, pos, text, align, w, fs, col)


func _spaced(text: String, center: Vector2, fs: int, col: Color, spacing: float, outline := 0, ocol := Color(0, 0, 0, 0.8)) -> void:
	var total := 0.0
	for ch in text:
		total += font.get_string_size(ch, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x + spacing
	total -= spacing
	var x := center.x - total * 0.5
	for ch in text:
		if outline > 0:
			draw_string_outline(font, Vector2(x, center.y), ch, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, outline, ocol)
		draw_string(font, Vector2(x, center.y), ch, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, col)
		x += font.get_string_size(ch, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x + spacing


func _bar(pos: Vector2, w: float, frac: float, col: Color, label: String, val: String) -> void:
	frac = clampf(frac, 0.0, 1.0)
	_txt(label, pos + Vector2(0, -4), 17, Color(0.86, 0.9, 0.95, 0.9), HORIZONTAL_ALIGNMENT_LEFT, -1, 4)
	_txt(val, pos + Vector2(w, -4), 17, Color(0.86, 0.9, 0.95, 0.9), HORIZONTAL_ALIGNMENT_RIGHT, -1, 4)
	draw_rect(Rect2(pos + Vector2(0, 2), Vector2(w, 9)), Color(0, 0, 0, 0.55))
	draw_rect(Rect2(pos + Vector2(1, 3), Vector2((w - 2) * frac, 7)), col)
	draw_rect(Rect2(pos + Vector2(1, 3), Vector2((w - 2) * frac, 3)), Color(1, 1, 1, 0.14))
	draw_rect(Rect2(pos + Vector2(0, 2), Vector2(w, 9)), Color(1, 1, 1, 0.25), false, 1.0)


func _button(id: String, label: String) -> void:
	var b: Array = buttons[id]
	var c: Vector2 = b[0]
	var r: float = b[1]
	var down: bool = held.has(id)
	draw_circle(c, r, Color(0.05, 0.06, 0.08, 0.62 if down else 0.4))
	draw_arc(c, r, 0.0, TAU, 48, Color(0.85, 0.9, 1.0, 0.7 if down else 0.38), 2.5, true)
	draw_arc(c, r - 7.0, -0.6, 1.6, 20, Color(0.85, 0.9, 1.0, 0.18), 2.0, true)
	_txt(label, c + Vector2(-r, 8), 24, Color(0.93, 0.95, 1.0, 0.95), HORIZONTAL_ALIGNMENT_CENTER, r * 2.0, 5)


func _draw() -> void:
	var vs := size
	if state == S_LOADING:
		draw_rect(Rect2(Vector2.ZERO, vs), Color(0.02, 0.025, 0.035, 1.0))
		_spaced("THE CARUCAUS", Vector2(vs.x * 0.5, vs.y * 0.45), 54, Color(0.75, 0.82, 0.92, 0.9), 14.0)
		var dots := ".".repeat(int(load_t * 2.0) % 4)
		_txt(loading_text + dots, Vector2(vs.x * 0.5 - 300, vs.y * 0.58), 24, Color(0.6, 0.68, 0.78, 0.8), HORIZONTAL_ALIGNMENT_CENTER, 600.0, 0)
		return
	if state == S_TITLE:
		_draw_title(vs)
		return
	if not show_ui:
		return
	# --- status panel
	var x0 := 34.0
	var y0 := 44.0
	_bar(Vector2(x0, y0), 250, health / 100.0, Color(0.72, 0.1, 0.1), "HEALTH", "%d" % int(health))
	_bar(Vector2(x0, y0 + 40), 250, warmth / 100.0, Color(0.35, 0.62, 0.95) if warmth > 25.0 else Color(0.55, 0.8, 1.0), "WARMTH", "%d%%" % int(warmth))
	_bar(Vector2(x0, y0 + 80), 250, fuel / 100.0, Color(0.95, 0.5, 0.12), "FIRE", "%d%%" % int(fuel))
	var gun_txt := "RIFLE" if slot == 0 else "AXE"
	_txt("AMMO %d" % ammo, Vector2(x0, y0 + 126), 24, Color(1, 0.88, 0.6, 0.95) if ammo > 0 else Color(0.9, 0.35, 0.3, 0.95))
	_txt("WOOD %d" % wood, Vector2(x0 + 140, y0 + 126), 24, Color(0.9, 0.93, 1.0, 0.95))
	_txt("STORED %d" % stash, Vector2(x0 + 262, y0 + 126), 24, Color(0.9, 0.93, 1.0, 0.95))
	_txt("[%s]" % gun_txt, Vector2(x0 + 410, y0 + 126), 22, Color(0.7, 0.78, 0.9, 0.9))
	# --- dawn timer
	var tl := maxf(time_left, 0.0)
	_txt("DAWN IN %d:%02d" % [int(tl) / 60, int(tl) % 60], Vector2(vs.x - 330, 62), 24, Color(0.92, 0.82, 0.62, 0.9), HORIZONTAL_ALIGNMENT_RIGHT, 300.0)
	_txt("KILLS %d" % kills, Vector2(vs.x - 330, 92), 20, Color(0.7, 0.75, 0.85, 0.8), HORIZONTAL_ALIGNMENT_RIGHT, 300.0)
	# --- crosshair
	var cc := vs * 0.5
	draw_circle(cc, 2.2, Color(1, 1, 1, 0.8))
	draw_arc(cc, 10.0, 0.0, TAU, 24, Color(1, 1, 1, 0.22), 1.5, true)
	# --- subtitle message and use-prompt
	if msg_a > 0.01 and msg != "":
		_txt(msg, Vector2(vs.x * 0.5 - 450, vs.y - 215), 28, Color(0.95, 0.96, 1.0, msg_a), HORIZONTAL_ALIGNMENT_CENTER, 900.0)
	if prompt != "":
		_txt(prompt, Vector2(vs.x * 0.5 - 300, vs.y - 150), 26, Color(1.0, 0.93, 0.75, 0.95), HORIZONTAL_ALIGNMENT_CENTER, 600.0)
	# --- touch controls
	if state == S_PLAY:
		_button("act", "SHOOT" if slot == 0 else "CHOP")
		_button("use", "USE")
		_button("swap", "SWAP")
		if joy_vis:
			draw_circle(joy_base, 80.0, Color(1, 1, 1, 0.1))
			draw_arc(joy_base, 80.0, 0.0, TAU, 40, Color(1, 1, 1, 0.3), 2.0, true)
			draw_circle(joy_knob, 34.0, Color(1, 1, 1, 0.3))
	# --- end screens
	if state == S_DEAD:
		draw_rect(Rect2(Vector2.ZERO, vs), Color(0, 0, 0, overlay_a * 0.85))
		_spaced("YOU DIED", Vector2(vs.x * 0.5, vs.y * 0.46), 104, Color(0.62, 0.04, 0.04, overlay_a), 18.0, 8, Color(0, 0, 0, overlay_a))
		_txt(reason, Vector2(vs.x * 0.5 - 400, vs.y * 0.56), 26, Color(0.75, 0.75, 0.8, overlay_a), HORIZONTAL_ALIGNMENT_CENTER, 800.0)
		if overlay_a > 0.95:
			_txt("TAP TO TRY AGAIN", Vector2(vs.x * 0.5 - 300, vs.y * 0.68), 28, Color(0.9, 0.9, 0.95, 0.5 + 0.4 * sin(title_t * 3.0)), HORIZONTAL_ALIGNMENT_CENTER, 600.0)
	elif state == S_WON:
		draw_rect(Rect2(Vector2.ZERO, vs), Color(0.05, 0.03, 0.0, overlay_a * 0.5))
		_spaced("DAWN BREAKS", Vector2(vs.x * 0.5, vs.y * 0.44), 92, Color(1.0, 0.86, 0.6, overlay_a), 16.0, 7, Color(0.1, 0.04, 0.0, overlay_a))
		_txt("You survived the night.   Kills: %d" % kills, Vector2(vs.x * 0.5 - 400, vs.y * 0.55), 28, Color(0.95, 0.9, 0.82, overlay_a), HORIZONTAL_ALIGNMENT_CENTER, 800.0)
		if overlay_a > 0.95:
			_txt("TAP TO PLAY AGAIN", Vector2(vs.x * 0.5 - 300, vs.y * 0.68), 28, Color(1, 0.95, 0.85, 0.5 + 0.4 * sin(title_t * 3.0)), HORIZONTAL_ALIGNMENT_CENTER, 600.0)


func _draw_title(vs: Vector2) -> void:
	# darkened edges so the title reads over the scene
	var top_h := vs.y * 0.5
	draw_polygon(PackedVector2Array([Vector2(0, 0), Vector2(vs.x, 0), Vector2(vs.x, top_h), Vector2(0, top_h)]), PackedColorArray([Color(0, 0, 0, 0.5), Color(0, 0, 0, 0.5), Color(0, 0, 0, 0.0), Color(0, 0, 0, 0.0)]))
	var bot_y := vs.y * 0.55
	draw_polygon(PackedVector2Array([Vector2(0, bot_y), Vector2(vs.x, bot_y), Vector2(vs.x, vs.y), Vector2(0, vs.y)]), PackedColorArray([Color(0, 0, 0, 0.0), Color(0, 0, 0, 0.0), Color(0, 0, 0, 0.6), Color(0, 0, 0, 0.6)]))
	var a := clampf(title_t * 0.6, 0.0, 1.0)
	var c := Vector2(vs.x * 0.5, vs.y * 0.36)
	for g in 3:
		_spaced("THE CARUCAUS", c, 96, Color(0.35, 0.55, 0.95, 0.06 * a), 22.0, 6 + g * 8, Color(0.3, 0.5, 0.95, 0.05 * a))
	_spaced("THE CARUCAUS", c, 96, Color(0.9, 0.94, 1.0, a), 22.0, 4, Color(0.02, 0.03, 0.06, 0.9 * a))
	_txt("SURVIVE UNTIL DAWN", Vector2(vs.x * 0.5 - 400, c.y + 56), 28, Color(0.82, 0.74, 0.6, a * 0.9), HORIZONTAL_ALIGNMENT_CENTER, 800.0, 4)
	var pulse := 0.55 + 0.4 * sin(title_t * 2.6)
	_txt("TAP TO BEGIN", Vector2(vs.x * 0.5 - 300, vs.y * 0.78), 32, Color(1, 1, 1, pulse * a), HORIZONTAL_ALIGNMENT_CENTER, 600.0, 5)
	# graphics button
	draw_rect(quality_rect, Color(0, 0, 0, 0.45))
	draw_rect(quality_rect, Color(0.85, 0.9, 1.0, 0.45), false, 2.0)
	_txt("GRAPHICS: %s" % quality_label, quality_rect.position + Vector2(0, 40), 24, Color(0.9, 0.94, 1.0, 0.95), HORIZONTAL_ALIGNMENT_CENTER, quality_rect.size.x, 0)
