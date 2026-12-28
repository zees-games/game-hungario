extends RefCounted
## The world's tick in gs-sim's [code]GSSimHunger[/code], one call per stage and tick: the commands, the monsters' move,
## who has food or prey under them, and the flags with each monster's mass. There is no script twin; the game's rules
## (splitting, throwing, eating, shedding) stay in [code]hungry_world.gd[/code] and run for whom these calls name.

const HungryContent := preload("hungry_content.gd")
const HungryField := preload("hungry_field.gd")
const HungryGrid := preload("hungry_grid.gd")
const HungryMonster := preload("hungry_monster.gd")
const HungryNetCommand := preload("net/hungry_net_command.gd")
const HungryPiece := preload("hungry_piece.gd")
const LayoutNative := preload("hungry_layout_native.gd")
const WorldShape := preload("hungry_world_adopt.gd")

const WORLD_SCRIPT := "hungry_world.gd"
## What a mode may still replace: one monster's whole move.
const MOVE_HOOKS: PackedStringArray = ["_roam"]
const SYSTEM := "hungry_world tick"
const PLACE_SIZE := 15

var _native: Object = null
var _asked := false
var _place := PackedFloat64Array()
## Each trait's share of the top speed, by id; the empty name's is the one an unknown trait gets.
var _speeds: Dictionary = {}
var _hook_asked := false
var _hooked := false


## Hands this tick's rules and rocks over. Before every other call that moves anything.
func begin(world: WorldShape, motor: GS2DMotor, delta: float) -> bool:
	if _sim() == null:
		return false
	var by := world.tunables
	var body := motor.body as GS2DBodyFlat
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


## Whether a mode's own [code]_roam[/code] moves the monsters. Asked once a world.
func roams_itself(world: WorldShape) -> bool:
	if not _hook_asked:
		_hook_asked = true
		_hooked = GSNativeHooks.overridden(world, _world_script(world), MOVE_HOOKS, SYSTEM)
	return _hooked


## Forgets the effects that have run out.
func expire(monsters: Array[HungryMonster], tick: int) -> void:
	if _sim() != null:
		_native.expire(monsters, tick)  # perf-lint: allow dynamic_call one call a tick


## Takes everybody's command and answers the buttons with a rule of their own, in pairs: whose (a place in
## [param monsters]) and which.
func orders(monsters: Array[HungryMonster], commands: Dictionary, authority: bool) -> PackedInt64Array:
	if _sim() == null:
		return PackedInt64Array()
	return _native.orders(monsters, commands, HungryNetCommand.MAX_REACH, authority)  # perf-lint: allow dynamic_call one call a tick


## Moves the living among [param monsters] by their last command and pushes their own pieces apart.
func roam_all(world: WorldShape, monsters: Array[HungryMonster], tick: int, authority: bool) -> void:
	if _sim() != null:
		_native.roam_all(monsters, _speeds, world.tunables.max_speed, tick, authority)  # perf-lint: allow dynamic_call one call a tick


## One predicted piece's tick. [param monster] and [param command] may be null.
func roam_piece(world: WorldShape, piece: HungryPiece, monster: HungryMonster, command: GS2DCommand, tick: int) -> void:
	if _sim() != null:
		_native.roam_piece(piece, monster, command, _speeds, world.tunables.max_speed, tick)  # perf-lint: allow dynamic_call one call a predicted piece


## Pushes one monster's own pieces apart.
func separate(monster: HungryMonster, tick: int) -> void:
	if _sim() != null:
		_native.separate(monster.pieces, tick)  # perf-lint: allow dynamic_call one call a client tick


## The pieces with anything edible under them, in the order the world eats.
func feeding(world: WorldShape, monsters: Array[HungryMonster]) -> PackedInt64Array:
	if _sim() == null:
		return PackedInt64Array()
	return _native.feeders((world.arena.grid as HungryGrid).native(), monsters, world.tunables.mass_rules.eat_overlap, HungryField.PIECE_ID_LIMIT)  # perf-lint: allow dynamic_call one call a tick


