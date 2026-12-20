extends SceneTree
## The full game beside the real one: starts from a recording's first frames, replays its
## input, and puts our picture next to the screenshot of the same frame.
##   godot --path . --script res://tests/side_by_side.gd -- 1-1 <run.json> <out.png> <frame+frame+...>

const C := preload("res://tests/compare_emu.gd")


func _initialize() -> void:
	run.call_deferred()


func run() -> void:
	var args := OS.get_cmdline_user_args()
	var frames: Array = JSON.parse_string(FileAccess.get_file_as_string(args[1])).frames
	var want := Array(args[3].split("+")).map(func(s: String) -> int: return int(s))
	var port := SubViewport.new()
	port.size = Vector2i(960, 544)
	port.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	root.add_child(port)
	var game := StageGame.new()
	game.with_opening = false
	game.read_input = false
	port.add_child(game)
	game.open(preload("res://game/main.gd").STAGES[args[0]])
	game.set_physics_process(false)
	game.sim.idle_enabled = false
	game.sim.blobs.clear()
	var start := C.start_from(LevelData.read(game.block + ".json"), frames)
	for b: ReferenceBlob in start.blobs:
		b.id += 1000     # Pictures are kept by id, and the stage's own blob had the first ones.
		game.sim.blobs.append(b)
	game.camera.start_at(game.sim.largest().centroid)
	var sheet := Image.create(1920, 544 * want.size(), false, Image.FORMAT_RGB8)
	for i in range(2, frames.size()):
		var keys: String = frames[i - 1].keys
		game.keys = {"left": keys.contains("L"), "right": keys.contains("R"), "button": keys.contains("O")}
		game._physics_process(1.0 / 60.0)
		var row := want.find(i)
		if row < 0:
			continue
		for wait in 3:
			await RenderingServer.frame_post_draw
		var real := Image.load_from_file(args[1].replace(".json", "_%04d.png" % i))
		real.resize(960, 544, Image.INTERPOLATE_LANCZOS)
		real.convert(Image.FORMAT_RGB8)
		var ours := port.get_texture().get_image()
		ours.convert(Image.FORMAT_RGB8)
		sheet.blit_rect(real, Rect2i(0, 0, 960, 544), Vector2i(0, row * 544))
		sheet.blit_rect(ours, Rect2i(0, 0, 960, 544), Vector2i(960, row * 544))
	sheet.save_png(args[2])
	quit()
