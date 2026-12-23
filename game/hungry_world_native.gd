extends RefCounted
## The world's tick in gs-sim's `GSSimHunger`, one call per stage and tick: the monsters' move, who has food or prey
## under them, and the flags with each monster's mass. [code]hungry_world.gd[/code] is the spec and does a stage itself
## when this says no: no library, a rule the native side does not have, or a script that overrides a hook it replaces.

const HungryContent := preload("hungry_content.gd")
const HungryField := preload("hungry_field.gd")
const HungryGrid := preload("hungry_grid.gd")
const HungryLayout := preload("hungry_layout.gd")
const HungryMonster := preload("hungry_monster.gd")
const HungryNetCommand := preload("net/hungry_net_command.gd")
const HungryPiece := preload("hungry_piece.gd")
const LayoutNative := preload("hungry_layout_native.gd")
const WorldShape := preload("hungry_world_adopt.gd")

const WORLD_SCRIPT := "hungry_world.gd"
const MOVE_HOOKS: PackedStringArray = ["_roam", "_separate", "command_for_piece", "block_piece", "pointer_of", "_tunables_for"]
const MOTOR_HOOKS: PackedStringArray = ["simulate", "wish_vector", "impulse", "_apply_mass", "_speed_limit", "_simulate_blob", "_apply_friction", "_integrate", "_apply_facing"]
const BODY_HOOKS: PackedStringArray = ["move", "move_through", "overlaps", "reflect", "_clamp_to_bounds", "_bounds_normal"]
const RULE_HOOKS: PackedStringArray = ["radius_for", "speed_scale", "decay"]
const LAYOUT_HOOKS: PackedStringArray = ["is_empty", "resolve_circle"]
const ARENA_HOOKS: PackedStringArray = ["clamp_position"]
const BLOCKED_HOOKS: PackedStringArray = ["blocked"]
const WEDGE_HOOKS: PackedStringArray = ["wedged_depth"]
const FLAG_HOOKS: PackedStringArray = ["_apply_flags"]
const SYSTEM := "hungry_world tick"
const FLAG_SYSTEM := "hungry_world tick flags"
const WEDGE_SYSTEM := "hungry_world outgrown"
const PLACE_SIZE := 15

## Off sends every world to the script; stages run natively so far, for suites and the console.
static var enabled := true
static var moved := 0
static var fed := 0
static var hunted := 0
static var swept := 0
## Stages answered by the calls that came with [code]GSSimHungerLevel[/code].
static var gated := 0

var _native: Object = null
var _looked := false
## What [member _move_stock] was asked about, asked again when one is swapped.
var _asked: Array[Object] = [null, null, null, null, null]
var _move_stock := false
var _flags_stock := false
var _queued: Array[HungryMonster] = []
var _pieces: Array[RefCounted] = []
var _rows := PackedFloat64Array()
## The rules as [method begin] hands them over, one array written over every tick.
var _place := PackedFloat64Array()


## Whether this tick's moves can be queued. True takes the place and the rules as they stand now.
func begin(world: WorldShape, motor: GS2DMotor, delta: float) -> bool:
	_queued.clear()
	_pieces.clear()
	_rows.clear()
	if not _ready_for(world):
		return false
	var by := world.tunables
	var body := motor.body as GS2DBodyFlat
	if by.mode != GS2DTunables.Mode.BLOB or by.mass_rules == null or by.bounce_off_walls:
		return false
	if motor.body != null and (body == null or not body.obstacles.is_empty()):
		return false
	if not _stock_move(world, motor):
		return false
	var rules := by.mass_rules
	_place.resize(PLACE_SIZE)
	_place[0] = rules.base_radius
	_place[1] = rules.radius_exponent
	_place[2] = rules.base_speed_scale
	_place[3] = rules.speed_exponent
	_place[4] = rules.min_speed_scale
	_place[5] = rules.decay_per_second
	_place[6] = rules.decay_floor
	_place[7] = by.friction
	_place[8] = by.boost_multiplier
	_place[9] = by.boost_mass_cost
	_place[10] = by.dead_reach
	_place[11] = by.full_speed_reach
	_place[12] = 1.0 if by.face_velocity else 0.0
	_place[13] = by.face_min_speed
	_place[14] = HungryNetCommand.MAX_REACH
	var rocks := world.layout.blocks if world.layout != null else PackedVector3Array()
	return _native.set_place(_place, world.arena.bounds, body.bounds if body != null else Rect2(), body != null, rocks, delta)  # perf-lint: allow dynamic_call one call a tick


func queue(monster: HungryMonster, command: GS2DCommand, max_speed: float) -> void:
	_queued.append(monster)
	_pieces.append_array(monster.pieces)
	_rows.push_back(monster.pieces.size())
	_rows.push_back(command.aim.x)
	_rows.push_back(command.aim.y)
	_rows.push_back(command.reach)
	_rows.push_back(1.0 if command.is_pressed(GS2DCommand.BUTTON_BOOST) else 0.0)
	_rows.push_back(max_speed)
	_rows.push_back(monster.admin)


