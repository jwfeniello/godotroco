extends Node2D
## Runs this project's solver and the reference solver on the same level with the
## same input. Needs local_assets/ (tools/import_local_assets.py).

const SCREEN_UNITS := 240.0      ## World units across the screen at zoom 1.
const FRUIT := ["mi_one_normal", "mi_S_normal", "mi_one_futaba", "mi_S_futaba"]

@onready var view: LevelView = $View
@onready var ours: BlobWorld = $Ours
@onready var theirs: BlobWorld = $Reference
@onready var camera: Camera2D = $Camera
@onready var label: Label = $UI/Label
@onready var music: StemMixer = $Music

var levels := PackedStringArray()
var level: LevelData
var level_index := 0
var focus: BlobWorld
var ghost := true
var skins: Array[LocalSkin] = []
var skin_index := 0
var coins := PackedVector2Array()
var fruit := PackedVector2Array()
var collected := 0


func _enter_tree() -> void:
	# Same feel as the demo, resized so that a one-unit blob matches the level scale.
	$Ours.params = BlobParams.new().scaled(ReferenceBlob.UNIT / BlobParams.new().unit_radius)
	$Reference.params = $Ours.params


func _ready() -> void:
	focus = theirs
	levels = LevelData.list()
	skins = LocalSkin.load_all()
	if levels.is_empty():
		label.text = "No local levels. Run: python tools/import_local_assets.py your.iso"
		set_physics_process(false)
		set_process(false)
		return
	if LocalSkin.ground_color.a > 0.0:
		view.solid = LocalSkin.ground_color
	view.sky = LocalSkin.sky_color
	RenderingServer.set_default_clear_color(view.sky)
	var first := levels.find("041385984.json")
	open_level(maxi(first, 0), 1)
	_apply_skin()


## Opens the next level from `index`, in direction `way`, that has a player start.
func open_level(index: int, way: int) -> void:
	for i in levels.size():
		level_index = posmod(index + i * way, levels.size())
		level = LevelData.read(levels[level_index])
		if level and level.has_start:
			break
	view.show_level(level)
	var index_a := ours.sim.terrain
	index_a.clear()
	index_a.cell = 8.0
	index_a.margin = 5.0
	level.fill_index(index_a)
	var reference: ReferenceSim = theirs.sim
	reference.clear_terrain()
	level.fill_reference(reference)
	restart()


func restart() -> void:
	coins = level.items.get("coin_one", PackedVector2Array()).duplicate()
	fruit = PackedVector2Array()
	for key: String in FRUIT:
		fruit.append_array(level.items.get(key, PackedVector2Array()))
	collected = 0
	for world: BlobWorld in [ours, theirs]:
		world.sim.blobs.clear()
		world.sim.spawn(level.start, 1)
		world.controls.tilt = 0.0
	camera.position = level.start


## Puts the other solver's blobs where the focused ones are.
func sync_other() -> void:
	var other := ours if focus == theirs else theirs
	other.sim.blobs.clear()
	for b in focus.sim.blobs:
		other.sim.spawn(b.centroid, b.units, b.velocity())
	other.controls.tilt = focus.controls.tilt


func _apply_skin() -> void:
	for world: BlobWorld in [ours, theirs]:
		world.skin = skins[skin_index] if skin_index >= 0 and not skins.is_empty() else null


func _unhandled_key_input(event: InputEvent) -> void:
	if not event.is_pressed() or event.is_echo() or level == null:
		return
	match event.physical_keycode:
		KEY_M: focus = ours if focus == theirs else theirs
		KEY_G: ghost = not ghost
		KEY_N: sync_other()
		KEY_R: restart()
		KEY_BRACKETLEFT: open_level(level_index - 1, -1)
		KEY_BRACKETRIGHT: open_level(level_index + 1, 1)
		KEY_T:
			skin_index = 0 if skin_index < 0 else -1
			_apply_skin()
		KEY_C:
			if not skins.is_empty():
				skin_index = (skin_index + 1) % skins.size()
				_apply_skin()


func _physics_process(_delta: float) -> void:
	# Only the focused side collects, but both sides grow, so that they stay comparable.
	for b: SoftBlob in focus.sim.blobs.duplicate():
		for i in range(coins.size() - 1, -1, -1):
			if b.centroid.distance_squared_to(coins[i]) < pow(b.rest_radius + 3.0, 2):
				coins.remove_at(i)
				collected += 1
		for i in range(fruit.size() - 1, -1, -1):
			if b.centroid.distance_squared_to(fruit[i]) < pow(b.rest_radius + 5.0, 2):
				fruit.remove_at(i)
				for world: BlobWorld in [ours, theirs]:
					var lead := world.sim.largest()
					if lead:
						world.sim.grow(lead)
	for world: BlobWorld in [ours, theirs]:
		for b: SoftBlob in world.sim.blobs.duplicate():
			if not level.bounds.has_point(b.centroid):
				world.sim.blobs.erase(b)
		if world.sim.blobs.is_empty():
			world.sim.spawn(level.start, 1)
	music.follow(focus.sim)


func _process(delta: float) -> void:
	var other := ours if focus == theirs else theirs
	other.visible = ghost
	other.modulate.a = 0.35
	focus.modulate.a = 1.0
	focus.z_index = 1
	other.z_index = 0
	var mean := Vector2.ZERO
	for b in focus.sim.blobs:
		mean += b.centroid * b.units / focus.sim.total_units()
	camera.position = camera.position.lerp(mean, 1.0 - exp(-8.0 * delta))
	camera.rotation = -focus.sim.tilt
	camera.zoom = Vector2.ONE * get_viewport_rect().size.x / SCREEN_UNITS
	label.text = "\n".join([
		"Q / W tilt    both or Space jump    S split    hold X gather",
		"M swap solver    N sync them    G ghost    R restart    [ ] level    T art    C character",
		"level %s    berries %d    size %d" % [level.name, collected, focus.sim.total_units()],
		_stats(theirs, "REFERENCE"), _stats(ours, "OURS     ")])
	queue_redraw()


func _stats(world: BlobWorld, title: String) -> String:
	var b := world.sim.largest()
	return "%s %s  x %7.1f  y %7.1f  speed %5.1f u/s  tilt %+5.1f  %s" % [">" if world == focus else "  ", title,
		b.centroid.x, b.centroid.y, b.velocity().length(), rad_to_deg(world.sim.tilt),
		"ground" if b.is_grounded() else "air"]


func _draw() -> void:
	var shown := Rect2(camera.position, Vector2.ZERO).grow(170.0)
	for q in coins:
		if shown.has_point(q):
			if LocalSkin.berry and skin_index >= 0:
				draw_texture_rect(LocalSkin.berry, Rect2(q - Vector2(4, 4), Vector2(8, 8)), false)
			else:
				draw_circle(q, 3.0, Color("e8506a"))
	for q in fruit:
		if shown.has_point(q):
			draw_circle(q, 5.0, Color("ff9f1c"))
	for q: Vector2 in level.items.get("goalhole", PackedVector2Array()) if level else PackedVector2Array():
		draw_arc(q, 10.0, 0.0, TAU, 32, Color.WHITE, 2.0)
