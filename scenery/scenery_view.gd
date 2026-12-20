class_name SceneryView
extends Node2D
## Draws one level's original scenery (docs/SCENERY_SPEC.md sections 1 to 3).
##
## open("150765568"), then call advance() once per tick, or leave `playing` on.
## Objects are named by id: the node's byte offset, or "<reference id>/<node id>" inside a template.
## Give an object a world transform with set_override(), or a soft one its points with set_points();
## anything without one animates itself.
## Canvas order: scenery behind the bodies, hair, bodies, scenery in front (see Layer).

enum Layer { BACK = -2, HAIR = -1, BODY = 0, FRONT = 40 }

const BODY_Z := 0.03
const MARGIN := 40.0             ## Objects this far outside the view are kept up to date.
## The sky goes black while a body splits. Both lengths were measured on screenshots.
const DARKEN_TICKS := 7.0
const LIGHTEN_TICKS := 30.0
const DARK_HOLD := 3             ## Ticks of black after the split.
const BOLT_TICK := 17            ## Lightning strikes this long after the start and fades (from three pictures).
const BOLT_REGION := Rect2(0, 0, 74, 256)
## Drifting petals and leaves: their motion was fitted to screenshots of stage 1-1.
const FALL_AREA := Vector2(480, 340)
const LIVE_SHADER := """shader_type canvas_item;
uniform sampler2D image : filter_linear_mipmap, repeat_enable;
uniform vec2 shift;
uniform vec4 tint = vec4(1.0);
varying vec4 vertex_tint;
void vertex() { vertex_tint = COLOR; }
void fragment() { COLOR = texture(image, UV + shift) * vertex_tint * tint; }
"""

signal opened

@export var playing := true      ## Advance by itself, once per physics frame.

var file: SceneryFile
var block := ""
var tick := 0                    ## The stage clock: 60 per second.
var bounds := Rect2()
var nodes: Array = []            ## As exported; see tools/import_scenery.py.
var clear_color := Color.WHITE:
	set(value):
		clear_color = value
		_draw_clear()
var dark := false                ## Set while a body winds up to split.

var _index := {}                 ## Object id -> index in `nodes`.
var _kids := {}
var _world: Array[Transform2D] = []
var _stamp := PackedInt32Array()
var _moves := PackedByteArray()  ## 1 if the node or one above it moves or is overridden.
var _rest := {}                  ## Node index -> stored world transform, for soft objects.
var _overrides := {}
var _items := {}                 ## Node index -> Array of [canvas item, kind, extra...]
var _clock := {}                 ## Node index -> [ticks run so far, running, direction]
var _near := PackedInt32Array()  ## Nodes near the view that need updating.
var _near_area := Rect2()
var _surfaces := {}              ## Water index -> simulated surface line.
var _fades := {}                 ## Cover index -> [level, change per tick]
var _live := {}                  ## Material index -> shader material.
var _rids: Array[RID] = []
var _clear: RID
var _back: RID
var _front: RID
var _shaders: Array[RID] = []
var _coin_art: CoinArt
var _taken := {}                 ## Coin index -> tick when it was taken.
var _darkness := 0.0
var _dark_hold := 0
var _dark_ticks := 0
var _bolt: ImageTexture


static func is_available(level: String) -> bool:
	return SceneryFile.exists(level + ".lvl")


func _notification(what: int) -> void:
	if what == NOTIFICATION_PREDELETE:
		close()


func close() -> void:
	for rid in _rids:
		RenderingServer.free_rid(rid)
	_rids.clear()
	for holder: Dictionary in [_index, _kids, _rest, _overrides, _items, _clock, _fades, _live, _taken, _surfaces]:
		holder.clear()
	_world.clear(); _stamp.clear(); _moves.clear(); _near.clear(); _shaders.clear()
	nodes = []
	file = null
	_near_area = Rect2()
	_clear = RID()
	_darkness = 0.0
	_dark_hold = 0
	tick = 0


