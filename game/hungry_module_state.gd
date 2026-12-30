extends GSGameModule

const HungryAmbience := preload("hungry_ambience.gd")

const HungryMapConfig := preload("hungry_map_config.gd")

const HungryPaths := preload("hungry_paths.gd")

const HungryBot := preload("hungry_bot.gd")

const HungryCombat := preload("hungry_combat.gd")

const HungryContent := preload("hungry_content.gd")

const HungryHazards := preload("hungry_hazards.gd")

const HungryHunters := preload("hungry_hunters.gd")

const HungryMaps := preload("hungry_maps.gd")

const HungryModTools := preload("hungry_mod_tools.gd")

const HungryMonster := preload("hungry_monster.gd")

const HungryNetBridge := preload("net/hungry_net_bridge.gd")

const HungryProgress := preload("hungry_progress.gd")

const HungryServices := preload("hungry_services.gd")

const HungryTuning := preload("hungry_tuning.gd")

const HungryModes := preload("hungry_modes.gd")

const HungryBotWorkbench := preload("hungry_bot_workbench.gd")

const HungryWorld := preload("hungry_world.gd")

## The workbench kind of the ambience cvar set (saved to cfg/.../ambience/server.yml).
const AMBIENT_KIND := "ambience"

## Binds a [HungryWorld] and its netcode to a [GSServer]: the tick, join, console, bots and game
## descriptors. The only file naming gs-server. The manager outlives the world: rebuilding
## [GSNetManager] on a game change would reset ids, peers and the clock, so only the bridge is rebound.

## The drawn mode ballot's notice topic. The client shell draws one menu per topic, and a
## server running several games sends its own `game_ballot` beside this one.
const MAP_BALLOT_TOPIC := &"map_ballot"

## Snapshots a second. Twenty is the number [GS2DNetSync.estimated_bits] was sized
## against: a hundred visible pieces at 104 bits each is about 1.3 kB a snapshot, so 20 Hz
## is 26 kB/s to a player in a crowd and a great deal less to everybody else.
const SNAPSHOT_RATE := 20

## Ids at or above this belong to bots. Well clear of anything [GSServer] hands out,
## which counts up from 1.
const BOT_ID_BASE := 900001

## The modes this server can switch between.
const GAME_CLASSIC := "hungry_classic"

const GAME_FRENZY := "hungry_frenzy"

const GAME_GAUNTLET := "hungry_gauntlet"

const GAME_WARRENS := "hungry_warrens"

const GAME_REEF := "hungry_reef"

const GAME_SHALLOWS := "hungry_shallows"

const GAME_FAMINE := "hungry_famine"

const GAME_FEAST := "hungry_feast"

## The world, which is gs-game's `game`; typed here because every call on it is the game's own.
var world: HungryWorld:
	get:
		return game as HungryWorld if game != null and is_instance_valid(game) else null
	set(value):
		game = value

## The base holds these as plain nodes; the typed views are what this game's code calls.
var hbridge: HungryNetBridge:
	get:
		return bridge as HungryNetBridge if bridge != null and is_instance_valid(bridge) else null

var hservices: HungryServices:
	get:
		return services as HungryServices if services != null and is_instance_valid(services) else null

## userid -> true, for the humans seated in the world.
var _joined: Dictionary:
	get:
		return roster.joined if roster != null else {}

## What players may bring in, and where their choices are kept.
## Memory-backed, right for a dedicated server (a persistent loadout is gs-user's profile); an operator
## points the config at the local backend or subclasses [GSLoadoutStore], which is the seam.
var loadouts: GSLoadoutManager = null

## Where the services write punishments: [constant HungryServices.PUNISHMENTS_PATH] unless a host says
## otherwise before this loads. Static because gs-server constructs the module in `load_module`,
## so no instance exists to set a field on.
static var punishments_path: String = HungryServices.PUNISHMENTS_PATH

