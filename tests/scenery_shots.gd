extends SceneTree
## Renders original scenery, alone or beside real-game screenshots of the same frames.
##   godot --path . --script res://tests/scenery_shots.gd -- at <block> <x> <y> <zoom> <degrees> <out.png> [ticks]
##   godot --path . --script res://tests/scenery_shots.gd -- tour <block+block+...> <out.png> [zoom]
##   godot --path . --script res://tests/scenery_shots.gd -- objects <block> <type+type+...> <out.png> [zoom]
##   godot --path . --script res://tests/scenery_shots.gd -- speed <block+block+...>
##   godot --path . --script res://tests/scenery_shots.gd -- real <block> <run.json> <out.png> <frame+frame+...> <zoom> [clock]
## "tour" draws four places of each level: the start, a third and two thirds of the way through its
## coins, and the goal. "real" draws the recorded blob with our camera, starting at the given zoom, and prints the camera
## that would match each picture best.

const SIZE := Vector2i(1440, 816)
const INSIDE := Vector2i(960, 544)   ## The emulator drew at this size and enlarged the result.
const SMALL := Vector2i(240, 136)
const LATENCY := 1
const PICTURE_LAG := 1           ## A screenshot shows the step before the recorded state.

var port: SubViewport
var small: SubViewport           ## Same world, for fitting.
var small_camera: Camera2D
var view: SceneryView


func _initialize() -> void:
	run.call_deferred()


func run() -> void:
	var args := OS.get_cmdline_user_args()
	port = SubViewport.new()
	port.size = SIZE
	port.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	root.add_child(port)
	small = SubViewport.new()
	small.size = SMALL
	small.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	small.world_2d = port.world_2d
	root.add_child(small)
	small_camera = Camera2D.new()
	small_camera.ignore_rotation = false
	small.add_child(small_camera)
	view = SceneryView.new()
	view.playing = false
	port.add_child(view)
	if args[0] == "speed":
		await speed(args)
		quit()
		return
	if args[0] != "tour":
		load_level(args[1])
	match args[0]:
		"tour": tour(args)
		"objects": objects(args)
		"at": at(args)
		"real": real(args)
	quit()


func load_level(block: String) -> void:
	var t0 := Time.get_ticks_usec()
	if not view.open(block):
		push_error("no scenery for " + block)
	print("%s: %.0f ms, %d canvas items, %d nodes" % [block, (Time.get_ticks_usec() - t0) / 1000.0, view._rids.size(), view.nodes.size()])


## Up to four objects of each type, one type per row.
func objects(args: PackedStringArray) -> void:
	var types := args[2].split("+")
	port.size = SIZE / 2
	var sheet := Image.create(SIZE.x * 2, SIZE.y / 2 * types.size(), false, Image.FORMAT_RGB8)
	var camera := Camera2D.new()
	camera.zoom = Vector2.ONE * (float(args[4]) if args.size() > 4 else 1.0) * port.size.x / 240.0
	port.add_child(camera)
	for row in types.size():
		var found := view.nodes.filter(func(n: Dictionary) -> bool: return n.type == types[row])
		for k in mini(4, found.size()):
			var node: Dictionary = found[k * found.size() / mini(4, found.size())]
			camera.position = view.world_of(node.id).origin
			camera.force_update_scroll()
			for tick in 10:
				view.advance()
			shot()
			sheet.blit_rect(shot(), Rect2i(Vector2i.ZERO, port.size), Vector2i(k * SIZE.x / 2, row * SIZE.y / 2))
	sheet.save_png(args[3])


## Flies through each level at 1920 x 1080 with 20 bodies on screen and times every frame.
func speed(args: PackedStringArray) -> void:
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	small.render_target_update_mode = SubViewport.UPDATE_DISABLED
	port.size = Vector2i(1920, 1080)
	var camera := Camera2D.new()
	port.add_child(camera)
	RenderingServer.viewport_set_measure_render_time(port.get_viewport_rid(), true)
	var bodies: Array[BlobView] = []
	for i in 20:
		var body := BlobView.new()
		body.blob = ReferenceBlob.new(BlobParams.new(), 1)
		body.slot = i
		port.add_child(body)
		bodies.append(body)
	for block in args[1].split("+"):
		load_level(block)
		var coins := view.nodes.filter(func(n: Dictionary) -> bool: return n.type.begins_with("coin_"))
		var view_time := []
		var body_time := []
		var gpu_time := []
		var frame_time := []
		var calls := 0
		for zoom: float in [1.0, 0.5]:
			camera.zoom = Vector2.ONE * zoom * port.size.x / 240.0
			for i in 600:
				var t0 := Time.get_ticks_usec()
				var k := i * (coins.size() - 1) / 600.0
				camera.position = view.world_of(coins[int(k)].id).origin.lerp(view.world_of(coins[int(k) + 1].id).origin, fmod(k, 1.0))
				camera.force_update_scroll()
				for n in 20:
					(bodies[n].blob as ReferenceBlob).place(camera.position + Vector2(n % 5 * 12 - 24, n / 5 * 12 - 18), Vector2.ZERO)
				var t1 := Time.get_ticks_usec()
				view.advance()
				var t2 := Time.get_ticks_usec()
				for body in bodies:
					body.step()
				var t3 := Time.get_ticks_usec()
				await process_frame
				if i > 10:
					view_time.append(t2 - t1)
					body_time.append(t3 - t2)
					frame_time.append(Time.get_ticks_usec() - t0)
					gpu_time.append(RenderingServer.viewport_get_measured_render_time_gpu(port.get_viewport_rid()) * 1000.0)
					calls = maxi(calls, RenderingServer.viewport_get_render_info(port.get_viewport_rid(),
							RenderingServer.VIEWPORT_RENDER_INFO_TYPE_CANVAS, RenderingServer.VIEWPORT_RENDER_INFO_DRAW_CALLS_IN_FRAME))
		print("  ms, median / 99%% / worst: scenery %s, 20 bodies %s, gpu %s, whole frame %s; up to %d draw calls" % [
				spread(view_time), spread(body_time), spread(gpu_time), spread(frame_time), calls])