## Builds the level. Returns false if it was not imported.
func open(level: String) -> bool:
	close()
	file = SceneryFile.read(level + ".lvl")
	if file == null:
		return false
	block = level
	nodes = file.data.nodes
	var box: PackedFloat32Array = file.data.bounds
	bounds = Rect2(box[0], box[1], box[2], box[3])
	_back = _item(get_canvas_item())
	_front = _item(get_canvas_item())
	RenderingServer.canvas_item_set_z_index(_back, Layer.BACK)
	RenderingServer.canvas_item_set_z_index(_front, Layer.FRONT)
	_clear = _item(_back)
	RenderingServer.canvas_item_set_draw_index(_clear, -1)
	if _bolt == null:
		var path := ProjectSettings.globalize_path(SceneryFile.ROOT + "art/lightning.png")
		if FileAccess.file_exists(path):
			_bolt = ImageTexture.create_from_image(Image.load_from_file(path))
	clear_color = file.data.clear
	_prepare_nodes()
	_make_live_materials()
	_build()
	_refresh_near(true)
	_update_all()
	opened.emit()
	return true


func _item(parent: RID) -> RID:
	var item := RenderingServer.canvas_item_create()
	RenderingServer.canvas_item_set_parent(item, parent)
	RenderingServer.canvas_item_set_default_texture_filter(item, RenderingServer.CANVAS_ITEM_TEXTURE_FILTER_LINEAR_WITH_MIPMAPS)
	RenderingServer.canvas_item_set_default_texture_repeat(item, RenderingServer.CANVAS_ITEM_TEXTURE_REPEAT_ENABLED)
	_rids.append(item)
	return item


func _draw_clear() -> void:
	if not _clear.is_valid():
		return
	RenderingServer.canvas_item_clear(_clear)
	RenderingServer.canvas_item_add_rect(_clear, Rect2(-50000, -50000, 100000, 100000),
			clear_color * Color(1.0 - _darkness, 1.0 - _darkness, 1.0 - _darkness))
	var strength := clampf((BOLT_TICK + 11 - _dark_ticks) / 9.0, 0.0, 1.0)
	if _dark_ticks < BOLT_TICK or strength == 0.0 or _bolt == null:
		return
	# As tall as the screen and upright on it, whatever the camera does.
	var size := get_viewport_rect().size
	var width := size.y * BOLT_REGION.size.x / BOLT_REGION.size.y
	RenderingServer.canvas_item_add_set_transform(_clear, get_global_transform_with_canvas().affine_inverse())
	RenderingServer.canvas_item_add_texture_rect_region(_clear, Rect2((size.x - width) * 0.5, 0, width, size.y),
			_bolt.get_rid(), BOLT_REGION, Color(1, 1, 1, strength))


## Fades the sky to black and back around a split.
func _update_sky() -> void:
	_dark_hold = DARK_HOLD if dark else _dark_hold - 1
	_dark_ticks = _dark_ticks + 1 if dark else 0
	var level := clampf(_darkness + (1.0 / DARKEN_TICKS if _dark_hold >= 0 else -1.0 / LIGHTEN_TICKS), 0.0, 1.0)
	if _dark_ticks == 1:
		level = _darkness     # It starts one tick late.
	if level != _darkness or _dark_ticks >= BOLT_TICK:
		_darkness = level
		_draw_clear()


func _prepare_nodes() -> void:
	var count := nodes.size()
	_world.resize(count)
	_stamp.resize(count)
	_stamp.fill(-1)
	_moves.resize(count)
	for i in count:
		var node: Dictionary = nodes[i]
		_index[node.id] = i
		if node.parent >= 0:
			if not _kids.has(node.parent):
				_kids[node.parent] = PackedInt32Array()
			_kids[node.parent].append(i)
		if node.has("tracks"):
			_clock[i] = [0, node.runs, 1]
		_moves[i] = int(node.has("tracks") or (node.parent >= 0 and _moves[node.parent] == 1))
		_world_of(i)


# --- Building the draw list --------------------------------------------------------------------

## Materials with texture or colour animation get a shader; everything else is a plain draw.
func _make_live_materials() -> void:
	for repeats: bool in [true, false]:
		var shader := RenderingServer.shader_create()
		RenderingServer.shader_set_code(shader, LIVE_SHADER if repeats else LIVE_SHADER.replace("repeat_enable", "repeat_disable"))
		_shaders.append(shader)
		_rids.append(shader)
	var used := {}
	for track: Array in file.data.tracks:
		used[track[1]] = true
	for b: Dictionary in file.data.bundles:
		for clip: Array in b.clips:
			for track: Array in clip[3]:
				used[track[1]] = true
	for m: int in used:
		var source: Array = file.data.materials[m]
		var rid := RenderingServer.material_create()
		RenderingServer.material_set_shader(rid, _shaders[0 if source[2] else 1])
		RenderingServer.material_set_param(rid, "image", file.texture_rid(source[1]))
		RenderingServer.material_set_param(rid, "shift", source[3])
		_live[m] = rid
		_rids.append(rid)


