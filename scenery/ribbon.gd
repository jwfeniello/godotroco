class_name Ribbon
extends RefCounted
## Scenery without a mesh: the purple flower (section 2.6), and bands for the other elastic objects.
## The spec does not say how the others are drawn. Their sizes here are chosen to suit their
## pictures (ASSUMPTION): HANAGE_HALF_WIDTH, TRUSS_HEIGHT, LEAF_HEIGHT and VINE_WIDTH.
## Water has no stored outline either. WATER is its size in OBJECTS_SPEC 13.4; the banks of the
## real pools agree with it (both ends of the surface lie in solid ground in 24 of 27).

const CURVE_STEPS := 4
const HANAGE_HALF_WIDTH := 1.2
const TRUSS_HEIGHT := 5.0        ## Picture 32 x 16, repeated along the trampoline, top on the line.
const LEAF_HEIGHT := 40.0        ## Picture 128 x 64, once along the oneway's 80 u.
const LEAF_BASE := 0.75          ## The oneway's line is this far down the picture.
const VINE_WIDTH := 14.0         ## Square picture, repeated down the rope.

const WATER := Rect2(-50, 0, 100, 100)


## `world_points` are the simulated points in OBJECTS_SPEC order, or empty for the resting shape.
static func draw(file: SceneryFile, node: Dictionary, item: RID, world: Transform2D, world_points: PackedVector2Array) -> void:
	match node.type:
		"hana": _flower(file, node, item, world, world_points)
		"hanage": _blade(file, node, item, world, world_points)
		"trampoline", "oneway": _platform(file, node, item, world, world_points)
		"seesaw": _plank(file, node, item, world, world_points)
		"rope": _vine(file, node, item, world, world_points)


## Flat colour below the surface line: the simulated one if given, otherwise a gentle wave.
static func draw_water(file: SceneryFile, node: Dictionary, item: RID, world: Transform2D, tick: int, surface := PackedVector2Array()) -> void:
	RenderingServer.canvas_item_clear(item)
	if surface.is_empty():
		for i in 41:
			var at := world * Vector2(WATER.position.x + WATER.size.x * i / 40.0, WATER.position.y)
			surface.append(at + Vector2(0, node.get("wave", 1.0) * sin(at.x * 0.12 + tick * 0.05)))
	var n := surface.size()
	var points := PackedVector2Array()
	for i in n:
		points.append(surface[i])
		points.append(world * Vector2(lerpf(WATER.position.x, WATER.end.x, i / (n - 1.0)), WATER.end.y))
	var tris := PackedInt32Array()
	for k in range(0, 2 * (n - 1), 2):
		tris.append_array([k, k + 1, k + 2, k + 2, k + 1, k + 3])
	_triangles(file, item, node.materials[0], points, PackedVector2Array(), tris)


static func _flower(file: SceneryFile, node: Dictionary, item: RID, world: Transform2D, p: PackedVector2Array) -> void:
	var head := PackedVector2Array()
	var stem := PackedVector2Array()
	if p.size() >= 12:
		head = p.slice(0, 7)
		stem = PackedVector2Array([p[3]]) + p.slice(7, 12)
	else:
		for i in 7:
			head.append(world * Vector2(i * 10.0 - 30.0, -100.0))
		for i in 6:
			stem.append(world * Vector2(0, i * 20.0 - 100.0))
	var along := stem[4].distance_to(stem[5])
	var u := PackedFloat32Array()
	for i in 7:
		u.append(1.0 - i / 6.0)
	var v := PackedFloat32Array()
	for i in 6:
		v.append(0.3 * i * along)
	var size: float = world.x.length()
	_band(file, item, node.materials[0], stem, 1.0, v, true)
	_band(file, item, node.materials[1], head, 7.5 * size, u, false)
	var right := world.x.normalized() * 60.0 * size
	var up := -world.y.normalized() * 30.0 * size
	var base := stem[5] - right * 0.5625 - up * 0.09375
	_triangles(file, item, node.materials[2], PackedVector2Array([base, base + right, base + up, base + right + up]),
			PackedVector2Array([Vector2(0, 0), Vector2(1, 0), Vector2(0, 1), Vector2(1, 1)]), PackedInt32Array([0, 1, 2, 2, 1, 3]))


## Points 0 to 6 run from the tip to the root.
static func _blade(file: SceneryFile, node: Dictionary, item: RID, world: Transform2D, p: PackedVector2Array) -> void:
	var line := PackedVector2Array()
	var u := PackedFloat32Array()
	for i in 7:
		var share: float = [1.0, 0.9167, 0.8, 0.65, 0.4667, 0.25, 0.0][i]
		line.append(p[i] if p.size() >= 7 else world * Vector2(share, 0))
		u.append(share)
	_band(file, item, node.materials[0], line, HANAGE_HALF_WIDTH, u, false)


