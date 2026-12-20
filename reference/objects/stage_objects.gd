class_name StageObjects
extends RefCounted
## Everything in a stage apart from the fixed ground: builds the nodes, runs the event
## table, and connects both to ReferenceSim. Follows docs/OBJECTS_SPEC.md.

signal coin_taken(value: int)
signal fruit_taken
signal item_taken(id: int)
signal goal_reached(units: int)
signal stage_failed
signal input_fired(node: StageNode, input: String)          ## For pictures and cameras.
signal thing_changed(node: StageNode, what: String, value: int)

const PASSIVE := ["movingbg", "movenull", "objectBundle", "reference"]

var sim: ReferenceSim
var nodes: Array[StageNode] = []
var by_id := {}
var state := PackedByteArray()      ## One flag per event slot.
var slot_owner := PackedInt32Array()
var slot_name := PackedStringArray()
var forward := {}
var updated: Array[StageNode] = []  ## Nodes that do something each step, parents first.
var moving: Array[StageNode] = []   ## Nodes whose transform can change, parents first.
var affecting: Array[StageNode] = []
var zones: Array[StageNode] = []     ## Gusts, streams and gravity boxes: they act among the contacts.
var driven: Array[StageNode] = []    ## Solid or parent objects the simulation moves.
var elastics: Array[StageNode] = []
var stiff_areas: Array[StageNode] = []
var waters: Array[StageWater.Water] = []
var ropes: Array[StageWater.Rope] = []
var balls: Array[Ball] = []
var shooters: Array[StageEnemies.Shooter] = []
var coins: Array[StageNode] = []
var ticks := 0
var _near_coins := {}               ## Grid cell -> coins that never move.
var surfaces: Array[Surface] = []
enum Intro { NONE, NORMAL, FRIEND }
var intro := Intro.NONE             ## How the stage begins. The tests skip it: everything is ready at once.
var finished_before := true         ## Then there are no lessons.
var talk: StageOpening.Talk        ## The one the level waits for.
var chats: Array[StageOpening.Talk] = []      ## Those that blobs begin by themselves.
var controls := {"tilting": false, "jumped": false, "both": false, "any": true, "pressed": true, "locked": false}   ## Filled in by the game each step.
var view := Rect2(-1e9, -1e9, 2e9, 2e9)               ## What the camera shows.
var fixed_camera: StageTypes.FixedCamera
var _presses := {"left": [], "right": []}             ## Ticks of the latest presses of one tilt button.
var _held := {"left": false, "right": false}
var finished := false
var meal_phase := 0                 ## Fruit is looked for every third step only. The tests set which.
## Bodies sorted by distance: [bodies, steps since it split off]. The first is the main group.
var groups := []
var join_within := 250.0
var join_goal := 250.0
var away := 0                       ## Units inside characters: not lost yet.
var total_fruit := 0
var bounds := Rect2()
var block := ""
var models: SceneryFile:             ## The characters' models: their animations move solid parts too. May be null.
	get:
		if models == null and block:
			models = SceneryFile.read(block + ".lvl")
			block = "" if models == null else block
		return models


func _init(level: LevelData, for_sim: ReferenceSim) -> void:
	sim = for_sim
	block = level.name
	sim.objects = self
	bounds = level.bounds
	for event: Dictionary in level.events:
		state.append(int(event.on))
		slot_owner.append(int(event.to))
		slot_name.append(event.name)
	for key: String in level.forward:
		forward[int(key)] = level.forward[key]
	for i in level.objects.size():
		var data: Dictionary = level.objects[i]
		var node := StageTypes.create(data)
		node.stage = self
		node.index = i
		node.id = data.id
		node.type = data.name
		node.instance = data.path
		node.parent = nodes[data.parent] if data.parent >= 0 else null
		if data.pos != null:
			node.pos = Vector2(data.pos[0], data.pos[1])
		node.rot = data.rot
		node.scale = Vector2(data.scale[0], data.scale[1])
		node.props = data.props
		node.inputs = data["in"]
		node.outputs = data.out
		node.tracks = data.get("tracks", {})
		node.moves = not node.tracks.is_empty() or (node.parent != null and node.parent.moves) or node is StagePlatforms.Rolling
		if not node.tracks.is_empty():
			node.pose(0.0)
		node.place()
		nodes.append(node)
		by_id[node.id] = node
		node.setup(data)
		if node.moves:
			moving.append(node)
		if node is StagePlatforms.Elastic:
			elastics.append(node)
		elif node is StagePlatforms.Mover or node is StagePlatforms.Rolling or node is StagePlatforms.Floating or node is StagePlatforms.Bumper or node is StagePlatforms.VertRider or node is StageEnemies.Biter or node is StageEnemies.Shooter:
			driven.append(node)
	for node in nodes:
		if node is StagePlatforms.VertRider:
			node.late_setup()
	_find_run_boxes()
	for surface in surfaces:
		surface._take_turns(sim.order, true)
	for coin: StageTypes.Coin in coins:
		if not coin.moves and not coin.hidden:
			_near_coins.get_or_add(Vector2i((coin.world.origin / 64.0).floor()), []).append(coin)


