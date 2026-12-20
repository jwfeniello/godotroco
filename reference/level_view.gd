class_name LevelView
extends Node2D
## Flat silhouettes of a level: clockwise loops are solid, others are hollows.

var solid := Color("35506b")
var sky := Color("bde1ec")
var unfilled := 0
var _points := PackedVector2Array()
var _owner := PackedInt32Array()   ## 1 = solid, 0 = hollow, per vertex.
var _tris := PackedInt32Array()


func show_level(level: LevelData) -> void:
	_points.clear(); _owner.clear(); _tris.clear()
	unfilled = 0
	var order := []
	for i in level.chains.size():
		if level.closed[i] and level.chains[i].size() > 2:
			order.append([LevelData.signed_area(level.chains[i]), level.chains[i]])
	order.sort_custom(func(a: Array, b: Array) -> bool: return absf(a[0]) > absf(b[0]))
	# If the biggest loop is a hollow, the level is carved out of solid ground.
	if not order.is_empty() and order[0][0] < 0.0:
		var b := level.bounds
		_add([b.position, Vector2(b.end.x, b.position.y), b.end, Vector2(b.position.x, b.end.y)], 1)
	for loop: Array in order:
		_add(loop[1], int(loop[0] > 0.0))
	queue_redraw()


func _add(points: PackedVector2Array, kind: int) -> void:
	var tris := Geometry2D.triangulate_polygon(points)
	if tris.is_empty():
		_add_cleaned(points, kind)
		return
	var base := _points.size()
	_points.append_array(points)
	for i in points.size():
		_owner.append(kind)
	for t in tris:
		_tris.append(base + t)


## Outlines that touch themselves cannot be triangulated until they are split up.
func _add_cleaned(points: PackedVector2Array, kind: int) -> void:
	var parts := Geometry2D.offset_polygon(points, -0.02 * signf(LevelData.signed_area(points)))
	parts.sort_custom(func(a: PackedVector2Array, b: PackedVector2Array) -> bool:
		return absf(LevelData.signed_area(a)) > absf(LevelData.signed_area(b)))
	var failed := parts.is_empty()
	for part in parts:
		var tris := Geometry2D.triangulate_polygon(part)
		failed = failed or tris.is_empty()
		var base := _points.size()
		_points.append_array(part)
		for i in part.size():
			_owner.append(1 - kind if Geometry2D.is_polygon_clockwise(part) else kind)
		for t in tris:
			_tris.append(base + t)
	unfilled += int(failed)


func _draw() -> void:
	if _tris.is_empty():
		return
	var colors := PackedColorArray()
	for kind in _owner:
		colors.append(solid if kind == 1 else sky)
	RenderingServer.canvas_item_add_triangle_array(get_canvas_item(), _tris, _points, colors)
