extends SceneTree
## Checks of the scenery code that need no picture. Needs local_assets/scenery.
##   godot --headless --path . --script res://tests/scenery_tests.gd

var failed := 0


func _initialize() -> void:
	run.call_deferred()


func check(name: String, ok: bool) -> void:
	failed += int(not ok)
	print("%s  %s" % ["ok  " if ok else "FAIL", name])


func run() -> void:
	var view := SceneryView.new()
	view.playing = false
	root.add_child(view)
	check("a missing level is refused", not view.open("000000001"))
	check("stage 1-1 opens", view.open("150765568"))
	# SCENERY_SPEC 3.5: this island turns clockwise once every 4 s.
	var island: Dictionary = view.nodes.filter(func(n: Dictionary) -> bool:
		return n.type == "moving" and n.pos.distance_to(Vector2(-891.3, -720.5)) < 1.0)[0]
	var before := view.world_of(island.id).get_rotation()
	for i in 60:
		view.advance()
	check("the round island turns a quarter clockwise in a second", absf(angle_difference(before, view.world_of(island.id).get_rotation()) - PI / 2) < 0.02)
	for i in 180:
		view.advance()
	check("and is back after four", absf(angle_difference(before, view.world_of(island.id).get_rotation())) < 0.02)

	view.open("047710208")
	var kid := view.nodes.filter(func(n: Dictionary) -> bool: return n.parent >= 0 and n.has("reach"))
	var parent: Dictionary = view.nodes[kid[0].parent]
	view.advance()
	var kid_at := view.world_of(kid[0].id).origin
	var moved := Transform2D(0.0, Vector2(50, 0)) * view.world_of(parent.id)
	view.set_override(parent.id, moved)
	view.advance()
	check("an override moves the object", view.world_of(parent.id).is_equal_approx(moved))
	check("and what hangs from it", view.world_of(kid[0].id).origin.distance_to(kid_at) > 10.0)
	view.clear_override(parent.id)
	view.advance()
	check("and can be taken off", not view.world_of(parent.id).is_equal_approx(moved))
	check("ids may be numbers", view.find(int(view.nodes[0].id)) == 0)
	view.set_override("nothing", Transform2D.IDENTITY)
	view.set_points("nothing", PackedVector2Array())

	view.open("200212480")
	var soft: Dictionary = view.nodes.filter(func(n: Dictionary) -> bool: return n.has("soft"))[0]
	var corners: PackedVector2Array = view.world_of(soft.id) * (soft.soft[1] as PackedVector2Array)
	check("a soft object has collision points", corners.size() > 3)
	view.set_points(soft.id, Transform2D(0.0, Vector2(3, 0)) * corners)
	view.set_points(soft.id, PackedVector2Array())
	for file in DirAccess.get_files_at(ProjectSettings.globalize_path(SceneryFile.ROOT)):
		if file.get_extension() == "lvl":
			var opened := view.open(file.get_basename())
			view.advance()
			var finite := true
			for node: Dictionary in view.nodes:
				finite = finite and view.world_of(node.id).is_finite()
			if not opened or not finite:
				check(file, false)
	check("every imported level opens", true)
	for name in BlobView.CHARACTERS:
		var body := BlobView.new()
		body.character = name
		body.blob = ReferenceBlob.new(BlobParams.new(), 20)
		(body.blob as ReferenceBlob).place(Vector2.ZERO, Vector2.ZERO)
		root.add_child(body)
		for clip: Array in BlobView.face_file(name).data.bundles[0].clips:
			body.play(clip[0])
			for i in 5:
				body.step()
		check("drawing leaves the body alone", body.blob.pos[0].is_equal_approx(Vector2(0, -body.blob.rest_radius)))
		check("%s has 23 clips and every face part" % name, BlobView.face_file(name).data.bundles[0].clips.size() == 23 and body._parts.size() == 9)
		body.free()
	view.free()
	print("%d failed" % failed)
	quit(mini(failed, 1))