## The stage waits until its first blob stands, or until the player has met a new friend.
func begin(how: Intro, before: bool) -> void:
	intro = how
	finished_before = before
	sim.begun = false
	controls.locked = true
	for node in nodes:                 # Switched on in the file only means that control is not off.
		if node is StageTypes.PlayerControl and node.inputs.has("in_start"):
			state[node.inputs.in_start] = 0


## True if the line enters a solid object.
func blocks(from: Vector2, to: Vector2) -> bool:
	var line := Rect2(from, Vector2.ZERO).expand(to)
	for surface in surfaces:
		if surface.touches(line) and surface.blocks(from, to):
			return true
	return false


## An idle blob turns to another one near it. False if nobody is free.
func start_chat(b: ReferenceBlob) -> bool:
	var other: ReferenceBlob = null
	for o: ReferenceBlob in sim.blobs:
		if o != b and not o.stray and not o.busy and not o.waiting and not o.talks and o.staying == 0 and o.held_by == null and o.rope == null \
				and o.core.distance_to(b.core) < (100.0 if other == null else other.core.distance_to(b.core)):
			other = o
	if other:
		chats.append(StageOpening.Talk.new(self, b, other, false))
	return other != null


func someone_stands() -> bool:
	return sim.blobs.any(func(b: ReferenceBlob) -> bool:
		return b.mode == ReferenceBlob.Mode.STAND and b.phase == ReferenceBlob.Phase.PLANTED)


## Boxes are worked out once, from the pose at load. A parent's includes its children's.
func _find_run_boxes() -> void:
	for i in range(nodes.size() - 1, -1, -1):
		var node := nodes[i]
		var key := "shori_box" if node.type in ["area_trigger", "poly_trigger"] else "bounding_box"
		if node is StageTypes.FrontAnim or node is StageTypes.FixedCamera or node is StageOpening.Guide:
			continue                   # They are not in the stage.
		if node.props.has(key) and not node is StageEnemies.Biter:
			var own := node.box(key)
			node.run_box = own.merge(node.run_box) if node.gated else own
			node.gated = true
		if node.gated and node.parent and node.parent.tracks.size() > 0:
			var up := node.parent
			up.run_box = node.run_box.merge(up.run_box) if up.gated else node.run_box
			up.gated = true


## Sets events; nodes that react immediately do so here.
func fire(slots: Array, strength := 0.0, depth := 0) -> void:
	if depth > 24:
		return
	for raw: Variant in slots:
		var slot := int(raw)
		if forward.has(slot):
			fire(forward[slot], strength, depth + 1)
		var to := slot_owner[slot]
		if to >= 0:
			input_fired.emit(nodes[to], slot_name[slot])
		if to >= 0 and nodes[to].signalled(slot_name[slot], strength):
			continue
		state[slot] = 1


## Poses and logic for this step. Runs before blobs meet surfaces.
func update() -> void:
	ticks += 1
	if talk:
		talk.step()
		if talk.over:
			talk = null
	for chat in chats:
		chat.step()
	chats = chats.filter(func(chat: StageOpening.Talk) -> bool: return not chat.over)
	for node in updated:
		if not node.gated or view.intersects(node.run_box):
			node.update()
	for node in moving:
		node.place()
	for surface in surfaces:
		if surface.node.moves and surface.local.size():
			surface.follow(surface.node.world)


func fire_from(id: String, output: String) -> void:
	if by_id.has(id):
		by_id[id].fire(output)


func near_blob(box: Rect2) -> bool:
	for b in sim.blobs:
		if box.grow(100.0).intersects(b.bounds):
			return true
	for ball in balls:
		if ball.awake and box.grow(40.0).intersects(ball.body.bounds):
			return true
	return false


## To be told each step what is held down and the new tilt. Returns the tilt after a fixed camera's pull.
func controlled(left: bool, right: bool, tilt: float) -> float:
	for side: String in _held:
		var down := left if side == "left" else right
		if down and not _held[side] and left != right:
			_presses[side].append(ticks)
			if _presses[side].size() > 5:
				_presses[side].pop_front()
		_held[side] = down
	return fixed_camera.pull(tilt) if fixed_camera else tilt


## The player breaks off a song or the goal: by a jump, by gathering or splitting, or by five quick presses
## of one tilt button. Section 15.12.
func wants_out() -> bool:
	for side: String in _presses:
		var list: Array = _presses[side]
		if list.size() == 5 and ticks - list[0] <= 60:
			return true
	return sim.released_jump or sim.merging or sim.tapped


func affect(b: ReferenceBlob) -> void:
	for node in affecting:
		if node.active:
			node.affect(b)