## Adds every drawing in z order. Neighbouring pieces of one tile share a canvas item.
func _build() -> void:
	var entries := []      # [z, order, node index or -1, surface or tile number, surface number]
	var order := 0
	for t in file.data.tiles.size():
		for piece: Array in file.data.tiles[t]:
			entries.append([piece[1], order, -1, t, piece[0]])
			order += 1
	for i in nodes.size():
		var node: Dictionary = nodes[i]
		if node.has("mesh"):
			for piece: Array in node.mesh:
				entries.append([node.z + piece[1], order, i, 0, piece[0]])
				order += 1
		elif node.has("bundles") or node.has("soft") or node.has("materials") or node.has("meshes") or CoinArt.is_coin(node.type):
			entries.append([node.z, order, i, 0, -1])
			order += 1
	entries.sort_custom(func(a: Array, b: Array) -> bool:
		return a[0] < b[0] or (a[0] == b[0] and a[1] < b[1]))
	var open_tiles := {}
	var last_node := -1
	var last_item := []
	var place := 0
	for e: Array in entries:
		var layer := _back if e[0] < BODY_Z else _front
		var node: int = e[2]
		var surface: int = e[4]
		var key := [layer, _material_key(surface)] if surface >= 0 else []
		var slot := []
		if node < 0:
			slot = open_tiles.get(e[3], [])
		else:
			open_tiles.clear()
			if node == last_node:
				slot = last_item
		if surface < 0 or slot.is_empty() or slot[1] != key:
			var item := _item(layer)
			RenderingServer.canvas_item_set_draw_index(item, place)
			place += 1
			slot = [item, key]
			if surface >= 0:
				_use_material(item, surface)
			if node >= 0:
				_add_object(node, item, surface >= 0)
		if surface >= 0:
			_add_surface(slot[0], surface)
		if node < 0:
			open_tiles[e[3]] = slot
		last_node = node
		last_item = slot


## Pieces with the same key can be drawn by one canvas item.
func _material_key(surface: int) -> Variant:
	var m: int = file.data.surfaces[surface][0]
	return m if _live.has(m) else file.data.materials[m][2]


func _use_material(item: RID, surface: int) -> void:
	var m: int = file.data.surfaces[surface][0]
	if _live.has(m):
		RenderingServer.canvas_item_set_material(item, _live[m])
	if not file.data.materials[m][2]:
		RenderingServer.canvas_item_set_default_texture_repeat(item, RenderingServer.CANVAS_ITEM_TEXTURE_REPEAT_DISABLED)


func _add_surface(item: RID, surface: int, at := Transform2D.IDENTITY) -> void:
	var m: int = file.data.surfaces[surface][0]
	RenderingServer.canvas_item_add_mesh(item, file.mesh(surface), at, file.surface_tint(surface),
			file.texture_rid(file.data.materials[m][1]))


func _add_object(i: int, item: RID, is_mesh: bool) -> void:
	var node: Dictionary = nodes[i]
	var entry := [item, "mesh"]
	if not is_mesh:
		if node.has("bundles"):
			entry = _add_bundles(node, item)
		elif node.has("soft"):
			entry = [item, "soft"]
		elif node.has("materials"):
			entry = [item, "water" if node.type == "water" else "ribbon"]
		elif node.has("meshes"):
			entry = [item, "fall", randi()]
		else:
			if _coin_art == null:
				_coin_art = CoinArt.new()
			entry = [item, "coin", randf() * TAU]
			node.shown = not node.type.begins_with("k") and not node.type.begins_with("m")     # These wait for a signal.
	if not _items.has(i):
		_items[i] = []
	_items[i].append(entry)
	if not node.shown or node.get("hidden", false):
		RenderingServer.canvas_item_set_visible(item, false)
	if node.has("hidden"):
		_fades[i] = [0.0 if node.hidden else 1.0, 0.0]
	_place(i, entry, _world[i])
	if entry[1] == "soft" or entry[1] == "ribbon":
		_shape(i, entry, PackedVector2Array())


