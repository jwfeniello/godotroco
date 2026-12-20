class_name Surface
extends RefCounted
## Segments that blobs collide with and that can move. OBJECTS_SPEC 3.3 and 4.1.

var node: StageNode
var local := PackedVector2Array()
var points := PackedVector2Array()       ## World, this step.
var before := PackedVector2Array()       ## World, last step.
var seg_a := PackedInt32Array()
var seg_b := PackedInt32Array()
var friction := PackedFloat32Array()
var plain := PackedByteArray()           ## Never bouncy.
var outs: Array = []                     ## Contact signals per segment.
var sticky := PackedInt32Array()
var pushes := {}                         ## Segment -> [push on end a, push on end b].
var bounds := Rect2()
var stale := false                      ## Some of `turns` are out of date.
var turns := PackedInt64Array()          ## Segment -> sorts like its turn in contacts.
var solid := true
var both_sides := false
var rate := 0.0                          ## Surface velocity factor.
var moved := false
var travel := 0.0                        ## Furthest any point moved this step.

# What a contact does. Rigid surfaces keep share at 0.
var share := Callable()                  ## (size) -> how much of the correction the surface takes.
var keep := 1.0                          ## Extra factor on the blob's own correction.
var bounce: Dictionary = {}              ## jump_rate, min, max: launches on jump release.
var on_contact := Callable()             ## (blob, point, correction, velocity, segment)
var counts_as_ground := true


func load_mesh(mesh: Dictionary) -> void:
	for i in range(0, mesh.vertices.size(), 2):
		local.append(Vector2(mesh.vertices[i], mesh.vertices[i + 1]))
	for group: Dictionary in mesh.groups:
		var list: Array = group.segments
		for i in range(0, list.size(), 2):
			add_segment(int(list[i]), int(list[i + 1]), group.friction, group.get("out", []), group.get("plain", 0) != 0, int(group.get("sticky", 0)))


## An exact outline from OBJECTS_SPEC 18.
func load_outline(key: String) -> void:
	var shape: Array = Outlines.ALL[key].corners
	var edges: Array = Outlines.ALL[key].edges
	for i in range(0, shape.size(), 2):
		local.append(Vector2(shape[i], -shape[i + 1]))
	for i in range(0, edges.size(), 2):
		add_segment(edges[i], edges[i + 1])


func add_segment(a: int, b: int, mu := -10000.0, out: Array = [], is_plain := false, sticks := 0) -> void:
	sticky.append(sticks)
	seg_a.append(a)
	seg_b.append(b)
	friction.append(mu)
	outs.append(out)
	plain.append(int(is_plain))


## in_stickyon and in_stickyoff: ASSUMPTION, number 1 stands in for "any".
func set_sticky(on: bool) -> void:
	for i in sticky.size():
		sticky[i] = maxi(1, sticky[i]) if on else 0


func follow(world: Transform2D, first := false) -> void:
	set_points(world * local, first)


func set_points(now: PackedVector2Array, first := false) -> void:
	before = now if first else points
	points = now
	moved = not first and before != points
	stale = stale or moved
	travel = 0.0
	if moved:
		for i in points.size():
			travel = maxf(travel, points[i].distance_squared_to(before[i]))
		travel = sqrt(travel)
	var box := Rect2(points[0], Vector2.ZERO) if points.size() else Rect2()
	for q in points:
		box = box.expand(q)
	bounds = box


func touches(box: Rect2) -> bool:
	return solid and bounds.grow(6.0).intersects(box)


func blocks(from: Vector2, to: Vector2) -> bool:
	for s in seg_a.size():
		var a := points[seg_a[s]]
		var b := points[seg_b[s]]
		var length := a.distance_to(b)
		if length > 0.000001:
			var t := (b - a) / length
			if ReferenceSim.crosses(a, t, length, from, to) or both_sides and ReferenceSim.crosses(b, -t, length, from, to):
				return true
	return false


## Elastic objects: where this step's own movement began, after the pushes of the blobs had been added. Measured in
## 2-7: friction does not feel those pushes.
var own_start := PackedVector2Array()

## Jelly that is solid from both sides still holds the centre from its stored open side only: a centre coming from
## inside passes. If the surface then overtakes it, it is put 1 u outside, and the next step throws the blob out
## that way. OBJECTS_SPEC 4.1.2; measured in 2-7.
var one_way_centre := false

