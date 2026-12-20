extends GSGameWorkbenchSuite

## game-hungario: the workbench over the config binder, one edit per profile set, the export and its cfg round trip, and the bot count.
## Run: godot --headless --path . res://examples/headless_workbench.tscn

const HungryServerConfig := preload("../game/hungry_server_config.gd")
const HungryBotWorkbench := preload("../game/hungry_bot_workbench.gd")
const BOT_CHECKS := 2


func _make_config() -> GSConfig:
	return HungryServerConfig.new()


func _make_binder(config: GSConfig) -> GSGameConfigBinder:
	return HungryServerConfig.make_binder(config)


## The base suite's checks, then the bot count: `bot_quota` is a set of the workbench and an edit of it moves the cvar.
func _report(expected := -1) -> void:
	_section_bots()
	super._report(expected + BOT_CHECKS if expected >= 0 else expected)


func _section_bots() -> void:
	var console := GSConsole.new()
	add_child(console)
	var module := GSModule.new()
	module.console = console
	var quota := GSBotQuota.install(module, 6)
	var bots := HungryBotWorkbench.make_set(console)
	_check(quota != null and bots != null and bots.schema.size() == 3, "the bot_quota cvars make a workbench set")
	if bots == null:
		_check(false, "an edit of the bot count moves bot_quota")
		_check(false, "and a mode edit moves bot_quota_mode")
		module.free()
		console.free()
		return
	var wb := GSGameWorkbench.new()
	wb.panel_mode = 2
	wb.config = {"enabled": false}
	add_child(wb)
	var started := wb.start()
	var api: Variant = wb.api
	if not started.ok or api == null:
		_check(false, "the workbench starts for the bot set")
		wb.free()
		module.free()
		console.free()
		return
	api.add_set(bots)
	GSGameWorkbench.bind_cvar_set(bots, api.runtime, console)
	var edit: GSResult = api.handle(GSGameWorkbench.LOCAL_ACTOR, {"op": "set", "kind": HungryBotWorkbench.KIND, "id": GSGameWorkbench.CVAR_SET_ID, "key": "bot_quota", "value": 11})
	_check(edit.ok and console.get_int("bot_quota") == 11, "an edit of the bot count moves bot_quota", str(edit.error.message if not edit.ok else ""))
	var mode: GSResult = api.handle(GSGameWorkbench.LOCAL_ACTOR, {"op": "set", "kind": HungryBotWorkbench.KIND, "id": GSGameWorkbench.CVAR_SET_ID, "key": "bot_quota_mode", "value": "fixed"})
	_check(mode.ok and console.get_string("bot_quota_mode") == "fixed", "and a mode edit moves bot_quota_mode")
	wb.free()
	module.free()
	console.free()
