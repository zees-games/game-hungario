extends RefCounted

## The eight modes' dials as configs: one [GSGameConfigBinder] per mode, kind `mode_<id>` (`cfg/game/game-hungario/mode_frenzy/frenzy.yml`), laid over [HungryPreset] by [method preset_for].
##
## A mode scene builds its preset before the module exists, so this is static and loads on first use.

const HungryPreset := preload("hungry_preset.gd")
const HungryModeConfig := preload("hungry_mode_config.gd")

const GAME_ID := "game-hungario"
const IDS: Array[StringName] = [&"classic", &"frenzy", &"gauntlet", &"warrens", &"reef", &"shallows", &"famine", &"feast"]

static var binders := {}
static var _result: GSResult = null
## The start menu's choice the modes were loaded with. A second game in the same process may bring another one.
static var _choice := ""


# hot-script: runs when a mode is built, never per tick
static func load_all() -> void:
	var choice := OS.get_environment("GS_START_OPTIONS")
	if _result != null and (choice == "" or choice == _choice):
		return
	_choice = choice
	_result = GSResult.success(null)
	for id in IDS:
		var raw := HungryPreset.for_id(id)
		var config := HungryModeConfig.new()
		config._mode_id = String(id)
		config.world_width = raw.world_size.x
		config.world_height = raw.world_size.y
		config.food_target = raw.food_target
		config.fruit_target = raw.fruit_target
		config.item_target = raw.item_target
		config.win_mass = raw.win_mass
		config.time_limit_sec = raw.time_limit_sec
		config.outgrown = raw.outgrown
		var binder := GSGameConfigBinder.create(config, GAME_ID, "hungry_mode_" + String(id))
		binder.profile_kind = "mode_" + String(id)
		binder.profile_id = String(id)
		binders[id] = binder
		var res := binder.load_layers()
		if not res.ok and _result.ok:
			_result = res


## The load outcome: a failure when strict and a layer was wrong.
static func result() -> GSResult:
	load_all()
	return _result


## The mode [param id] with its configured values: use this, not [method HungryPreset.for_id], wherever a game is built.
static func preset_for(id: StringName) -> HungryPreset:
	var preset := HungryPreset.for_id(id)
	load_all()
	var binder: GSGameConfigBinder = binders.get(preset.id)
	if binder == null:
		return preset
	var c: HungryModeConfig = binder.config
	preset.world_size = Vector2(c.world_width, c.world_height)
	preset.food_target = c.food_target
	preset.fruit_target = c.fruit_target
	preset.item_target = c.item_target
	preset.win_mass = c.win_mass
	preset.time_limit_sec = c.time_limit_sec
	preset.outgrown = c.outgrown
	return preset


## Forgets everything loaded (tests).
static func reset() -> void:
	binders = {}
	_result = null


## The mode the start menu chose, or [param fallback]. By path: a build with an older gs-game has no such choice.
# hot-script: read when a match opens, never per tick
static func start_mode(fallback: StringName = &"") -> StringName:
	var path := "res://addons/gs_game/runtime/gs_game_start_options.gd"
	var mode: StringName = load(path).start_mode() if ResourceLoader.exists(path) else &""
	return mode if IDS.has(mode) else fallback
