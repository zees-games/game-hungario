extends RefCounted
## The level's searches in gs-sim's `GSSimHungerLevel`. [code]hungry_layout.gd[/code] and the scripts that ask here are
## the spec, and do the work themselves when [method ready] says no: no library, or a script that overrides a hook.

const HungryMonster := preload("hungry_monster.gd")

const SYSTEM := "hungry_layout searches"
const REGION_HOOKS: PackedStringArray = ["blocked", "_grid", "_diagonal_check"]
const NAV_HOOKS: PackedStringArray = ["blocked", "_clear_line"]
const FIT_HOOKS: PackedStringArray = ["is_empty", "resolve_circle", "depth_in_rocks"]
const PRESSURE_HOOKS: PackedStringArray = ["_pressure_on", "eat_ratio"]

## Off sends every search to the script, for suites and the console.
static var enabled := true
static var _native: Object = null
static var _looked := false


## The native searches, or null when the script must do it.
static func level() -> Object:
	if not enabled:
		return null
	if not _looked:
		_looked = true
		if GSSim.has(&"hunger_level"):
			_native = ClassDB.instantiate(&"GSSimHungerLevel")
	return _native


## [method level], unless [param owner] changes one of [param hooks] of [param base].
static func ready(owner: Object, base: Script, hooks: PackedStringArray) -> Object:
	var native := level()
	return null if native == null or GSNativeHooks.overridden(owner, base, hooks, SYSTEM) else native


## [method HungryLayout.main_region]'s answer, or empty when the script must flood the grid.
static func main_region(layout: Object, base: Script, bounds: Rect2, radius: float, cell: float) -> Dictionary:  # perf-lint: allow untyped_array the script's own answer has this shape
	var native := ready(layout, base, REGION_HOOKS)
	if native == null:
		return {}  # perf-lint: allow alloc once a placement pass
	var found: Array = native.main_region(bounds, radius, cell, layout.blocks)  # perf-lint: allow untyped_array once a placement pass
	return {  # perf-lint: allow alloc once a placement pass
		"columns": found[0], "rows": found[1], "cell": cell, "seen": found[2],
		"reached": found[3], "free": found[4],
	}


## [method HungryLayout.nearest_clear] among [param blocks], native or not.
static func nearest_clear(blocks: PackedVector3Array, at: Vector2, radius: float, bounds: Rect2) -> Vector2:
	var native := level()
	if native != null:
		return native.nearest_clear(at, radius, bounds, blocks)  # perf-lint: allow dynamic_call one call in place of twelve passes over the rocks
	var here := at

	# Bounded, because two overlapping rocks can hand a point back and forth. Twelve is
	# far more than the three or four a real layout needs and still terminates.
	for _attempt in range(12):
		var pushed := here
		var hit := false

		for block in blocks:
			var block_at := Vector2(block.x, block.y)
			var clearance := block.z + radius
			var away := pushed - block_at
			var distance := away.length()

			if distance >= clearance:
				continue

			var normal := away / distance if distance > 0.001 else Vector2.RIGHT
			pushed = block_at + normal * clearance
			hit = true

		here = Vector2(
			clampf(pushed.x, bounds.position.x + radius, bounds.end.x - radius),
			clampf(pushed.y, bounds.position.y + radius, bounds.end.y - radius)
		)

		if not hit:
			break

	return here


## Fills [param data] with the points and joins of a layout's nav grid. False when the script must.
static func fill_nav(data: GSNpcNavData, layout: Object, base: Script, bounds: Rect2, clearance: float, spacing: float) -> bool:
	var native := ready(layout, base, NAV_HOOKS)
	if native == null:
		return false
	var graph: Array = native.nav_grid(bounds, clearance, spacing, layout.blocks)  # perf-lint: allow untyped_array points and joins, once a layout
	var joins: PackedInt32Array = graph[1]
	for point: Vector2 in graph[0]:
		data.add_point(GSNpcInstance.to_plane(point))
	for i in range(0, joins.size(), 2):
		data.connect_points(joins[i], joins[i + 1])
	return true


## How hunted each of [param monsters] is, in one call; empty when the script must do it. [param states] are the hunters'.
static func pressures(owner: Object, base: Script, monsters: Array[HungryMonster], states: Array, mass_of: Callable, ratio: float, reach: float) -> PackedFloat64Array:  # perf-lint: allow untyped_array a dictionary's values
	var native := ready(owner, base, PRESSURE_HOOKS)
	if native == null:
		return PackedFloat64Array()
	var centres := PackedVector2Array()
	var masses := PackedFloat64Array()
	for monster in monsters:
		centres.push_back(monster.centre())
		masses.push_back(monster.mass())
	var hunters := PackedVector2Array()
	var weights := PackedFloat64Array()
	for state: Dictionary in states:
		if state["alive"]:
			hunters.push_back(state["at"])
			weights.push_back(mass_of.call(state["kind"]))  # perf-lint: allow dynamic_call one per living hunter, a lookup the script made for every monster
	return native.pressures(centres, masses, hunters, weights, ratio, reach)  # perf-lint: allow dynamic_call one call a tick
