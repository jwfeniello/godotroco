class_name BlobView
extends Node2D
## Draws one body with its character's original face and hair (docs/SCENERY_SPEC.md section 4).
##
## Set `blob` and `character`, then call step() once per tick after the simulation.
## Put it next to a SceneryView, under the same parent: the canvas order is in SceneryView.Layer.

const CHARACTERS := ["yellow", "red", "pink", "green", "blue", "black"]
const BODY_COLORS := {
	"yellow": Color8(247, 186, 29), "red": Color8(237, 0, 0), "pink": Color8(247, 119, 186),
	"green": Color8(98, 146, 44), "blue": Color8(2, 116, 193), "black": Color8(0, 0, 0)}
const PIECES := 4                ## Straight pieces per control point.
const PARTS := [["C_pe_head", "hair"],
	["C_pe_shirome_l", "eye"], ["C_pe_shirome_r", "eye"], ["C_pe_kurome_l", "pupil"], ["C_pe_kurome_r", "pupil"],
	["C_pe_mabuta_l", "lid"], ["C_pe_mabuta_r", "lid"], ["C_pe_mouse", "mouth"], ["C_pe_nose", "eye"]]
const EXCITED := ["hint", "hakken"]
const NO_BLINK := ["sleeploop", "sigh"]
## The mouth follows the song unless one of these plays.
const NO_SONG := ["call", "eat", "waaa", "kakegoe", "hakken", "talkfine", "talknorm", "sleeploop", "sigh", "hanauta", "kusukusu"]
const FIDGETS := [["kyoro", "kyoro", "kyoro", "talknorm", "talkfine", "sigh"],
	["kyoro", "kyoro", "kyoro", "talknorm", "sleepstart", "kusukusu"],
	["kyoro", "kyoro", "kyoro", "talkfine", "laugh", "hanauta", "kusukusu"]]

static var _files := {}
static var _fans := {}
static var _weights := PackedFloat32Array()

var blob: SoftBlob
var slot := 0                    ## 0 to 29; higher ones are drawn in front.
var gaze := Vector2.INF          ## World point to look at, or INF.
var mirrored := false
var singing := -1                ## Song level 0 to 15 while this body has a part, else -1.
var hums := true                 ## Without a real song, open and close the mouth as if singing (ASSUMPTION).
var mood := 0
var sways := true                ## Let a clip move the top of the body. Off if the simulation does it with sway().
var character := "yellow":
	set(value):
		character = value
		_file = face_file(value)
		_find_parts()
var clip := "oh"

var _file: SceneryFile
## Pictures, hair first: [surface, node, kind, canvas item, image drawn on it or -1].
var _parts := []
var _top := 1                    ## The face's first node: its place is the body's sway.
var _clip_index := 5
var _clip_tick := 0
var _held := 0                   ## Ticks left of a timed clip.
var _then := "stay"
var _look := Vector2.ZERO
var _blink := -1
var _blink_length := 15
var _next_blink := 0
var _last_mode := -1
var _note := 0                   ## Level and ticks left of the made-up song.
var _note_ticks := 0
var _hair_item: RID
var _body_item: RID


static func face_file(name_: String) -> SceneryFile:
	if not _files.has(name_):
		_files[name_] = SceneryFile.read("characters/%s.chr" % name_)
	return _files[name_]


func _init() -> void:
	_hair_item = _item(get_canvas_item())
	_body_item = _item(get_canvas_item())
	RenderingServer.canvas_item_set_z_index(_hair_item, SceneryView.Layer.HAIR)
	_next_blink = randi_range(0, 239)


func _item(parent: RID) -> RID:
	var item := RenderingServer.canvas_item_create()
	RenderingServer.canvas_item_set_parent(item, parent)
	RenderingServer.canvas_item_set_default_texture_filter(item, RenderingServer.CANVAS_ITEM_TEXTURE_FILTER_LINEAR_WITH_MIPMAPS)
	return item


func _notification(what: int) -> void:
	if what == NOTIFICATION_PREDELETE:
		for part: Array in _parts:
			RenderingServer.free_rid(part[3])
		RenderingServer.free_rid(_hair_item)
		RenderingServer.free_rid(_body_item)


func _ready() -> void:
	if _file == null:
		character = character


func _find_parts() -> void:
	for part: Array in _parts:
		RenderingServer.free_rid(part[3])
	_parts.clear()
	if _file == null:
		return
	var b: Dictionary = _file.data.bundles[0]
	_top = b.names.find("P_pe_all")
	for part: Array in PARTS:
		for draw: Array in b.draws:
			if b.names[draw[0]] == part[0]:
				var item := _item(_hair_item if part[1] == "hair" else _body_item)
				RenderingServer.canvas_item_set_draw_index(item, _parts.size())
				_parts.append([draw[1], draw[0], part[1], item, -1])


## Plays a clip for some ticks, then `after`. With 0 ticks it loops until something else is chosen.
func play(name_: String, ticks := 0, after := "stay") -> void:
	if clip != name_:
		_clip_tick = 0
	clip = name_
	_clip_index = _file.clip_index(0, name_) if _file else 0
	_held = ticks
	_then = after
	if blob and blob.get("mode") != null:
		_last_mode = blob.get("mode")     # It lasts until the body starts doing something else.


