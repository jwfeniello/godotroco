extends SceneTree
## Scripted run of the A/B scene on several local levels; saves res://shots/ab_*.png.

var ab: Node
var tick := 0
var stage := 0
var level_files := ["041385984.json", "050593792.json", "055541760.json"]


func _initialize() -> void:
	ab = load("res://demo/ab.tscn").instantiate()
	root.add_child(ab)
	DirAccess.make_dir_recursive_absolute("res://shots")
	FileAccess.open("res://shots/.gdignore", FileAccess.WRITE)
	for node in ["Ours", "Reference"]:
		ab.get_node(node).read_input = false
	physics_frame.connect(_tick)


func _tick() -> void:
	if not ab.is_node_ready():
		return
	if tick == 0:
		var t0 := Time.get_ticks_msec()
		ab.open_level(ab.levels.find(level_files[stage]), 1)
		print("level %s: loaded in %d ms, %d chains, %d not filled" % [ab.level.name, Time.get_ticks_msec() - t0, ab.level.chains.size(), ab.view.unfilled])
	tick += 1
	var phase := tick % 150
	for node in ["Ours", "Reference"]:
		ab.get_node(node).drive(1.0 / 60.0, phase > 125 and phase < 145, tick > 60)
	if tick in [50, 330, 700]:
		_shot("ab_%d_%03d" % [stage, tick])
		for node in ["Ours", "Reference"]:
			var b: SoftBlob = ab.get_node(node).sim.largest()
			print("  t=%3d %-9s x %.0f y %.0f speed %.0f size %d" % [tick, node, b.centroid.x, b.centroid.y, b.velocity().length(), ab.get_node(node).sim.total_units()])
	if tick >= 710:
		tick = 0
		stage += 1
		if stage >= level_files.size():
			quit()


func _shot(file: String) -> void:
	await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png("res://shots/%s.png" % file)