## Section 13.3 and PHYSICS_SPEC 4.3.1.
func find_rope(b: ReferenceBlob) -> void:
	b.rope_near = Vector2.INF
	if b.rope or b.stray:
		return
	for rope in ropes:
		rope.try_grab(b)
	var best := 50.0
	for rope in ropes:
		if rope.closed or rope.rider or b.wind_locks.has(rope.number) or b.core.distance_to(rope.now[2]) > rope.length * 5.0 + 60.0:
			continue
		for i in 5:
			var q := Geometry2D.get_closest_point_to_segment(b.core, rope.now[i], rope.now[i + 1])
			if q.distance_to(b.core) < best:
				best = q.distance_to(b.core)
				b.rope_near = rope.now[2]      # Measured: it looks at this point, not at the nearest.


func push_in_zones(b: ReferenceBlob) -> void:
	for node in zones:
		if node.active:
			node.affect(b)


func stiffen(b: ReferenceBlob) -> void:
	if b.age <= 2:          # A new body is not affected until its second step (measured).
		return
	for area: StageTypes.Stiffness in stiff_areas:
		if area.holds(b):
			b.assist = area.props.katasa
			b.in_stiff_area = true
			return


func collide(b: ReferenceBlob, start: Vector2) -> void:
	var box := b.zone_box.expand(start)
	for q in b.pos:
		box = box.expand(q)
	var found := {}
	for surface in surfaces:
		if surface.touches(box):
			surface.gather(sim.order, box, found)
	if found.is_empty():
		return
	var turns := PackedInt64Array(found.keys())
	turns.sort()
	var crossed := false
	for turn in turns:
		var surface: Surface = found[turn][0]
		if surface.solid and surface.collide(sim, b, start, found[turn][1]):
			crossed = true
	if crossed:
		b.core += b.crossed_normal


## Coins, falling out of the world, and losing. Runs at the end of the step.
func after_step() -> void:
	var limit := bounds.size * 0.5
	for b: ReferenceBlob in sim.blobs.duplicate():
		if absf(b.centroid.x) > limit.x or absf(b.centroid.y) > limit.y:
			sim._remove(b)
			continue
		if b.stray:
			continue
		var cell := Vector2i((b.centroid / 64.0).floor())
		for y in range(-1, 2):
			for x in range(-1, 2):
				for coin: StageTypes.Coin in _near_coins.get(cell + Vector2i(x, y), []):
					_try_coin(b, coin)
		for coin: StageTypes.Coin in coins:
			if coin.moves or coin.clock >= 0.0:
				_try_coin(b, coin)
	if not finished:
		_sort_groups()
	if not finished and away == 0 and sim.blobs.all(func(b: ReferenceBlob) -> bool: return b.stray):
		finished = true
		stage_failed.emit()
		for node in nodes:
			if node.type == "stagefailed":
				node.fire("out_start")


## Blobs that stay too far from the main group for 10 seconds are lost. Section 11.1.
func _sort_groups() -> void:
	join_within = move_toward(join_within, join_goal, 1.0)
	var loose := sim.blobs.duplicate()
	for group: Array in groups:
		var kept: Array = group[0].filter(func(b: ReferenceBlob) -> bool: return loose.has(b))
		var middle := _middle_of(kept)
		group[0] = kept.filter(func(b: ReferenceBlob) -> bool: return b.centroid.distance_to(middle) <= join_within + 100.0)
		for b: ReferenceBlob in group[0]:
			loose.erase(b)
	groups = groups.filter(func(group: Array) -> bool: return not group[0].is_empty())
	for b: ReferenceBlob in loose:
		var joined := false
		for group: Array in groups:
			if b.centroid.distance_to(_middle_of(group[0])) <= join_within:
				group[0].append(b)
				joined = true
				break
		if not joined:
			groups.append([[b], 0])
	for i in range(groups.size() - 1, 0, -1):
		var group: Array = groups[i]
		if _middle_of(group[0]).distance_to(_middle_of(groups[0][0])) <= join_within:
			groups[0][0].append_array(group[0])
			groups.remove_at(i)
			continue
		group[1] += 1
		if group[1] >= 600:
			for b: ReferenceBlob in group[0]:
				sim._remove(b)
			groups.remove_at(i)


func _middle_of(bodies: Array) -> Vector2:
	var sum := Vector2.ZERO
	var weight := 0
	for b: ReferenceBlob in bodies:
		sum += b.centroid * b.units
		weight += b.units
	return sum / maxi(1, weight)


func _try_coin(b: ReferenceBlob, coin: StageTypes.Coin) -> void:
	if coin.shown() and reaches(b, coin.spot(), coin.radius):
		coin.take()


## True if any ring point's line from the old centre passes within `radius` of `center`
## (pickups and spikes, section 10.1).
static func reaches(b: ReferenceBlob, center: Vector2, radius: float) -> bool:
	if b.core.distance_squared_to(center) > pow(b.rest_radius * 2.5 + radius, 2):
		return false
	for q in b.pos:
		if Geometry2D.get_closest_point_to_segment(center, b.core, q).distance_squared_to(center) <= radius * radius:
			return true
	return false


func units_inside(test: Callable) -> int:
	var count := 0
	for b: ReferenceBlob in sim.blobs:
		if not b.stray and test.call(b.centroid):
			count += b.units
	return count