## Advances the face by one tick and redraws the body.
func step() -> void:
	if blob == null:
		return
	if blob is ReferenceBlob:        # The simulation chooses the clip, and has already moved the ring by it.
		if clip != blob.clip:
			clip = blob.clip
			_clip_index = _file.clip_index(0, clip) if _file else 0
		_clip_tick = int(blob.clip_tick) - 1
		mirrored = blob.mirrored
		sways = false
	elif clip != "waaa" and blob.get("windup") != null and blob.get("windup") >= 0:
		play("waaa", 30)
	elif _held > 0:
		_held -= 1
		if _held == 0:
			play(_then)
	else:
		_follow_mode()
	_clip_tick += 1
	_note_ticks -= 1
	if _note_ticks <= 0:
		_note = 0 if _note > 0 else randi_range(5, 15)
		_note_ticks = randi_range(6, 30)
	_next_blink -= 1
	if _next_blink <= 0:
		_next_blink = randi_range(120, 239)
		_blink = 0
		_blink_length = [15, 30][randi() % 2]
	elif _blink >= 0:
		_blink += 1
		if _blink >= _blink_length:
			_blink = -1
	redraw()


## Picks the clip for what the body is doing (section 4.5).
func _follow_mode() -> void:
	var mode: int = blob.get("mode") if blob.get("mode") != null else 0
	if mode == _last_mode:
		return
	_last_mode = mode
	match mode:
		ReferenceBlob.Mode.GATHER: play("call")
		ReferenceBlob.Mode.STAND: play("stay")
		ReferenceBlob.Mode.WANDER: play("right")
		ReferenceBlob.Mode.FIDGET:
			var pick: String = FIDGETS[0 if mood <= 30 else (1 if mood <= 89 else 2)].pick_random()
			if pick == "sleepstart":
				play(pick, 120, "sleeploop")
			else:
				play(pick)
		_: play("oh")


func redraw() -> void:
	var ring := blob.pos
	var windup = blob.get("windup")
	if windup != null and windup > 0 and windup % 2 == 0:
		ring = blob.prev     # On every second wind-up step the game shows the previous positions (measured).
	var up := (ring[0] - blob.centroid).normalized()
	var frame := Transform2D(up.angle() + PI / 2.0, Vector2(-1.0 if mirrored else 1.0, 1.0), 0.0, ring[0])
	var length := _file.clip_ticks(0, _clip_index) if _file else 0
	var at := _clip_tick % length if length > 0 else 0
	var pose: Array[Transform2D] = _file.pose(0, _clip_index, at) if _file else []
	var lean := frame.basis_xform(pose[_top].origin) if sways and _file else Vector2.ZERO
	if lean != Vector2.ZERO:
		ring = swayed(ring, lean)
		frame.origin = ring[0]
	var outline := spline(control_points(ring, blob.centroid))
	var tint: Color = BODY_COLORS.get(character, Color.WHITE)
	RenderingServer.canvas_item_set_z_index(_body_item, SceneryView.Layer.BODY + slot)
	RenderingServer.canvas_item_clear(_body_item)
	var fan := outline.duplicate()
	fan.append(blob.centroid)
	RenderingServer.canvas_item_add_triangle_array(_body_item, _fan_triangles(outline.size()), fan, PackedColorArray([tint]))
	if _file == null:
		return
	var look := Vector2.ZERO
	if gaze != Vector2.INF:
		look = (frame.affine_inverse().basis_xform(gaze - ring[0])).limit_length(1.0)
	_look += (look - _look) * 0.25
	# The clip's texture tracks swap the eyelid and mouth pictures.
	var images := {}
	for track: Array in _file.data.bundles[0].clips[_clip_index][3]:
		if track[0] == 0:
			images[track[1]] = track[2][4][SceneryFile.step_index(track[2], at / 60.0)]
	var named: Dictionary = _file.data.images
	for part: Array in _parts:
		var m: int = _file.data.surfaces[part[0]][0]
		var image: int = images.get(m, _file.data.materials[m][1])
		var move := _look
		var here: Transform2D = pose[part[1]]
		var tint_of := Color.WHITE
		match part[2]:
			"hair":
				move = Vector2.ZERO
				tint_of = tint
				image = named["__head0%d" % ((2 if clip in EXCITED else 0) + (0 if blob.units == 1 else 1))]
			"pupil": move = _look * 1.4
			"mouth":
				move = Vector2(0, look.y)
				var level := singing if singing >= 0 else (_note if hums else -1)
				if level >= 0 and not clip in NO_SONG:
					image = named["__mouth_close" if level == 0 else "__mouth_open"]
					if level > 0:
						here = here * Transform2D(0.0, Vector2(1, (level + 1) / 16.0), 0.0, Vector2.ZERO)
			"lid":
				tint_of = tint
				if _blink >= 0 and not clip in NO_BLINK:
					image = named["__mabuta0%d" % mini(4, int(5.0 * absf(sin(PI * _blink / 15.0))))]
		_draw_part(part, frame * Transform2D(0.0, move - pose[_top].origin) * here, tint_of, image, outline)


