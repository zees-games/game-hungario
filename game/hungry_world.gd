@tool
extends "hungry_world_adopt.gd"

const HungryMonster := preload("hungry_monster.gd")
const HungryNetCommand := preload("net/hungry_net_command.gd")
const HungryPiece := preload("hungry_piece.gd")
const _state_type := GS2DState
const HungryPlayerStack := preload("hungry_player_stack.gd")
const HungryPreset := preload("hungry_preset.gd")
const HungryTuning := preload("hungry_tuning.gd")
const HungrySpectate := preload("hungry_spectate.gd")
const HungryWorldNative := preload("hungry_world_native.gd")

## The game: an arena, four fields of food, a set of monsters, and the rules that
## connect them.

const SERVICE := &"hungry_world"

## A monster ate a piece of food or a planted crumb.
signal food_eaten(player_id: int, grid_id: int, mass: float)

## A monster ate a fruit.
signal fruit_eaten(player_id: int, grid_id: int, kind: HungryContent.Fruit)

## A monster picked a throwable up.
signal item_taken(player_id: int, grid_id: int, item: StringName)

## A piece ate another player's piece.
signal piece_eaten(eater_id: int, victim_player: int, mass: float)

## A player lost their last piece.
signal player_died(player_id: int, killer_id: int)

signal player_spawned(player_id: int)

## A piece came into or went out of existence. What the netcode bridge replicates.
signal piece_created(piece: HungryPiece)
signal piece_destroyed(piece: HungryPiece)

signal projectile_thrown(shot: HungryProjectile)
signal projectile_impact(shot: HungryProjectile, at: Vector2, hit_player: int)

## Somebody was burst by a pepper.
signal monster_burst(player_id: int, by_player: int, pieces: int)

signal match_state_changed(from: GSMatch.State, to: GSMatch.State)

## The food field changed and a delta is waiting in [member field].
signal field_changed()

@export_group("Simulation")

@export_range(1, 240, 1) var tick_rate: int = HungryContent.TICK_RATE

## Whether this instance decides who eats whom.
@export var is_authority: bool = true

@export_group("World")

## Which mode this is. Null means [method HungryPreset.classic].
@export var preset: HungryPreset = null

@export var world_size: Vector2 = HungryContent.WORLD_SIZE

## Two peers with the same seed lay the same fields out, so a client can place eleven
## hundred pieces of food from one integer rather than receiving eleven hundred
## positions.
@export_range(1, 2147483647, 1) var world_seed: int = 20260828

@export_group("Service")

@export var register_service: bool = true

@export var service_scope: StringName = &""

## What a monster wedged in a refuge it has outgrown does (`[refuge-outgrown-1]`). Taken from
## the preset on setup and changed live by the server's `hungry_outgrown`.
enum Outgrown { ACCEPT, CAP, EJECT }
var outgrown: int = Outgrown.ACCEPT

## A layout variant set by whoever builds this world, over everything else. Empty: the
## operator's `hungry_warrens_corners`, then the preset's own. Read once, when the layout is
## built at setup — never mid-round: rocks moving under a monster are a different game.
var layout_variant: String = ""

## How deep into a rock counts as wedged, in units: less than this is a piece brushing one.
const WEDGED_DEPTH := 1.0

var match_node: GSMatch = null

## What an eaten monster does on every screen, and which death reactions the server allows:
## gs-player-char's `sv_ragdoll*` set. The module hands this world its own (bound to the
## cvars, which outlive a mode change); offline it is the stock set. See [method decide_death].
var ragdoll_rules: GSPlayerRagdollRules = GSPlayerRagdollRules.new()
var motor: GS2DMotor = null

## The throwables a monster may carry. gs-loadout's, so the server can check one
## without loading anything.
var items: GSItemCatalogue = null

## What decides whether a thrown item does anything, and how much.
var damage_gate: Callable = Callable()

## Whether a player's client is still behind its loading cover: `func(player_id: int) -> bool`.
var loading_fn: Callable = Callable()