## Moves everything queued. The monsters still to move by script: none, or all of them with nothing changed.
func finish(tick: int, authority: bool) -> Array[HungryMonster]:
	if not _queued.is_empty() and _native.roam(_pieces, _rows, tick, authority):  # perf-lint: allow dynamic_call one call a tick
		moved += 1
		_queued.clear()
	return _queued


## The pieces, in id order, with something edible under them; every piece of [param all] when the script must look.
func feeding(world: WorldShape, monsters: Array[HungryMonster], all: Callable) -> PackedInt64Array:
	var grid := world.arena.grid as HungryGrid
	if _ready_for(world) and grid != null:
		var kernel: Variant = grid.native()
		if kernel != null:
			var ids: PackedInt64Array = _native.feeders(kernel, monsters, world.tunables.mass_rules.eat_overlap, HungryField.PIECE_ID_LIMIT)  # perf-lint: allow dynamic_call one call a tick
			if ids.is_empty() or ids[0] != -2:
				fed += 1
				return ids
	return PackedInt64Array(all.call())  # perf-lint: allow dynamic_call one call a tick, only when the script looks


## The pieces, in id order, from the first that could eat another monster's; every piece when the script must look.
func hunting(world: WorldShape, monsters: Array[HungryMonster], all: Callable, tick: int) -> PackedInt64Array:
	var first := 0
	if _ready_for(world):
		var rules := world.tunables.mass_rules
		first = _native.first_hunter(monsters, tick, rules.eat_overlap, rules.eat_ratio, HungryContent.MAW_RATIO_MULTIPLIER)  # perf-lint: allow dynamic_call one call a tick
		if first != -2:
			hunted += 1
		if first == -1:
			return PackedInt64Array()
	var ids := PackedInt64Array(all.call())  # perf-lint: allow dynamic_call at most one call a tick
	return ids.slice(ids.bsearch(first)) if first > 0 else ids


## The monsters with two pieces to merge now; all of them when the script must look.
func merging(world: WorldShape, monsters: Array[HungryMonster], tick: int) -> Array[HungryMonster]:
	if not _gates(world):
		return monsters
	return _named(monsters, _native.mergers(monsters, tick))  # perf-lint: allow dynamic_call one call a tick


## The monsters touching one of [param places]; all of them when the script must look.
func touching(world: WorldShape, monsters: Array[HungryMonster], places: PackedVector2Array, radii: PackedFloat64Array) -> Array[HungryMonster]:
	if not _gates(world):
		return monsters
	return _named(monsters, _native.touching(monsters, places, radii))  # perf-lint: allow dynamic_call one call a tick


## The first hunter, by index, that reaches somebody: -1 for none, 0 when the script must look at them all.
func first_contact(world: WorldShape, monsters: Array[HungryMonster], hunters: PackedVector2Array, reaches: PackedFloat64Array) -> int:
	if not _gates(world):
		return 0
	var first: int = _native.hunter_contacts(monsters, hunters, reaches)  # perf-lint: allow dynamic_call one call a tick
	return maxi(first, 0) if first != -1 else -1


## The pieces still in a rock where they stand; all of them when the script must look.
func wedged(world: WorldShape, pieces: Array) -> Array:  # perf-lint: allow untyped_array a dictionary's values
	if not _gates(world) or not _stock_wedge(world):
		return pieces
	var ids: PackedInt64Array = _native.wedged(pieces, world.arena.bounds, world.layout.blocks)  # perf-lint: allow dynamic_call one call a tick
	if not ids.is_empty() and ids[0] == -2:
		return pieces
	gated += 1
	var out: Array[HungryPiece] = []  # perf-lint: allow alloc one a tick, of the few wedged
	for i in ids:
		out.append(pieces[i])
	return out


## [method HungryWorld._mass_that_fits], native or by asking [param wedged_depth] up to 14 times.
func mass_that_fits(world: WorldShape, piece: HungryPiece, wanted: float, wedged_depth: Callable, allowed: float) -> float:
	var level := LayoutNative.level()
	var now := piece.mass()
	if enabled and level != null and world.layout != null and not world.layout.is_empty() and _stock_wedge(world):
		var rules := world.tunables.mass_rules
		return level.mass_that_fits(piece.state.position, now, wanted, rules.base_radius, rules.radius_exponent, world.arena.bounds, world.layout.blocks)  # perf-lint: allow dynamic_call one call a meal, in place of up to 14 passes over the rocks
	if wedged_depth.call(piece, wanted) <= allowed:  # perf-lint: allow dynamic_call the script's own search, so an override is asked
		return wanted
	if wedged_depth.call(piece, now) > allowed:  # perf-lint: allow dynamic_call the script's own search, so an override is asked
		return now
	var low := now
	var high := wanted
	for i in 12:
		var mid := (low + high) * 0.5
		if wedged_depth.call(piece, mid) <= allowed:  # perf-lint: allow dynamic_call the script's own search, so an override is asked
			low = mid
		else:
			high = mid
	return low


