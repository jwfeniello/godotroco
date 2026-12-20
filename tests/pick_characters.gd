extends SceneTree
## Places a blob where each character acts, for recordings in the real game.
##   godot --headless --path . --script res://tests/pick_characters.gd -- <states folder> <output folder> <jobs.json>

## Type -> [offset from its place, frames pinned, input script]. An offset may use the blob's radius R below.
const CASES := {
	"chuppa": [Vector2(3, -44), 40, "200:,14:LR,60:"],
	"kerakera": [Vector2(0, -32), 40, "160:"],
	"unfuku": [Vector2(0, -30), 40, "160:"],
	"ikarinyokki": [Vector2(0, -60), 40, "400:"],
	"kabenyokki": [Vector2(-45, -12), 40, "140:R"],
	"nenyokki": [Vector2(40, -14), 40, "100:L"],
	"kunamama": [Vector2(-40, -6), 40, "100:R"],
	"musukusu": [Vector2(0, -14), 10, "340:"],
	"gamumut": [Vector2(45, -10), 10, "200:"],
	"capricho": [Vector2(0, -38), 10, "120:,14:LR,10:,14:LR,10:,14:LR,60:"],
	"domingo": [Vector2(-25, -6), 10, "120:R"],
	"kojya": [Vector2(0, -10), 10, "60:,14:LR,80:"],
	"kocchi": [Vector2(0, 0), 10, "220:"],
}


func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	var stages: Dictionary = preload("res://game/main.gd").STAGES
	var jobs := []
	var seen := {}
	for stage: String in stages:
		var level := LevelData.read(stages[stage] + ".json")
		var sim := ReferenceSim.new(BlobParams.new())
		level.fill_reference(sim)
		var objects := StageObjects.new(level, sim)
		var state := "%s/ready_%s.ppst" % [args[0], stage]
		for node in objects.nodes:
			var count: int = seen.get(node.type, 0)
			if CASES.has(node.type) and count < 2:
				var case: Array = CASES[node.type]
				var at: Vector2 = node.file_place().origin + case[0]
				if sim._blocked(at, at + Vector2(0, -8)) or sim._blocked(at + Vector2(0, -8), at):
					continue
				seen[node.type] = count + 1
				jobs.append({state = state, at = [at.x, at.y], hold = case[1], settle = 0, script = case[2], shots = [0, 40, 100], out = "%s/%s_%s%d.json" % [args[1], stage, node.type, count]})
			if node is StageWater.Rope and seen.get("hang", 0) < 8 and (node.type == "rope" or seen.get("tongue", 0) < 2):
				for i in 60: node.update()
				var at: Vector2 = node.now[3] + Vector2(1, 3)
				var what := "tongue" if node.type != "rope" else "hang"
				seen[what] = seen.get(what, 0) + 1
				jobs.append({state = state, at = [at.x, at.y], hold = 20, settle = 0, shots = [0, 60, 150], out = "%s/%s_%s%d.json" % [args[1], stage, what, seen[what]],
					script = "260:" if what == "tongue" else "90:,40:R,60:L,60:R,14:LR,50:"})
	FileAccess.open(args[2], FileAccess.WRITE).store_string(JSON.stringify(jobs, "\t"))
	print(jobs.size(), " jobs ", seen)
	quit()
