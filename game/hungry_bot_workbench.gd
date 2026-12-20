extends RefCounted

## The bot count in the workbench: gs-server's `GSBotQuota` cvars (how many, in which mode, whether they play on an empty
## server) as one cvar set, so an admin edits them live in the window, on the web page or from a client.

## The workbench kind of the set (saved to cfg/.../bots/server.yml).
const KIND := "bots"

const TYPES := {"bot_quota": "int", "bot_quota_mode": "string", "bot_quota_empty": "bool"}


## The set over [param console]'s `bot_quota*` cvars; null before [method GSBotQuota.install] made them.
static func make_set(console: GSConsole) -> GSProfileSet:
	return GSGameWorkbench.cvar_set(console, TYPES, KIND)
