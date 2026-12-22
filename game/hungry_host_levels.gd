extends RefCounted
## The addon levels this game is checked to run on, below the levels it is built against.
##
## requires.floor.json lowers four addons to the levels the released server lock carries
## (gs-server-deploy v0.1.204, 2026-12-18), so a fix can ship while a newer shell is held
## back. The game's own code uses nothing those levels lack (gs-ci's check-floor-uses.py,
## and v0.1.24 ran on that shell): on a host at the floor it runs the same path as on the
## newest one. This asks the host for each level once at load (server module) and names, in the log, any
## addon that is below what the game was checked on, since a host that mounts the pack
## without reading requires.json (a source run, an old loader) would otherwise fail later
## with a parse error that names a member instead of the addon. Keep FLOORS equal to
## requires.floor.json; headless_presentation checks they match.

const CHANNEL := "hungry.host"

const FLOORS := {
	"gs_bot": 62,
	"gs_core": 65,
	"gs_net": 33,
	"gs_player_char": 99,
	"gs_game": 82,
	"gs_menu": 29,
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
