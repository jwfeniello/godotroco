extends "res://tests/compare_emu.gd"
## Plays the finale of 5-8 by placing the blob at each button, as tools did in the real game, and checks that
## the world turns twice and the stage is won.
##   godot --headless --path . --script res://tests/finale_test.gd

const STEPS := [["door1", Vector2(197, -758), 20, 75], ["button1", Vector2(197, -766), 20, 30], ["turned1", null, 0, 360],
		["door2", Vector2(-617, 2023), 20, 75], ["button2", Vector2(-607, 2023), 20, 30], ["turned2", null, 0, 360],
		["upper", Vector2(647, -92), 20, 60], ["lower", Vector2(647, -373), 20, 60], ["launcher", Vector2(700, -233), 20, 90], ["thrown", null, 0, 60, true],
		["doors", Vector2(547, -240), 20, 80], ["last", Vector2(521, -233), 20, 60], ["won", null, 0, 420]]


func _initialize() -> void:
	var level := LevelData.read(preload("res://game/main.gd").STAGES["5-8"] + ".json")
	var sim := ReferenceSim.new(BlobParams.new())
	level.fill_reference(sim)
	var objects := StageObjects.new(level, sim)
	for node in objects.nodes:
		if node is StageEnemies.Biter:
			objects.updated.erase(node)          # One bite would end the run.
	var won := [false]
	objects.goal_reached.connect(func(_n: int) -> void: won[0] = true)
	var fired := []
	var turns := []
	var top := INF                        # "Up" is -x in the last room.
	objects.input_fired.connect(func(n: StageNode, what: String) -> void:
		if n.type in ["transition", "switch1kai", "world_rotate", "stagecleared", "countdown", "sousa"]:
			fired.append("%d %d %s.%s" % [objects.ticks, n.index, n.type, what]))
	var b: ReferenceBlob = sim.spawn(level.start, 1)
	for i in 60:
		sim.step(0.0)
	for row: Array in STEPS:
		fired.clear()
		if sim.blobs.is_empty():
			print("no blob left before ", row[0])
			break
		b = sim.blobs[0]
		if row[1] != null:
			b.place(row[1], Vector2.ZERO)
		for i in row[2] + row[3]:
			if i < row[2]:
				b.place(row[1], Vector2.ZERO)
			look(sim)
			if row.size() > 4 and i % 12 == 8 and i < 40:
				sim.jump(3.0 / 7.0)           # Both buttons held for 8 steps, then let go.
			sim.step(0.0)
			if sim.blobs.is_empty():
				break
			b = sim.blobs[0]
			if row[0] == "thrown":
				top = minf(top, b.core.x)
		turns.append(roundi(rad_to_deg(sim.world_turn)))
		print("%-9s blob %s  turn %.0f  won %s  %s" % [row[0], b.centroid.round(), rad_to_deg(sim.world_turn), won[0], fired.slice(0, 14)])
	var ok: bool = -90 in turns and 90 in turns and won[0]
	print("thrown up to x = %.0f" % top)
	print("%d failed" % int(not ok))
	quit(int(not ok))