## Where a dead monster's owner looks. Built by [method setup] on the authority and on a
## client alike, because both ends need the camera to point somewhere.
var spectate: HungrySpectate = null

## Who is in the session, which side, which trait, where they appear, and the physics.
var player_stack: HungryPlayerStack = null

## player id -> [HungryMonster].
var _monsters: Dictionary = {}
## What [method monsters] hands out; null after a join or a leave, never edited, so a walk in progress keeps its own.
var _roster: Variant = null

## piece id -> [HungryPiece]. Every live piece in the world.
var _pieces: Dictionary = {}

var _next_piece_id: int = 1
var _tick: int = 0
var _registered_name: StringName = &""

## The loops of [method tick] in gs-sim, when it can take them.
var _native_tick := HungryWorldNative.new()
## Who eats whom.
var _feast: RefCounted = GSNativeHooks.make(&"GSSimHungerFeast", "monsters do not eat each other")
var _one: Array[HungryMonster] = [null]
## Every monster's mass as [method _sync_flags] left it, in order; empty when the script did it.
var _masses := PackedFloat64Array()


func _exit_tree() -> void:
	if _registered_name != &"":
		GSRegistry.unregister_instance(_registered_name, self)
		_registered_name = &""


func setup() -> GSResult:
	if preset == null:
		preset = HungryPreset.classic()

	var preset_valid := preset.validate()

	if not preset_valid.ok:
		return preset_valid

	world_size = preset.world_size
	outgrown = preset.outgrown

	tunables = HungryContent.tunables()
	tunables.max_speed = preset.max_speed
	tunables.mass_rules.merge_delay_sec = preset.merge_delay_sec

	var server_config := HungryTuning.settings()
	predicted.rush_multiplier = server_config.rush_speed_multiplier
	predicted.frost_multiplier = server_config.frost_speed_multiplier
	predicted.split_cooldown_ticks = server_config.split_cooldown_ticks
	predicted.eject_cooldown_ticks = server_config.eject_cooldown_ticks
	predicted.max_speed = tunables.max_speed
	predicted.merge_delay_sec = preset.merge_delay_sec

	var valid := tunables.validate()
	if not valid.ok:
		return valid

	items = HungryContent.item_catalogue()

	var catalogue_valid := items.validate()
	if not catalogue_valid.ok:
		return catalogue_valid

	_build_arena()
	_native_tick.setup(self)

	motor = GS2DMotor.with_tunables(tunables)
	motor.body = arena.body

	# Before the field, because the field is culled against it.
	layout = HungryLayout.for_id(
		HungryLayout.with_variant(preset.layout, _chosen_layout_variant()), arena.bounds
	)

	field = HungryField.over(arena.bounds, world_seed)
	field.food.target_count = preset.food_target
	field.fruit.target_count = preset.fruit_target
	field.items.target_count = preset.item_target
	_cull_blocked(field.fill_all())
	field.populate(arena.grid)

	var match_result := _build_match()

	if not match_result.ok:
		return match_result

	spectate = HungrySpectate.new()
	if not spectate.attach_to(self):
		spectate = null
	_build_player_stack()

	if register_service:
		_registered_name = GSRegistry.scoped_name(SERVICE, service_scope) if service_scope != &"" else SERVICE
		GSRegistry.register(_registered_name, self)

	return GSResult.success(null)


## The bounded plane the pieces live on, sized to this world and added as its child.
func _build_arena() -> void:
	arena = GS2DArena.new()
	arena.name = "Arena"
	arena.register_service = false
	arena.bounds = Rect2(-world_size * 0.5, world_size)
	arena.cell_size = HungryContent.CELL_SIZE
	arena.interest_extent = Vector2(1180.0, 760.0)
	arena.interest_scales_with_size = true
	_use_native_grid()
	add_child(arena)
	arena.setup()


