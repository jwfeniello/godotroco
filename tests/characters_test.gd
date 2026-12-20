extends SceneTree
## Drops blobs onto every character and compares what happens with OBJECTS_SPEC 15.
##   godot --headless --path . --script res://tests/characters_test.gd

var failed := 0
var stages: Dictionary = preload("res://game/main.gd").STAGES


func check(ok: bool, what: String, detail := "") -> void:
	failed += int(not ok)
	print("%-5s %s  %s" % ["ok" if ok else "FAIL", what, detail])


## The first stage with this type: [simulation, node]. Nothing else moves the blob: no ground is loaded.
func find(type: String) -> Array:
	for stage: String in stages:
		var level := LevelData.read(stages[stage] + ".json")
		if not level.objects.any(func(o: Dictionary) -> bool: return o.name == type):
			continue
		var sim := ReferenceSim.new(BlobParams.new())
		sim.idle_enabled = false
		var objects := StageObjects.new(level, sim)
		for node in objects.nodes:
			if node.type == type:
				objects.updated.assign([node])
				objects.affecting.assign([node])
				objects.zones.clear()
				objects.surfaces.assign(objects.surfaces.filter(func(s: Surface) -> bool: return s.node == node))
				return [sim, node, stage]
	return []


func speed(b: ReferenceBlob) -> Vector2:
	var v := Vector2.ZERO
	for i in b.pos.size():
		v += (b.pos[i] - b.prev[i]) / b.pos.size()
	return v


func _initialize() -> void:
	seed(5)
	launcher()
	laugher()
	painter()
	trap()
	lurker()
	blower()
	clinger()
	runaway()
	wall()
	column()
	tongue()
	big_biter()
	biters_are_in_place()
	hop_zone()
	ferry()
	print("%d failed" % failed)
	quit(mini(failed, 1))


func launcher() -> void:
	for units: int in [1, 5]:
		var found := find("chuppa")
		var sim: ReferenceSim = found[0]
		var node: StageCharacters.Launcher = found[1]
		var b: ReferenceBlob = sim.spawn(node.at + Vector2(3, -42 - ReferenceBlob.UNIT * sqrt(units)), units)
		var states := []
		var kick := 0.0
		var shot := 0.0
		for i in 1200:
			var was := speed(b)
			var state := node.state
			sim.step(0.0)
			if node.state != state:
				states.append([state, i])
				if state == node.IDLE: kick = (speed(b) - was).length()
				if state == node.SHOT:
					shot = speed(b).length()
					break
		check(states.map(func(s: Array) -> int: return s[0]) == [0, 1, 2, 3, 4, 5], "launcher goes through its states, size %d" % units, str(states))
		check(absf(kick - 7.0) < 0.6, "kick at the touch, size %d" % units, "%.2f, want 7.0" % kick)
		check(absf(shot - float(node.props.power)) < 0.5, "shot, size %d" % units, "%.2f, want %.1f" % [shot, node.props.power])
		check(sim.total_units() == units and b.held_by == null, "blob is free and whole, size %d" % units)


func laugher() -> void:
	var found := find("kerakera")
	var sim: ReferenceSim = found[0]
	var node: StageNode = found[1]
	var b: ReferenceBlob = sim.spawn(node.world.origin + Vector2(0, -24), 1)
	var most := 0.0
	for i in 60:
		var was := speed(b)
		sim.step(0.0)
		most = maxf(most, was.y - speed(b).y)
	check(b.tickled > 0 and most > 3.9 and most < 6.5, "laugher throws up", "%.2f, want 4 to 5 and a bounce" % most)
	var height := b.centroid.y
	sim.jump(1.0)
	sim.step(0.0)
	check(b.centroid.y > height - 6.0, "no jump while tickled")


func painter() -> void:
	var found := find("unfuku")
	var sim: ReferenceSim = found[0]
	var node: StageCharacters.Painter = found[1]
	node.props.locosplit = 0
	sim.spawn(node.at + Vector2(0, -26), 1)
	sim.spawn(node.at + Vector2(90, -60), 4)
	var lowest := 99
	for i in 900:
		sim.step(0.0)
		lowest = mini(lowest, sim.total_units() + node.stage.away)
		if node.state == node.PAUSE: break
	check(node.state == node.PAUSE and sim.total_units() == 5 and lowest == 5 and node.stage.away == 0, "painter keeps all units", "%d units, state %d" % [sim.total_units(), node.state])
	check(sim.blobs.any(func(b: ReferenceBlob) -> bool: return b.color != ""), "painter changes the colour")


