extends GSGameCheckSuite

const HungryBot := preload("../game/hungry_bot.gd")
const HungryPreset := preload("../game/hungry_preset.gd")
const HungryWorld := preload("../game/hungry_world.gd")
const HungryWorldNative := preload("../game/hungry_world_native.gd")

## The world's tick through gs-sim's `GSSimHunger` leaves every piece, monster and score where the script leaves them,
## to the bit: two worlds of one seed play side by side, one native and one script. With no library the native half is
## skipped; [code]GS_SIM_REQUIRE_NATIVE=1[/code] (CI) fails instead.


## A mod's world: its own hook must run, so the move stays in the script.
class ModdedWorld extends "../game/hungry_world.gd":
	var blocked := 0

	func block_piece(piece: HungryPiece) -> bool:
		blocked += 1
		return super.block_piece(piece)


const PRESETS := [&"classic", &"frenzy", &"gauntlet", &"warrens", &"reef", &"shallows", &"famine", &"feast"]
const SECTIONS := 4
const CHECKS := 12
const TICK_RATE := 60
const SEED := 9157
const BOTS := 12
const MATCH_BOTS := 32
## Ticks each preset plays in lockstep, and the bot match.
const PRESET_TICKS := 900
const MATCH_TICKS := 3600
const MOD_TICKS := 120
const BENCH_TICKS := 900

var _entered := 0
var _finished := 0
var _compared := 0
var _differed := 0
var _eaten := 0
## Ticks that began with somebody alive: a world is empty until its first match tick spawns them.
var _peopled := 0
var _first := ""


func _ready() -> void:
	GSLog.set_level(GSLog.Level.ERROR)
	_run.call_deferred()


func _run() -> void:
	print("Hungario native world tick")
	print("")
	if not _section_library():
		return
	_section_lockstep()
	_section_override()
	_section_cost()
	_report_sections(_entered, _finished, SECTIONS, CHECKS)


func _section_library() -> bool:
	_entered += 1
	print("the library has the tick")
	if not GSSim.has(&"hunger"):
		print("  gs-sim's hunger module is not loaded: the native half is skipped")
		var required := OS.get_environment("GS_SIM_REQUIRE_NATIVE") == "1"
		_check(not required, "the library is loaded (GS_SIM_REQUIRE_NATIVE=1)")
		_finished += 1
		_report_sections(_entered, _finished, 1, 1)
		return false
	_check(HungryWorldNative.enabled, "HungryWorldNative.enabled is on without the game turning it on")
	_finished += 1
	return true


func _section_lockstep() -> void:
	_entered += 1
	print("native and script worlds side by side")
	_zero()
	var ticks := 0
	for id: StringName in PRESETS:
		_lockstep(id, BOTS, PRESET_TICKS)
		ticks += PRESET_TICKS
	_verdict("every preset", ticks)
	_zero()
	_lockstep(&"classic", MATCH_BOTS, MATCH_TICKS)
	_verdict("a %d-bot match" % MATCH_BOTS, MATCH_TICKS)
	_finished += 1


func _verdict(what: String, ticks: int) -> void:
	print("  %s: native ran move %d of %d, field %d, pieces %d, flags %d of %d ticks; %d states compared, %d differed; %d pieces eaten" % [
		what, HungryWorldNative.moved, _peopled, HungryWorldNative.fed, HungryWorldNative.hunted, HungryWorldNative.swept, ticks, _compared, _differed, _eaten])
	_check(_peopled > ticks / 2 and HungryWorldNative.moved == _peopled, "%s: every move was native" % what, "%d of %d" % [HungryWorldNative.moved, _peopled])
	_check(HungryWorldNative.fed == ticks and HungryWorldNative.hunted == ticks and HungryWorldNative.swept == ticks, "%s: so were food, prey and flags" % what)
	_check(_compared > ticks and _differed == 0, "%s: nothing differs from the script" % what, _first)
	_check(_eaten > 0, "%s: monsters ate each other" % what)


func _section_override() -> void:
	_entered += 1
	print("a world that overrides block_piece keeps its hook")
	_zero()
	var world := ModdedWorld.new()
	_start(world, &"classic", BOTS)
	for tick in MOD_TICKS:
		world.tick(_commands(world, tick))
	_check(world.blocked >= MOD_TICKS and HungryWorldNative.moved == 0, "the script moved every piece", "%d calls, %d native" % [world.blocked, HungryWorldNative.moved])
	_check(HungryWorldNative.swept == MOD_TICKS, "the stages it leaves alone stay native")
	_drop(world)
	_finished += 1