## gs-moderation's live tools with this game's verbs (`HungryModTools`), and their
## commands. Built here rather than in the services layer because the world they act on is
## replaced by a game change and this module is what knows the current one.
var mod_tools: GSModTools = null

var mod_commands: GSModToolCommands = null

## NPC monsters, and the director that decides when they arrive.
var hunters: HungryHunters = null

## How good the hunters are, server-wide: `npc_skill`, `npc_reaction_scale`,
## `npc_reaction_min`. Here rather than on [member hunters] because the console is
## registered before the hunters are built, and the value has to be there to hand them.
var npc_skill: GSNpcAiSkill = GSNpcAiSkill.new()

## Rocks, spikes and lures.
var hazards: HungryHazards = null

## What a throwable does to somebody, through gs-combat's rules.
var combat: HungryCombat = null

## Boards and achievements over the numbers this game already counts.
var progress: HungryProgress = null

## The modes as maps, the rotation, and the vote over them.
var maps: HungryMaps = null

## Reports this server to its site listing, when an operator has configured one.
##
## Null on a server with no integration token, which is every LAN game and every test.
var backbone: GSBackboneClient = null

## Counts what every monster did, and reports it through [member backbone].
## Always built (the session figures are the game's own); reported only with a backbone. Keyed by the
## scoped id gs-platform resolved, so a guest with no scoped key is counted under nothing.
var stats: GSStatsTracker = null
## The skill rank (gs-stats' GSStatsRank): weighted lifetime figures, filed as rank_score.
var rank: GSStatsRank = null
## Files kills for the head-to-head table (gs-stats), keyed like the counters.
var _kill_feed: GSStatsEventFeed = null

## userid -> the scoped key the tracker knows them by.
var _stat_keys: Dictionary = {}

## player id -> display name, for the bots.
var _bots: Dictionary = {}
## id -> the [GS2DCommand] each bot is driven through, rewritten in place every tick.
var _bot_commands: Dictionary[int, GS2DCommand] = {}

var _next_bot_id: int = BOT_ID_BASE

## Gets the bots from the number there are to the number [GSBotQuota] wants, named.
var _roster := GSBotRoster.new()

## `hungry_bots`, the old fixed count, kept only as an alias. See [method _register_console].
var _cv_bots: GSConVar = null

## How many bots, from how many people: gs-server's one rule for every game.
var _quota: GSBotQuota = null

var _cv_pack: GSConVar = null

var _cv_auth_config: GSConVar = null

var _cv_hunters: GSConVar = null

## gs-workbench over the config and the modes; null until the load finishes.
var workbench: GSGameWorkbench = null

## Per-preset spawn points, one set for the module's life: every world's player stack applies
## it and the workbench edits it, so a mode change does not leave the workbench on a freed stack.
var spawn_overrides: GSProfileSet = GSSpawnOverrides.make_set(HungryMapConfig.GAME_ID)

## The admins' permission check the workbench runtime asks through [method _runtime_permit].
var _admin_permit := Callable()

## gs-player-char's `sv_ragdoll*` set: how an eaten monster goes down. The module's, because
## the cvars outlive a mode change and the world does not; each world is handed this one.
var ragdoll_rules: GSPlayerRagdollRules = GSPlayerRagdollRules.new()

## The ambience cvars (`hungry_ambient*`): REPLICATED, because each client plays its own ambience under the server's intent.
var ambient_rules: GSAmbienceRules = HungryAmbience.make_rules()

var _cv_hazards: GSConVar = null

## Who last said something. What `hungry_status` reports, off the accepted line.
var _last_spoke: String = ""

func _module_name() -> String:
	return "hungry"

func _module_version() -> String:
	return "0.1.0"

func _module_description() -> String:
	return "Monsters that eat: food, fruit, throwables, and each other."

func _module_author() -> String:
	return "dot"