## Stands up the player-facing addons and binds them to this world.
func _build_player_stack() -> void:
	player_stack = HungryPlayerStack.new()
	player_stack.name = "PlayerStack"
	# A client mirrors what the server decided. It never applies a physics profile: its
	# tick rate is the server's, and a client counting at a different one would predict
	# a monster's mass against a schedule the server does not use.
	player_stack.apply_physics = is_authority
	player_stack.register_service = register_service
	add_child(player_stack)

	var res := player_stack.setup(self)

	if not res.ok:
		GSLog.warn(CHANNEL, "the player stack is off", {"why": res.error.message})
		remove_child(player_stack)
		player_stack.queue_free()
		player_stack = null


func _build_match() -> GSResult:
	var rules := HungryContent.rules(tick_rate)
	rules.mass_to_win = preset.win_mass
	rules.time_limit_sec = preset.time_limit_sec
	# The win condition is mass, and gs-match cannot know what mass is. This is the
	# whole of that bridge.
	rules.mass_fn = func(key: String) -> float:
		var monster := monster_for(int(key))
		return monster.mass() if monster != null else 0.0

	match_node = GSMatch.new()
	match_node.name = "Match"
	match_node.rules = rules
	match_node.register_service = false
	# Its own point only. Left to look for itself the match collects every spawn point under
	# the current scene, and a solo mode change has the old client's world in the tree beside
	# this one, freed a moment later (gs-match's history: it crashed the engine).
	match_node.spawns_ref = GSNodeRef.of_self()

	var config := GSMatchConfig.new()
	config.tick_rate = tick_rate
	config.auto_start = false
	config.balance_between_rounds = false
	config.idle_seconds = 0.0
	match_node.config = config

	# Before the match node enters the tree: [method GSMatch.refresh_spawns] runs from
	# `_ready` and warns when it finds nothing, so a point added afterwards silences every
	# respawn but not the one at startup.
	_add_spawn_point()
	add_child(match_node)

	match_node.respawn_due.connect(_on_respawn_due)
	match_node.state_changed.connect(
		func(from: GSMatch.State, to: GSMatch.State) -> void:
			# Reset first, announce afterwards: a listener told the round started while the old field is still there sends clients a field about to be thrown away,
			# and the new one then arrives as a delta on top of it (clients hold double the food).
			if to == GSMatch.State.LIVE:
				reset_world()

			match_state_changed.emit(from, to)
	)

	return GSResult.success(null)


## Gives gs-match one spawn point, which this game then ignores.
func _add_spawn_point() -> void:
	var point := GSSpawnPoint.new()
	point.name = "Nominal"
	# No cooldown: with one point, a cooldown would make it unavailable for two seconds
	# after every respawn and put the warning straight back.
	point.cooldown_ticks = 0
	match_node.add_child(point)


func start(tick: int = 0) -> void:
	_tick = tick
	match_node.start(tick)


## Puts the world back to its starting state. What a new round does.
func reset_world() -> void:
	# Through `_destroy_piece`, not by clearing the dictionary: clearing never emits [signal piece_destroyed],
	# which the netcode bridge listens to, so entities stay registered and clients keep the old round's pieces.
	for piece_id in _sorted_piece_ids():
		var piece: HungryPiece = _pieces.get(piece_id)

		if piece != null:
			_destroy_piece(piece)

	_pieces.clear()
	_shots.clear()

	for monster in monsters():
		monster.clear_pieces()
		monster.carried.clear()
		monster.effects.clear()

	# The old field leaves the grid before the new one enters it.
	for grid_id in field.alive_ids():
		arena.grid.remove(grid_id)

	# A fresh seed per round, so a server that has been up all night is not laying the
	# same field out for the hundredth time and the regulars have not learnt it.
	field.reseed(world_seed + match_node.round_number)
	_cull_blocked(field.fill_all())
	field.populate(arena.grid)
	field_changed.emit()


## Which variant of the layout to build: this world's own, then the operator's cvar, then the preset's.
## The cvar is read through the registry (none offline) and registered after the first world, so it takes effect from the next mode change.
func _chosen_layout_variant() -> String:
	if layout_variant != "":
		return layout_variant
	var console: Object = GSRegistry.get_service(&"gs_console")
	if console != null and console.has_method("get_string"):
		var operator := str(console.call("get_string", "hungry_warrens_corners", "")).strip_edges().to_lower()
		if HungryLayout.CORNER_VARIANTS.has(operator):
			return "" if operator == HungryLayout.CORNER_DEFAULT else operator
	return preset.layout_variant


