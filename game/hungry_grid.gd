extends GS2DGrid

const HungryField := preload("hungry_field.gd")

## The world's [GS2DGrid], whose gs-sim `GSSimGrid2D` is given this game's rules and a worth per id for the bots.
## Why and how: docs/comment-notes.md.

## What a bot scores an item drop at: worth no mass, but a detour.
const PICKUP_WORTH := 220.0
## The bias under a snack's distance, so a crumb underfoot does not score infinitely.
const DISTANCE_BIAS := 40.0
## Anything this close to the head is the head itself (or on it) and is not looked at.
const NEAR := 0.001

## id -> what eating it is worth in mass, read when an id at or above
## [constant HungryField.PIECE_ID_LIMIT] is placed. The world's [method HungryField.mass_of].
var worth_of: Callable = Callable()

## The base grid's gs-sim state once a bot has asked for it, with rules and worths set.
var _native: Variant = null
## Whether the native grid also judges the pieces it sees (`forage_judged`, gs-sim after 0.2.7);
## an older library forages and the script judges.
var judges := false


func _init(p_cell_size: float = 128.0) -> void:
	super(p_cell_size)


## The base grid's own gs-sim state with this game's rules and worths, set on the first ask.
func native() -> Variant:
	if _native == null:
		_native = kernel()
		_set_rules(_native)
		for id: int in ids(): _native.set_worth(id, _worth(id))  # perf-lint: allow dynamic_call gs-sim class, reached by name
		judges = _native.has_method(&"forage_judged")  # perf-lint: allow dynamic_call gs-sim class, reached by name
	return _native


## Forgets the rules and worths; the next [method native] sets them again.
func drop_native() -> void:
	_native = null
	judges = false


func place(id: int, position: Vector2, radius: float = 0.0) -> void:
	super(id, position, radius)
	if _native != null:
		_native.set_worth(id, _worth(id))  # perf-lint: allow dynamic_call gs-sim class, reached by name


func _worth(id: int) -> float:
	if id < HungryField.PIECE_ID_LIMIT or not worth_of.is_valid():
		return 0.0
	return float(worth_of.call(id))


func _set_rules(grid: Variant) -> void:
	grid.set_forage_rules(
		HungryField.PIECE_ID_LIMIT, HungryField.ITEM_ID_BASE, HungryField.PLANTED_ID_BASE,
		PICKUP_WORTH, DISTANCE_BIAS, NEAR
	)
