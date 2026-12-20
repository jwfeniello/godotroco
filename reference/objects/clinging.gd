class_name Clinging
extends RefCounted
## Sticky walls and ceilings. docs/OBJECTS_SPEC.md 13.5.
## A body's `sticks` maps ring point -> [surface or null, segment, place along it, number].


## A ring point touched a sticky segment.
static func touch(b: ReferenceBlob, point: int, surface: Surface, segment: int, along: float, number: int) -> void:
	if b.stray or b.carried_by != null or b.rope != null:
		return
	if not b.clinging:
		if b.cling_wait < 11:
			return
		b.clinging = true
		b.end_mode()
	b.sticks[point] = [surface, segment, along, number]


static func let_go(b: ReferenceBlob) -> void:
	b.clinging = false
	b.cling_wait = 0
	b.sticks.clear()


## After integration, springs and jumps, before contacts.
static func step(sim: ReferenceSim, b: ReferenceBlob) -> void:
	if not b.clinging:
		b.cling_wait += 1
		return
	var n := b.pos.size()
	var most := 3 if n == 8 else 5 if n == 16 else 7
	var numbers := []
	for i in n:
		if b.sticks.has(i) and b.sticks[i][3] not in numbers and numbers.size() < 2:
			numbers.append(b.sticks[i][3])
	var kept := {}
	var runs := []
	for number: int in numbers:
		var run := _run(b, number, most)
		runs.append(run)
		for i: int in run:
			kept[i] = b.sticks[i]
	b.sticks = kept
	if runs.size() == 1 and not runs[0].is_empty():
		_crawl(sim, b, runs[0], most)
	for i: int in b.sticks:
		var at := place_of(sim, b.sticks[i])
		b.pos[i] = at
		b.prev[i] = at


## Neighbouring points on one surface, lowest side first, in ring order.
static func _run(b: ReferenceBlob, number: int, most: int) -> Array:
	var n := b.pos.size()
	var first := -1
	for i in n:
		if b.sticks.has(i) and b.sticks[i][3] == number:
			first = i
			break
	var run := [first]
	var down := true
	var up := true
	while run.size() < most and (down or up):
		if down:
			var i := posmod(run[0] - 1, n)
			down = b.sticks.has(i) and b.sticks[i][3] == number and i not in run
			if down: run.push_front(i)
		if up and run.size() < most:
			var i := posmod(run[-1] + 1, n)
			up = b.sticks.has(i) and b.sticks[i][3] == number and i not in run
			if up: run.push_back(i)
	return run


static func _crawl(sim: ReferenceSim, b: ReferenceBlob, run: Array, most: int) -> void:
	var t := Vector2.ZERO
	for i: int in run:
		t += direction_of(sim, b.sticks[i])
	t = t.normalized()
	var c := t.dot(-sim.up())
	if absf(c) <= 0.2:
		return
	var n := b.pos.size()
	var ahead := c > 0.0
	var front: int = run[0] if ahead else run[-1]
	var next := posmod(front - 1 if ahead else front + 1, n)
	var reach := 3.0 * (1.0 + b.units / 20.0) * (0.55 if n == 32 else 1.0)
	var aim := place_of(sim, b.sticks[front]) + direction_of(sim, b.sticks[front]) * (reach if ahead else -reach)
	var from := b.pos[next]
	var to := from + (aim - from).normalized() * 5.0 * (1.0 + b.units / 10.0)
	var hit := sim.cast(from, to)
	if hit.is_empty() or hit[3] <= 0:
		return
	if run.size() >= most:
		b.sticks.erase(run[-1] if ahead else run[0])
	b.sticks[next] = hit      # It lands exactly on the surface, so it would not count as a contact.


static func place_of(sim: ReferenceSim, stick: Array) -> Vector2:
	if stick[0] == null:
		return sim.point_on(stick[1], stick[2])
	var s: Surface = stick[0]
	return s.points[s.seg_a[stick[1]]] + direction_of(sim, stick) * stick[2]


static func direction_of(sim: ReferenceSim, stick: Array) -> Vector2:
	if stick[0] == null:
		return sim.direction_on(stick[1])
	var s: Surface = stick[0]
	return (s.points[s.seg_b[stick[1]]] - s.points[s.seg_a[stick[1]]]).normalized()
