extends SceneTree
## Plays the real demo scene with scripted input and saves screenshots to res://shots.
## godot --path . --script res://tests/playthrough.gd

var demo: Node
var tick := 0
var shots := 0


func _initialize() -> void:
	demo = load("res://demo/demo.tscn").instantiate()
	root.add_child(demo)
	demo.get_node("World").read_input = false
	DirAccess.make_dir_recursive_absolute("res://shots")
	FileAccess.open("res://shots/.gdignore", FileAccess.WRITE)
	physics_frame.connect(_tick)


func _tick() -> void:
	tick += 1
	var world: BlobWorld = demo.get_node("World")
	var sim := world.sim
	if sim == null or sim.blobs.is_empty():
		return
	var lead := sim.largest()
	if tick == 900 and sim.blobs.size() == 1:
		print("tick 900: whole blob x=%.0f units=%d" % [lead.centroid.x, sim.total_units()])
	if tick == 1000:
		sim.split_all()
	sim.merging = tick > 2300
	# Roll right, with a jump every three seconds until the tunnel.
	var jump := tick < 800 and tick % 180 > 150
	world.drive(1.0 / 60.0, jump, true)
	if tick in [60, 170, 420, 880, 1012, 1200, 1500, 2250, 2700]:
		_shot()
	if tick >= 2700:
		var xs := sim.blobs.map(func(b: SoftBlob) -> int: return int(b.centroid.x))
		print("end: blobs=%d units=%d won=%s x=%s gains=%s" % [sim.blobs.size(), sim.total_units(), demo.won, xs, demo.get_node("Music").gains])
		quit()


func _shot() -> void:
	await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png("res://shots/%04d.png" % tick)