## An object made of nested bundles: [item, "bundle", parts], each part
## [bundle, clip, start tick, parent item, [[item, node], ...]].
func _add_bundles(node: Dictionary, item: RID) -> Array:
	var parts := []
	for source: Array in node.bundles:
		var clip := file.clip_index(source[0], source[1])
		var holder := _item(item)
		RenderingServer.canvas_item_set_draw_index(holder, parts.size())
		parts.append([source[0], clip, 0, holder, _add_draws(source[0], holder)])
	var entry := [item, "bundle", parts]
	if node.has("state"):
		_add_fruit(node, parts)
		_show_plant(parts, node.state)
	return entry


func _add_draws(bundle: int, holder: RID, shift := Transform2D.IDENTITY) -> Array:
	var out := []
	var last := []
	for draw: Array in file.data.bundles[bundle].draws:
		var key := [draw[0], _material_key(draw[1])]
		if last != key:
			var item := _item(holder)
			RenderingServer.canvas_item_set_draw_index(item, out.size())
			_use_material(item, draw[1])
			out.append([item, draw[0]])
			last = key
		_add_surface(out[-1][0], draw[1], shift)
	return out


# --- Fruit plants: parts are [sprout, tree, fruit]. The tree's "child_spot" nodes hold the fruit. ---

func _add_fruit(node: Dictionary, parts: Array) -> void:
	if parts.size() < 3:
		return
	var tree: Array = parts[1]
	var rest := SceneryFile.bundle_pose(file.data.bundles[parts[2][0]], -1, 0.0)
	var fruit := []
	for spot: int in file.data.bundles[tree[0]].spots:
		var item := _item(tree[3])
		RenderingServer.canvas_item_set_draw_index(item, tree[4].size())
		for draw: Array in file.data.bundles[parts[2][0]].draws:
			_use_material(item, draw[1])
			_add_surface(item, draw[1], rest[draw[0]])
		tree[4].append([item, spot])
		fruit.append(item)
	RenderingServer.canvas_item_set_visible(parts[2][3], false)
	node.fruit = fruit


func _show_plant(parts: Array, state: int) -> void:
	RenderingServer.canvas_item_set_visible(parts[0][3], state == 1)
	RenderingServer.canvas_item_set_visible(parts[1][3], state == 2)


# --- Every tick --------------------------------------------------------------------------------

func _physics_process(_delta: float) -> void:
	if playing:
		advance()


## Moves the stage clock on by one tick and updates what is near the view.
func advance() -> void:
	if file == null:
		return
	tick += 1
	for i: int in _clock:
		var clock: Array = _clock[i]
		if clock[1]:
			clock[0] += clock[2]
	for i: int in _fades:
		var fade: Array = _fades[i]
		if fade[1] != 0.0:
			fade[0] = clampf(fade[0] + fade[1], 0.0, 1.0)
			if fade[0] == 0.0 or fade[0] == 1.0:
				fade[1] = 0.0
			for entry: Array in _items.get(i, []):
				RenderingServer.canvas_item_set_visible(entry[0], fade[0] > 0.0)
				RenderingServer.canvas_item_set_modulate(entry[0], Color(1, 1, 1, fade[0]))
	_update_sky()
	_refresh_near(false)
	_update_all()


## Jumps to another time on the stage clock, as if nothing had been switched on or off.
func set_clock(at: int) -> void:
	for i: int in _clock:
		if _clock[i][1]:
			_clock[i][0] = at
	tick = at
	_stamp.fill(-1)
	_refresh_near(true)
	_update_all()


## The part of the world that the current view shows.
func visible_area() -> Rect2:
	var view := get_viewport()
	if view == null:
		return bounds
	return (get_global_transform_with_canvas().affine_inverse()) * Rect2(Vector2.ZERO, view.get_visible_rect().size)


func _refresh_near(force: bool) -> void:
	var view := visible_area()
	if not force and _near_area.encloses(view):
		return
	_near_area = view.grow(MARGIN)
	_near.clear()
	for i: int in _items:
		if _needs_updates(i):
			var r = nodes[i].get("reach")
			if r == null or _overrides_above(i) or _near_area.intersects(Rect2(r[0], r[1], r[2], r[3])):
				_near.append(i)


func _needs_updates(i: int) -> bool:
	var node: Dictionary = nodes[i]
	return _moves[i] == 1 or node.has("bundles") or node.has("meshes") or node.type == "water" or CoinArt.is_coin(node.type)


