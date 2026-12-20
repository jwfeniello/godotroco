class_name StageHud
extends CanvasLayer
## Unit counter in the corner and the result at the goal, drawn with the disc's own pictures.

const ICONS := "a2d0df72aa35"     ## ico_locoroco_all: six faces, 24 x 24 each.
const DIGITS := "27047d8bc40e"    ## ico_number: ten digits, 12 x 16 each.
const FACE_ORDER := ["yellow", "blue", "green", "pink", "red", "black"]   ## Each with its own palette.

var _canvas := Control.new()
var _faces: Array[Texture2D] = []
var _digits: Texture2D
var _units := 1
var _coins := 0
var _face := 0
var _charge := 0.0
var _result := PackedStringArray()
var _result_for := 0             ## Steps since the score came up.
var _counted := Vector2i.ZERO    ## Units at the goal, and the most there could be.
var _counter := 0.0              ## Opacity of the unit counter, without the bars.
var bars := 1.0                  ## Opacity of the black bars, which StageGame draws behind the guide. OBJECTS_SPEC 17.2.
const IDLE_TICKS := 181          ## So long without input, the counter goes.
var _counter_goes := false
var _start_at := 999
var _dark := 0.0
var _dark_goal := 0.0
var _dark_pace := 1.0
var _help := ""
var _help_for := 0               ## Steps since the guide began to appear.
const HELP_OPEN := 56


func _ready() -> void:
	for i in FACE_ORDER.size():
		_faces.append(_load(ICONS + ("_p%d" % i if i else "")))
	_digits = _load(DIGITS)
	_canvas.set_anchors_preset(Control.PRESET_FULL_RECT)
	_canvas.draw.connect(_draw_hud)
	add_child(_canvas)


func _load(id: String) -> Texture2D:
	var path := ProjectSettings.globalize_path("res://local_assets/textures/%s.png" % id)
	return ImageTexture.create_from_image(Image.load_from_file(path)) if FileAccess.file_exists(path) else null


func show_state(units: int, coins: int, character: String, charge: float) -> void:
	_units = units
	_coins = coins
	_face = maxi(0, FACE_ORDER.find(character))
	_charge = charge
	_help_for += 1
	_dark = move_toward(_dark, _dark_goal, _dark_pace)
	_result_for += int(not _result.is_empty())
	_start_at += 1
	_canvas.queue_redraw()


## Once per step. `scene`: the stage has not begun, or the player has no control. OBJECTS_SPEC 17.2 and 17.3.
func show_scene(begun: bool, scene: bool, idle: int) -> void:
	bars = move_toward(bars, float(scene), 1.0 / 15.0)
	_counter = move_toward(_counter, float(begun and idle < IDLE_TICKS and not _counter_goes), 1.0 / 60.0)


func show_help(text: String) -> void:
	_help = text
	_help_for = 0


## "START" in the bubble of the opening animation, open from its 34th to its 86th tick.
func show_start() -> void:
	_start_at = 0


## Fades the picture to black, or back, in so many steps.
func darken(on: bool, steps: int) -> void:
	_dark_goal = float(on)
	_dark_pace = 1.0 / maxi(1, steps)


func hide_counter() -> void:
	_counter_goes = true


func show_result(units: int, of: int, coins: int, items: int, seconds: float, score: int) -> void:
	_counted = Vector2i(units, of)
	_result_for = 0
	_result = ["Berries   %d" % coins, "Items   %d" % items,
			"Time   %d:%02d" % [int(seconds) / 60, int(seconds) % 60], "Score   %d" % score]


func _draw_hud() -> void:
	# Positions are in the original's 480 x 272 screen, read off screenshots.
	var s := _canvas.size.x / 480.0
	if _dark > 0.0:
		_canvas.draw_rect(Rect2(Vector2.ZERO, _canvas.size), Color(0, 0, 0, _dark))
	var seen := _counter * (1.0 - bars)
	if seen > 0.0:
		if _faces[_face]:
			_canvas.draw_texture_rect_region(_faces[_face], Rect2(Vector2(4, 2) * s, Vector2(24, 24) * s), Rect2(_face * 24, 0, 24, 24), Color(1, 1, 1, seen))
		_number(_units, Vector2(40, 5), s, Color(Color("ffd95e"), seen))
	if _start_at >= 34 and _start_at <= 86:
		_canvas.draw_string(ThemeDB.fallback_font, Vector2(323, 183) * s, "START", HORIZONTAL_ALIGNMENT_CENTER, 100 * s, int(18 * s), Color("7d7a68"))
		_canvas.draw_string_outline(ThemeDB.fallback_font, Vector2(323, 183) * s, "START", HORIZONTAL_ALIGNMENT_CENTER, 100 * s, int(18 * s), int(2 * s), Color("7d7a68"))
	if _help and _help_for > HELP_OPEN and _result.is_empty():
		_words(s)
	if not _result.is_empty():
		_score(s)


