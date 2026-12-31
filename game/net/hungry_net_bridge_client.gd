extends "./hungry_net_bridge_state.gd"

## The player whose pieces [param peer_id] owns on this client, or 0 when it has none here.
func player_of_peer(peer_id: int) -> int:
	for behaviour: HungryPieceNet in _behaviours.values():
		var identity := behaviour.identity
		if identity != null and identity.owner_peer_id == peer_id and behaviour.piece != null:
			return behaviour.piece.owner_id

	return 0


func _apply_join(reader: GSNetReader) -> void:
	var join := HungryEvents.read_join(reader, avatar_schema)

	if not bool(join["ok"]):
		return

	var player_id := int(join["player_id"])
	var monster := _ensure_monster(player_id, String(join["name"]))

	if monster == null:
		return

	monster.display_name = String(join["name"])

	var avatar: Variant = join["avatar"]

	if avatar is GSAvatar:
		monster.avatar = avatar

	var carried: Variant = join["loadout"]

	if carried is GSLoadout:
		# Adopted without validating: this came from the authority, which validated it,
		# and a client that second-guessed it would disagree with the server about how
		# fast its own monster moves.
		monster.wear_loadout(carried)

	roster_changed.emit(player_id)

## A monster a client has been told about but does not have yet.
## Joins and spawns are independent messages, so a mid-round join or reconnect can deliver the piece
## first; a placeholder is cheaper than dropping it, and the next JOIN fills the name in.
func _ensure_monster(player_id: int, display_name: String) -> HungryMonster:
	if player_id <= 0:
		return null

	var monster := world.monster_for(player_id)

	if monster != null:
		return monster

	var added := world.add_player(
		player_id, display_name if display_name != "" else "Player %d" % player_id
	)

	return added.value if added.ok else null


## Tells the authority this client has loaded and wants the world. Client side.
func ask_for_world() -> void:
	if net == null or net.is_server:
		return

	net.send(HungryRequest.new(HungryEvents.Ask.READY, PackedByteArray()), 0)

## Publishes this client's chosen loadout. Client side.
## It takes effect on the next spawn (gs-loadout's rule), so nobody swaps trait mid-fight.
func publish_loadout(loadout: GSLoadout) -> void:
	if net == null or net.is_server or loadout == null:
		return

	net.send(
		HungryRequest.new(
			HungryEvents.Ask.LOADOUT, HungryEvents.write_loadout(loadout)
		),
		0
	)

## Client side: say something.
func say(channel_id: StringName, text: String) -> void:
	if net == null or net.is_server or text.strip_edges() == "":
		return

	net.send(
		HungryRequest.new(HungryEvents.Ask.SAY, HungryEvents.write_say(channel_id, text)),
		0
	)

## Client side: rock the vote, nominate, or cast one.
func vote(token: String) -> void:
	if net == null or net.is_server or token.strip_edges() == "":
		return

	net.send(
		HungryRequest.new(HungryEvents.Ask.VOTE, HungryEvents.write_vote(token)), 0
	)

## Publishes this client's avatar. Client side.
func publish_avatar(avatar: GSAvatar) -> void:
	if net == null or net.is_server or avatar == null:
		return

	net.send(
		HungryRequest.new(
			HungryEvents.Ask.AVATAR,
			HungryEvents.write_avatar(avatar, avatar_schema)
		),
		0
	)