func _overrides_above(i: int) -> bool:
	if _overrides.is_empty():
		return false
	while i >= 0:
		if _overrides.has(i):
			return true
		i = nodes[i].parent
	return false


func _update_all() -> void:
	_animate_materials(file.data.tracks, tick / 60.0)
	for i in _near:
		var world := _world_of(i) if _moves[i] else _world[i]
		for entry: Array in _items[i]:
			if _moves[i]:
				_place(i, entry, world)
			match entry[1]:
				"bundle": _update_bundle(entry)
				"coin": _coin_art.draw(entry[0], nodes[i].type, tick, entry[2], world, tick - _taken[i] if _taken.has(i) else -1)
				"fall": _draw_falling(entry, nodes[i])
				"water": Ribbon.draw_water(file, nodes[i], entry[0], world, tick, _surfaces.get(i, PackedVector2Array()))


func _place(i: int, entry: Array, world: Transform2D) -> void:
	if entry[1] == "mesh" or entry[1] == "bundle":
		RenderingServer.canvas_item_set_transform(entry[0], world)
	elif (entry[1] == "soft" or entry[1] == "ribbon") and _rest.has(i):
		RenderingServer.canvas_item_set_transform(entry[0], world * _rest[i].affine_inverse())


func _update_bundle(entry: Array) -> void:
	for part: Array in entry[2]:
		var clip: int = part[1]
		var length := file.clip_ticks(part[0], clip)
		var at: int = tick - part[2]
		if length > 0:
			if part.size() > 5 and at >= length:     # A clip that plays once, then another.
				part[1] = part[5]
				part[2] = tick
				part.resize(5)
				clip = part[1]
				at = 0
				length = file.clip_ticks(part[0], clip)
			at = at % length if length > 0 else 0
		else:
			at = 0
		var pose := file.pose(part[0], clip, at)
		if entry.size() > 3:
			pose = _turned(part[0], pose, entry[3][0], entry[3][1])
		for draw: Array in part[4]:
			RenderingServer.canvas_item_set_transform(draw[0], pose[draw[1]])
		if clip >= 0:
			var tracks: Array = file.data.bundles[part[0]].clips[clip][3]
			if not tracks.is_empty():
				_animate_materials(tracks, at / 60.0)


func _turned(bundle: int, pose: Array[Transform2D], part_name: String, turn: float) -> Array[Transform2D]:
	var b: Dictionary = file.data.bundles[bundle]
	var out := pose.duplicate()
	var first := Array(b.names).find(part_name)
	var pivot := pose[first].origin
	var by := Transform2D(0.0, pivot) * Transform2D(turn, Vector2.ZERO) * Transform2D(0.0, -pivot)
	var carried := {first: true}
	for i in pose.size():
		if carried.has(i) or carried.has(b.parents[i]):
			carried[i] = true
			out[i] = by * pose[i]
	return out


## Petals drift, sway and turn inside an area around the view; leaving one side they return on the other.
func _draw_falling(entry: Array, node: Dictionary) -> void:
	var meshes: Array = node.meshes
	if meshes.is_empty():
		return
	RenderingServer.canvas_item_clear(entry[0])
	var corner := visible_area().get_center() - FALL_AREA * 0.5
	# Culling ignores the transforms of the meshes inside an item.
	RenderingServer.canvas_item_set_custom_rect(entry[0], true, Rect2(corner, FALL_AREA).grow(10.0))
	for i: int in node.count:
		# Four numbers from 0 to 1 that stay the same for this petal.
		var h := hash(entry[2] + i)
		var r := Vector4((h & 255) / 255.0, (h >> 8 & 255) / 255.0, (h >> 16 & 255) / 255.0, (h >> 24 & 255) / 255.0)
		var at := Vector2(r.x * FALL_AREA.x, r.y * FALL_AREA.y) + tick * Vector2(lerpf(0.2, 0.4, r.z), lerpf(0.1, 0.27, r.w))
		at.x += 2.0 * sin(tick * 0.08 + r.z * TAU)
		at = corner + (at - corner).posmodv(FALL_AREA)
		var turn := Transform2D(r.w * TAU + tick * lerpf(0.035, 0.054, r.z), at)
		for piece: Array in meshes[0]:
			_add_surface(entry[0], piece[0], turn)