## How far the current clip moves ring point 0, in world units.
func sway() -> Vector2:
	if _file == null or blob == null:
		return Vector2.ZERO
	var length := _file.clip_ticks(0, _clip_index)
	var turn := (blob.pos[0] - blob.centroid).angle() + PI / 2.0
	return _file.pose(0, _clip_index, _clip_tick % length if length > 0 else 0)[_top].origin.rotated(turn)


## The ring with point 0 moved by `by`, and its neighbours less and less.
static func swayed(ring: PackedVector2Array, by: Vector2) -> PackedVector2Array:
	var out := ring.duplicate()     # Packed arrays are shared, and this one is the simulation's.
	var n := ring.size()
	for k in n:
		out[k] += by * maxf(0.0, 1.0 - 3.2 * mini(k, n - k) / n)
	return out


## Draws one picture. All but the hair are cut off at the body's outline.
func _draw_part(part: Array, to_world: Transform2D, tint: Color, image: int, outline: PackedVector2Array) -> void:
	var item: RID = part[3]
	var s: Array = _file.data.surfaces[part[0]]
	if absf(to_world.determinant()) < 0.0001:
		RenderingServer.canvas_item_clear(item)
		part[4] = -1
		return
	var points: PackedVector2Array = to_world * (s[1] as PackedVector2Array)
	var whole := true
	if part[2] != "hair":
		for q in points:
			whole = whole and Geometry2D.is_point_in_polygon(q, outline)
	if whole:
		RenderingServer.canvas_item_set_transform(item, to_world)
		if part[4] != image:
			RenderingServer.canvas_item_clear(item)
			RenderingServer.canvas_item_add_mesh(item, _file.mesh(part[0]), Transform2D.IDENTITY, tint, _file.texture_rid(image))
			part[4] = image
		return
	RenderingServer.canvas_item_clear(item)
	RenderingServer.canvas_item_set_transform(item, Transform2D.IDENTITY)
	part[4] = -1
	# Each picture is one rectangle, stored as a strip of four corners.
	var uv: PackedVector2Array = s[2]
	var from := Transform2D(points[1] - points[0], points[2] - points[0], points[0]).affine_inverse()
	for piece in Geometry2D.intersect_polygons(PackedVector2Array([points[0], points[1], points[3], points[2]]), outline):
		var tris := Geometry2D.triangulate_polygon(piece)
		if tris.is_empty():
			continue
		var uvs := PackedVector2Array()
		for q in piece:
			var k := from * q
			uvs.append(uv[0] + (uv[1] - uv[0]) * k.x + (uv[2] - uv[0]) * k.y)
		RenderingServer.canvas_item_add_triangle_array(item, tris, piece, PackedColorArray([tint]), uvs,
				PackedInt32Array(), PackedFloat32Array(), _file.texture_rid(image))


## The smallest bodies get a point between each pair, halfway in angle and in radius.
static func control_points(ring: PackedVector2Array, center: Vector2) -> PackedVector2Array:
	if ring.size() > 8:
		return ring
	var out := PackedVector2Array()
	for i in ring.size():
		var a := ring[i] - center
		var b := ring[(i + 1) % ring.size()] - center
		out.append(ring[i])
		out.append(center + Vector2.from_angle(lerp_angle(a.angle(), b.angle(), 0.5)) * (a.length() + b.length()) * 0.5)
	return out


## Closed uniform cubic B-spline through the control points' neighbourhood.
static func spline(p: PackedVector2Array) -> PackedVector2Array:
	if _weights.is_empty():
		for k in PIECES:
			var t := float(k) / PIECES
			_weights.append_array([(1.0 - t) ** 3 / 6.0, (3.0 * t ** 3 - 6.0 * t * t + 4.0) / 6.0,
				(-3.0 * t ** 3 + 3.0 * t * t + 3.0 * t + 1.0) / 6.0, t ** 3 / 6.0])
	var out := PackedVector2Array()
	var n := p.size()
	out.resize(n * PIECES)
	for k in PIECES:
		var w0 := _weights[k * 4]
		var w1 := _weights[k * 4 + 1]
		var w2 := _weights[k * 4 + 2]
		var w3 := _weights[k * 4 + 3]
		var a := p[n - 1]
		var b := p[0]
		var c := p[1]
		var at := k
		for i in n:
			var d := p[(i + 2) % n]
			out[at] = a * w0 + b * w1 + c * w2 + d * w3
			at += PIECES
			a = b
			b = c
			c = d
	return out


## Triangles from each edge of an outline to a centre stored after it.
static func _fan_triangles(count: int) -> PackedInt32Array:
	if not _fans.has(count):
		var tris := PackedInt32Array()
		for i in count:
			tris.append_array([count, i, (i + 1) % count])
		_fans[count] = tris
	return _fans[count]