func trap() -> void:
	for pulls: int in [0, 3]:
		var found := find("capricho")
		var sim: ReferenceSim = found[0]
		var node: StageCharacters.Trap = found[1]
		sim.spawn(node.at + Vector2(0, -40), 8)
		for i in 400:
			if node.state == node.CAUGHT and pulls > 0 and i % 20 == 0: sim.jump(0.2)
			sim.step(0.0)
			if node.state == node.SHUT or node.state == node.AWAY: break
		check(sim.total_units() == (8 if pulls else 6), "trap with %d jumps" % pulls, "%d units left" % sim.total_units())


func lurker() -> void:
	var found := find("musukusu")
	var sim: ReferenceSim = found[0]
	var node: StageCharacters.Lurker = found[1]
	node.state = node.WAIT
	sim.spawn(node.at + Vector2(0, -20), 3)
	sim.step(0.0)
	sim.step(0.0)
	check(node.state == node.BITE and sim.total_units() == 2 and node.stage.away == 1, "lurker bites off one unit", "%d left" % sim.total_units())


func blower() -> void:
	var found := find("gamumut")
	var sim: ReferenceSim = found[0]
	var node: StageCharacters.Blower = found[1]
	var b: ReferenceBlob = sim.spawn(node.at + Vector2(-50.0 if node.faces_left() else 50.0, -8), 1)
	var gain := 0.0
	for i in 90:
		var was := speed(b)
		b.pos = b.pos if i > 48 else b.prev.duplicate()      # Held still until it blows.
		sim.step(0.0)
		gain = maxf(gain, absf(speed(b).x - was.x))
	check(absf(gain - 5.0) < 0.3, "blower blows", "%.2f, want 5.0" % gain)
	b.place(node.at + Vector2(0, -32), Vector2.ZERO)
	node.to_state(node.STAND)
	for i in 60:
		sim.step(0.0)
	check(node.state >= node.DYING, "blower is beaten from above")


func clinger() -> void:
	var found := find("kojya")
	var sim: ReferenceSim = found[0]
	var node: StageCharacters.Clinger = found[1]
	var b: ReferenceBlob = sim.spawn(node.at + Vector2(0, -6), 1)
	sim.step(0.0)
	sim.step(0.0)
	check(node.state == node.CLING and b.clingers.size() == 1, "clinger holds on")


func runaway() -> void:
	var found := find("domingo")
	var sim: ReferenceSim = found[0]
	var node: StageCharacters.Runaway = found[1]
	sim.spawn(node.at + Vector2(-13, -4), 1, Vector2(150, 0))
	for i in 12:
		sim.step(0.0)
	check(node.state >= node.HIT, "runaway is knocked off")


## Runs a song event with this many units dropped into its box.
func sing(type: String, units: int, steps: int) -> Array:
	var found := find(type)
	var sim: ReferenceSim = found[0]
	var node: StageCharacters.SongEvent = found[1]
	var fired := []
	node.stage.input_fired.connect(func(n: StageNode, what: String) -> void: fired.append(what))
	var ground := node.places[0].y
	sim.add_segment(Vector2(node.home.x - 400, ground), Vector2(node.home.x + 400, ground), 0.6)
	var area := node.box("event_box")
	for i in units:
		sim.spawn(Vector2(area.get_center().x + (i % 5 - 2) * 9.0, ground - 8.0 - 11.0 * (i / 5)), 1)
	for i in steps:
		sim.step(0.0)
	return [sim, node]


func wall() -> void:
	for units: int in [9, 10]:
		var out := sing("kabenyokki", units, 1720)        # Up to 220 steps until its sleeping clip ends.
		var node: StageCharacters.Singer = out[1]
		var highest := INF
		for q in node.parts[0].points:
			highest = minf(highest, q.y)
		var sunk := highest - (node.home.y - 87.1)
		check((sunk > 126.0) == (units == 10), "wall with %d singers" % units, "sunk %.0f u, want %d" % [sunk, 127 if units == 10 else 0])
		check((out[0] as ReferenceSim).total_units() == units, "nobody is lost, %d singers" % units)
	var found := find("kabenyokki")
	var sim: ReferenceSim = found[0]
	var at: Vector2 = found[1].at
	var b: ReferenceBlob = sim.spawn(at + Vector2(-60, -40), 1, Vector2(240, 0))
	for i in 60:
		sim.step(0.0)
	check(b.centroid.x < at.x - 27.0, "wall stops a fast blob")


