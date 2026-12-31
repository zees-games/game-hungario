extends "./hungry_net_bridge_state.gd"

## Mirrors the match entity on a client. Called once, from the first HELLO.
func _mirror_match_entity(net_id: int) -> GSResult:
	if _match_identity != null:
		return GSResult.success(_match_identity)

	var root := Node2D.new()
	root.name = "Match"
	_entities.add_child(root)

	_match_behaviour = HungryMatchNet.new()
	_match_behaviour.name = "Net"
	_match_behaviour.world = world
	_match_behaviour.bridge = self
	root.add_child(_match_behaviour)

	_match_identity = GSNetIdentity.new()
	_match_identity.name = "Identity"
	_match_identity.owner_peer_id = 1
	_match_identity.always_relevant = true
	root.add_child(_match_identity)

	return net.registry.register(_match_identity, net_id, net.clock.tick, net.config)

## Builds the node, behaviour and identity that make a piece replicate.
func _build_piece_entity(piece: HungryPiece, peer_id: int) -> GSNetIdentity:
	var root := Node2D.new()
	root.name = "Piece%d" % piece.id
	root.position = piece.position()
	_entities.add_child(root)

	var behaviour := HungryPieceNet.new()
	behaviour.name = "Net"
	behaviour.piece = piece
	behaviour.bridge = self
	root.add_child(behaviour)

	var identity := GSNetIdentity.new()
	identity.name = "Identity"
	identity.owner_peer_id = peer_id
		# SHARED, not SERVER: `GSNetIdentity.is_predicted()` is false for any other authority, so the
		# player would see their own monster a full round trip late.
	identity.authority = GSNetIdentity.Authority.SHARED
	identity.interest_tags = PackedStringArray(["piece"])
	root.add_child(identity)

	piece.net = behaviour
	_behaviours[piece.id] = behaviour

	return identity

## The player whose pieces [param peer_id] owns on this client, or 0 when it has none here.
func player_of_peer(peer_id: int) -> int:
	for behaviour: HungryPieceNet in _behaviours.values():
		var identity := behaviour.identity
		if identity != null and identity.owner_peer_id == peer_id and behaviour.piece != null:
			return behaviour.piece.owner_id

	return 0


func _apply_hello(reader: GSNetReader) -> void:
	var hello := HungryEvents.read_hello(reader)

	if not bool(hello["ok"]):
		GSLog.warn(CHANNEL, "a truncated hello")
		return

	local_player_id = int(hello["player_id"])
	avatar_pack_url = String(hello["pack_url"])
	world.tick_rate = int(hello["tick_rate"])
	world.set_tick(int(hello["tick"]))
	# Size before seed. The field is hashed into the arena rectangle, so a seed adopted
	# against the wrong one lays every crumb out somewhere else.
	world.adopt_world_size(hello["world_size"])
	# After the size, because the discs are laid out proportionally inside the arena
	# rectangle — the same ordering rule the seed above obeys, and for the same reason.
	world.adopt_layout(StringName(String(hello["layout"])))
	world.adopt_field_seed(int(hello["seed"]))
	world.adopt_predicted(hello["predicted"])

	hello_received.emit(local_player_id)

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

func _apply_spawn(reader: GSNetReader) -> void:
	var spawn := HungryEvents.read_spawn(reader)

	if not bool(spawn["ok"]):
		return

	var net_id := int(spawn["net_id"])

	if net.registry.has(net_id):
		return

	# A piece id of zero is the match entity, which has no piece and no owner.
	if int(spawn["piece_id"]) == 0:
		_mirror_match_entity(net_id)
		return

	var monster := _ensure_monster(int(spawn["owner_id"]), "")

	if monster == null:
		return

	var piece := world.attach_piece(
		monster, spawn["position"], float(spawn["mass"]), int(spawn["piece_id"])
	)

	var identity := _build_piece_entity(piece, int(spawn["peer_id"]))
	var registered := net.registry.register(
		identity, net_id, net.clock.tick, net.config
	)

	if not registered.ok:
		GSLog.warn(CHANNEL, "could not mirror a piece", {
			"net_id": net_id, "error": str(registered.error)
		})
		world.forget_piece(piece.id)
		return

	_piece_of_net[net_id] = piece.id

func _apply_despawn(reader: GSNetReader) -> void:
	var net_id := reader.read_varint()

	if not reader.ok() or not _piece_of_net.has(net_id):
		return

	var piece_id := int(_piece_of_net[net_id])
	_piece_of_net.erase(net_id)

	var behaviour: HungryPieceNet = _behaviours.get(piece_id)
	_behaviours.erase(piece_id)

	net.registry.unregister(net_id)

	if behaviour != null and behaviour.identity != null:
		var node: Node = behaviour.identity.entity

		if node != null and is_instance_valid(node):
			node.queue_free()

	world.forget_piece(piece_id)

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