## What a player owns.
## Nothing by default, deliberately: granting everything passes every test and ships free unlocks nobody
## reports. Only items marked free are permitted until gs-platform's entitlement source says otherwise.
func _entitlements_for_key(user_key: String) -> GSLoadoutEntitlements:
	var granted := GSLoadoutEntitlements.none()
	var platform: Object = server.modules.get_module("platform")

	if platform == null or not platform.has_method("entitlements_for"):
		return granted

	var owned: Variant = platform.call("entitlements_for", user_key)

	if owned is PackedStringArray or owned is Array:
		for id in (owned as Array if owned is Array else Array(owned)):
			granted.grant(StringName(str(id)))

	return granted

## The manager's answer, not [method _entitlements_for_key]'s: the manager adds what the site store sold, and a bridge that did not know of it refused the loadout holding it.
func _entitlements_for_player(player_id: int) -> GSLoadoutEntitlements:
	var key: String = HungryContent.loadout_key(player_id)
	return loadouts.entitlements_for(key) if loadouts != null else _entitlements_for_key(key)

## Saves a published loadout, so it survives a respawn and a mode change.
## Through the manager, the trust boundary (rate limit, cap, schema, entitlements, key usability);
## the bridge's schema validation is repeated so neither half is the only check.
func _store_loadout(player_id: int, loadout: GSLoadout) -> GSResult:
		# Awaited: a store write may be slow, and the cache must not update before it succeeds, or a player
		# loses their change at the next load without explanation.
	return await loadouts.publish(HungryContent.loadout_key(player_id), loadout, 0)

## The loadout a player spawns with, loaded from the store.
## Awaited, so not on the join path: the player enters with the schema default and their own arrives
## a moment later.
func _apply_stored_loadout(player_id: int) -> void:
	var active: GSResult = await loadouts.active_for(
		HungryContent.loadout_key(player_id)
	)

	if not active.ok or world == null:
		return

	var monster := world.monster_for(player_id)

	if monster == null:
		return

	monster.wear_loadout(active.value)
	hbridge._announce(monster)


## Starts reporting this server to its listing, if an operator has configured one.
## The token comes from a config file only: it is a sensitive key (refused from environment and argv)
## and a cvar would be settable over RCON. Absent one, the server is simply not listed.
func _build_reporting() -> void:
	var config := GSAuthConfig.new()
	var path := _cv_auth_config.get_string() if _cv_auth_config != null else ""

	if path != "" and FileAccess.file_exists(path):
		var loaded := config.load_layered(path)

		if not loaded.ok:
			log_warn("could not read the backbone configuration", {
				"path": path, "error": str(loaded.error)
			})
			return

	if config.integration_token.strip_edges() == "":
		log_info("no integration token; this server will not appear in a listing", {
			"config": path
		})
		return

	backbone = GSBackboneClient.new()
	backbone.name = "Backbone"
	backbone.config = config
	# Sampled when they are sent rather than pushed when they change, which is the whole
	# reason these are callables: a report is a snapshot of now, not of the last time
	# somebody joined.
	backbone.stats_provider = stats_report
	backbone.roster_provider = roster_report
	add_child(backbone)

	var started := backbone.start()

	if not started.ok:
		log_warn("backbone reporting did not start", {"error": str(started.error)})
		remove_child(backbone)
		backbone.queue_free()
		backbone = null
		return

	log_info("reporting to the site listing", {"url": config.backbone_url})

## What this server looks like from outside.
## gs-server's own report says `bots: 0`, so a listing would overstate humans; the map is the mode
## (`hungry_frenzy`), not the content id. Public so it can be checked without a token.
func stats_report() -> Dictionary:
	var report := server.to_stats_report()

	report["bots"] = bot_count()
	report["curUsers"] = _joined.size()
	report["gameMode"] = "ffa"

	if world != null and world.preset != null:
		report["map"] = String(world.preset.id)

	return report

func roster_report() -> Array:
	return server.to_roster_report()


