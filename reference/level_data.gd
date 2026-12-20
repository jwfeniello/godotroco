class_name LevelData
extends RefCounted
## A level outline from local_assets/levels (made by tools/import_local_assets.py).

const ROOT := "res://local_assets/levels/"

var name := ""
var bounds := Rect2()
var start := Vector2.ZERO
var has_start := false
var items := {}                           ## Object name without digits -> positions.
var objects := []                         ## Every object, as exported; see the importer.
var events := []
var forward := {}
var friction := ReferenceSim.DEFAULT_FRICTION  ## Of ground without its own. Snow stages differ.
var segments := []                        ## [from, to, friction]
var chains: Array[PackedVector2Array] = []
var closed: Array[bool] = []


static func list() -> PackedStringArray:
	var dir := DirAccess.open(ProjectSettings.globalize_path(ROOT))
	return dir.get_files() if dir else PackedStringArray()


static func read(file: String) -> LevelData:
	var json = JSON.parse_string(FileAccess.get_file_as_string(ProjectSettings.globalize_path(ROOT) + file))
	if not json is Dictionary:
		return null
	var out := LevelData.new()
	out.name = file.get_basename()
	var box: Array = json.bounds
	out.bounds = Rect2(box[0], box[1], box[2], box[3])
	out.objects = json.objects
	out.events = json.events
	out.forward = json.forward
	out.friction = json.get("friction", ReferenceSim.DEFAULT_FRICTION)
	var worlds: Array[Transform2D] = []
	for object: Dictionary in json.objects:
		var local := Transform2D(object.rot, Vector2(object.scale[0], object.scale[1]), 0.0, Vector2.ZERO)
		if object.pos != null:
			local.origin = Vector2(object.pos[0], object.pos[1])
		worlds.append(worlds[object.parent] * local if object.parent >= 0 else local)
		if object.pos == null:
			continue
		var key: String = object.name.rstrip("0123456789")
		var at := worlds[-1].origin
		if key == "start" and not out.has_start:
			out.start = at
			out.has_start = true
		if not out.items.has(key):
			out.items[key] = PackedVector2Array()
		out.items[key].append(at)
	var verts := PackedVector2Array()
	for i in range(0, json.vertices.size(), 2):
		verts.append(Vector2(json.vertices[i], json.vertices[i + 1]))
	# Some levels repeat a corner under several indices, so join by position.
	var same := PackedInt32Array()
	var seen := {}
	for i in verts.size():
		var key := Vector2i((verts[i] * 100.0).round())
		if not seen.has(key):
			seen[key] = i
		same.append(seen[key])
	var next := {}
	var entered := {}
	var spare := []
	for group: Dictionary in json.groups:
		var list_: Array = group.segments
		for i in range(0, list_.size(), 2):
			var a := int(list_[i])
			var b := int(list_[i + 1])
			out.segments.append([verts[a], verts[b], group.friction, int(group.sticky)])
			a = same[a]
			b = same[b]
			if a == b:
				continue
			if next.has(a):
				spare.append([a, b])    # Outlines that touch at a corner.
			else:
				next[a] = b
			entered[b] = true
	# Open chains first, then whatever is left must be loops.
	var heads := next.keys().filter(func(v: int) -> bool: return not entered.has(v))
	for head: int in heads + next.keys():
		if not next.has(head):
			continue
		var points := PackedVector2Array([verts[head]])
		var at := head
		while next.has(at):
			var to: int = next[at]
			next.erase(at)
			at = to
			if at != head:
				points.append(verts[at])
		if points.size() > 1:
			out.chains.append(points)
			out.closed.append(at == head)
	for pair: Array in spare:
		out.chains.append(PackedVector2Array([verts[pair[0]], verts[pair[1]]]))
		out.closed.append(false)
	return out


## The largest closed outline in a mesh record.
static func longest_loop(mesh: Dictionary) -> PackedVector2Array:
	var next := {}
	for group: Dictionary in mesh.groups:
		for i in range(0, group.segments.size(), 2):
			next[int(group.segments[i])] = int(group.segments[i + 1])
	var best := PackedVector2Array()
	while not next.is_empty():
		var at: int = next.keys()[0]
		var loop := PackedVector2Array()
		while next.has(at):
			loop.append(Vector2(mesh.vertices[at * 2], mesh.vertices[at * 2 + 1]))
			var to: int = next[at]
			next.erase(at)
			at = to
		if loop.size() > best.size():
			best = loop
	return best


static func signed_area(points: PackedVector2Array) -> float:
	var total := 0.0
	for i in points.size():
		total += points[i - 1].cross(points[i])
	return total * 0.5


func fill_index(index: TerrainIndex) -> void:
	for i in chains.size():
		var clean := PackedVector2Array()
		for q in chains[i]:
			if clean.is_empty() or q.distance_squared_to(clean[-1]) > 0.0001:
				clean.append(q)
		if clean.size() > 2 or (clean.size() == 2 and not closed[i]):
			index.add_chain(clean, closed[i])


func fill_reference(sim: ReferenceSim) -> void:
	sim.default_friction = friction
	sim.order.set_bounds(bounds.size)
	for s: Array in segments:
		sim.add_segment(s[0], s[1], s[2], s[3])