## Whether each of [param ids] landed in a rock, native or by asking the layout.
func blocked(world: WorldShape, ids: Array[int]) -> PackedByteArray:
	var out := PackedByteArray()
	var level := LayoutNative.ready(world.layout, HungryLayout, BLOCKED_HOOKS)
	if not enabled or level == null or ids.is_empty():
		for grid_id in ids:
			out.push_back(int(world.layout.blocked(world.field.position_of(grid_id), world.field.radius_of(grid_id))))
		return out
	var at := PackedVector2Array()
	var radii := PackedFloat64Array()
	for grid_id in ids:
		at.push_back(world.field.position_of(grid_id))
		radii.push_back(world.field.radius_of(grid_id))
	return level.blocked_many(at, radii, world.layout.blocks)  # perf-lint: allow dynamic_call one call a tick


## Writes every monster's flags and answers their masses in order; empty when the script must do it.
func sweep(world: WorldShape, monsters: Array[HungryMonster], tick: int) -> PackedFloat64Array:
	if not _ready_for(world) or not _flags_stock:
		return PackedFloat64Array()
	var masses: PackedFloat64Array = _native.sweep(monsters, tick)  # perf-lint: allow dynamic_call one call a tick
	if not masses.is_empty():
		swept += 1
	return masses


## The [param count] heaviest, in order. Script: each mass is added up once, not at every comparison.
static func leaders(ranked: Array[HungryMonster], count: int) -> Array[HungryMonster]:
	var masses: Dictionary[int, float] = {}  # perf-lint: allow alloc one a call, in place of two sums over the pieces at every comparison
	for monster in ranked:
		masses[monster.id] = monster.mass()
	ranked.sort_custom(func(a: HungryMonster, b: HungryMonster) -> bool:
		if not is_equal_approx(masses[a.id], masses[b.id]):
			return masses[a.id] > masses[b.id]
		# Ties on the id, so two machines produce the same order. A leaderboard whose
		# rows swap for no reason is the classic symptom of an unstable sort.
		return a.id < b.id
	)
	return ranked.slice(0, count)


func _ready_for(world: WorldShape) -> bool:
	if not enabled:
		return false
	if not _looked:
		_looked = true
		if GSSim.has(&"hunger"):
			_native = ClassDB.instantiate(&"GSSimHunger")
			_flags_stock = not GSNativeHooks.overridden(world, _world_script(world), FLAG_HOOKS, FLAG_SYSTEM)
	return _native != null


## Whether the native side is here and new enough to have the stages after the moves.
func _gates(world: WorldShape) -> bool:
	return _ready_for(world) and GSSim.has(&"hunger_level")


func _named(monsters: Array[HungryMonster], ids: PackedInt64Array) -> Array[HungryMonster]:
	if not ids.is_empty() and ids[0] == -2:
		return monsters
	gated += 1
	var out: Array[HungryMonster] = []  # perf-lint: allow alloc one a stage and tick, of the few with work
	for i in ids:
		out.append(monsters[i])
	return out


func _stock_wedge(world: WorldShape) -> bool:
	return not (
		GSNativeHooks.overridden(world, _world_script(world), WEDGE_HOOKS, WEDGE_SYSTEM)
		or GSNativeHooks.overridden(world.layout, HungryLayout, LayoutNative.FIT_HOOKS, WEDGE_SYSTEM)
		or GSNativeHooks.overridden(world.arena, GS2DArena, ARENA_HOOKS, WEDGE_SYSTEM)
		or GSNativeHooks.overridden(world.tunables.mass_rules, GS2DMassRules, RULE_HOOKS, WEDGE_SYSTEM)
	)


func _stock_move(world: WorldShape, motor: GS2DMotor) -> bool:
	var rules := world.tunables.mass_rules
	if (
		_asked[0] != motor or _asked[1] != motor.body or _asked[2] != rules
		or _asked[3] != world.layout or _asked[4] != world.arena
	):
		_asked[0] = motor
		_asked[1] = motor.body
		_asked[2] = rules
		_asked[3] = world.layout
		_asked[4] = world.arena
		_move_stock = not (
			GSNativeHooks.overridden(world, _world_script(world), MOVE_HOOKS, SYSTEM)
			or GSNativeHooks.overridden(motor, GS2DMotor, MOTOR_HOOKS, SYSTEM)
			or (motor.body != null and GSNativeHooks.overridden(motor.body, GS2DBodyFlat, BODY_HOOKS, SYSTEM))
			or GSNativeHooks.overridden(rules, GS2DMassRules, RULE_HOOKS, SYSTEM)
			or (world.layout != null and GSNativeHooks.overridden(world.layout, HungryLayout, LAYOUT_HOOKS, SYSTEM))
			or GSNativeHooks.overridden(world.arena, GS2DArena, ARENA_HOOKS, SYSTEM)
		)
	return _move_stock


## The game's own world script under whatever extends it. By path: naming it here would be a cycle.
static func _world_script(world: WorldShape) -> Script:
	var script: Script = world.get_script()
	while script.resource_path.get_file() != WORLD_SCRIPT and script.get_base_script() != null:
		script = script.get_base_script()
	return script
