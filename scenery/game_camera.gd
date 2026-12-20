class_name GameCamera
extends Camera2D
## The original camera (docs/SCENERY_SPEC.md section 5). Call follow() once per tick, after the
## input and before the simulation step: in the game's pictures the camera turns and zooms with the
## current input, but follows where the bodies were one step earlier (measured).

const VIEW := Vector2(240, 136)      ## World units on screen at zoom 1.
const IDLE_TICKS := 181

signal area_changed(id: String, inside: bool)

var target := Vector2.ZERO           ## Follow position, before offsets.
var view_zoom := 1.0
var wanted_zoom := 1.0               ## What view_zoom is moving to.
var zoom_normal := 1.0
var zoom_idle := 2.5
var zoom_min := 0.5
var started := true                  ## False during a stage's opening.
var idle := 0                        ## Ticks without input.
var join_range := 250.0

var _scenery: SceneryView
var _group := {}                     ## Bodies being followed.
var _areas := []                     ## [node index, node, inside, ticks waited]
var _offset := Vector3.ZERO          ## Current x, y and zoom.
var _offset_from := Vector3.ZERO
var _offset_to := Vector3.ZERO
var _offset_tick := 0
var _offset_ticks := 0
var _offset_id := ""
var _offset_props := {}
var _offset_share := 1.0             ## Fades out while idle.
var _range_goal := 250.0
var _range_at_once := false
var _fixed := {}                     ## Switched-on camera: {id, weight, step, ticks, zoom}
var _last := Vector2.ZERO


func _init() -> void:
	ignore_rotation = false


## Uses a level's start marker and camera areas.
func set_up(scenery: SceneryView) -> void:
	_scenery = scenery
	_areas.clear()
	for node: Dictionary in scenery.nodes:
		if node.type == "start":
			zoom_normal = node.props.cam_zoom_def
			zoom_idle = node.props.cam_zoom_max
			zoom_min = node.props.cam_zoom_min
			start_at(scenery.world_of(node.id).origin)
		elif node.type == "cam_area_trigger" or node.type == "cam_poly_trigger":
			_areas.append([node, false, 0])


func start_at(at: Vector2, at_zoom := zoom_normal) -> void:
	target = at
	_last = at
	view_zoom = at_zoom
	idle = 0
	_group.clear()
	_apply(0.0, 0.0, false)


## `bodies` need `centroid` and `units`. `tilt` is the simulation's tilt, `charge` the jump charge,
## `active` is true while any tilt, jump or split/gather button is held, `gathering` while gathering.
func follow(bodies: Array, tilt: float, charge: float, active: bool, gathering := false) -> void:
	idle = 0 if active else idle + 1
	_follow_group(bodies)
	if target.distance_to(_last) > 2.0:
		idle = 0
	_last = target
	_test_areas()
	_move_offset()
	_move_zoom()
	_apply(tilt, charge, gathering)


func _follow_group(bodies: Array) -> void:
	join_range = _range_goal if _range_at_once else move_toward(join_range, _range_goal, 1.0)
	var group := {}
	for b in bodies:
		if _group.has(b):
			group[b] = true
	if group.is_empty() and not bodies.is_empty():
		var first = bodies[0]
		for b in bodies:
			if b.units > first.units:
				first = b
		group[first] = true
	var center := _middle(group)
	for b in bodies:
		var far: float = b.centroid.distance_to(center)
		if group.has(b) and far > join_range + 100.0 and group.size() > 1:
			group.erase(b)
		elif not group.has(b) and far < join_range:
			group[b] = true
	_group = group
	if group.is_empty():
		return
	center = _middle(group)
	var box := VIEW * 0.2 / view_zoom     # 40% of half the screen.
	target = target.clamp(center - box, center + box)
	target += (center - target) * 0.05


func _middle(group: Dictionary) -> Vector2:
	var sum := Vector2.ZERO
	var units := 0.0
	for b in group:
		sum += b.centroid * b.units
		units += b.units
	return sum / maxf(units, 1.0)


func _move_zoom() -> void:
	var stays: bool = _offset_props.get("upoff", 0) != 0
	var wanted := zoom_normal + _offset.z
	if not started:
		wanted = (zoom_normal + zoom_idle) * 0.5
	elif idle >= IDLE_TICKS and not stays:
		wanted = zoom_idle
	if _group.size() > 1 and _offset_props.get("hikioff", 0) == 0:
		var far := Vector2.ZERO
		for b in _group:
			far = far.max((b.centroid - target).abs())
		var fit := minf(108.0 / maxf(far.x, 0.01), 61.2 / maxf(far.y, 0.01))
		wanted = minf(wanted, maxf(fit, zoom_min))
	wanted_zoom = wanted
	view_zoom += (wanted - view_zoom) * (0.008 if wanted > zoom_normal else 0.05)


