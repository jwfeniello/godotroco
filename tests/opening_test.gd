extends SceneTree
## Plays how stages begin, through the whole game: the wait until the first blob stands, and the meeting with a
## new friend. Prints when what happens. SHOTS=<steps> saves a picture so often to shots/. Without arguments it checks all five meetings and five ordinary stages.
##   godot --headless --path . --script res://tests/opening_test.gd [-- stage...]

const Main := preload("res://game/main.gd")


func _initialize() -> void:
	await process_frame
	var failed := 0
	var wanted := OS.get_cmdline_user_args()
	for stage in wanted if wanted else PackedStringArray(["2-1", "2-6", "3-3", "3-8", "4-5", "1-2", "1-8", "2-2", "4-2", "5-8"]):
		failed += int(not await play(stage, not wanted.is_empty()))
	print("%d failed" % failed)
	quit(mini(failed, 1))


func play(stage: String, telling: bool) -> bool:
	var game := StageGame.new()
	game.read_input = false
	var meets: bool = Main.NEW_FRIENDS.has(stage)
	if meets:
		game.friend_of = Main.character_for(Main.STAGES.keys()[Main.STAGES.keys().find(stage) - 1])
	game.character = Main.character_for(stage)
	root.add_child(game)
	if not game.open(Main.STAGES[stage]):
		return false
	game.set_physics_process(false)
	await process_frame
	var log := []
	var ticks := [0]
	game.objects.input_fired.connect(func(n: StageNode, what: String) -> void:
		if n.type in ["sousa", "frontanim", "kocchi", "tutorialmuimui", "cball_detect_area", "petton_create", "stay_area", "anim_camera", "stageready"]:
			log.append("%d %s.%s" % [ticks[0], n.type, what]))
	var talked := [-1, -1]
	var guide := -1
	var pressed := -1
	var free := -1
	var two := 0
	for i in 2400:
		ticks[0] = i
		game.keys.left = guide >= 0 and i == guide + 200
		game._physics_process(1.0 / 60.0)
		two = maxi(two, game.sim.blobs.size())
		if OS.has_environment("SHOTS") and i % int(OS.get_environment("SHOTS")) == 0:      # In a window only.
			await process_frame
			await RenderingServer.frame_post_draw
			root.get_texture().get_image().save_png("shots/open_%s_%04d.png" % [stage, i])
		if game.objects.talk and talked[0] < 0:
			talked[0] = i
		if game.objects.talk == null and talked[0] >= 0 and talked[1] < 0:
			talked[1] = i
		for node in game.objects.nodes:
			if node is StageOpening.Guide and node.state == StageOpening.Guide.HERE and guide < 0:
				guide = i
		if game.keys.left:
			pressed = i
		if free < 0 and game.sim.begun and not game.objects.controls.locked:
			free = i
			break
		if telling and i % 30 == 0:
			print("f%d %s" % [i, game.sim.blobs.map(func(b: ReferenceBlob) -> String: return "%s %s m%d p%d %s%s" % [b.kind if b.kind else "new", b.core.round(), b.mode, b.phase, b.clip, " joy" if b.joy else ""])])
	var ok := free >= 0 and game.sim.blobs.size() == 1 and (not meets or two == 2 and (game.sim.blobs[0] as ReferenceBlob).kind == "")
	print("%s %s: talk %s, guide %d, pressed %d, control at %d, left %s" % ["ok  " if ok else "FAIL", stage, talked, guide, pressed, free,
			game.sim.blobs.map(func(b: ReferenceBlob) -> String: return b.kind if b.kind else game.character)])
	if telling:
		print(log)
	game.queue_free()
	await process_frame
	return ok