## What this game counts per player. Declared once; the site learns it at boot.
## Every stat is published. The kinds are the contract: `top_mass` is a BEST, so a monster that shrank
## keeps its record, and everything else adds.
static func stats_schema() -> GSStatsSchema:
	var schema := GSStatsSchema.new()
	for id in [&"food", &"fruit", &"pieces_eaten", &"kills", &"deaths", &"bursts", &"items"]:
		schema.define(id).publish = true
	var mass := schema.define(&"mass_eaten", GSStatsDef.Kind.COUNTER, "Mass eaten")
	mass.publish = true
	mass.decimals = 1
	var top := schema.define(&"top_mass", GSStatsDef.Kind.BEST, "Biggest")
	top.publish = true
	top.decimals = 1
	var _rank := GSStatsRank.declare(schema, &"rank_score", "Rank score")
	return schema

# By path: a gs-stats from before boards has no such file.
const BOARDS_SCRIPT := "res://addons/gs_stats/runtime/gs_stats_boards.gd"
const BOARD_ROWS := [
	{"key": "top_mass", "stat": &"top_mass", "name": "Biggest monster", "unit": " mass"},
	{"key": "pieces_eaten", "stat": &"pieces_eaten", "name": "Most devoured"},
]


func _build_stats() -> void:
	stats = GSStatsTracker.new()
	stats.name = "Stats"
	stats.schema = stats_schema()
	stats.report_to_backbone = backbone != null
	stats.reporter.client = backbone
	add_child(stats)
	rank = GSStatsRank.new()
	rank.terms = [
		{"stat": "pieces_eaten", "weight": 1.0},
		{"stat": "kills", "weight": 1.0},
		{"stat": "fruit", "weight": 0.2},
		{"stat": "food", "weight": 0.01},
		{"stat": "bursts", "weight": 0.25},
		{"stat": "deaths", "weight": -0.5},
	]
	rank.record_fn = func(who: Variant, stat: StringName, value: float) -> void: stats.record(StringName(str(who)), stat, value)
	_kill_feed = GSStatsEventFeed.new(stats)
	_kill_feed.key_of = func(id: Variant) -> StringName: return _stat_key(int(id))
	_kill_feed.extra = func() -> Dictionary: return {"mode": String(world.preset.id) if world != null and world.preset != null else ""}
	# The registered tracker is what GSGameStatsReport's default apply flips.
	GSRegistry.register(GSGameStatsFeed.SERVICE, stats)
	var _report := bind_stats_report()

	# The site boards of HungryProgress.board_defs that a visit's numbers answer: nothing else files them.
	# Not fewest_deaths, which standing still would win.
	if ResourceLoader.exists(BOARDS_SCRIPT):
		var site_boards: GDScript = load(BOARDS_SCRIPT)
		site_boards.attach(stats, BOARD_ROWS)

	_watch_stats(world)


## Counts what happens in [param target]: at load, and again for the world each mode change brings.
func _watch_stats(target: HungryWorld) -> void:
	if target == null or stats == null or target.food_eaten.is_connected(_on_stat_food):
		return
	target.food_eaten.connect(_on_stat_food)
	target.fruit_eaten.connect(_on_stat_fruit)
	target.item_taken.connect(_on_stat_item)
	target.piece_eaten.connect(_on_stat_piece)
	target.player_died.connect(_on_stat_death)
	target.monster_burst.connect(_on_stat_burst)
	if target.match_node != null:
		target.match_node.round_ended.connect(_report_round_points)


## App points for a finished round (`round_played`), one per seated player; an abandoned round pays nobody.
func _report_round_points(_number: int, _winner: int, outcome: int) -> void:
	if outcome == GSMatchRules.Outcome.ABANDONED or roster == null:
		return
	for userid: int in roster.joined:
		var session := roster.session_of(userid)
		if session != null:
			var _r := report_points(session, "round_played", 1, {"humans": roster.joined.size()})


## The tracker's key for a world player id, or empty for a bot or a keyless guest.
func _stat_key(player_id: int) -> StringName:
	return StringName(str(_stat_keys.get(player_id, "")))