func is_fixed() -> bool:
	return not _fixed.is_empty()


func _apply(tilt: float, charge: float, gathering: bool) -> void:
	var at := target + Vector2(_offset.x, _offset.y) * _offset_share
	var turn := -tilt
	var z := view_zoom
	if not _fixed.is_empty() and _scenery:
		_fixed.weight = clampf(_fixed.weight + _fixed.step, 0.0, 1.0)
		var w := _ease(_fixed.weight)
		var world := _scenery.world_of(_fixed.id)
		at = at.lerp(world.origin, w)
		z = lerpf(z, _fixed.zoom, w)
		if _fixed.weight == 0.0 and _fixed.step < 0.0:
			_fixed = {}
	if gathering:
		at += Vector2(_bell() * 2.0, _bell() * 3.0) / z
	position = at + Vector2(0, -6.0 * charge).rotated(turn)
	rotation = turn
	if is_inside_tree():
		zoom = Vector2.ONE * z * get_viewport_rect().size.x / VIEW.x


static func _bell() -> float:
	return clampf(randfn(0.0, 1.0 / 6.0), -1.0, 1.0)


static func _ease(t: float) -> float:
	return (1.0 - cos(PI * t)) * 0.5


# --- Offset areas ------------------------------------------------------------------------------

func _test_areas() -> void:
	if _scenery == null:
		return
	var at := target + Vector2(_offset.x, _offset.y) * _offset_share
	for area: Array in _areas:
		var node: Dictionary = area[0]
		var world := _scenery.world_of(node.id)
		var inside := false
		if node.props.has("polygon"):
			inside = Geometry2D.is_point_in_polygon(world.affine_inverse() * at, node.props.polygon)
		elif node.props.has("bounding_box"):
			var b: PackedFloat32Array = node.props.bounding_box
			inside = (world * Rect2(b[0], b[1], b[2] - b[0], b[3] - b[1])).has_point(at)
		if inside == area[1]:
			area[2] = 0
			continue
		area[2] += 1
		if area[2] > 2.0 * node.props.get("delay_camerain" if inside else "delay_cameraout", 0.0):
			area[1] = inside
			area[2] = 0
			area_changed.emit(node.id, inside)
			for wire: Array in node.props.get("out_camerain" if inside else "out_cameraout", []):
				signal_in(wire[0], wire[1])


## Sends an input ("in_start" or "in_stop") to a camera object.
func signal_in(id: String, input: String) -> void:
	var i := _scenery.find(id) if _scenery else -1
	if i < 0:
		return
	var node: Dictionary = _scenery.nodes[i]
	var on := input == "in_start"
	if not node.has("props") or (not on and input != "in_stop"):
		return
	var p: Dictionary = node.props
	match node.type:
		"camera_offset":
			if on:
				_offset_id = id
				_offset_props = p
				_aim_offset(Vector3(p.offset[0], -p.offset[1], p.offset[2]), p.duration_start)
			elif _offset_id == id:
				_offset_id = ""
				_offset_props = {}
				_aim_offset(Vector3.ZERO, p.duration_stop)
		"group_range_change":
			_range_goal = p.group_in_range if on else 250.0
			_range_at_once = on and p.immediate != 0
		"fixed_camera", "anim_camera":
			if on:
				_fixed = {"id": id, "weight": 0.0, "step": 1.0 / maxf(1.0, p.duration_start * 2.0), "zoom": VIEW.x / p.orthographicWidth}
				_scenery.set_running(id, true, 1, true)
			elif _fixed.get("id", "") == id:
				_fixed.step = -1.0 / maxf(1.0, p.duration_stop * 2.0)


func _aim_offset(to: Vector3, frames: float) -> void:
	_offset_from = _offset
	_offset_to = to
	_offset_tick = 0
	_offset_ticks = maxi(1, int(frames * 2.0))


func _move_offset() -> void:
	if _offset_tick < _offset_ticks:
		_offset_tick += 1
		_offset = _offset_from.lerp(_offset_to, _ease(float(_offset_tick) / _offset_ticks))
	var rests: bool = idle >= IDLE_TICKS and _offset_props.get("upoff", 0) == 0
	_offset_share += ((0.0 if rests else 1.0) - _offset_share) * 0.03