func _hold_centre(b: ReferenceBlob, start: Vector2, p: Vector2, e: Vector2, t: Vector2, length: float, old_a: Vector2, old_b: Vector2) -> bool:
	if not (ReferenceSim.crosses(p, t, length, start, b.core) or moved and _overtaken(old_a, old_b, e, p, start, b.core)):
		return false
	var d0 := t.cross(start - p)
	b.core = start.lerp(b.core, d0 / (d0 - t.cross(b.core - p))) if d0 <= 0.0 else (p + e) * 0.5
	b.crossed_normal = Vector2(t.y, -t.x)
	return true


static var _stamp := 0

## Works out every segment's turn. One whose ends moved counts as newly added. PHYSICS_SPEC 5.2.1.
func _take_turns(order: ContactOrder, first: bool) -> void:
	stale = false
	turns.resize(seg_a.size())
	for s in seg_a.size():
		var a := seg_a[s]
		var b := seg_b[s]
		if first or points[a] != before[a] or points[b] != before[b]:
			_stamp += 1
			var lo := points[a].min(points[b]).min(before[a].min(before[b]))
			var hi := points[a].max(points[b]).max(before[a].max(before[b]))
			turns[s] = (order.place(lo, hi) << 36) + 0xfffffffff - _stamp


## Adds the segments that a body's box touches: turn -> [surface, segment].
func gather(order: ContactOrder, box: Rect2, found: Dictionary) -> void:
	if stale:
		_take_turns(order, false)
	var lo := box.position
	var hi := box.end
	for s in seg_a.size():
		var a := points[seg_a[s]]
		var b := points[seg_b[s]]
		var low := a.min(b)
		var high := a.max(b)
		if moved:
			low = low.min(before[seg_a[s]].min(before[seg_b[s]]))
			high = high.max(before[seg_a[s]].max(before[seg_b[s]]))
		if low.x <= hi.x and high.x >= lo.x and low.y <= hi.y and high.y >= lo.y:
			found[turns[s]] = [self, s]


## One segment against one body. `start` is the body's centre before its last contacts, where contact
## rays begin. Returns true if the centre itself would have passed through.
func collide(sim: ReferenceSim, b: ReferenceBlob, start: Vector2, s: int) -> bool:
	var n := b.pos.size()
	var crossed := false
	var p := points[seg_a[s]]
	var e := points[seg_b[s]]
	var length := p.distance_to(e)
	if length < 0.000001:
		return false
	var i0 := seg_a[s]
	var i1 := seg_b[s]
	var t := (e - p) / length
	var crossed_first := one_way_centre and _hold_centre(b, start, p, e, t, length, before[i0], before[i1])
	crossed = crossed_first
	if both_sides and t.cross(start - p) > 0.0:
		t = -t
		p = points[i1]
		e = points[i0]
		i0 = seg_b[s]
		i1 = seg_a[s]
	var old_a := before[i0]
	var old_b := before[i1]
	var drift := (p - old_a + e - old_b) * rate if moved else Vector2.ZERO
	if moved and not own_start.is_empty():
		drift = (p - own_start[i0] + e - own_start[i1]) * rate
	# Only a surface moving towards the body needs the swept test.
	var sweeping := moved and t.cross(old_a - p) + t.cross(old_b - p) > 0.0
	var shift := p - old_a + e - old_b if moved else Vector2.ZERO
	# The same protection for the centre as on fixed ground.
	if one_way_centre:
		pass
	elif ReferenceSim.crosses(p, t, length, start, b.core) or (sweeping and t.cross(start - p) > 0.0 and _swept(old_a, old_b, t, length, p, start)) \
			or (moved and share.is_valid() and _overtaken(old_a, old_b, e, p, start, b.core)):
		var d0 := t.cross(start - p)
		var d1 := t.cross(b.core - p)
		if d0 <= 0.0:
			b.core = start.lerp(b.core, d0 / (d0 - d1))
		else:                          # It was overtaken, so there is no crossing.
			b.core = (p + e) * 0.5 if share.is_valid() else p + t * t.dot(start - p)
		crossed = true
		b.crossed_normal = Vector2(t.y, -t.x)
	var lo := p.min(e)
	var hi := p.max(e)
	if moved:
		lo = lo.min(before[i0]).min(before[i1])
		hi = hi.max(before[i0]).max(before[i1])
	var boxed := b.boxed_at.size() == n
	for i in n:
		var q := b.pos[i]
		if boxed and not b.box_meets(i, start, lo, hi):
			continue
		# An edge that moved tests the strip it swept, unless it moves the same way as the point lies.
		# A point in a strip the edge has just left is pulled after it. OBJECTS_SPEC 15.1.
		# Soft surfaces only test the new position: one that advances faster than 1 u per step overtakes the centre
		# and then touches nothing until it slows down. That is how the launcher in 5-8 throws. OBJECTS_SPEC 4.1.1.
		if moved and not share.is_valid() and shift.dot(q - start) <= 0.0 and shift != Vector2.ZERO:
			if not _in_strip(old_a, old_b, e, p, start, q):
				continue
		elif t.cross(q - p) <= 0.0 or not ReferenceSim.crosses(p, t, length, start, q):
			continue
		var velocity := q - b.prev[i]
		var slide := (velocity - drift).dot(t)
		var fix := p + t * t.dot(q - p) - q
		var taken := 0.0
		if share.is_valid():
			taken = share.call(b.units)
			# Measured: the split goes by the distances from where the point ends up.
			var ends := q + fix * (1.0 - taken)
			var along := ends.distance_to(p) / (ends.distance_to(p) + ends.distance_to(e))
			var push: Array = pushes.get_or_add(s, [Vector2.ZERO, Vector2.ZERO])
			var flip := int(i0 != seg_a[s])
			push[flip] -= fix * taken * (1.0 - along)
			push[1 - flip] -= fix * taken * along
		b.pos[i] = q + fix * (1.0 - taken) * keep
		if boxed:
			b.boxed_at[i] = b.pos[i]
		b.prev[i] += fix * (1.0 - taken) * b.recoil
		b.pushes[i] += fix
		if sticky[s] > 0 and not b.is_ball:
			Clinging.touch(b, i, self, s, (b.pos[i] - points[seg_a[s]]).dot((points[seg_b[s]] - points[seg_a[s]]) / length), sticky[s])
		if not bounce.is_empty() and not plain[s]:
			b.bounce_count += 1
			b.bounce_by = self
			b.bounce_along += e - p
			var w: float = 0.15 * bounce.jump_rate / pow(b.units, 0.25)
			var waiting: Vector2 = pushes[s][0] + pushes[s][1] if pushes.has(s) else Vector2.ZERO
			b.bounce_pull -= ((points[i0] + points[i1]) + waiting - bounce.home.call(i0) - bounce.home.call(i1)) * w
		elif counts_as_ground:
			b.contact_sum += fix
			b.contacts += 1
		b.touches += 1
		var mu := sim.default_friction if friction[s] < -9999.0 else friction[s]
		b.gripped = b.gripped or mu > 0.0
		if b.touches <= n >> 1:
			b.prev[i] += t * clampf(mu * slide, -0.75, 0.75)
		if on_contact.is_valid():
			on_contact.call(b, i, fix, velocity, s)
		if not outs[s].is_empty():
			node.stage.fire(outs[s], fix.length())
	return crossed


