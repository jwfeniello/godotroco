class_name BlobWorld
extends Node2D
## Owns the simulation, reads input, and draws the blobs.
## Add SplineTerrain nodes anywhere below this node.

@export var params: BlobParams
@export var body_color := Color("f7b548")
@export var read_input := true
@export var reference := false   ## Use ReferenceSim instead of this project's solver.

var sim: BlobSim
var skin: LocalSkin          ## Optional textures; see LocalSkin.
var controls: TiltInput


func _ready() -> void:
	if params == null:
		params = BlobParams.new()
	sim = ReferenceSim.new(params) if reference else BlobSim.new(params)
	controls = ReferenceInput.new(params) if reference else TiltInput.new(params)
	rebuild_terrain()


func rebuild_terrain() -> void:
	sim.terrain.clear()
	for node in find_children("*", "Path2D", true, false):
		if node is SplineTerrain:
			node.register(sim.terrain)


func _physics_process(delta: float) -> void:
	if read_input:
		var left := Input.is_physical_key_pressed(KEY_Q) or Input.is_physical_key_pressed(KEY_LEFT) \
				or Input.is_joy_button_pressed(0, JOY_BUTTON_LEFT_SHOULDER)
		var right := Input.is_physical_key_pressed(KEY_W) or Input.is_physical_key_pressed(KEY_RIGHT) \
				or Input.is_joy_button_pressed(0, JOY_BUTTON_RIGHT_SHOULDER)
		if Input.is_physical_key_pressed(KEY_SPACE):
			left = true
			right = true
		sim.merging = Input.is_physical_key_pressed(KEY_X) or Input.is_joy_button_pressed(0, JOY_BUTTON_B)
		drive(delta, left, right)
	sim.step(delta)
	queue_redraw()


func drive(delta: float, left: bool, right: bool) -> void:
	var strength := controls.update(delta, left, right)
	sim.tilt = controls.tilt
	sim.charge = controls.charge
	if strength >= 0.0:
		sim.jump(strength)


func _unhandled_input(event: InputEvent) -> void:
	if not read_input or not event.is_pressed() or event.is_echo():
		return
	if (event is InputEventKey and event.physical_keycode == KEY_S) \
			or (event is InputEventJoypadButton and event.button_index == JOY_BUTTON_X):
		sim.split_all()


func _draw() -> void:
	for b in sim.blobs:
		_draw_blob(b)


func _draw_blob(b: SoftBlob) -> void:
	var ring := PackedVector2Array()
	var tint := skin.body_color if skin else body_color
	var n := b.pos.size()
	for i in n:
		for t in [0.0, 0.34, 0.67]:
			ring.append(b.pos[i].cubic_interpolate(b.pos[(i + 1) % n], b.pos[i - 1], b.pos[(i + 2) % n], t))
	# A fan cannot fail the way polygon triangulation can on a badly squashed ring.
	var verts := PackedVector2Array([b.centroid])
	var colors := PackedColorArray([tint if skin else tint.lightened(0.35)])
	var tris := PackedInt32Array()
	var count := ring.size()
	for i in count:
		verts.append(ring[i])
		colors.append(tint)
		tris.append_array([0, i + 1, (i + 1) % count + 1])
	RenderingServer.canvas_item_add_triangle_array(get_canvas_item(), tris, verts, colors)
	if skin:
		skin.draw_on(b, get_canvas_item())
		return
	ring.append(ring[0])
	draw_polyline(ring, tint.darkened(0.45), params.unit_radius * 0.125, true)
	var r := params.unit_radius * pow(b.units, 0.35)
	var look := (b.velocity() * 0.004).limit_length(1.0) * r * 0.06
	for side: float in [-1.0, 1.0]:
		var eye := b.centroid + Vector2(side * r * 0.3, -r * 0.15).rotated(b.angle)
		draw_circle(eye, r * 0.17, Color.WHITE)
		draw_circle(eye + look, r * 0.09, Color("2b2030"))