func spread(times: Array) -> String:
	times.sort()
	return "%.2f / %.2f / %.2f" % [times[times.size() / 2] / 1000.0, times[times.size() * 99 / 100] / 1000.0, times[-1] / 1000.0]


func tour(args: PackedStringArray) -> void:
	var blocks := args[1].split("+")
	var zoom := float(args[3]) if args.size() > 3 else 0.75
	port.size = SIZE / 2
	var sheet := Image.create(SIZE.x * 2, SIZE.y / 2 * blocks.size(), false, Image.FORMAT_RGB8)
	var camera := Camera2D.new()
	camera.zoom = Vector2.ONE * zoom * port.size.x / 240.0
	port.add_child(camera)
	for row in blocks.size():
		load_level(blocks[row])
		var coins := []
		var start := Vector2.ZERO
		var goal := Vector2.ZERO
		for i in view.nodes.size():
			var at_ := view.world_of(view.nodes[i].id).origin
			match view.nodes[i].type:
				"coin_one", "coin_simple": coins.append(at_)
				"start": start = at_
				"shukuhou": goal = at_
		var places := [start, start, start, goal]
		if coins.size() > 3:
			places[1] = coins[coins.size() / 3]
			places[2] = coins[coins.size() * 2 / 3]
		for k in 4:
			camera.position = places[k]
			camera.force_update_scroll()
			for tick in 30:
				view.advance()
			shot()
			sheet.blit_rect(shot(), Rect2i(Vector2i.ZERO, port.size), Vector2i(k * SIZE.x / 2, row * SIZE.y / 2))
	sheet.save_png(args[2])


func shot() -> Image:
	RenderingServer.force_draw(false)
	var image := port.get_texture().get_image()
	image.convert(Image.FORMAT_RGB8)
	return image


func at(args: PackedStringArray) -> void:
	var camera := Camera2D.new()
	camera.ignore_rotation = false
	camera.position = Vector2(float(args[2]), float(args[3]))
	camera.zoom = Vector2.ONE * float(args[4]) * SIZE.x / 240.0
	camera.rotation_degrees = float(args[5])
	port.add_child(camera)
	for i in int(args[7]) if args.size() > 7 else 1:
		view.advance()
	shot()
	shot().save_png(args[6])


func real(args: PackedStringArray) -> void:
	port.size = INSIDE
	var frames: Array = JSON.parse_string(FileAccess.get_file_as_string(args[2])).frames
	var want := Array(args[4].split("+")).map(func(s: String) -> int: return int(s))
	var camera := GameCamera.new()
	port.add_child(camera)
	camera.set_up(view)
	var params := BlobParams.new()
	var controls := ReferenceInput.new(params)
	var blobs := {}
	var views := {}
	var search := args.size() > 6 and args[6] == "search"
	var clock_errors := PackedFloat32Array()
	if search:
		clock_errors.resize(1800)
	elif args.size() > 6:
		view.set_clock(int(args[6]))
	var sheet := Image.create(SIZE.x * 2, SIZE.y * want.size(), false, Image.FORMAT_RGB8)
	for i in range(1, frames.size()):
		var keys: String = frames[i - mini(i, LATENCY)].keys
		controls.update(1.0 / 60.0, keys.contains("L"), keys.contains("R"))
		if i > 1:
			camera.follow(blobs.values(), controls.tilt, controls.charge, keys != "")
		var seen := {}
		for body: Dictionary in frames[i].bodies:
			var id := "%d/%d" % [body.slot, body.size]
			seen[id] = true
			if not blobs.has(id):
				blobs[id] = ReferenceBlob.new(params, int(body.size))
				views[id] = BlobView.new()
				views[id].blob = blobs[id]
				views[id].slot = int(body.slot)
				port.add_child(views[id])
			var b: ReferenceBlob = blobs[id]
			b.pos = ring(body.points)
			b.prev = ring(body.prev)
			b.sync()
			b.windup = windup_at(frames, i) if b.units > 1 else -1
			views[id].step()
		for id: String in blobs.keys():
			if not seen.has(id):
				views[id].free()
				views.erase(id)
				blobs.erase(id)
		var turn := -controls.tilt
		if i == 1:
			camera.start_at(blobs.values()[0].centroid, float(args[5]))
			camera.idle = GameCamera.IDLE_TICKS     # The recordings start after a wait.
		view.dark = windup_at(frames, i) > 0
		view.advance()
		var row := want.find(i + PICTURE_LAG)
		if row < 0:
			continue
		var picture := Image.load_from_file(args[2].replace(".json", "_%04d.png" % want[row]))
		picture.convert(Image.FORMAT_RGB8)
		if search:
			search_clock(picture, camera, i, clock_errors)
			continue
		var at_start := Vector3(camera.position.x, camera.position.y, camera.zoom.x * 240.0 / INSIDE.x)
		var best := match_camera(picture, at_start, turn)
		print("frame %d: picture (%.1f, %.1f) zoom %.3f turn %.1f | camera (%.1f, %.1f) zoom %.3f turn %.1f | error %.1f, best %.1f" % [want[row],
				best[0].x, best[0].y, best[0].z, rad_to_deg(best[0].w), at_start.x, at_start.y, at_start.z, rad_to_deg(turn), best[2], best[1]])
		shot()
		var ours := shot()
		ours.resize(SIZE.x, SIZE.y, Image.INTERPOLATE_BILINEAR)
		sheet.blit_rect(picture, Rect2i(Vector2i.ZERO, SIZE), Vector2i(0, row * SIZE.y))
		sheet.blit_rect(ours, Rect2i(Vector2i.ZERO, SIZE), Vector2i(SIZE.x, row * SIZE.y))
	if search:
		var order := Array(range(clock_errors.size()))
		order.sort_custom(func(a: int, b: int) -> bool: return clock_errors[a] < clock_errors[b])
		for k: int in order.slice(0, 8):
			print("clock %d: error %.2f" % [k * 4, clock_errors[k] / want.size()])
		return
	sheet.save_png(args[3])


