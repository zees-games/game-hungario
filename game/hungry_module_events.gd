extends "./hungry_module_console.gd"

## Our disconnect handler goes on the server before the roster's, so it still sees the player in the world.
func _build_roster() -> void:
	if server != null:
		server.client_disconnected.connect(_on_client_disconnected)

	super()
	# This module opens its own tracker sessions (see [method _begin_stats]).
	stats_feed.open_sessions = false
	roster.add_fn = _seat_player
	roster.remove_fn = _unseat_player
	roster.seated.connect(_on_seated)

## The session id, not the peer id: a peer id is reassigned on reconnect and the next
## player to join would inherit this one's monster.
func _seat_player(session: GSClientSession) -> Variant:
	return hbridge.add_player(
		session.peer_id, session.userid, session.display_name, _avatar_for(session)
	)

func _unseat_player(session: GSClientSession) -> void:
	hbridge.remove_peer(session.peer_id)

## The roster has added them to the world and told the services (so chat and voice have somewhere to put a frame).
func _on_seated(session: GSClientSession) -> void:
	_apply_stored_loadout(session.userid)
	_begin_stats(session)

	if progress != null:
		progress.begin(str(_stat_keys.get(session.userid, "")))

	# The welcome is not sent from here: `client_spawn` ends signon but the client builds its scene
	# after it, so the peer is never ready yet. See [method _on_peer_admitted].

@warning_ignore("native_method_override")
func _on_client_disconnected(session_object: Object, _reason: String) -> void:
	var session := session_object as GSClientSession
	if not _joined.has(session.userid):
		return

		# Off the broadcast set first: everything below announces this person to everybody else, and their
		# socket is gone ("Attempt to call RPC with unknown peer ID" in every disconnect log).
	hbridge.mark_not_ready(session.peer_id)

	if hservices != null:
		hservices.chat.leave_notice(session.peer_id, HungryServices.CHANNEL_ALL)

	if mod_tools != null:
		mod_tools.forget(StringName(str(session.userid)))

	if maps != null and maps.director != null:
		# The vote forgets them, or a rock-the-vote threshold counts a ballot from
		# somebody who has left, which is how a server ends up unable to change at all.
		maps.director.forget_voter(StringName(str(session.userid)))

	if progress != null:
		progress.end(str(_stat_keys.get(_player_of_session(session), "")))

	_end_stats(session)

## The world player id a session is in the arena under, or zero.
func _player_of_session(session: GSClientSession) -> int:
	return hbridge.player_for_peer(session.peer_id) if hbridge != null else 0


## Somebody said something through gs-server's own chat path.
## Taken and cancelled, not watched: [GSChatRouter] owns this game's rules, so cancelling keeps one
## path, and the line still reaches every player after sanitising, the gag check and hearing range.
func _on_player_chat(event: GSEvent) -> void:
	event.cancel("routed by the game's chat", _module_name())

	var session := event.get_session()

	if session == null or hservices == null or hservices.chat == null:
		return

	# A browser shell's own chat box has no way to name a channel, so the legacy path
	# lands on the room channel — which is the one they would have picked.
	_on_say_requested(
		session.peer_id, HungryServices.CHANNEL_ALL, event.get_string("text")
	)

## An unclaimed `!command` from chat.
## Routed into gs-server's console with the player's permissions, not a second command table, so
## it is permission-checked and audited.
func _on_chat_command(peer_id: int, command: String, args: PackedStringArray) -> void:
	var session := server.session_of(peer_id)

	if session == null:
		return

	if server.console.find_command(command) == null:
		GSLog.debug(CHANNEL, "an unknown chat command was ignored", {
			"peer": peer_id, "command": command,
		})
		return

	var ctx: GSCmdContext = session.make_context(
		command,
		args,
		GSCmdContext.Source.CHAT,
		func(line: String) -> void:
			hservices.chat.notice(peer_id, line, HungryServices.CHANNEL_ALL)
	)

	var line := command

	for arg in args:
		line += " " + arg

	server.console.execute(line, ctx)

func _voter_is_admin(voter: StringName) -> bool:
	var player_id := String(voter).to_int()
	var peer_id := hbridge.peer_for_player(player_id)
	var session: GSClientSession = server.session_of(peer_id) if peer_id > 0 else null
	# CHANGEMAP, not any flag: `is_admin()` is "holds a flag at all", which a reserved slot
	# or admin chat satisfies, and this gates extending the map, an instant rtv and the
	# nomination bypasses. The console's own extend asks for CHANGEMAP; the wire must too.
	return session != null and session.has_permission(GSAdminFlags.CHANGEMAP)