func _note_mass(player_id: int) -> void:
	var key := _stat_key(player_id)
	if key == &"":
		return
	var monster := world.monster_for(player_id)
	if monster != null:
		stats.record(key, &"top_mass", monster.mass())

func _on_stat_food(player_id: int, _grid_id: int, mass: float) -> void:
	var key := _stat_key(player_id)
	if key == &"":
		return
	stats.record(key, &"food")
	stats.record(key, &"mass_eaten", mass)
	_note_mass(player_id)
	_publish_rank(key)

func _on_stat_fruit(player_id: int, _grid_id: int, _kind: HungryContent.Fruit) -> void:
	var key := _stat_key(player_id)
	if key != &"":
		stats.record(key, &"fruit")
		_publish_rank(key)

func _on_stat_item(player_id: int, _grid_id: int, _item: StringName) -> void:
	var key := _stat_key(player_id)
	if key != &"":
		stats.record(key, &"items")

func _on_stat_piece(eater_id: int, _victim: int, mass: float) -> void:
	var key := _stat_key(eater_id)
	if key == &"":
		return
	stats.record(key, &"pieces_eaten")
	stats.record(key, &"mass_eaten", mass)
	_note_mass(eater_id)
	_publish_rank(key)

func _on_stat_death(player_id: int, killer_id: int) -> void:
	var victim := _stat_key(player_id)
	if victim != &"":
		stats.record(victim, &"deaths")
		_publish_rank(victim)
	var killer := _stat_key(killer_id)
	if killer != &"" and killer_id != player_id:
		stats.record(killer, &"kills")
		_publish_rank(killer)
		var _filed := _kill_feed.report_kill(killer_id, player_id)

func _on_stat_burst(_player_id: int, by_player: int, _pieces: int) -> void:
	var key := _stat_key(by_player)
	if key != &"":
		stats.record(key, &"bursts")
		_publish_rank(key)

## Republishes a player's rank_score from the stored lifetime baseline plus this session.
func _publish_rank(key: StringName) -> void:
	if rank != null and stats.has_player(key):
		var _s := rank.publish_lifetime(key, stats.session_values(key), stats.schema)

## Starts counting for a session under gs-game's stable per-server key (guests too); a bot is counted under nothing.
func _begin_stats(session: GSClientSession) -> void:
	if stats == null:
		return
	if session.local:
		return
	var key := String(stats_feed.key_for(session))
	_stat_keys[session.userid] = StringName(key)
	# The stored lifetime totals are read before this session's figures are flushed into the store (reading later would count them twice).
	if rank != null and stats.store != null:
		rank.load_baseline(stats.store, StringName(key))
	stats.begin(StringName(key), session.display_name)


func _end_stats(session: GSClientSession) -> void:
	if stats == null or not _stat_keys.has(session.userid):
		return
	if rank != null:
		rank.forget(_stat_keys[session.userid])
	stats.end(_stat_keys[session.userid])
	_stat_keys.erase(session.userid)
	stats_feed.forget(session.userid)


## The avatar gs-platform resolved for this session, if there is a gs-platform.
## Duck-typed on purpose: naming [code]GSPlatformModule[/code] would make a LAN server impossible
## without gs-auth and gs-user. A module answering to `player_for` is enough (gs-server's admin contract).
func _avatar_for(session: GSClientSession) -> GSAvatar:
	var platform: Object = server.modules.get_module("platform")

	if platform == null or not platform.has_method("player_for"):
		return null

	var player: Variant = platform.call("player_for", session)

	if player == null or not (player is Object):
		return null

	var avatar: Variant = (player as Object).get("avatar")
	return avatar as GSAvatar if avatar is GSAvatar else null