func monster_for(id: int) -> HungryMonster:
	return _monsters.get(id)


## Everybody here, in joining order. Shared until somebody joins or leaves: read it, do not edit it.
func monsters() -> Array[HungryMonster]:
	if _roster == null:
		var out: Array[HungryMonster] = []
		out.assign(_monsters.values())
		_roster = out
	return _roster


func player_ids() -> Array[int]:
	var out: Array[int] = []
	out.assign(_monsters.keys())
	out.sort()
	return out


func piece_for(piece_id: int) -> HungryPiece:
	return _pieces.get(piece_id)


func pieces() -> Array[HungryPiece]:
	var out: Array[HungryPiece] = []
	for key in _sorted_piece_ids():
		out.append(_pieces[key])
	return out


func piece_count() -> int:
	return _pieces.size()


## Puts a player in the world with one piece.
## A spawn position with nobody big enough to eat you standing on it.
func _safe_spawn(id: int) -> Vector2:
	# [b]The director first, and it is the same rule rather than a different one.[/b]
	if player_stack != null:
		var chosen := player_stack.choose_spawn(id)

		if chosen.ok:
			var at3 := (chosen.value as GSSpawnChoice).transform.origin
			return _clear_of_layout(Vector2(at3.x, at3.y))

	var start_radius := tunables.mass_rules.radius_for(HungryContent.START_MASS)

	for attempt in range(14):
		var candidate := arena.spawn_position(id * 977 + attempt + _tick, 240.0)
		var threats := arena.overlapping(candidate, start_radius * 7.0)
		var dangerous := false

		for other_id in threats:
			if other_id >= HungryField.PIECE_ID_LIMIT:
				continue

			var piece: HungryPiece = _pieces.get(other_id)

			if piece != null and piece.mass() > HungryContent.START_MASS:
				dangerous = true
				break

		if not dangerous:
			return _clear_of_layout(candidate)

	# Every candidate was dangerous, which on a very full server is possible. Spawning
	# somewhere bad beats not spawning: the alternative is a player who watches.
	return _clear_of_layout(arena.spawn_position(id, 240.0))


## Moves a spawn out of the level's geometry, if it landed in it.
func _clear_of_layout(at: Vector2) -> Vector2:
	if layout == null or layout.is_empty():
		return at

	var start_radius := tunables.mass_rules.radius_for(HungryContent.START_MASS)
	return layout.nearest_clear(at, start_radius, arena.bounds)


## How deep [param piece] would sit in a rock at [param mass], where it stands, after the
## push-out and the arena clamp a tick would give it. 0 when it fits.
func wedged_depth(piece: HungryPiece, mass: float = -1.0) -> float:
	if layout == null or layout.is_empty():
		return 0.0
	return _native_tick.depth_at(self, piece.state.position,
		piece.radius() if mass < 0.0 else tunables.mass_rules.radius_for(mass))


## `cap`: the most of [param wanted] the piece can have and still fit where it stands, or its
## mass now if it is already wedged. Bisected, because growth is continuous and a piece in a
## room is not.
func _mass_that_fits(piece: HungryPiece, wanted: float) -> float:
	return _native_tick.mass_that_fits(self, piece, wanted)


## Where the player is pointing, in world units.
static func pointer_of(monster: HungryMonster, command: GS2DCommand) -> Vector2:
	if monster == null or command == null:
		return Vector2.ZERO

	return monster.centre() + command.aim * command.reach


## Moves one monster's pieces and pushes them apart. The spec of gs-sim's `GSSimHunger.roam`.
# native-twin: GSSimHunger.roam_all
func _roam(monster: HungryMonster, _command: GS2DCommand, _delta: float) -> void:
	_one[0] = monster
	_native_tick.roam_all(self, _one, _tick, is_authority)


