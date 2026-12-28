extends RefCounted

const HungryContent := preload("hungry_content.gd")
const HungryGrid := preload("hungry_grid.gd")
const HungryMonster := preload("hungry_monster.gd")
const HungryNetCommand := preload("net/hungry_net_command.gd")
const HungryWorld := preload("hungry_world.gd")

## A monster that plays itself.
##
## [b]It is a test fixture and a server that is never empty, not an opponent.[/b] It
## chases the best thing it can reach, runs from anything that can eat it, splits when
## that would win a chase, and throws what it is carrying at whoever is in front of it.
## That is enough to exercise every path in [HungryWorld] — eating, bursting, merging,
## dying, respawning — which is the job.
##
## [b]Everything here is deterministic.[/b] No [method @GlobalScope.randf], no clock: a
## bot's command is a pure function of the world, its own id and the tick, so a replay of
## a recorded round produces the same one. The little bit of variety that stops eight bots
## from moving as one body comes from hashing the id, which is the same trick
## [GS2DScatter] uses to place a field.
##
## [b]How well it plays is gs-bot's `bot_difficulty`[/b] ([GSBotSettings] on the world: the
## module binds the cvars, the offline client the console variables). Three of the settings
## mean something on a plate: `bot_sight` scales how far it looks ([constant SIGHT] at medium),
## `bot_reaction` how soon it runs from something that can eat it (the margin past six radii,
## [constant FLEE_MARGIN] at medium, scaled by medium's reaction over this one's), and
## `bot_aim_error` / `bot_aim_floor` how far off a throw leaves (degrees, either side, drawn
## from the id and the tick so it stays deterministic).

## How far a bot looks, in world units. Roughly a screen, so it does not react to things
## a player could not see it react to.
const SIGHT := 900.0

## How far past six of its radii a threat makes a medium bot run, in world units.
const FLEE_MARGIN := 180.0

## The preset every scale is relative to, so medium plays as this file always did.
static var _medium: GSBotProfile = GSBotProfile.new()

## How much bigger something has to be before it is worth running from. Slightly under
## the eat ratio, so a bot starts moving before it is actually in danger.
const FEAR_RATIO := 1.15

## Split when the prey is within this many of the bot's own radii and the split would
## still leave each half big enough to eat them.
const SPLIT_REACH := 3.2

## Throw at anything inside this, roughly ahead.
const THROW_REACH := 700.0


## gs-sim's `GSSimHungerBot`, made on the first batched ask.
static var _batch: Object = null
static var _asked := false


## Writes what every bot wants this tick into [param commands], id -> the [GS2DCommand] the caller keeps for that bot
## (empty for one with no living monster). One call for all of them, and the same objects every tick.
static func drive(world: HungryWorld, commands: Dictionary[int, GS2DCommand], tick: int) -> void:
	var grid := world.arena.grid as HungryGrid if world != null else null

	if commands.is_empty() or grid == null or grid.native() == null or not _ready():
		return

	var rules := world.tunables.mass_rules
	var asks := GSNativeHooks.overridden(rules, GS2DMassRules, ["can_split"], "hunger_bot")

	_batch.drive(  # perf-lint: allow dynamic_call one call a tick; gs-sim is asked by name
		grid.native(), world._monsters, world._pieces, commands, world.arena.bounds, tick, _rules_row(world, asks))

	if asks:
		for id: int in commands:
			var monster := world.monster_for(id)
			if monster != null:
				_veto_split(rules, monster, commands[id])


## The command each of [param monsters] wants this tick, in their order; a null or dead one gets an empty command.
## One call into gs-sim's [code]GSSimHungerBot[/code] looks and decides for every bot. An overridden
## [method GS2DMassRules.can_split] is asked for each bot that wants to split.
static func commands_for(
	world: HungryWorld,
	monsters: Array[HungryMonster],
	tick: int
) -> Array[GS2DCommand]:
	var commands: Array[GS2DCommand] = []

	for _monster in monsters:
		commands.append(GS2DCommand.new())

	var grid := world.arena.grid as HungryGrid if world != null else null

	if grid == null or grid.native() == null or not _ready():
		return commands

	var rules := world.tunables.mass_rules
	var asks := GSNativeHooks.overridden(rules, GS2DMassRules, ["can_split"], "hunger_bot")

	_batch.fill(  # perf-lint: allow dynamic_call one call; gs-sim is asked by name
		grid.native(), monsters, world._pieces, commands, world.arena.bounds, tick, _rules_row(world, asks))

	if asks:
		for i in monsters.size():
			_veto_split(rules, monsters[i], commands[i])

	return commands


## The numbers gs-sim's bots decide by. With an overridden `can_split` it is asked afterwards, so nothing forbids here.
static func _rules_row(world: HungryWorld, asks: bool) -> PackedFloat64Array:
	var rules := world.tunables.mass_rules
	var skill := GSBotSettings.of(world).profile
	return PackedFloat64Array([
		SIGHT * skill.sight / _medium.sight,
		FLEE_MARGIN * clampf(_medium.reaction / maxf(skill.reaction, 0.05), 0.25, 3.0),
		SPLIT_REACH, THROW_REACH, FEAR_RATIO, rules.eat_ratio,
		0.0 if asks else rules.min_split_mass, float(1 << 30) if asks else float(rules.max_pieces),
		skill.aim_floor, skill.aim_error,
		HungryContent.MAX_CARRIED, HungryNetCommand.MAX_REACH,
		GS2DCommand.BUTTON_SPLIT, GS2DCommand.BUTTON_ACTION,
	])


static func _ready() -> bool:
	if not _asked:
		_asked = true
		if GSSim.has(&"hunger_bot"):
			_batch = ClassDB.instantiate(&"GSSimHungerBot")
		if _batch == null:
			push_error("hungry_bot: gs-sim is not installed, so the bots stand still")
	return _batch != null


## Takes back a split an overridden [method GS2DMassRules.can_split] refuses.
static func _veto_split(rules: GS2DMassRules, monster: HungryMonster, command: GS2DCommand) -> void:
	if command.buttons & GS2DCommand.BUTTON_SPLIT == 0:
		return
	var head := monster.rider_piece()
	if head == null or not rules.can_split(head.mass(), monster.piece_count()):
		command.set_button(GS2DCommand.BUTTON_SPLIT, false)


## The command one bot wants this tick. Many bots are asked with [method commands_for].
static func command_for(world: HungryWorld, monster: HungryMonster, tick: int) -> GS2DCommand:
	return commands_for(world, [monster], tick)[0]
