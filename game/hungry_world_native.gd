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

const NOBODY: Array[HungryMonster] = []
const NOTHING: Array[int] = []

var _native: Object = GSNativeHooks.make(&"GSSimHunger", "nobody moves")
var _place := PackedFloat64Array()
## Each trait's share of the top speed, by id; the empty name's is the one an unknown trait gets.
var _speeds: Dictionary[Variant, Variant] = _make_speeds()
## The radii of a fruit, an item drop and each crumb tier, as [code]slots_blocked[/code] reads them, and the tiers' cuts.
var _sizes := PackedFloat64Array([HungryContent.FRUIT_RADIUS, HungryContent.ITEM_RADIUS]) + PackedFloat64Array(HungryContent.FOOD_TIER_RADIUS)
var _cutoffs := PackedFloat64Array(HungryContent.FOOD_TIER_CUTOFF)
## Whether a mode's own [code]_roam[/code] moves the monsters.
var roams_itself := false
## [method hunted]'s answer without the library.
var _nobody_seen: Array[Variant] = [PackedInt64Array(), PackedVector3Array(), PackedFloat64Array(), PackedFloat64Array()]


## Hands this tick's rules and rocks over. Before every other call that moves anything.
# native-twin: GSSimHunger.set_place
func begin(world: WorldShape, motor: GS2DMotor, delta: float) -> bool:
	if _native == null:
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
	return _native.set_place(_place, world.arena.bounds, body.bounds if body != null else Rect2(), body != null, rocks, delta)


## Asks once, before a world's first tick, whether its mode replaces the move.
func setup(world: WorldShape) -> void:
	roams_itself = GSNativeHooks.overridden(world, _world_script(world), MOVE_HOOKS, SYSTEM)


## Forgets the effects that have run out.
# native-twin: GSSimHunger.expire
func expire(monsters: Array[HungryMonster], tick: int) -> void:
	if _native != null:
		_native.expire(monsters, tick)


## Takes everybody's command and answers the buttons with a rule of their own, in pairs: whose (a place in
## [param monsters]) and which.
# native-twin: GSSimHunger.orders
func orders(monsters: Array[HungryMonster], commands: Dictionary[Variant, Variant], authority: bool) -> PackedInt64Array:
	if _native == null:
		return PackedInt64Array()
	return _native.orders(monsters, commands, HungryNetCommand.MAX_REACH, authority)


## Moves the living among [param monsters] by their last command and pushes their own pieces apart.
# native-twin: GSSimHunger.roam_all
func roam_all(world: WorldShape, monsters: Array[HungryMonster], tick: int, authority: bool) -> void:
	if _native != null:
		_native.roam_all(monsters, _speeds, world.tunables.max_speed, tick, authority)


## One predicted piece's tick. [param monster] and [param command] may be null.
# native-twin: GSSimHunger.roam_piece
func roam_piece(world: WorldShape, piece: HungryPiece, monster: HungryMonster, command: GS2DCommand, tick: int) -> void:
	if _native != null:
		_native.roam_piece(piece, monster, command, _speeds, world.tunables.max_speed, tick)


## Pushes one monster's own pieces apart.
# native-twin: GSSimHunger.separate
func separate(monster: HungryMonster, tick: int) -> void:
	if _native != null:
		_native.separate(monster.pieces, tick)


## What each piece has under it to eat: pairs of piece id and grid id, in the order the world eats.
# native-twin: GSSimHunger.meals
func meals(world: WorldShape, monsters: Array[HungryMonster]) -> PackedInt64Array:
	if _native == null:
		return PackedInt64Array()
	return _native.meals((world.arena.grid as HungryGrid).native(), monsters, world.tunables.mass_rules.eat_overlap, HungryField.PIECE_ID_LIMIT)


## Pairs of eater piece and another monster's piece in its reach, from the first piece that can eat one on.
# native-twin: GSSimHunger.prey_pairs
func prey_pairs(world: WorldShape, monsters: Array[HungryMonster], tick: int) -> PackedInt64Array:
	if _native == null:
		return PackedInt64Array()
	var rules := world.tunables.mass_rules
	return _native.prey_pairs((world.arena.grid as HungryGrid).native(), monsters, tick, rules.eat_overlap, rules.eat_ratio, HungryContent.MAW_RATIO_MULTIPLIER, HungryField.PIECE_ID_LIMIT)


## The monsters with two pieces ready to merge.
# native-twin: GSSimHunger.merging
func merging(monsters: Array[HungryMonster], tick: int) -> Array[HungryMonster]:
	if _native == null:
		return NOBODY
	return _native.merging(monsters, tick)


## The thrown things that land this tick: its place in [param shots], 1 if on somebody, and whom.
# native-twin: GSSimHunger.landings
func landings(world: WorldShape, shots: Array[Variant], monsters: Array[HungryMonster], tick: int) -> PackedInt64Array:
	if _native == null:
		return PackedInt64Array()
	return _native.landings(
		(world.arena.grid as HungryGrid).native(), shots, monsters, world.arena.bounds, Vector2i(tick, world.tick_rate),
		Vector3(HungryContent.THROW_SPEED, HungryContent.THROW_RANGE, HungryContent.THROW_RADIUS),
		HungryContent.ITEM_LURE, HungryField.PIECE_ID_LIMIT)