## Whether [param player_id] may be eaten, burst, hit or hunted now. False only while their
## client is behind its loading cover; a bot or a world with no [member loading_fn] is always
## harmable, so a suite that never connects a client is unchanged.
func can_be_harmed(player_id: int) -> bool:
	if not loading_fn.is_valid():
		return true
	return not bool(loading_fn.call(player_id))


## Eaten by something at least this many times your mass: swallowed whole, which is this
## game's headshot (gs-player-char's `needs_headshot`: the headshot launch).
const SWALLOWED_WHOLE := 4.0

## The mass ratio a [code]death_power[/code] of 0 and of 1 stand for. A power launch needs 0.5,
## so it takes a monster ten times your size.
const POWER_FROM_RATIO := 2.0
const POWER_FULL_RATIO := 18.0


## How powerful an eat was, 0 to 1, from the eater's mass over the victim's.
static func power_of(ratio: float) -> float:
	return clampf((ratio - POWER_FROM_RATIO) / (POWER_FULL_RATIO - POWER_FROM_RATIO), 0.0, 1.0)


## The fall an eaten monster gets: gs-player-char's reaction rule over `sv_ragdoll_reactions`, seeded from the player and tick so every client draws the same one.
## [param mass] is the damage, [param away] the push on the plane. Authority only; a client draws the one that came on DIED.
func decide_death(player_id: int, swallowed: bool, power: float, mass: float, away: Vector2) -> GSPlayerDeath:
	return GSPlayerDeath.decide(
		ragdoll_rules.reactions() if ragdoll_rules != null else GSPlayerDeathReactions.stock(),
		swallowed, mass, Vector3(away.x, 0.0, away.y),
		GSPlayerDeath.seed_of(player_id, _tick), null, power
	)


## Removes a piece the authority says is gone. Client side.
func _sorted_piece_ids() -> Array[int]:
	var out: Array[int] = []
	out.assign(_pieces.keys())
	out.sort()
	return out


## Halves every eligible piece and throws one half along the aim.
## Takes back every slot that landed inside the level's own geometry.
func _cull_blocked(ids: Array[int]) -> Array[int]:
	if layout == null or layout.is_empty() or not is_authority or HungryWorldNative.LayoutNative.level == null:
		return ids

	var kept: Array[int] = []

	var answers := _native_tick.blocked(self, ids)
	for i in ids.size():
		if answers[i] == 1:
			field.take(ids[i])
		else:
			kept.append(ids[i])

	return kept


func _on_respawn_due(key: String, _spawn: GSSpawnPoint, _tick_value: int) -> void:
	spawn(int(key))


## Everything a player should be told about: pieces and food in their view.
func interest_for(player_id: int, limit: int = 420) -> Array[int]:
	var monster := monster_for(player_id)
	if monster == null or not monster.alive:
		return []
	return _native_tick.interest(self, monster, 95.0, limit)


func leaderboard(count: int = 10) -> Array[HungryMonster]:
	return _native_tick.leaders(monsters(), count)


func current_tick() -> int:
	return _tick


func describe() -> Dictionary:
	return {
		"tick": _tick,
		"authority": is_authority,
		"players": _monsters.size(),
		"pieces": _pieces.size(),
		"shots": _shots.size(),
		"field": field.describe() if field != null else {},
		"layout": layout.describe() if layout != null else {},
		"arena": arena.describe() if arena != null else {},
		"match": match_node.describe() if match_node != null else {},
	}


func describe_lines() -> PackedStringArray:
	var out := PackedStringArray()
	out.append("hungry   tick %d, %d pieces, %d in flight" % [
		_tick, _pieces.size(), _shots.size()
	])

	if field != null:
		out.append("field    %d food (%d planted), %d fruit, %d drops" % [
			field.food_count(), field.planted_count(),
			field.fruit_count(), field.item_count(),
		])

	for monster in leaderboard(8):
		out.append("  %-16s %8.0f  %d pieces  %-14s%s" % [
			monster.display_name.substr(0, 16),
			monster.mass(),
			monster.piece_count(),
			"+".join(monster.carried_names()),
			"" if monster.alive else "  (dead)",
		])

	return out
