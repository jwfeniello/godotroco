extends Node
## Entry point: the 40 stages if local assets were imported, otherwise the built-in demo.
## Optional command line after "--": a stage such as 2-3, and a character colour.

const STAGES := {
	"1-1": "150765568", "1-2": "197165056", "1-3": "039944192", "1-4": "125698048", "1-5": "045219840", "1-6": "053805056", "1-7": "069337088", "1-8": "095092736",
	"2-1": "151781376", "2-2": "058490880", "2-3": "067862528", "2-4": "127008768", "2-5": "175046656", "2-6": "118652928", "2-7": "055541760", "2-8": "096665600",
	"3-1": "060489728", "3-2": "047710208", "3-3": "176521216", "3-4": "130088960", "3-5": "050593792", "3-6": "072384512", "3-7": "041385984", "3-8": "090570752",
	"4-1": "173703168", "4-2": "195690496", "4-3": "121077760", "4-4": "070680576", "4-5": "127991808", "4-6": "052363264", "4-7": "062488576", "4-8": "093159424",
	"5-1": "153944064", "5-2": "194281472", "5-3": "042729472", "5-4": "131104768", "5-5": "117112832", "5-6": "046202880", "5-7": "066191360", "5-8": "200212480"}

## Who joins where. From there on a stage is played with the latest one, unless C chose another.
const NEW_FRIENDS := {"2-1": "pink", "2-6": "blue", "3-3": "red", "3-8": "black", "4-5": "green"}
const PROGRESS := "user://progress.cfg"

var stage := "1-1"
var chosen := ""
var finished := {}             ## Stages finished at least once.
var themed := {}               ## Stages that played the character's own song when they were last left.
## In its own stages a character's theme plays every second time, beginning with the first. OBJECTS_SPEC 17.1.
const OWN_STAGES := {"yellow": ["1-2", "4-2", "5-2"], "pink": ["1-1", "2-1", "5-1"], "blue": ["2-6", "4-3", "5-5"],
	"red": ["2-5", "3-3", "4-1"], "black": ["1-8", "2-8", "3-8", "4-8"], "green": ["1-4", "2-4", "3-4", "4-5", "5-4"]}
var game: StageGame
var _note := Label.new()
var _note_time := 0.0


func _ready() -> void:
	for arg in OS.get_cmdline_user_args():
		if STAGES.has(arg):
			stage = arg
		elif arg in StageGame.CHARACTERS:
			chosen = arg
	var file := ConfigFile.new()
	if file.load(PROGRESS) == OK:
		finished = file.get_value("stages", "finished", {})
		themed = file.get_value("stages", "themed", {})
	if not SceneryView.is_available(STAGES[stage]):
		get_tree().change_scene_to_file.call_deferred("res://demo/demo.tscn")
		return
	var layer := CanvasLayer.new()
	layer.layer = 20
	add_child(layer)
	_note.add_theme_font_size_override("font_size", 20)
	_note.add_theme_color_override("font_outline_color", Color(0.2, 0.15, 0.05))
	_note.add_theme_constant_override("outline_size", 8)
	_note.position = Vector2(20, 660)
	layer.add_child(_note)
	start(stage)


func start(to: String) -> void:
	stage = to
	if game:
		game.queue_free()
		remove_child(game)
	game = StageGame.new()
	game.character = chosen if chosen else character_for(stage)
	game.finished_before = finished.has(stage)
	if NEW_FRIENDS.has(stage) and not finished.has(stage):
		game.friend_of = chosen if chosen and chosen != NEW_FRIENDS[stage] else character_for(_neighbour(-1))
		game.character = NEW_FRIENDS[stage]
	game.theme = game.friend_of != "" or stage in OWN_STAGES[game.character] and not themed.get(stage, false)
	add_child(game)
	if not game.open(STAGES[stage]):
		push_error("Stage %s could not be opened." % stage)
		return
	game.left.connect(_on_left)
	say("Stage %s     Q / W tilt     both or Space jump     X tap split, hold gather     R restart     [ ] stage     C character" % stage)


func _on_left(won: bool) -> void:
	if won:
		finished[stage] = true
	themed[stage] = game.theme
	var file := ConfigFile.new()
	file.set_value("stages", "finished", finished)
	file.set_value("stages", "themed", themed)
	file.save(PROGRESS)
	start(_neighbour(1) if won else stage)


## The latest character that has joined by this stage.
static func character_for(of_stage: String) -> String:
	var latest := "yellow"
	for name_: String in STAGES:
		latest = NEW_FRIENDS.get(name_, latest)
		if name_ == of_stage:
			break
	return latest


func say(text: String) -> void:
	_note.text = text
	_note_time = 6.0


func _process(delta: float) -> void:
	_note_time -= delta
	_note.modulate.a = clampf(_note_time, 0.0, 1.0)


func _neighbour(step: int) -> String:
	var names := STAGES.keys()
	return names[posmod(names.find(stage) + step, names.size())]


func _unhandled_key_input(event: InputEvent) -> void:
	if not event.is_pressed() or event.is_echo() or game == null:
		return
	match event.physical_keycode:
		KEY_R: start(stage)
		KEY_BRACKETLEFT: start(_neighbour(-1))
		KEY_BRACKETRIGHT: start(_neighbour(1))
		KEY_C:
			chosen = StageGame.CHARACTERS[(StageGame.CHARACTERS.find(game.character) + 1) % StageGame.CHARACTERS.size()]
			start(stage)
		KEY_F11:
			var full := DisplayServer.window_get_mode() == DisplayServer.WINDOW_MODE_FULLSCREEN
			DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_WINDOWED if full else DisplayServer.WINDOW_MODE_FULLSCREEN)
