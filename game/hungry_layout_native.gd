extends RefCounted
## The level's searches in gs-sim's [code]GSSimHungerLevel[/code]. There is no script twin: without gs-sim [member level]
## is null and that is said once.

const SYSTEM := "hungry_layout searches"

## Null without the library, which has been reported once.
static var level: Object = GSNativeHooks.make(&"GSSimHungerLevel", "the level cannot be searched")


## [member level], or null when [param owner] changes one of [param hooks] of [param base] and is asked itself.
static func ready(owner: Object, base: Script, hooks: PackedStringArray) -> Object:
	return null if GSNativeHooks.overridden(owner, base, hooks, SYSTEM) else level


## [method HungryLayout.main_region]'s answer.
static func build_main_region(blocks: PackedVector3Array, bounds: Rect2, radius: float, cell: float) -> Dictionary[Variant, Variant]:
	if level == null:
		return {}
	var found: Array = level.main_region(bounds, radius, cell, blocks)  # perf-lint: allow untyped_array once a placement pass
	return {  # perf-lint: allow alloc once a placement pass
		"columns": found[0], "rows": found[1], "cell": cell, "seen": found[2],
		"reached": found[3], "free": found[4],
	}


## [method HungryLayout.nearest_clear] among [param blocks].
static func nearest_clear(blocks: PackedVector3Array, at: Vector2, radius: float, bounds: Rect2) -> Vector2:
	return at if level == null else level.nearest_clear(at, radius, bounds, blocks)


## Fills [param data] with the points and joins of a layout's nav grid, once a layout.
static func fill_nav(data: GSNpcNavData, blocks: PackedVector3Array, bounds: Rect2, clearance: float, spacing: float) -> void:
	if level == null:
		return
	var graph: Array = level.nav_grid(bounds, clearance, spacing, blocks)  # perf-lint: allow untyped_array points and joins, once a layout
	var joins: PackedInt32Array = graph[1]
	for point: Vector2 in graph[0]:
		data.add_point(GSNpcInstance.to_plane(point))
	for i in range(0, joins.size(), 2):
		data.connect_points(joins[i], joins[i + 1])
