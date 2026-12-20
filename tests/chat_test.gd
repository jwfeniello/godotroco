extends SceneTree
## Two idle blobs on flat ground: they must talk now and then, and anything the player does must end it.
##   godot --headless --path . --script res://tests/chat_test.gd

func _initialize() -> void:
	var level := LevelData.read(preload("res://game/main.gd").STAGES["2-6"] + ".json")
	var sim := ReferenceSim.new(BlobParams.new())
	level.fill_reference(sim)
	var objects := StageObjects.new(level, sim)
	for x in [-10.0, 30.0]:
		sim.spawn(level.start + Vector2(x, 225), 1)
	var begun := 0
	var ended := 0
	var lasted := []
	var since := 0
	for i in 40000:
		objects.view = Rect2((sim.blobs[0] as ReferenceBlob).core - Vector2(120, 68), Vector2(240, 136))
		var had := objects.chats.size()
		sim.step(0.0)
		if objects.chats.size() > had:
			begun += 1
			since = i
		elif objects.chats.size() < had:
			ended += 1
			lasted.append(i - since)
	var failed := int(begun < 5 or begun - ended > 1)
	# A jump ends one.
	while objects.chats.is_empty() and since < 10000000:
		since += 1
		sim.step(0.0)
	for i in 30:
		sim.step(0.0)
	sim.jump(1.0)
	for i in 3:
		sim.step(0.0)
	var free := sim.blobs.all(func(b: ReferenceBlob) -> bool: return not b.waiting and not b.led and b.expression == "")
	failed += int(not objects.chats.is_empty() or not free)
	print("talks begun %d, ended %d, steps %s, free after a jump: %s" % [begun, ended, lasted.slice(0, 12), free])
	print("%d failed" % failed)
	quit(mini(failed, 1))