## Keeps the bot population where [GSBotQuota] says and hands each one its command.
## Every tick: it is two counts and a comparison, and a joining person takes a bot's place on the tick
## they arrive. A leaver is out of the world before the next tick, so nobody half-disconnected counts.
func _drive_bots() -> void:
	var wanted := 0

	if _quota != null:
		var humans := maxi(world.player_ids().size() - _bots.size(), 0)
		var slots: int = server.config.max_players if server != null and server.config != null else -1
		wanted = _quota.wanted(humans, slots)

	# gs-bot's roster: named from its pool, never a person's name, newest out first.
	# The names in use are asked for only on the ticks that add one.
	var taken: Array = []
	if wanted > _bots.size():
		for id in world.player_ids():
			var someone := world.monster_for(id)
			if someone != null:
				taken.append(someone.display_name)
	var _kept := _roster.keep(wanted, _bots.keys(), _add_bot, _remove_bot, taken)

	HungryBot.drive(world, _bot_commands, tick)
	hbridge._commands.merge(_bot_commands, true)

func _remove_bot(doomed: Variant) -> void:
	world.remove_player(int(doomed))
	_on_bot_removed(int(doomed))

func _on_bot_added(bot_id: int, display_name: String) -> void:
	_bots[bot_id] = display_name
	_bot_commands[bot_id] = GS2DCommand.new()

func _on_bot_removed(bot_id: int) -> void:
	var _gone := _bots.erase(bot_id)
	var _unmanned := _bot_commands.erase(bot_id)

func clear_bots() -> void:
	_bots.clear()
	_bot_commands.clear()

## Adds one bot called [param display_name]; its id, or 0 when the bridge refused.
func _add_bot(display_name: String) -> int:
	var bot_id := _next_bot_id
	_next_bot_id += 1

	var index := bot_id - BOT_ID_BASE
	var added := hbridge.add_player(0, bot_id, display_name)

	if not added.ok:
		log_warn("could not add a bot", {"error": str(added.error)})
		return 0

		# Bots take turns through the traits and throwables so the loadout paths a human's choice takes are
		# exercised on a server nobody has joined, and an operator sees them doing something.
	var monster: HungryMonster = added.value
	var loadout := GSLoadout.empty(hbridge.loadout_schema.id)
	loadout.set_item(
		HungryContent.SLOT_STARTER,
		HungryContent.ITEM_IDS[index % HungryContent.ITEM_IDS.size()]
	)
	# Only the free ones: a bot is not entitled to anything either, and handing it an
	# unlock nobody has would be a server quietly deciding entitlements do not apply.
	loadout.set_item(
		HungryContent.SLOT_TRAIT,
		HungryContent.TRAIT_IDS[index % 2]
	)

	var legal := GSLoadoutValidator.validate(
		loadout, hbridge.loadout_schema, GSLoadoutEntitlements.none()
	)

	if legal.ok:
		monster.wear_loadout(loadout)
	else:
		log_warn("a bot loadout was not legal", {"error": str(legal.error)})

	_on_bot_added(bot_id, display_name)
	return bot_id

func bot_count() -> int:
	return _bots.size()

## Pushes the cosmetics manifest URL onto the bridge, so joining clients are told it.
## Connected clients are not re-told (the hello is sent once, on admission); a change takes effect
## from the next join.
func _sync_pack() -> void:
	if hbridge != null and _cv_pack != null:
		hbridge.avatar_pack_url = _cv_pack.get_string()


## What a server browser is told about this game.
## `HungryBrowser` lists DQP, A2S and the rest; this is the answering end. The mode is the map, so
## `map` is the preset ("hungry_classic"), not a file or a content id.
func _build_query_provider() -> void:
	var provider := HungryQueryProvider.new()
	provider.module = self

	# Logged rather than checked: a server with neither query protocol enabled is a
	# legitimate deployment — a peer-to-peer session has no listener to answer on — and
	# refusing to load the game over it would take the game down for a listing.
	GSLog.result(CHANNEL, "the query provider", add_query_provider(provider), GSLog.Level.DEBUG)