## The four-cornered area between the old edge a-b and the new one d-c holds one end of the line, or the line
## crosses one of its diagonals.
static func _in_strip(a: Vector2, b: Vector2, c: Vector2, d: Vector2, from: Vector2, to: Vector2) -> bool:
	if _inside(a, b, c, d, to) or _inside(a, b, c, d, from):
		return true
	return Geometry2D.segment_intersects_segment(from, to, a, c) != null or Geometry2D.segment_intersects_segment(from, to, b, d) != null


static func _inside(a: Vector2, b: Vector2, c: Vector2, d: Vector2, q: Vector2) -> bool:
	var s0 := (b - a).cross(q - a)
	var s1 := (c - b).cross(q - b)
	var s2 := (d - c).cross(q - c)
	var s3 := (a - d).cross(q - d)
	return s0 >= 0.0 and s1 >= 0.0 and s2 >= 0.0 and s3 >= 0.0 or s0 <= 0.0 and s1 <= 0.0 and s2 <= 0.0 and s3 <= 0.0


## The centre was in front of the old edge a-b, is behind the new one d-c, and was in between. OBJECTS_SPEC 4.1.1.
static func _overtaken(a: Vector2, b: Vector2, c: Vector2, d: Vector2, from: Vector2, to: Vector2) -> bool:
	return (b - a).cross(from - a) <= 0.0 and (c - d).cross(to - d) > 0.0 and _in_strip(a, b, c, d, from, to)


## The point was in front of the surface's old position and is behind the new one.
func _swept(old_a: Vector2, old_b: Vector2, t: Vector2, length: float, p: Vector2, q: Vector2) -> bool:
	var was := old_b - old_a
	if was.length_squared() < 0.000001 or was.cross(q - old_a) > 0.0:
		return false
	var along := t.dot(q - p)
	return along >= 0.0 and along <= length


## Limits of the speed a bouncy surface gives. OBJECTS_SPEC 4.2.
func slowest() -> float:
	return (minf(bounce.min, bounce.max) + 10.0) / 3.0


func fastest() -> float:
	return (maxf(bounce.min, bounce.max) + 10.0) / 3.0