## The pieces of [param all] from the first that can eat another monster's piece on.
func hunting(world: WorldShape, monsters: Array[HungryMonster], all: Callable, tick: int) -> PackedInt64Array:
	if _sim() == null:
		return PackedInt64Array()
	var rules := world.tunables.mass_rules
	var first: int = _native.first_hunter(monsters, tick, rules.eat_overlap, rules.eat_ratio, HungryContent.MAW_RATIO_MULTIPLIER)  # perf-lint: allow dynamic_call one call a tick
	if first < 0:
		return PackedInt64Array()
	var ids := PackedInt64Array(all.call())  # perf-lint: allow dynamic_call only on a tick somebody eats somebody
	return ids.slice(ids.bsearch(first))


## The monsters with two pieces ready to merge.
func merging(monsters: Array[HungryMonster], tick: int) -> Array[HungryMonster]:
	if _sim() == null:
		return []
	return _named(monsters, _native.mergers(monsters, tick))  # perf-lint: allow dynamic_call one call a tick


## The thrown things that land this tick: its place in [param shots], 1 if on somebody, and whom.
func landings(world: WorldShape, shots: Array, monsters: Array[HungryMonster], tick: int) -> PackedInt64Array:  # perf-lint: allow untyped_array the world's own typed list
	if _sim() == null:
		return PackedInt64Array()
	return _native.landings(  # perf-lint: allow dynamic_call one call a tick, only with something in the air
		(world.arena.grid as HungryGrid).native(), shots, monsters, world.arena.bounds, Vector2i(tick, world.tick_rate),
		Vector3(HungryContent.THROW_SPEED, HungryContent.THROW_RANGE, HungryContent.THROW_RADIUS),
		HungryContent.ITEM_LURE, HungryField.PIECE_ID_LIMIT)


## Pushes everybody out of the solid hazards of [param places]; the bursts come back as a monster's place and a piece.
func hazards(monsters: Array[HungryMonster], places: PackedVector3Array, effects: PackedInt64Array) -> PackedInt64Array:
	if _sim() == null:
		return PackedInt64Array()
	return _native.hazards(monsters, places, effects)  # perf-lint: allow dynamic_call one call a tick


## Everybody a hunter may notice: ids, places on the plane, loudness, and the health the director reads.
func hunted(monsters: Array[HungryMonster], hunters: Dictionary, masses: Dictionary, ratio: float, reach: float) -> Array:  # perf-lint: allow untyped_array four packed arrays
	if _sim() == null:
		return [PackedInt64Array(), PackedVector3Array(), PackedFloat64Array(), PackedFloat64Array()]  # perf-lint: allow alloc only without gs-sim
	return _native.hunted(monsters, hunters, masses, ratio, reach)  # perf-lint: allow dynamic_call one call a tick


## Who meets whom, four numbers a meeting: hunter, place in [param monsters], piece, and 1 where the piece eats the hunter.
func bites(monsters: Array[HungryMonster], hunters: Dictionary, masses: Dictionary, ratio: float) -> PackedInt64Array:  # perf-lint: allow untyped_array a hunter's fields differ in type
	if _sim() == null:
		return PackedInt64Array()
	return _native.bites(monsters, hunters, masses, ratio)  # perf-lint: allow dynamic_call one call a tick


## The [param pieces] the rocks hold too tight.
func wedged(world: WorldShape, pieces: Array) -> Array:  # perf-lint: allow untyped_array a dictionary's values
	if _sim() == null:
		return []  # perf-lint: allow alloc only without gs-sim
	var out: Array = []  # perf-lint: allow alloc one a tick, of the few that are stuck; perf-lint: allow untyped_array as above
	for i: int in _native.wedged(pieces, world.arena.bounds, world.layout.blocks):  # perf-lint: allow dynamic_call one call a tick
		out.append(pieces[i])
	return out