## A [GSQueryProvider] over this module. An inner class for game-fatal-contact's reason: it is
## one method and a reference, and a file for it would be a file about nothing else.
class HungryQueryProvider extends GSQueryProvider:
	## The module, held as an [Object] because this script has no [code]class_name[/code]
	## and an inner class cannot name the outer script it lives in. Every read off it is
	## typed on arrival instead.
	var module: Object = null

	func _provider_name() -> String:
		return "hungry"

	func _contribute(snapshot: GSQuerySnapshot) -> void:
		if module == null or module.world == null:
			return

		# Typed explicitly rather than inferred: this is an inner class of the script it
		# is reading, so the outer type is not yet resolved while this one is compiled and
		# `:=` cannot infer anything off it.
		var world: HungryWorld = module.world
		var preset: Object = world.preset
		var match_node: GSMatch = world.match_node

		var values := {
			"mode": String(preset.id) if preset != null else "",
			"mode_name": preset.display_name if preset != null else "",
			# The preset IS the map in this game. See above.
			"map": String(preset.id) if preset != null else "",
			"players": module._joined.size(),
			"bots": module._bots.size(),
			"world_size": "%dx%d" % [
				int(preset.world_size.x), int(preset.world_size.y)
			] if preset != null else "",
			"win_mass": preset.win_mass if preset != null else 0.0,
			"food": world.field.food_count() if world.field != null else 0,
			# The two cvars that make this a different game, which is exactly what a
			# person reading a server list wants to know before they join.
			"hunters": module.hunters != null and module.hunters.is_enabled(),
			"hazards": module.hazards != null,
		}

		if match_node != null:
			values["state"] = GSMatch.State.keys()[match_node.state]
			values["round"] = match_node.round_number

		var top: Array[HungryMonster] = world.leaderboard(1)

		if not top.is_empty():
			# The leader's mass rather than a name: a list filters on how far through a
			# round is, and a name in a query row is a name in somebody's scraper.
			values["top_mass"] = int(top[0].mass())

		for key: String in values:
			snapshot.game[key] = values[key]

func describe() -> Dictionary:
	var out := super.describe()
	out["players"] = _joined.size()
	out["bots"] = _bots.size()
	out["tick"] = tick
	out["world"] = String(world.preset.id) if world != null else "<none>"
	out["loadouts"] = loadouts.describe() if loadouts != null else {}
	return out

## Binds the server config's cvars and commands, and keeps the live round in step with an edit.
func _bind_tuning() -> void:
	var binder := HungryTuning.binder
	var _made := binder.bind_cvars(add_cvar, GSConVar.FLAG_ARCHIVE | GSConVar.FLAG_NOTIFY)
	binder.bind_commands(add_command)
	binder.field_changed.connect(_on_tuning_changed)

## The rules object was built from the config at load; the fields that feed it follow an edit.
func _on_tuning_changed(key: String, _value: Variant, _source: String) -> void:
	if world == null or world.match_node == null or world.match_node.rules == null:
		return
	var rules: GSMatchRules = world.match_node.rules
	var tuning := HungryTuning.settings()
	match key:
		"respawn_delay_sec":
			rules.respawn_delay_sec = tuning.respawn_delay_sec
		"spawn_protection_sec":
			rules.spawn_protection_sec = tuning.spawn_protection_sec
		"intermission_sec":
			rules.intermission_sec = tuning.intermission_sec
		"match_end_sec":
			rules.match_end_sec = tuning.match_end_sec
		"friendly_fire", "pepper_damage":
			if combat != null and combat.rules != null:
				var fresh := HungryCombat.damage_rules()
				combat.rules.friendly_fire = fresh.friendly_fire
				combat.rules.minimum = fresh.minimum
				combat.rules.maximum = fresh.maximum
		"max_pieces":
			if world.tunables != null and world.tunables.mass_rules != null:
				world.tunables.mass_rules.max_pieces = HungryContent.mass_rules().max_pieces

