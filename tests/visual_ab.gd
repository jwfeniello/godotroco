extends SceneTree
## Puts real-game screenshots beside this project's render of the same frames.
## The white outline is the real blob's recorded shape, drawn over ours.
##   godot --path . --script res://tests/visual_ab.gd -- <level> <run.json> <out.png> <frame+frame+...>

class Overlay extends Node2D:
	var ring := PackedVector2Array()
	func _draw() -> void:
		if ring.size() > 2:
			draw_polyline(ring + PackedVector2Array([ring[0]]), Color.WHITE, 0.6, true)

const LATENCY := 1
const SIZE := Vector2i(960, 544)


func _initialize() -> void:
	run.call_deferred()


func points_of(frame: Dictionary) -> PackedVector2Array:
	var out := PackedVector2Array()
	for i in range(0, frame.points.size(), 2):
		out.append(Vector2(frame.points[i], frame.points[i + 1]))
	return out


func run() -> void:
	var args := OS.get_cmdline_user_args()
	var level := LevelData.read(args[0] + ".json")
	var frames: Array = JSON.parse_string(FileAccess.get_file_as_string(args[1])).frames
	var want := Array(args[3].split("+")).map(func(s: String) -> int: return int(s))
	var skins := LocalSkin.load_all()
	var port := SubViewport.new()
	port.size = SIZE
	port.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	root.add_child(port)
	var sky := ColorRect.new()
	sky.color = LocalSkin.sky_color
	sky.size = Vector2(20000, 20000)
	sky.position = -sky.size / 2.0
	var view := LevelView.new()
	view.sky = LocalSkin.sky_color
	view.solid = Color("ff8000")
	view.show_level(level)
	var world := BlobWorld.new()
	world.reference = true
	world.read_input = false
	world.set_physics_process(false)
	var overlay := Overlay.new()
	var camera := Camera2D.new()
	camera.ignore_rotation = false
	camera.zoom = Vector2.ONE * SIZE.x / 240.0
	for node: Node in [sky, view, world, overlay, camera]:
		port.add_child(node)
	world.set_physics_process(false)
	world.skin = skins[0] if skins else null
	level.fill_reference(world.sim)
	var b: ReferenceBlob = world.sim.spawn(Vector2.ZERO, 1)
	b.pos = points_of(frames[1])
	b.prev = points_of(frames[0])
	b.contacts = 2
	b.contact_sum = Vector2(0, -1)
	b.sync()
	var sheet := Image.create(SIZE.x * 2, SIZE.y * want.size(), false, Image.FORMAT_RGB8)
	for i in range(2, frames.size()):
		var keys: String = frames[i - mini(i, LATENCY)].keys
		world.drive(1.0 / 60.0, keys.contains("L"), keys.contains("R"))
		world.sim.step(1.0 / 60.0)
		var row := want.find(i)
		if row < 0:
			continue
		overlay.ring = points_of(frames[i])
		camera.position = world.sim.blobs[0].centroid
		camera.rotation = -world.sim.tilt
		camera.reset_smoothing()
		world.queue_redraw()
		overlay.queue_redraw()
		for wait in 3:
			await RenderingServer.frame_post_draw
		var real := Image.load_from_file(args[1].replace(".json", "_%04d.png" % i))
		real.resize(SIZE.x, SIZE.y, Image.INTERPOLATE_LANCZOS)
		real.convert(Image.FORMAT_RGB8)
		var ours := port.get_texture().get_image()
		ours.convert(Image.FORMAT_RGB8)
		sheet.blit_rect(real, Rect2i(Vector2i.ZERO, SIZE), Vector2i(0, row * SIZE.y))
		sheet.blit_rect(ours, Rect2i(Vector2i.ZERO, SIZE), Vector2i(SIZE.x, row * SIZE.y))
		print("frame %d: centres differ by %.2f units" % [i, SoftBlobMath.middle(overlay.ring).distance_to(world.sim.blobs[0].centroid)])
	sheet.save_png(args[2])
	quit()


class SoftBlobMath:
	static func middle(points: PackedVector2Array) -> Vector2:
		var sum := Vector2.ZERO
		for q in points:
			sum += q
		return sum / points.size()