func _animate_materials(tracks: Array, seconds: float) -> void:
	for track: Array in tracks:
		var curve: Array = track[2]
		var rid: RID = _live[track[1]]
		match track[0]:
			0: RenderingServer.material_set_param(rid, "image", file.texture_rid(curve[4][SceneryFile.step_index(curve, seconds)]))
			1, 2:
				var shift: Vector2 = file.data.materials[track[1]][3]
				shift[track[0] - 1] = SceneryFile.number(curve, seconds)
				file.data.materials[track[1]][3] = shift
				RenderingServer.material_set_param(rid, "shift", shift)
			3:
				var base: Color = file.data.materials[track[1]][0]
				var c := SceneryFile.color(curve, seconds)
				# The stored colour is already in the draw call, so pass the ratio.
				RenderingServer.material_set_param(rid, "tint", Color(_ratio(c.r, base.r), _ratio(c.g, base.g), _ratio(c.b, base.b), _ratio(c.a, base.a)))


static func _ratio(a: float, b: float) -> float:
	return a / b if b > 0.0 else a


## World transform at the current tick.
func _world_of(i: int) -> Transform2D:
	if _stamp[i] == tick and tick > 0:
		return _world[i]
	_stamp[i] = tick
	var node: Dictionary = nodes[i]
	if _overrides.has(i):
		_world[i] = _overrides[i]
		return _world[i]
	var pos: Vector2 = node.pos
	var rot: float = node.rot
	var size: Vector2 = node.scale
	if _clock.has(i):
		var seconds: float = _seconds(i)
		for track: Array in node.tracks:
			match track[0]:
				0: pos = SceneryFile.vector(track[1], seconds)
				1: rot = SceneryFile.angle(track[1], seconds)
				2: size = SceneryFile.vector(track[1], seconds)
				3:
					var on: bool = track[1][4][SceneryFile.step_index(track[1], seconds)] == 1
					for entry: Array in _items.get(i, []):
						RenderingServer.canvas_item_set_visible(entry[0], on)
	var here := Transform2D(rot, size, 0.0, pos)
	_world[i] = _world_of(node.parent) * here if node.parent >= 0 else here
	return _world[i]


func _seconds(i: int) -> float:
	return maxf(0.0, _clock[i][0] / 60.0 - nodes[i].get("wait", 0.0) / 30.0)


# --- Shapes built in code: soft scenery and ribbons --------------------------------------------

func _shape(i: int, entry: Array, world_points: PackedVector2Array) -> void:
	var node: Dictionary = nodes[i]
	var item: RID = entry[0]
	RenderingServer.canvas_item_clear(item)
	RenderingServer.canvas_item_set_transform(item, Transform2D.IDENTITY)
	if world_points.is_empty():
		_rest[i] = _world[i]
	else:
		_rest.erase(i)
	if entry[1] == "soft":
		for piece: Array in node.soft[0]:
			var s: Array = file.data.surfaces[piece[0]]
			var points: PackedVector2Array = _world[i] * (s[1] as PackedVector2Array)
			if not world_points.is_empty():
				var links: PackedInt32Array = s[5]
				for k in links.size():
					if links[k] >= 0:
						points[k] = world_points[links[k]]
			var colors: PackedColorArray = s[4] if s[4] != null else PackedColorArray([file.data.materials[s[0]][0]])
			RenderingServer.canvas_item_add_triangle_array(item, s[3], points, colors, s[2],
					PackedInt32Array(), PackedFloat32Array(), file.texture_rid(file.data.materials[s[0]][1]))
	else:
		Ribbon.draw(file, node, item, _world[i], world_points)


# --- For the game ------------------------------------------------------------------------------

## Index in `nodes` for an object id (a String, or the plain number of a top-level object), or -1.
func find(id: Variant) -> int:
	return _index.get(id if id is String else str(int(id)), -1)


## World transform of an object as drawn now.
func world_of(id: Variant) -> Transform2D:
	var i := find(id)
	return _world_of(i) if i >= 0 else Transform2D.IDENTITY


## Puts an object (and everything below it) at a world transform until clear_override().
func set_override(id: Variant, world: Transform2D) -> void:
	var i := find(id)
	if i < 0:
		return
	var is_new := not _overrides.has(i)
	_overrides[i] = world
	if is_new:
		_mark(i)
		_near_area = Rect2()


func clear_override(id: Variant) -> void:
	var i := find(id)
	if _overrides.erase(i):
		_mark(i)
		_near_area = Rect2()