## gs-workbench over the server config and the six modes: the HTTP page only with `workbench.enabled` in cfg/server.yml, the F9 panel never on a dedicated server.
func _start_workbench() -> void:
	var rt: GSProfileRuntime = hbridge.ensure_runtime() if hbridge != null else GSProfileRuntime.new()
	var admin_permit := Callable()
	if server != null and server.admins != null:
		admin_permit = server.admins.uid_has_permission
	# Methods, not lambdas: the static HungryTuning.binder keeps rt past the tree, and a lambda
	# there holds this base script until the engine's exit walk frees it mid-walk (exit 134).
	_admin_permit = admin_permit
	rt.permit = _runtime_permit
	rt.actor_name = _runtime_actor_name
	workbench = GSGameWorkbench.new()
	workbench.name = "Workbench"
	workbench.dedicated = DisplayServer.get_name() == "headless"
	workbench.listen_host_fn = func() -> bool: return DisplayServer.get_name() != "headless"
	workbench.restart_round_fn = func(_args: Variant) -> GSResult:
		world.start(tick)
		return GSResult.success("Round restarted.")
	workbench.permit_fn = func(actor: Variant, flag: String) -> bool:
		return admin_permit.is_valid() and actor is String and bool(admin_permit.call(actor, flag))
	for set: GSProfileSet in HungryTuning.binder.profile_sets():
		workbench.add_set(set, "Server settings: %s" % set.rel_path.trim_prefix("config_"))
	var ambient_set: GSProfileSet = null
	if server != null and server.console != null:
		ambient_set = GSGameWorkbench.cvar_set(server.console, HungryAmbience.cvar_types(), AMBIENT_KIND)
	if ambient_set != null:
		workbench.add_set(ambient_set, "Ambience (hungry_ambient*)")
	var bot_set: GSProfileSet = HungryBotWorkbench.make_set(server.console) if server != null and server.console != null else null
	if bot_set != null:
		workbench.add_set(bot_set, "Bots (bot_quota*)")
	for id in HungryModes.IDS:
		workbench.add_set(HungryModes.binders[id].profile_set(), "Mode: %s" % id)
	workbench.add_set(spawn_overrides, "Spawn points (per preset)")
	add_child(workbench)
	var started := workbench.start(rt)
	if not started.ok:
		GSLog.result(CHANNEL, "the workbench", started)
		return
	# Off until the owner sets sv_workbench_remote 1; then flagged admins edit from a client.
	if net != null:
		var _served := workbench.serve_remote(net)
	HungryTuning.binder.attach(rt)
	if ambient_set != null:
		var _applied := GSGameWorkbench.bind_cvar_set(ambient_set, rt, server.console)
	if bot_set != null:
		var _bots_applied := GSGameWorkbench.bind_cvar_set(bot_set, rt, server.console)
	for id in HungryModes.IDS:
		HungryModes.binders[id].attach(rt)
	add_command("workbench", func(ctx: GSCmdContext) -> void: ctx.reply_lines(_workbench_lines()),
		"Show the admin workbench's state", GSAdminFlags.CVAR)

## Hands [member spawn_overrides] to [param target]'s player stack, which lays its grid again with them.
func _hand_spawn_overrides(target: HungryWorld) -> void:
	if target != null and target.player_stack != null:
		target.player_stack.use_spawn_overrides(spawn_overrides)

## [member GSProfileRuntime.permit]: the server's admin flags, by user id.
func _runtime_permit(actor: Variant, flag: String) -> bool:
	return _admin_permit.is_valid() and actor is String and bool(_admin_permit.call(actor, flag))

## [member GSProfileRuntime.actor_name].
func _runtime_actor_name(actor: Variant) -> String:
	return str(actor)

func _workbench_lines() -> PackedStringArray:
	if workbench == null:
		return PackedStringArray(["workbench    off"])
	if workbench.running_http:
		return PackedStringArray(["workbench    http " + JSON.stringify(workbench.http.call("describe"))])
	return PackedStringArray(["workbench    off (workbench.enabled in cfg/server.yml)"])


## The server's bots, marked on the workbench's Players page.
func bot_ids() -> Array:  # perf-lint: allow untyped_array read when the panel opens
	return _bots.keys()
