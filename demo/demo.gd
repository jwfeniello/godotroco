extends Node2D
## Demo level: roll right, eat fruit to grow, split to pass the low tunnel, reach the flag.

const FRUIT := [Vector2(520, 360), Vector2(800, 395), Vector2(1080, 300), Vector2(1420, 260), Vector2(1800, 385), Vector2(3150, 330)]
const START := Vector2(180, 300)
const GOAL_X := 3900.0

@onready var world: BlobWorld = $World
@onready var camera: Camera2D = $Camera
@onready var music: StemMixer = $Music
@onready var label: Label = $UI/Label

var fruit: Array[Vector2] = []
var won := false
var skins: Array[LocalSkin] = []
var skin_index := -1


func _ready() -> void:
	fruit.assign(FRUIT)
	world.sim.spawn(START, 2)
	camera.position = START
	skins = LocalSkin.load_all()
	if not skins.is_empty():
		use_skin(0)


## Index -1 selects the built-in art.
func use_skin(index: int) -> void:
	skin_index = index
	world.skin = skins[index] if index >= 0 else null
	$Background/Photo.texture = LocalSkin.backdrop if index >= 0 else null
	var original := index >= 0 and LocalSkin.ground_color.a > 0.0
	for node in world.find_children("*", "Path2D", true, false):
		node.fill = LocalSkin.ground_color if original else Color("35506b")
		node.rim = LocalSkin.ground_color.lightened(0.12) if original else Color("8fd6a8")
		node.queue_redraw()


func _unhandled_key_input(event: InputEvent) -> void:
	if not event.is_pressed() or event.is_echo() or skins.is_empty():
		return
	if event.physical_keycode == KEY_T:
		use_skin(0 if skin_index < 0 else -1)
	elif event.physical_keycode == KEY_C:
		use_skin((skin_index + 1) % skins.size())



func _physics_process(_delta: float) -> void:
	for i in range(fruit.size() - 1, -1, -1):
		for b in world.sim.blobs:
			if b.centroid.distance_to(fruit[i]) < b.rest_radius + 18.0:
				world.sim.grow(b)
				fruit.remove_at(i)
				break
	for b: SoftBlob in world.sim.blobs.duplicate():
		if b.centroid.y > 1500.0:
			b.place_circle(START, Vector2.ZERO)
	won = not world.sim.blobs.is_empty()
	for b in world.sim.blobs:
		won = won and b.centroid.x > GOAL_X
	music.follow(world.sim)
	queue_redraw()


func _process(delta: float) -> void:
	var sim := world.sim
	if sim.blobs.is_empty():
		return
	var mean := Vector2.ZERO
	var lo := INF
	var hi := -INF
	for b in sim.blobs:
		mean += b.centroid * b.units / sim.total_units()
		lo = minf(lo, b.centroid.x)
		hi = maxf(hi, b.centroid.x)
	var k := 1.0 - exp(-5.0 * delta)
	camera.position = camera.position.lerp(mean + sim.up() * 60.0, k)
	# The camera turns with gravity, so on screen it is the world that tilts.
	camera.rotation = -sim.tilt
	var zoom := clampf(900.0 / maxf(hi - lo + 300.0, 1.0), 0.6, 1.25)
	camera.zoom = camera.zoom.lerp(Vector2(zoom, zoom), k)
	label.text = "Q / W  tilt     both or Space  charge, release to jump     S  split     hold X  merge%s\nsize %d   blobs %d%s" % [
		"     T  swap art     C  character" if not skins.is_empty() else "",
		sim.total_units(), sim.blobs.size(), "     You made it!" if won else ""]


func _draw() -> void:
	for f in fruit:
		if skin_index >= 0 and LocalSkin.berry:
			draw_texture_rect(LocalSkin.berry, Rect2(f - Vector2(20, 20), Vector2(40, 40)), false)
			continue
		draw_circle(f, 13.0, Color("e8506a"))
		draw_circle(f + Vector2(-4, -4), 4.0, Color("ffd0d8"))
	draw_line(Vector2(GOAL_X, 440), Vector2(GOAL_X, 300), Color.WHITE, 5.0)
	draw_colored_polygon([Vector2(GOAL_X, 300), Vector2(GOAL_X + 60, 320), Vector2(GOAL_X, 340)], Color("e8506a"))
