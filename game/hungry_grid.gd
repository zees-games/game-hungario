extends GS2DGrid

const HungryField := preload("hungry_field.gd")

## The world's [GS2DGrid], with gs-sim's `GSSimGrid2D` kept beside it for the bots.
## A native [GS2DGrid] is shared and given a worth per id; else a copy is built on a bot's first ask.
## Why and how: docs/comment-notes.md.

## What a bot scores an item drop at: worth no mass, but a detour (see [method HungryBot.look_script]).
const PICKUP_WORTH := 220.0
## The bias under a snack's distance, so a crumb underfoot does not score infinitely.
const DISTANCE_BIAS := 40.0
## Anything this close to the head is the head itself (or on it) and is not looked at.
const NEAR := 0.001

## id -> what eating it is worth in mass, read when an id at or above
## [constant HungryField.PIECE_ID_LIMIT] is placed. The world's [method HungryField.mass_of].
var worth_of: Callable = Callable()

## The native copy, null until a bot asks for it (or when it could not be made).
var _native: Variant = null
## Whether the native copy also judges the pieces it sees (`forage_judged`, gs-sim after 0.2.7);
## an older library forages and the script judges.
var judges := false
## Whether [member _native] is the base grid's own state rather than a copy kept beside it.
var _shared := false


func _init(p_cell_size: float = 128.0) -> void:
	super(p_cell_size)


## The native copy, made from the cells as they stand on the first ask. Null without the
## library's `grid2d` module or when the copy failed (an error each time it is tried).
func native() -> Variant:
	if _native == null and GSSim.has(&"grid2d"):
		_native = _base_kernel()
		_shared = _native != null
		if not _shared:
			_native = _adopted()
	return _native


## Drops the native copy; the next [method native] makes a fresh one.
func drop_native() -> void:
	_native = null
	_shared = false
	judges = false


func place(id: int, position: Vector2, radius: float = 0.0) -> void:
	super(id, position, radius)
	if _native == null:
		return
	if _shared:
		_native.set_worth(id, _worth(id))
	else:
		_native.place(id, position, _worth(id))


func remove(id: int) -> void:
	super(id)
	if _native != null and not _shared:
		_native.remove(id)


func clear() -> void:
	super()
	if _native != null and not _shared:
		_native.clear()


func _worth(id: int) -> float:
	if id < HungryField.PIECE_ID_LIMIT or not worth_of.is_valid():
		return 0.0
	return float(worth_of.call(id))


## The base grid's own native state with this game's rules and worths, or null when the base is
## the script (no library, switched off, or a GameSpice 2D from before `kernel`).
func _base_kernel() -> Variant:
	if not has_method(&"kernel"):  # perf-lint: allow dynamic_call an older GameSpice 2D has no kernel()
		return null
	var base: Variant = call(&"kernel")  # perf-lint: allow dynamic_call an older GameSpice 2D has no kernel()
	if base == null:
		return null
	_set_rules(base)
	for id: int in ids():
		base.set_worth(id, _worth(id))  # perf-lint: allow dynamic_call GameSpice Sim is optional, so its class is not typed
	judges = base.has_method(&"forage_judged")  # perf-lint: allow dynamic_call GameSpice Sim is optional, so its class is not typed
	return base


func _set_rules(grid: Variant) -> void:
	grid.set_forage_rules(
		HungryField.PIECE_ID_LIMIT, HungryField.ITEM_ID_BASE, HungryField.PLANTED_ID_BASE,
		PICKUP_WORTH, DISTANCE_BIAS, NEAR
	)


func _adopted() -> Variant:
	var copy: Variant = ClassDB.instantiate(&"GSSimGrid2D")
	copy.set_cell_size(cell_size)
	_set_rules(copy)

	var keys := PackedInt64Array()
	var counts := PackedInt64Array()
	var ids := PackedInt64Array()
	var positions := PackedVector2Array()
	var worths := PackedFloat64Array()

	for key in _cells:
		var bucket: Array = _cells[key]
		keys.append(int(key))
		counts.append(bucket.size())
		for entry in bucket:
			var id := int(entry)
			ids.append(id)
			positions.append(position_of(id))
			worths.append(_worth(id))

	if not copy.adopt(keys, counts, ids, positions, worths) or copy.size() != size():
		push_error("HungryGrid: the native copy did not take the grid (%d ids, %d copied)" % [size(), copy.size()])
		return null

	judges = copy.has_method(&"forage_judged")
	return copy
