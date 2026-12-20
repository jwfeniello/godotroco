class_name TerrainIndex
extends RefCounted
## Signed-distance queries against closed polylines, through a uniform grid.

var cell := 32.0
## Penetration depth that can still be recovered. Solids should be thicker than
## twice this. Must exceed max_speed * substep time.
var margin := 26.0

var seg_a := PackedVector2Array()
var seg_d := PackedVector2Array()
var seg_inv := PackedFloat32Array()
var seg_n := PackedVector2Array()
var vert_na := PackedVector2Array()
var vert_nb := PackedVector2Array()
var cells := {}


static func cell_key(x: int, y: int) -> int:
	return (x << 32) ^ (y & 0xffffffff)


func clear() -> void:
	seg_a.clear(); seg_d.clear(); seg_inv.clear(); seg_n.clear()
	vert_na.clear(); vert_nb.clear(); cells.clear()


## Adds a closed loop, in either winding. Solid is inside, or outside if inverted.
func add_loop(source: PackedVector2Array, inverted := false) -> void:
	var pts := PackedVector2Array()
	for q in source:
		if pts.is_empty() or q.distance_squared_to(pts[-1]) > 0.01:
			pts.append(q)
	if pts.size() > 1 and pts[0].distance_squared_to(pts[-1]) < 0.01:
		pts.remove_at(pts.size() - 1)
	var n := pts.size()
	if n < 3:
		return
	var area := 0.0
	for i in n:
		area += pts[i].cross(pts[(i + 1) % n])
	if (area < 0.0) != inverted:
		pts.reverse()
	add_chain(pts, true)


## Adds points whose solid side is to the right of travel, as seen on screen.
func add_chain(pts: PackedVector2Array, closed: bool) -> void:
	var n := pts.size()
	var normals := PackedVector2Array()
	for i in n:
		var d := pts[(i + 1) % n] - pts[i]
		normals.append(Vector2(d.y, -d.x).normalized())
	for i in (n if closed else n - 1):
		var a := pts[i]
		var b := pts[(i + 1) % n]
		var id := seg_a.size()
		seg_a.append(a)
		seg_d.append(b - a)
		seg_inv.append(1.0 / (b - a).length_squared())
		seg_n.append(normals[i])
		# Vertex normals make the inside/outside sign right at corners.
		var first := not closed and i == 0
		var last := not closed and i == n - 2
		vert_na.append(normals[i] if first else normals[(i + n - 1) % n] + normals[i])
		vert_nb.append(normals[i] if last else normals[i] + normals[(i + 1) % n])
		var lo := a.min(b) - Vector2(margin, margin)
		var hi := a.max(b) + Vector2(margin, margin)
		for cy in range(floori(lo.y / cell), floori(hi.y / cell) + 1):
			for cx in range(floori(lo.x / cell), floori(hi.x / cell) + 1):
				var key := cell_key(cx, cy)
				if not cells.has(key):
					cells[key] = PackedInt32Array()
				cells[key].append(id)


## Pushes a blob's points out of solids and applies Coulomb friction.
func collide(blob: SoftBlob, friction: float, up: Vector2, ground_min: float) -> void:
	var pos := blob.pos
	var prev := blob.prev
	for i in pos.size():
		var q := pos[i]
		var found = cells.get(cell_key(floori(q.x / cell), floori(q.y / cell)))
		if found == null:
			continue
		var best := margin * margin
		var best_seg := -1
		var best_t := 0.0
		var best_d := Vector2.ZERO
		for k: int in found:
			var rel := q - seg_a[k]
			var d := seg_d[k]
			var t := clampf(rel.dot(d) * seg_inv[k], 0.0, 1.0)
			var off := rel - d * t
			var dist2 := off.length_squared()
			if dist2 < best:
				best = dist2
				best_seg = k
				best_t = t
				best_d = off
		if best_seg < 0:
			continue
		var side := seg_n[best_seg]
		if best_t <= 0.0:
			side = vert_na[best_seg]
		elif best_t >= 1.0:
			side = vert_nb[best_seg]
		if best_d.dot(side) > 0.0:
			continue
		var depth := sqrt(best)
		var normal := -best_d / depth if depth > 0.001 else seg_n[best_seg]
		q += normal * depth
		var move := q - prev[i]
		var slide := move - normal * move.dot(normal)
		var slide_len := slide.length()
		if slide_len > 0.00001:
			q -= slide * minf(1.0, friction * depth / slide_len)
		pos[i] = q
		blob.touch(normal, up, ground_min)
	blob.pos = pos
