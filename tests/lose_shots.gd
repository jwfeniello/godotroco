extends "res://tests/place_shots.gd"
## The end of a lost stage: removes the last blob at frame 0.   -- <stage> <x> <y> <frames> [colour]
func _tick() -> void:
	super()
	if game.ticks == 150:
		for b in game.sim.blobs.duplicate():
			game.sim._remove(b)
