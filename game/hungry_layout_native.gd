extends RefCounted
## The level's searches in gs-sim's [code]GSSimHungerLevel[/code]. There is no script twin: without gs-sim [method level]
## is null and says so once.

const SYSTEM := "hungry_layout searches"

static var _native: Object = null
static var _looked := false


static func level() -> Object:
	if not _looked:
		_looked = true
		if GSSim.has(&"hunger_level"):
			_native = ClassDB.instantiate(&"GSSimHungerLevel")
		if _native == null:
			push_error("hungry_layout: gs-sim is not installed, so the level cannot be searched")
	return _native


## [method level], or null when [param owner] changes one of [param hooks] of [param base] and is asked itself.
static func ready(owner: Object, base: Script, hooks: PackedStringArray) -> Object:
	return null if GSNativeHooks.overridden(owner, base, hooks, SYSTEM) else level()


## [method HungryLayout.main_region]'s answer.
static func main_region(blocks: PackedVector3Array, bounds: Rect2, radius: float, cell: float) -> Dictionary:  # perf-lint: allow untyped_array the caller's own shape
	var native := level()
	if native == null:
		return {}  # perf-lint: allow alloc only without gs-sim
	var found: Array = native.main_region(bounds, radius, cell, blocks)  # perf-lint: allow untyped_array once a placement pass
	return {  # perf-lint: allow alloc once a placement pass
		"columns": found[0], "rows": found[1], "cell": cell, "seen": found[2],
		"reached": found[3], "free": found[4],
	}


## [method HungryLayout.nearest_clear] among [param blocks].
static func nearest_clear(blocks: PackedVector3Array, at: Vector2, radius: float, bounds: Rect2) -> Vector2:
	var native := level()
	return at if native == null else native.nearest_clear(at, radius, bounds, blocks)  # perf-lint: allow dynamic_call one call a search


## Fills [param data] with the points and joins of a layout's nav grid, once a layout.
static func fill_nav(data: GSNpcNavData, blocks: PackedVector3Array, bounds: Rect2, clearance: float, spacing: float) -> void:
	var native := level()
	if native == null:
		return
	var graph: Array = native.nav_grid(bounds, clearance, spacing, blocks)  # perf-lint: allow untyped_array points and joins, once a layout
	var joins: PackedInt32Array = graph[1]
	for point: Vector2 in graph[0]:
		data.add_point(GSNpcInstance.to_plane(point))
	for i in range(0, joins.size(), 2):
		data.connect_points(joins[i], joins[i + 1])
