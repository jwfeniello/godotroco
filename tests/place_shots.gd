extends SceneTree
## Puts the blob next to something in a stage and saves pictures, to compare with a recording of the same spot.
##   godot --path . --script res://tests/place_shots.gd -- 1-3 <x> <y> 0+40+100 [yellow] [R from frame 0]

var game: StageGame
var want := []
var stage := ""
var at := Vector2.ZERO
var keys := ""


func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	stage = args[0]
	at = Vector2(float(args[1]), float(args[2]))
	want = Array(args[3].split("+")).map(func(s: String) -> int: return int(s))
	game = StageGame.new()
	game.with_opening = false
	game.read_input = false
	if args.size() > 4:
		game.character = args[4]
	if args.size() > 5:
		keys = args[5]
	root.add_child(game)
	DirAccess.make_dir_recursive_absolute("res://shots")
	FileAccess.open("res://shots/.gdignore", FileAccess.WRITE)
	if not game.open(preload("res://game/main.gd").STAGES[stage]):
		push_error("cannot open " + stage)
		quit(1)
		return
	physics_frame.connect(_tick)


func _tick() -> void:
	var i := game.ticks - 140          # The stage's start comes first.
	if i < 0:
		return
	if i == 0:
		var b: ReferenceBlob = game.sim.blobs[0]
		b.place(at, Vector2.ZERO)
		game.camera.target = at
		game.camera.started = true
	game.keys.right = keys == "R"
	game.keys.left = keys == "L"
	if i in want:
		await RenderingServer.frame_post_draw
		root.get_texture().get_image().save_png("res://shots/place_%s_%04d.png" % [stage, i])
	if i > want[-1] + 3:
		quit()