static func _platform(file: SceneryFile, node: Dictionary, item: RID, world: Transform2D, p: PackedVector2Array) -> void:
	var line := p.slice(0, 17)
	if line.size() < 17:
		line = PackedVector2Array()
		for i in 17:
			line.append(world * Vector2(i * 5.0 - 40.0, 0))
	var truss: bool = node.type == "trampoline"
	var above := 0.0 if truss else LEAF_HEIGHT * LEAF_BASE
	var below := TRUSS_HEIGHT if truss else LEAF_HEIGHT * (1.0 - LEAF_BASE)
	var up := -world.y.normalized()
	var points := PackedVector2Array()
	var uvs := PackedVector2Array()
	var tris := PackedInt32Array()
	var along := 0.0
	for i in line.size():
		if i > 0:
			along += line[i].distance_to(line[i - 1])
			tris.append_array([i * 2 - 2, i * 2 - 1, i * 2, i * 2, i * 2 - 1, i * 2 + 1])
		var u := along / (TRUSS_HEIGHT * 2.0) if truss else i / 16.0
		points.append_array([line[i] + up * above, line[i] - up * below])
		uvs.append_array([Vector2(u, 0), Vector2(u, 1)])
	_triangles(file, item, node.materials[0], points, uvs, tris)


## Points 0 to 3 are the corners: top right, top left, bottom right, bottom left.
static func _plank(file: SceneryFile, node: Dictionary, item: RID, world: Transform2D, p: PackedVector2Array) -> void:
	var corners := p.slice(0, 4)
	if corners.size() < 4:
		corners = world * PackedVector2Array([Vector2(50, -2), Vector2(-50, -2), Vector2(50, 2), Vector2(-50, 2)])
	_triangles(file, item, node.materials[0], corners,
			PackedVector2Array([Vector2(1, 0), Vector2(0, 0), Vector2(1, 1), Vector2(0, 1)]), PackedInt32Array([0, 1, 2, 2, 1, 3]))


## Six points from the top down, then a leaf at the end.
static func _vine(file: SceneryFile, node: Dictionary, item: RID, world: Transform2D, p: PackedVector2Array) -> void:
	var line := p.slice(0, 6)
	if line.size() < 6:
		line = PackedVector2Array()
		for i in 6:
			line.append(world * Vector2(0, i * 20.0))
	var v := PackedFloat32Array()
	var along := 0.0
	for i in 6:
		if i > 0:
			along += line[i].distance_to(line[i - 1]) / VINE_WIDTH
		v.append(along)
	_band(file, item, node.materials[0], line, VINE_WIDTH * 0.5, v, true)
	var down := (line[5] - line[4]).normalized()
	var side := down.orthogonal() * VINE_WIDTH * 0.5
	var tip := line[5] + down * VINE_WIDTH * 0.5
	_triangles(file, item, node.materials[1], PackedVector2Array([line[5] - side, line[5] + side, tip - side, tip + side]),
			PackedVector2Array([Vector2(0, 1), Vector2(1, 1), Vector2(0, 0), Vector2(1, 0)]), PackedInt32Array([0, 1, 2, 2, 1, 3]))


## A band along `line`. `along` is the texture coordinate at each point. With `crosswise` it is V
## and U runs from side to side; otherwise it is U and V is 1 on the left side of travel.
static func _band(file: SceneryFile, item: RID, material: int, line: PackedVector2Array, half_width: float,
		along: PackedFloat32Array, crosswise: bool) -> void:
	var points := PackedVector2Array()
	var uvs := PackedVector2Array()
	var tris := PackedInt32Array()
	var last := line.size() - 1
	for i in line.size():
		for step in CURVE_STEPS if i < last else 1:
			var t := float(step) / CURVE_STEPS
			var a := line[maxi(i - 1, 0)]
			var d := line[mini(i + 2, last)]
			var next := line[mini(i + 1, last)]
			var at := line[i].cubic_interpolate(next, a, d, t)
			var ahead := (next - a).lerp(d - line[i], t)
			var side := ahead.normalized().orthogonal() * half_width     # Left of travel, seen on screen.
			var w := lerpf(along[i], along[mini(i + 1, last)], t)
			points.append_array([at + side, at - side])
			uvs.append_array([Vector2(1, w), Vector2(0, w)] if crosswise else [Vector2(w, 1), Vector2(w, 0)])
	for k in range(0, points.size() - 2, 2):
		tris.append_array([k, k + 1, k + 2, k + 2, k + 1, k + 3])
	_triangles(file, item, material, points, uvs, tris)


static func _triangles(file: SceneryFile, item: RID, material: int, points: PackedVector2Array, uvs: PackedVector2Array, tris: PackedInt32Array) -> void:
	var m: Array = file.data.materials[material]
	RenderingServer.canvas_item_add_triangle_array(item, tris, points, PackedColorArray([m[0]]), uvs,
			PackedInt32Array(), PackedFloat32Array(), file.texture_rid(m[1]))