## Pushes everybody out of the solid hazards of [param places]; the bursts come back as a monster's place and a piece.
# native-twin: GSSimHunger.hazards
func hazards(monsters: Array[HungryMonster], places: PackedVector3Array, effects: PackedInt64Array) -> PackedInt64Array:
	if _native == null:
		return PackedInt64Array()
	return _native.hazards(monsters, places, effects)


## Everybody a hunter may notice: ids, places on the plane, loudness, and the health the director reads.
# native-twin: GSSimHunger.hunted
func hunted(monsters: Array[HungryMonster], hunters: Dictionary[Variant, Variant], masses: Dictionary[Variant, Variant], ratio: float, reach: float) -> Array[Variant]:
	if _native == null:
		return _nobody_seen
	return _native.hunted(monsters, hunters, masses, ratio, reach)


## Who meets whom, four numbers a meeting: hunter, place in [param monsters], piece, and 1 where the piece eats the hunter.
# native-twin: GSSimHunger.bites
func bites(monsters: Array[HungryMonster], hunters: Dictionary, masses: Dictionary, ratio: float) -> PackedInt64Array:  # perf-lint: allow untyped_array a hunter's fields differ in type
	if _native == null:
		return PackedInt64Array()
	return _native.bites(monsters, hunters, masses, ratio)


## The [param pieces] the rocks hold too tight.
# native-twin: GSSimHunger.stuck
func wedged(world: WorldShape, pieces: Array) -> Array:  # perf-lint: allow untyped_array a dictionary's values
	if _native == null:
		return NOTHING
	return _native.stuck(pieces, world.arena.bounds, world.layout.blocks)


## How deep a circle of [param radius] at [param at] stays in the rocks once pushed out of what it can be.
# native-twin: GSSimHungerLevel.wedged_depth
func depth_at(world: WorldShape, at: Vector2, radius: float) -> float:
	var level := LayoutNative.level
	return 0.0 if level == null else level.wedged_depth(at, radius, world.arena.bounds, world.layout.blocks)


## The most of [param wanted] mass [param piece] can have where it is.
# native-twin: GSSimHungerLevel.mass_that_fits
func mass_that_fits(world: WorldShape, piece: HungryPiece, wanted: float) -> float:
	var level := LayoutNative.level
	if level == null or world.layout == null or world.layout.is_empty():
		return wanted
	var rules := world.tunables.mass_rules
	return level.mass_that_fits(piece.state.position, piece.mass(), wanted, rules.base_radius, rules.radius_exponent, world.arena.bounds, world.layout.blocks)


## 1 for each of the field's [param ids] that stands in a rock.
# native-twin: GSSimHungerLevel.slots_blocked
func blocked(world: WorldShape, ids: Array[int]) -> PackedByteArray:
	return LayoutNative.level.slots_blocked(world.field, ids, _sizes, _cutoffs, world.layout.blocks)


## Writes the flags of [param monsters] and their pieces; answers each one's mass.
# native-twin: GSSimHunger.sweep
func sweep(monsters: Array[HungryMonster], tick: int) -> PackedFloat64Array:
	if _native == null:
		return PackedFloat64Array()
	return _native.sweep(monsters, tick)


## Writes the masses [method sweep] gave into [param records], the scoreboard's by key.
# native-twin: GSSimHunger.scores
func scores(monsters: Array[HungryMonster], masses: PackedFloat64Array, records: Dictionary[Variant, Variant]) -> void:
	if _native != null:
		_native.scores(monsters, masses, records)


## The grid ids a player is sent, its surroundings' pieces before the food.
# native-twin: GSSimHunger.interest_ids
func interest(world: WorldShape, monster: HungryMonster, usual: float, limit: int) -> Array[int]:
	if _native == null:
		return NOTHING
	return _native.interest_ids((world.arena.grid as HungryGrid).native(), monster, world.arena.interest_extent, usual, HungryField.PIECE_ID_LIMIT, limit)


## The [param count] heaviest of [param ranked], the heaviest first.
# native-twin: GSSimHunger.heaviest
func leaders(ranked: Array[HungryMonster], count: int) -> Array[HungryMonster]:
	if _native == null:
		return NOBODY
	return _native.heaviest(ranked, count)


static func _make_speeds() -> Dictionary[Variant, Variant]:
	var speeds: Dictionary[Variant, Variant] = {}
	for id: StringName in HungryContent.TRAIT_IDS:
		speeds[id] = HungryContent.trait_speed(id)
	speeds[&""] = HungryContent.trait_speed(&"")
	return speeds


static func _world_script(world: WorldShape) -> Script:
	var script: Script = world.get_script()
	while script.resource_path.get_file() != WORLD_SCRIPT and script.get_base_script() != null:
		script = script.get_base_script()
	return script
