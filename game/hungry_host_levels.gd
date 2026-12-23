extends RefCounted
## The addon levels this game is checked to run on: requires.floor.json lowers some below the built-against ones.
## The server module asks each once and logs any below its floor (a source run or old loader skips requires.json).
## Keep FLOORS equal to requires.floor.json; headless_presentation checks they match.

const CHANNEL := "hungry.host"

const FLOORS := {
	"gs_bot": 62,
	"gs_core": 68,
	"gs_net": 33,
	"gs_player_char": 99,
	"gs_game": 94,
	"gs_menu": 32,
}


## How many floored addons the host has below their floor, each named in the log. Zero on a sound host.
static func check() -> int:
	var low := 0
	if GSAddonApi.build_level("gs_bot") < int(FLOORS["gs_bot"]):
		low += _say("gs_bot")
	if GSAddonApi.build_level("gs_core") < int(FLOORS["gs_core"]):
		low += _say("gs_core")
	if GSAddonApi.build_level("gs_net") < int(FLOORS["gs_net"]):
		low += _say("gs_net")
	if GSAddonApi.build_level("gs_player_char") < int(FLOORS["gs_player_char"]):
		low += _say("gs_player_char")
	if GSAddonApi.build_level("gs_game") < int(FLOORS["gs_game"]):
		low += _say("gs_game")
	if GSAddonApi.build_level("gs_menu") < int(FLOORS["gs_menu"]):
		low += _say("gs_menu")
	return low


static func _say(addon: String) -> int:
	GSLog.error(CHANNEL, "this host's addon is older than the game was checked on", {  # perf-lint: allow alloc error path, once at load
		"addon": addon, "have": GSAddonApi.build_level(addon), "floor": int(FLOORS[addon]),
	})
	return 1