func column() -> void:
	var found := find("ikarinyokki")
	var sim: ReferenceSim = found[0]
	var node: StageCharacters.Column = found[1]
	var b: ReferenceBlob = sim.spawn(node.at + Vector2(0, -57), 1)
	var fastest := 0.0
	var at := -1
	for i in 400:
		sim.step(0.0)
		if -speed(b).y > fastest:
			fastest = -speed(b).y
			at = i
	check(fastest > 12.0 and fastest < 15.0, "column throws", "%.1f at step %d, want 13.0 after about 323" % [fastest, at])


func tongue() -> void:
	for hold: bool in [true, false]:
		var found := find("putoragenyo")
		var sim: ReferenceSim = found[0]
		var node: StageCharacters.Tongue = found[1]
		node.stage.ropes.assign([node])
		for i in 40:
			node.update()
		sim.spawn(node.now[5] + Vector2(0, 2), 3)
		var grabbed := false
		for i in (300 if hold else 105):        # Later it would fall back and grab it again.
			grabbed = grabbed or node.rider != null
			if not hold and i in [40, 50, 60, 70, 80]: sim.jump(0.5)      # Only the fifth lets go.
			sim.step(0.0)
		check(grabbed and sim.total_units() == (2 if hold else 3), "tongue, %s" % ["held too long" if hold else "let go in time"], "%d units left" % sim.total_units())


func big_biter() -> void:
	var found := find("ojya")
	var sim: ReferenceSim = found[0]
	var node: StageEnemies.BigBiter = found[1]
	sim.add_segment(node.start + Vector2(-900, 50), node.start + Vector2(900, 50), 0.6)
	for hit in 24:                 # Three times a knock, then a hit while it is dazed.
		if node.doing == StageEnemies.Biter.State.GONE: break
		for b: ReferenceBlob in sim.blobs.duplicate(): sim._remove(b)
		if node.doing == StageEnemies.Biter.State.STRUCK or node.doing == StageEnemies.Biter.State.RISE:
			for i in 500:
				sim.step(0.0)
				if not node.doing in [StageEnemies.Biter.State.STRUCK, StageEnemies.Biter.State.RISE]: break
		sim.spawn(node.at + Vector2(-34, 0), 5, Vector2(300, 0))
		for i in 6: sim.step(0.0)
	check(node.doing == StageEnemies.Biter.State.GONE and node.lives == 0, "big biter is beaten by knocks and hits", "state %d, lives %d" % [node.doing, node.lives])


func biters_are_in_place() -> void:
	for type: String in ["mojya", "bottyoro", "ojya"]:
		var found := find(type)
		var node: StageNode = found[1]
		check(node.start.distance_to(node.file_place().origin) < 0.01 and node.start.length() > 60.0, "%s starts where the level puts it" % type, str(node.start.round()))
	var found := find("mojya")
	var sim: ReferenceSim = found[0]
	var node: StageEnemies.Biter = found[1]
	var died := []
	node.stage.thing_changed.connect(func(_n: StageNode, what: String, _v: int) -> void: died.append(what))
	sim.spawn(node.at + Vector2(-26, 0), 2, Vector2(300, 0))
	for i in 12: sim.step(0.0)
	check(died.has("hit"), "a fast blob beats the small biter", str(died))


func hop_zone() -> void:
	var found := find("kocchi")
	var sim: ReferenceSim = found[0]
	var node: StageNode = found[1]
	var at := node.world.origin
	sim.add_segment(at + Vector2(-600, 0), at + Vector2(600, 0), 0.6)
	var b: ReferenceBlob = sim.spawn(at + Vector2(0, -6), 1)
	var start := b.centroid.x
	for i in 500:
		sim.step(0.0)
	var way := signf(float(node.props.direction))
	check((b.centroid.x - start) * way > 20.0, "hop zone leads on", "%.0f u, way %d" % [b.centroid.x - start, way])


func ferry() -> void:
	var out := sing("kunakuna", 10, 1900)
	var sim: ReferenceSim = out[0]
	var node: StageCharacters.Ferry = out[1]
	check(node.ready, "ferry is ready after the song")
	for b: ReferenceBlob in sim.blobs.duplicate(): sim._remove(b)
	var b: ReferenceBlob = sim.spawn(node.at + Vector2(0, -14), 1)
	var start := node.at
	for i in 260: sim.step(0.0)
	check(node.at.distance_to(start) > 60.0 and b.centroid.distance_to(node.at) < 45.0, "ferry carries its rider", "moved %.0f u, rider %.0f u from it" % [node.at.distance_to(start), b.centroid.distance_to(node.at)])
