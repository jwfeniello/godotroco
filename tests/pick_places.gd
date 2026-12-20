extends SceneTree
## Chooses places for recordings in the real game: open ground beside each kind of object, and some
## elsewhere. Every place is tried here first: a blob dropped there must still be near it later.
##   godot --headless --path . --script res://tests/pick_places.gd -- <states folder> <output folder> <jobs.json>

const KINDS := ["rope", "water", "trampoline", "jumpbody", "softbody", "softstage", "moving", "moveplus", "rolling", "rollhana",
	"seesaw", "bumper", "drum", "hanage", "hana", "bane", "kinomi_a", "kinomi_b", "toge", "mojya", "bottyoro", "kaze", "toppu",
	"pitching_toppu", "kawa", "gravity_box", "uneune", "uneplus", "oneway", "kenban", "loco_katasa", "sigemi"]
const EACH := 3                ## Places for each kind, in different stages.
const SCRIPT := "36:R,14:LR,40:R,30:L,14:LR,46:L"

func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	var stages: Dictionary = preload("res://game/main.gd").STAGES
	var left := {}
	for kind: String in KINDS: left[kind] = EACH
	var jobs := []
	var order := stages.keys()
	seed(7)
	order.shuffle()
	for stage: String in order:
		var state := "%s/ready_%s.ppst" % [args[0], stage]
		if stage in ["2-6", "3-3", "3-8", "4-5"] or not FileAccess.file_exists(state):
			continue
		var level := LevelData.read(stages[stage] + ".json")
		var sim := ReferenceSim.new(BlobParams.new())
		level.fill_reference(sim)
		var objects := StageObjects.new(level, sim)
		var taken := 0
		for node in objects.nodes:
			if taken >= 4: break
			if left.get(node.type, 0) <= 0: continue
			var at := node.world.origin
			if node.props.has("path"):
				at = node.world * Vector2(node.props.path[0], node.props.path[1])
			elif node.props.has("rotrect"):
				at = node.world * Vector2(node.props.rotrect[0], node.props.rotrect[1])
			var spot := _ground_near(level, sim, at)
			if spot == Vector2.INF: continue
			left[node.type] -= 1
			taken += 1
			jobs.append({state = state, script = SCRIPT, at = [spot.x, spot.y], settle = 25, shots = [0, 90, 170],
				out = "%s/%s_%s%d.json" % [args[1], stage, node.type.replace("_", ""), EACH - left[node.type]]})
		var other := _ground_near(level, sim, level.bounds.get_center() + Vector2(randf_range(-0.35, 0.35), randf_range(-0.3, 0.3)) * level.bounds.size, 900.0)
		if other != Vector2.INF:
			jobs.append({state = state, script = SCRIPT, at = [other.x, other.y], settle = 25, shots = [0, 90, 170], out = "%s/%s_open.json" % [args[1], stage]})
	FileAccess.open(args[2], FileAccess.WRITE).store_string(JSON.stringify(jobs, "\t"))
	print(jobs.size(), " places; nothing found for ", left.keys().filter(func(k: String) -> bool: return left[k] == EACH))
	quit()


## The middle of an upward-facing segment near `at` with room above it.
func _ground_near(level: LevelData, sim: ReferenceSim, at: Vector2, reach := 110.0) -> Vector2:
	var found := []
	for s: Array in level.segments:
		var a: Vector2 = s[0]
		var b: Vector2 = s[1]
		var t := (b - a).normalized()
		var up := Vector2(t.y, -t.x)
		var mid := (a + b) * 0.5
		if up.y < -0.75 and mid.distance_to(at) < reach:
			found.append([mid.distance_to(at), mid + Vector2(0, -9)])
	found.sort()
	for f: Array in found.slice(0, 30):
		var p: Vector2 = f[1]
		if sim._blocked(p, p + Vector2(0, -45)) or sim._blocked(p, p + Vector2(22, -8)) or sim._blocked(p, p + Vector2(-22, -8)):
			continue
		return p
	return Vector2.INF