## Steps of a split's wind-up done by frame `i`, or -1.
func windup_at(frames: Array, i: int) -> int:
	for steps in range(1, ReferenceSim.WINDUP_STEPS + 1):
		var up := i - steps - ReferenceSim.SPLIT_DELAY - LATENCY     # The first frame with the button up again.
		if up > 0 and frames[up - 1].keys.contains("O") and not frames[up].keys.contains("O"):
			return steps if frames[i].bodies.size() == frames[up].bodies.size() else -1
	return -1


func ring(flat: Array) -> PackedVector2Array:
	var out := PackedVector2Array()
	for i in range(0, flat.size(), 2):
		out.append(Vector2(flat[i], flat[i + 1]))
	return out


## Adds each possible clock's error at this frame to `total`.
func search_clock(picture: Image, camera: Camera2D, frame: int, total: PackedFloat32Array) -> void:
	for node: Dictionary in view.nodes:
		if node.type == "fall_symbol":     # These are random.
			view.set_shown(node.id, false)
	picture.resize(SMALL.x, SMALL.y, Image.INTERPOLATE_TRILINEAR)
	for k in total.size():
		view.set_clock(k * 4 + frame)
		total[k] += difference(picture.get_data(), Vector4(camera.position.x, camera.position.y,
				camera.zoom.x * 240.0 / INSIDE.x, camera.rotation))


## Finds the camera [(x, y, zoom, angle), error] whose picture is closest, outside the HUD and
## speech bubble, then the error at the start.
func match_camera(picture: Image, from: Vector3, turn: float) -> Array:
	var goal := picture.duplicate()
	goal.resize(SMALL.x, SMALL.y, Image.INTERPOLATE_TRILINEAR)
	var data: PackedByteArray = goal.get_data()
	var best := Vector4(from.x, from.y, from.z, turn)
	var error := difference(data, best)
	var first := error
	for step: float in [16.0, 8.0, 4.0, 2.0, 1.0, 0.5, 0.25, 0.12]:
		var better := true
		while better:
			better = false
			for k in 8:
				var move := Vector4.ZERO
				move[k >> 1] = [1.0, 1.0, 0.02, 0.01][k >> 1] * (step if k & 1 else -step)
				var tried := best + move
				var e := difference(data, tried)
				if tried.z > 0.3 and e < error:
					error = e
					best = tried
					better = true
	return [best, error, first]


func difference(goal: PackedByteArray, at_: Vector4) -> float:
	small_camera.position = Vector2(at_.x, at_.y)
	small_camera.zoom = Vector2.ONE * at_.z * SMALL.x / 240.0
	small_camera.rotation = at_.w
	small_camera.force_update_scroll()
	RenderingServer.force_draw(false)
	var image := small.get_texture().get_image()
	image.convert(Image.FORMAT_RGB8)
	var data := image.get_data()
	var sum := 0
	var count := 0
	for y in range(0, 108, 2):
		for x in range(0, 240, 2):
			if (y < 14 and x < 32) or (x > 130 and y > 32):
				continue
			var k := (y * 240 + x) * 3
			sum += absi(data[k] - goal[k]) + absi(data[k + 1] - goal[k + 1]) + absi(data[k + 2] - goal[k + 2])
			count += 1
	return float(sum) / count