func _mark(i: int) -> void:
	_moves[i] = 1     # Stays on, so that a cleared object returns to its place.
	for kid in _kids.get(i, PackedInt32Array()):
		_mark(kid)


## World positions of a soft object's collision vertices, or of the points of a hana, hanage,
## trampoline, oneway or rope in the order of OBJECTS_SPEC section 4. Empty returns it to rest.
func set_points(id: Variant, world_points: PackedVector2Array) -> void:
	var i := find(id)
	if i >= 0 and nodes[i].type == "water":
		_surfaces[i] = world_points      ## The surface line, left to right.
	elif i >= 0:
		for entry: Array in _items.get(i, []):
			if entry[1] == "soft" or entry[1] == "ribbon":
				_shape(i, entry, world_points)


func hide_part(id: Variant, part_name: String, on := false) -> void:
	for entry: Array in _items.get(find(id), []):
		if entry[1] == "bundle":
			var i := Array(file.data.bundles[entry[2][0][0]].names).find(part_name)
			for draw: Array in entry[2][0][4]:
				if draw[1] == i:
					RenderingServer.canvas_item_set_visible(draw[0], on)


## Draws an object over everything else.
func set_front(id: Variant) -> void:
	for entry: Array in _items.get(find(id), []):
		RenderingServer.canvas_item_set_z_as_relative_to_parent(entry[0], false)
		RenderingServer.canvas_item_set_z_index(entry[0], 1000)


## Where the camera inside a model stands, for overlays.
func own_camera(id: Variant) -> Vector2:
	for entry: Array in _items.get(find(id), []):
		if entry[1] == "bundle":
			var b: Dictionary = file.data.bundles[entry[2][0][0]]
			for i in b.names.size():
				if b.names[i].begins_with("anim_camera"):
					return b.pos[i]
	return Vector2.ZERO


func set_shown(id: Variant, on: bool) -> void:
	for entry: Array in _items.get(find(id), []):
		RenderingServer.canvas_item_set_visible(entry[0], on)


## A taken coin: its fruit goes and the bug flies off. With `on` false it is put back.
func take_coin(id: Variant, on := true) -> void:
	var i := find(id)
	if on and i >= 0:
		_taken[i] = tick
	else:
		_taken.erase(i)


## Starts, stops or reverses an animated object that has no override.
func set_running(id: Variant, on: bool, direction := 1, restart := false) -> void:
	var clock = _clock.get(find(id))
	if clock != null:
		clock[1] = on
		clock[2] = direction
		if restart:
			clock[0] = 0


## Fades a cover (kakushi) out or in.
func set_cover(id: Variant, hidden: bool) -> void:
	var i := find(id)
	if _fades.has(i):
		_fades[i][1] = (-1.0 if hidden else 1.0) / maxf(1.0, nodes[i].fade * 2.0)


## Plays a named clip of an enemy, plant or other bundle object: once and then `after`, or looping.
func play(id: Variant, clip: String, after := "", part := 0) -> void:
	for entry: Array in _items.get(find(id), []):
		if entry[1] == "bundle":
			var p: Array = entry[2][part]
			p.resize(5)
			p[1] = file.clip_index(p[0], clip)
			p[2] = tick
			if after:
				p.append(file.clip_index(p[0], after))


## Shows one moment of a clip, for models the simulation animates. `turn` adds a turn to one named part
## and everything on it.
func show_clip(id: Variant, clip: String, at: int, part_name := "", turn := 0.0) -> void:
	for entry: Array in _items.get(find(id), []):
		if entry[1] == "bundle":
			var p: Array = entry[2][0]
			p.resize(5)
			p[1] = file.clip_index(p[0], clip)
			p[2] = tick - at
			if part_name:
				entry.resize(3)
				entry.append([part_name, turn])


## Fruit plant state: 0 hidden, 1 sprout, 2 with fruit. `growing` plays the growth first.
func set_plant(id: Variant, state: int, growing := false) -> void:
	for entry: Array in _items.get(find(id), []):
		if entry[1] == "bundle":
			_show_plant(entry[2], state)
	if growing and state > 0:
		play(id, "grow", "idle", state - 1)


## Shows or hides one fruit of a plant.
func set_fruit(id: Variant, number: int, on: bool) -> void:
	var i := find(id)
	if i >= 0 and nodes[i].has("fruit") and number < nodes[i].fruit.size():
		RenderingServer.canvas_item_set_visible(nodes[i].fruit[number], on)