## The vote picked something. gs-server changes the game; nothing here does.
func _on_change_due(game_id: StringName) -> void:
	if not maps.available(game_id):
		log_warn("the vote picked a mode this head count cannot play", {
			"game": String(game_id)
		})
		return

	server.games.change_game(game_id, "vote")


## One app-points event (`hg_achievement`) on the site; off until the operator configures app points.
func _file_app_points(userid: int) -> void:
	var session: GSClientSession = server.session_by_userid(userid) if server != null else null
	if session != null:
		var _r := report_points(session, "hg_achievement")


## The game id a preset is played under, which gs-server, the vote and the rotation call a mode.
## The preset id alone ("classic") is not one: the vote would not recognise the running mode.
static func game_id_of(preset_id: StringName) -> StringName:
	return StringName("hungry_%s" % preset_id)

## The module every mode runs, relative to the pack, as `module:` in game.yml.
const MODULE_PATH := "game/hungry_module.gd"

## The modes, so `changegame` and a vote have something to change to.
## [b]Delivered, the modes carry a content key[/b] and a scene relative to the mount ([param here]).
## Why (a vote that sent no content sync): docs/comment-notes.md.
static func game_descriptors(here: String = "") -> Array[GSGameDescriptor]:
	var out: Array[GSGameDescriptor] = []
	var mount := _mount_of(here if here != "" else HungryPaths.root())

	for row in [
		[GAME_CLASSIC, "Hungario: Classic", "res://game/modes/classic.tscn"],
		[GAME_FRENZY, "Hungario: Frenzy", "res://game/modes/frenzy.tscn"],
		[GAME_GAUNTLET, "Hungario: Gauntlet", "res://game/modes/gauntlet.tscn"],
		[GAME_WARRENS, "Hungario: Warrens", "res://game/modes/warrens.tscn"],
		[GAME_REEF, "Hungario: Reef", "res://game/modes/reef.tscn"],
		[GAME_SHALLOWS, "Hungario: Shallows", "res://game/modes/shallows.tscn"],
		[GAME_FAMINE, "Hungario: Famine", "res://game/modes/famine.tscn"],
		[GAME_FEAST, "Hungario: Feast", "res://game/modes/feast.tscn"],
	]:
		var descriptor := GSGameDescriptor.new()
		descriptor.game_id = String(row[0])
		descriptor.display_name = String(row[1])
		descriptor.scene = String(row[2])
		if not mount.is_empty():
			descriptor.scene = String(row[2]).trim_prefix("res://")
			descriptor.content_id = mount.content_id
			descriptor.version = mount.version
				# Deliberately empty: [GSClientLink] refuses an absolute scene path outside gs-cloud's mount
				# prefix, and this game ships inside the build, so the client owns its scene ([HungryClient]).
				# A game delivered through gs-cloud sets a relative path here.
		descriptor.client_scene = "game/client/hungry_client.tscn" if not mount.is_empty() else ""
		descriptor.min_players = 0
		# The module path the host loads for this mode (as game.yml's `module:`). A server that gets the modes from here
		# and not from a content list has no other way to know it, and unloads the module on the first mode change.
		descriptor.metadata["module"] = MODULE_PATH
		out.append(descriptor)

	return out

## The content id and version of a pack mounted at [param root] ([code]res://gs_cloud/<id>/<version>[/code], the id may hold a slash), or an empty dictionary built in.
static func _mount_of(root: String) -> Dictionary:
	var prefix := "res://gs_cloud/"

	if not root.begins_with(prefix):
		return {}

	var rest := root.trim_prefix(prefix).trim_suffix("/")
	var cut := rest.rfind("/")

	if cut <= 0 or cut == rest.length() - 1:
		return {}

	return {"content_id": rest.substr(0, cut), "version": rest.substr(cut + 1)}


## Registers both modes, unless the host already did.
## A host wanting one as [member GSGameManager.initial_game] adds them before the server boots, so
## registration here is idempotent; [method game_descriptors] is the same list for that case.
func _register_games() -> void:
	if server.games == null:
		return

	for descriptor in game_descriptors():
		if server.games.find_game(descriptor.game_id) != null:
			continue

		var added := server.games.add_game(descriptor)

		if not added.ok:
			log_warn("could not register a game", {
				"game": descriptor.game_id, "error": str(added.error)
			})