func _section_cost() -> void:
	_entered += 1
	print("the cost: one tick of each world, alternated")
	var native := _world(&"classic", MATCH_BOTS)
	var script := _world(&"classic", MATCH_BOTS)
	var spent := [0, 0]
	for tick in BENCH_TICKS:
		var commands := [_commands(native, tick), _commands(script, tick)]
		for turn in 2:
			var at := (turn + tick) % 2
			HungryWorldNative.enabled = at == 0
			var start := Time.get_ticks_usec()
			(native if at == 0 else script).tick(commands[at])
			spent[at] += Time.get_ticks_usec() - start
	HungryWorldNative.enabled = true
	print("  %d bots, %d ticks: script %.3f ms, native %.3f ms per world tick" % [MATCH_BOTS, BENCH_TICKS, spent[1] / 1000.0 / BENCH_TICKS, spent[0] / 1000.0 / BENCH_TICKS])
	_check(spent[0] > 0 and spent[1] > 0, "both ways were timed")
	_drop(native)
	_drop(script)
	_finished += 1


func _zero() -> void:
	HungryWorldNative.moved = 0
	HungryWorldNative.fed = 0
	HungryWorldNative.hunted = 0
	HungryWorldNative.swept = 0
	_compared = 0
	_differed = 0
	_eaten = 0
	_peopled = 0
	_first = ""


func _lockstep(id: StringName, bots: int, ticks: int) -> void:
	var native := _world(id, bots)
	var script := _world(id, bots)
	native.piece_eaten.connect(func(_eater: int, _victim: int, _mass: float) -> void: _eaten += 1)
	for tick in ticks:
		var ours := _commands(native, tick)
		var theirs := _commands(script, tick)
		if native.monsters().any(func(monster: Object) -> bool: return monster.alive):
			_peopled += 1
		native.tick(ours)
		HungryWorldNative.enabled = false
		script.tick(theirs)
		HungryWorldNative.enabled = true
		_compare(native, script, "%s tick %d" % [id, tick])
	_drop(native)
	_drop(script)


func _compare(native: HungryWorld, script: HungryWorld, where: String) -> void:
	var ours := _states(native)
	var theirs := _states(script)
	_compared += theirs.size()
	if ours.size() != theirs.size():
		_differed += absi(ours.size() - theirs.size())
	for at in mini(ours.size(), theirs.size()):
		if ours[at] != theirs[at]:
			_differed += 1
			if _first == "":
				_first = "%s: native %s; script %s" % [where, bytes_to_var(ours[at]), bytes_to_var(theirs[at])]


## Every monster, then every piece, each as bytes, so a last-bit difference shows.
func _states(world: HungryWorld) -> Array[PackedByteArray]:
	var out: Array[PackedByteArray] = []
	for monster in world.leaderboard(1000):
		var record := world.match_node.scoreboard.find(str(monster.id))
		out.append(var_to_bytes([monster.id, monster.alive, monster.flags, monster.effects, monster.best_mass, monster.carried, monster.pieces.size(), record.score if record != null else 0]))
		for piece in monster.pieces:
			var state := piece.state
			out.append(var_to_bytes([piece.id, state.position, state.velocity, state.facing, state.radius, state.mass, state.active, state.flags, state.admin, state.tick, piece.drawn_from, piece.drawn_two_back]))
	return out


func _world(id: StringName, bots: int) -> HungryWorld:
	var world := HungryWorld.new()
	_start(world, id, bots)
	return world


func _start(world: HungryWorld, id: StringName, bots: int) -> void:
	world.is_authority = true
	world.name = "World"
	world.preset = HungryPreset.for_id(id)
	world.tick_rate = TICK_RATE
	world.world_seed = SEED
	world.register_service = false
	add_child(world)
	var ready_result := world.setup()
	if not ready_result.ok:
		push_error(str(ready_result.error))
	world.start(0)
	for i in bots:
		world.add_player(i + 1, "Bot %d" % (i + 1))


func _drop(world: HungryWorld) -> void:
	remove_child(world)
	world.free()


func _commands(world: HungryWorld, tick: int) -> Dictionary:
	var out := {}
	for monster in world.monsters():
		out[monster.id] = HungryBot.command_for(world, monster, tick)
	return out
