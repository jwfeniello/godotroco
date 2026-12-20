class_name ContactOrder
extends RefCounted
## The order in which a body meets segments. PHYSICS_SPEC 5.2.1. The game keeps them in a tree of
## quarters; a node's own segments come first, newest first, then lower left, lower right, upper
## left, upper right. Here every segment gets a number that sorts the same way.

const DEEPEST := 7

var half := Vector2(2000, 2000)
var depth := DEEPEST


func set_bounds(size: Vector2) -> void:
	half = (size + Vector2(0.01, 0.01)) * 0.5
	depth = 0
	while depth < DEEPEST and maxf(half.x, half.y) / (1 << depth) >= 20.0:
		depth += 1


## The node that keeps an upright box: one digit from 1 to 4 for each quarter taken, then zeros.
func place(lo: Vector2, hi: Vector2) -> int:
	var middle := (lo + hi) * 0.5
	var center := Vector2.ZERO
	var size := half
	var out := 0
	var down := true
	for level in DEEPEST:
		out *= 5
		if not down or level >= depth:
			continue
		size *= 0.5
		var right := middle.x > center.x
		var upper := middle.y < center.y          # y points down here.
		var next := center + Vector2(size.x if right else -size.x, -size.y if upper else size.y)
		var slack := size + Vector2(0.01, 0.01)
		if lo.x < next.x - slack.x or hi.x > next.x + slack.x or lo.y < next.y - slack.y or hi.y > next.y + slack.y:
			down = false
			continue
		center = next
		out += 1 + int(right) + 2 * int(upper)
	return out