## How deep a circle of [param radius] at [param at] stays in the rocks once pushed out of what it can be.
func depth_at(world: WorldShape, at: Vector2, radius: float) -> float:
	var level := LayoutNative.level()
	return 0.0 if level == null else level.wedged_depth(at, radius, world.arena.bounds, world.layout.blocks)  # perf-lint: allow dynamic_call one call a stuck piece


## The most of [param wanted] mass [param piece] can have where it is.
func mass_that_fits(world: WorldShape, piece: HungryPiece, wanted: float) -> float:
	var level := LayoutNative.level()
	if level == null or world.layout == null or world.layout.is_empty():
		return wanted
	var rules := world.tunables.mass_rules
	return level.mass_that_fits(piece.state.position, piece.mass(), wanted, rules.base_radius, rules.radius_exponent, world.arena.bounds, world.layout.blocks)  # perf-lint: allow dynamic_call one call a grown piece


## 1 for each of the field's [param ids] that stands in a rock.
func blocked(world: WorldShape, ids: Array[int]) -> PackedByteArray:
	var level := LayoutNative.level()
	if level == null:
		var none := PackedByteArray()
		none.resize(ids.size())
		return none
	var at := PackedVector2Array()
	var radii := PackedFloat64Array()
	for id in ids:
		at.push_back(world.field.position_of(id))
		radii.push_back(world.field.radius_of(id))
	return level.blocked_many(at, radii, world.layout.blocks)  # perf-lint: allow dynamic_call one call a planting


## Writes the flags of [param monsters] and their pieces; answers each one's mass.
func sweep(monsters: Array[HungryMonster], tick: int) -> PackedFloat64Array:
	if _sim() == null:
		return PackedFloat64Array()
	return _native.sweep(monsters, tick)  # perf-lint: allow dynamic_call one call a tick


## Writes the masses [method sweep] gave into [param records], the scoreboard's by key.
func scores(monsters: Array[HungryMonster], masses: PackedFloat64Array, records: Dictionary) -> void:
	if _sim() != null:
		_native.scores(monsters, masses, records)  # perf-lint: allow dynamic_call one call a tick


## The grid ids a player is sent, its surroundings' pieces before the food.
func interest(world: WorldShape, monster: HungryMonster, usual: float, limit: int) -> Array[int]:
	var out: Array[int] = []  # perf-lint: allow alloc one a player's snapshot
	if _sim() != null:
		out.assign(_native.interest((world.arena.grid as HungryGrid).native(), monster, world.arena.interest_extent, usual, HungryField.PIECE_ID_LIMIT, limit))  # perf-lint: allow dynamic_call one call a player's snapshot
	return out


## The [param count] heaviest of [param ranked], the heaviest first.
func leaders(ranked: Array[HungryMonster], count: int) -> Array[HungryMonster]:
	if _sim() == null:
		return []
	return _named(ranked, _native.leaders(ranked, count))  # perf-lint: allow dynamic_call one call a ranking


func _sim() -> Object:
	if not _asked:
		_asked = true
		if GSSim.has(&"hunger"):
			_native = ClassDB.instantiate(&"GSSimHunger")
		if _native == null:
			push_error("hungry_world: gs-sim is not installed, so nobody moves")
		for id: StringName in HungryContent.TRAIT_IDS:
			_speeds[id] = HungryContent.trait_speed(id)
		_speeds[&""] = HungryContent.trait_speed(&"")
	return _native


func _named(monsters: Array[HungryMonster], places: PackedInt64Array) -> Array[HungryMonster]:
	var out: Array[HungryMonster] = []  # perf-lint: allow alloc one a stage and tick, of the few with work
	for i in places:
		if i >= 0:
			out.append(monsters[i])
	return out


static func _world_script(world: WorldShape) -> Script:
	var script: Script = world.get_script()
	while script.resource_path.get_file() != WORLD_SCRIPT and script.get_base_script() != null:
		script = script.get_base_script()
	return script
