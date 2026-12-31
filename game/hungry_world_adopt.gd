@tool
extends GSSimHungryWorldNode
## The world's shape and the calls a client uses to adopt the server's copy of it: layout,
## predicted rules and projectiles. [code]hungry_world.gd[/code] extends this.

const HungryContent := preload("hungry_content.gd")
const HungryGrid := preload("hungry_grid.gd")
const HungryField := preload("hungry_field.gd")
const HungryLayout := preload("hungry_layout.gd")
const HungryPredicted := preload("hungry_predicted.gd")
const HungryProjectile := preload("hungry_projectile.gd")
const CHANNEL := "hungry"
var arena: GS2DArena = null
## What is solid in this world: the level's own geometry.
var layout: HungryLayout = HungryLayout.none()
var field: HungryField = null
var tunables: GS2DTunables = null
## What a client predicts with: built from the server's config and mode, sent in the hello, adopted by clients. Shared with every monster.
var predicted: HungryPredicted = HungryPredicted.new()
## projectile id -> [HungryProjectile].
var _shots: Dictionary = {}
var _next_shot_id: int = 1


func projectiles() -> Array[HungryProjectile]:
	var out: Array[HungryProjectile] = []
	var keys := _shots.keys()
	keys.sort()
	for key in keys:
		out.append(_shots[key])
	return out


## With gs-sim's grid2d the bots' neighbour loop runs natively over a copy of the arena's grid
## (HungryGrid, made on the first bot ask); without it, gs-2d's own grid.
func _use_native_grid() -> void:
	if not GSSim.has(&"grid2d"):
		return

	var grid := HungryGrid.new(HungryContent.CELL_SIZE)
	grid.worth_of = _grid_worth
	arena.grid = grid


## What eating grid id [param grid_id] is worth, for [HungryGrid]'s native copy.
func _grid_worth(grid_id: int) -> float:
	return field.mass_of(grid_id) if field != null else 0.0


## The workbench's Players page (GSGameWorkbench): every monster, `monsters()` of the world above.
func players() -> Array:  # perf-lint: allow untyped_array read when the panel opens
	return call(&"monsters")
