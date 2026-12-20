extends SceneTree
## Plays the real game scene with a scripted roll to the right and saves pictures.
##   godot --path . --script res://tests/game_shots.gd -- 1-1 120+400+800 [yellow]

var game: StageGame
var want := []
var stage := "1-1"


func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	stage = args[0]
	want = Array(args[1].split("+")).map(func(s: String) -> int: return int(s))
	game = StageGame.new()
	game.with_opening = false
	game.read_input = false
	if args.size() > 2:
		game.character = args[2]
	root.add_child(game)
	DirAccess.make_dir_recursive_absolute("res://shots")
	FileAccess.open("res://shots/.gdignore", FileAccess.WRITE)
	var t0 := Time.get_ticks_msec()
	if not game.open(preload("res://game/main.gd").STAGES[stage]):
		push_error("cannot open " + stage)
		quit(1)
		return
	print("%s opened in %d ms" % [stage, Time.get_ticks_msec() - t0])
	physics_frame.connect(_tick)


func _tick() -> void:
	var i := game.ticks
	game.keys.right = i > 60
	game.keys.left = i % 110 > 96
	game.keys.button = i > 560 and i % 400 > 250
	if i in want:
		_shot(i)
	if i > want[-1] + 5:
		print("units %d  coins %d  fps %d  at %s" % [game.sim.total_units(), game.coins, Engine.get_frames_per_second(), game.sim.largest().centroid.round() if game.sim.largest() else "-"])
		quit()


func _shot(i: int) -> void:
	await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png("res://shots/game_%s_%04d.png" % [stage, i])
