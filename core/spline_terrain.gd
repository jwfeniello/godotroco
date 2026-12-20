@tool
class_name SplineTerrain
extends Path2D
## Solid terrain from a closed spline. Either edit the Path2D curve in the editor,
## or fill `control_points` to get a smooth curve through them.

@export var control_points := PackedVector2Array():
	set(value):
		control_points = value
		_rebuild()
## Control points turning more sharply than this keep a hard corner.
@export_range(0, 180) var corner_angle := 60.0:
	set(value):
		corner_angle = value
		_rebuild()
@export var inverted := false        ## Solid outside the loop instead of inside.
@export var segment_length := 18.0
@export var fill := Color("35506b")
@export var rim := Color("8fd6a8")

var outline := PackedVector2Array()


func _ready() -> void:
	_rebuild()
	if Engine.is_editor_hint():
		curve.changed.connect(_refresh_outline)


func _rebuild() -> void:
	if control_points.size() >= 3:
		curve = smooth_loop(control_points, corner_angle)
	_refresh_outline()


func _refresh_outline() -> void:
	outline = PackedVector2Array()
	if curve and curve.point_count >= 3:
		outline = curve.tessellate_even_length(6, segment_length)
	queue_redraw()


## Catmull-Rom style closed Bezier loop through `points`.
static func smooth_loop(points: PackedVector2Array, hard_angle: float) -> Curve2D:
	var c := Curve2D.new()
	var n := points.size()
	for i in n + 1:
		var q := points[i % n]
		var before := q - points[(i + n - 1) % n]
		var after := points[(i + 1) % n] - q
		var handle := Vector2.ZERO
		if absf(before.angle_to(after)) < deg_to_rad(hard_angle):
			handle = (before.normalized() + after.normalized()).normalized()
		c.add_point(q, -handle * before.length() / 3.0, handle * after.length() / 3.0)
	return c


func register(index: TerrainIndex) -> void:
	index.add_loop(global_transform * outline, inverted)


func _draw() -> void:
	if outline.size() < 4:
		return
	if not inverted:
		draw_colored_polygon(outline.slice(0, outline.size() - 1), fill)
	draw_polyline(outline, rim, 7.0, true)
