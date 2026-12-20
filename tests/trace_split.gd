extends SceneTree
const C := preload("res://tests/compare_emu.gd")
func _initialize() -> void:
	var level := LevelData.read("150765568.json")
	var frames: Array = JSON.parse_string(FileAccess.get_file_as_string("D:/ppsspp-ab/runs/s2_split.json")).frames
	var sim := C.start_from(level, frames)
	sim.idle_enabled = false
	for i in range(2, 64):
		sim.split_button(String(frames[i - 1].keys).contains("O"))
		sim.step(0.0)
		if i < 23 or (i > 30 and i < 50): continue
		var line := "%d " % i
		for body: Dictionary in frames[i].bodies:
			var p := C.points_of(body)
			var b := Rect2(p[0], Vector2.ZERO)
			for q in p: b = b.expand(q)
			line += " real%d %s %s" % [int(body.size), C.middle(p).snapped(Vector2(.01,.01)), b.size.snapped(Vector2(.01,.01))]
		for b in sim.blobs:
			line += " | ours%d %s %s" % [b.units, b.centroid.snapped(Vector2(.01,.01)), b.bounds.size.snapped(Vector2(.01,.01))]
		print(line)
	quit()