## The score, laid out after the original's: letters that drop in, and a jar that fills with the units.
func _score(s: float) -> void:
	var font := ThemeDB.fallback_font
	_canvas.draw_rect(Rect2(Vector2.ZERO, _canvas.size), Color(Color("fffdf4"), minf(1.0, _result_for / 40.0)))
	const TITLE := "STAGE CLEAR!!"
	const TINTS := ["c8502a", "6b7885", "86657d", "9a5a4a", "ff8d3f", "ffffff", "8d594a", "6f7d1c", "a77c1f", "b07818", "c8502a", "92703a", "9b6f80"]
	for i in TITLE.length():
		var t := clampf((_result_for - i * 4) / 18.0, 0.0, 1.0)
		var y := lerpf(-40.0, 58.0, 1.0 - (1.0 - t) * (1.0 - t)) + sin(t * PI) * 14.0
		_canvas.draw_string_outline(font, Vector2(92 + i * 22, y) * s, TITLE[i], HORIZONTAL_ALIGNMENT_CENTER, 36 * s, int(36 * s), int(5 * s), Color(TINTS[i]))
		_canvas.draw_string(font, Vector2(92 + i * 22, y) * s, TITLE[i], HORIZONTAL_ALIGNMENT_CENTER, 36 * s, int(36 * s), Color(TINTS[i]))
	var t := _result_for - 90
	if t < 0:
		return
	var glass := PackedVector2Array()
	for q: Vector2 in [Vector2(32, 88), Vector2(32, 100), Vector2(20, 112), Vector2(16, 126), Vector2(16, 206), Vector2(24, 216),
			Vector2(86, 216), Vector2(94, 206), Vector2(94, 126), Vector2(90, 112), Vector2(78, 100), Vector2(78, 88)]:
		glass.append((q + Vector2(100, 0)) * s)
	_canvas.draw_polyline(glass, Color("b4b4b4"), 9.0 * s, true)
	var inside := clampi(t / 10, 0, _counted.x)
	for i in mini(inside + 1, _counted.x):
		# They pile up in rows of five and four.
		var row := (i / 9) * 2 + int(i % 9 >= 5)
		var col := i % 9 - (5 if i % 9 >= 5 else 0)
		var rest := Vector2(121 + col * 15 + (7 if i % 9 >= 5 else 0), 188 - row * 13)
		var fall := clampf((t - i * 10) / 22.0, 0.0, 1.0)
		var at := Vector2(lerpf(143.0, rest.x, fall * fall), lerpf(60.0, rest.y, fall * fall))
		if _faces[_face]:
			_canvas.draw_texture_rect_region(_faces[_face], Rect2(at * s, Vector2(22, 22) * s), Rect2(_face * 24, 0, 24, 24))
	_canvas.draw_string(font, Vector2(224, 140) * s, str(inside), HORIZONTAL_ALIGNMENT_RIGHT, 50 * s, int(34 * s), Color("6d5f45"))
	_canvas.draw_string(font, Vector2(276, 150) * s, "/ %d" % _counted.y, HORIZONTAL_ALIGNMENT_LEFT, 80 * s, int(24 * s), Color("a3a184"))
	if t > _counted.x * 10 + 30:
		for i in _result.size():
			_canvas.draw_string(font, Vector2(238, 176 + i * 18) * s, _result[i], HORIZONTAL_ALIGNMENT_LEFT, 200 * s, int(14 * s), Color("6d5f45"))


## The words in the guide's bubble, which is part of its model and opens late in its first clip.
func _words(s: float) -> void:
	var font := ThemeDB.fallback_font
	var lines := _help.split("\n")
	var seen := clampf((_help_for - HELP_OPEN) / 10.0, 0.0, 1.0)
	for i in lines.size():
		var y := 137.0 + (i - (lines.size() - 1) * 0.5) * 20.0
		_canvas.draw_string(font, Vector2(284, y) * s, lines[i], HORIZONTAL_ALIGNMENT_CENTER, 176 * s, int(13 * s), Color(Color("7d7a68"), seen))


func _number(value: int, at: Vector2, s: float, tint: Color) -> void:
	if _digits == null:
		return
	var text := str(value)
	for i in text.length():
		var region := Rect2(int(text[i]) * 12, 0, 12, 16)
		var spot := at + Vector2(i * 11, 0)
		for shift: Vector2 in [Vector2(-1, 0), Vector2(1, 0), Vector2(0, -1), Vector2(0, 1)]:
			_canvas.draw_texture_rect_region(_digits, Rect2((spot + shift) * s, Vector2(12, 16) * s), region, Color("8a5a1e"))
		_canvas.draw_texture_rect_region(_digits, Rect2(spot * s, Vector2(12, 16) * s), region, tint)
