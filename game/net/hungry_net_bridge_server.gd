extends "./hungry_net_bridge_client.gd"

## One player, as everybody else needs to know them.
func _join_body(monster: HungryMonster) -> PackedByteArray:
	return HungryEvents.write_join(
		monster.id,
		peer_for_player(monster.id),
		monster.display_name,
		monster.avatar,
		avatar_schema,
		monster.loadout
	)

## Tells everybody about a player whose name, avatar or loadout has changed.
func _announce(monster: HungryMonster) -> void:
	if monster != null:
		_broadcast(HungryEvents.Kind.JOIN, _join_body(monster))

func _on_field_changed() -> void:
	_field_dirty = true

func _on_match_state_changed(_from: GSMatch.State, to: GSMatch.State) -> void:
	if to != GSMatch.State.LIVE:
		return

	# A new round has replaced the field wholesale. Nobody can derive that from a delta,
	# so everybody is resynchronised.
	for peer_id in _ready_peers.keys():
		_send_full_field(int(peer_id))

	# And the delta the reset produced is superseded by what was just sent. Left pending
	# it would go out again a tick later as a second copy of the same field, which costs
	# a few kilobytes to every client and tells them nothing.
	world.field.drain_delta()
	_field_dirty = false


## Takes a client's avatar, through the schema.
## The schema is the whole check and loads nothing: every index is validated against the slot and part
## tables, so a bad part is refused, not clamped, and a server with no art can still say no.
func _apply_avatar(player_id: int, reader: GSNetReader) -> void:
	var monster := world.monster_for(player_id)

	if monster == null:
		return

	var decoded := HungryEvents.read_avatar(reader, avatar_schema)

	if not decoded.ok:
		GSLog.info(CHANNEL, "refused an avatar", {
			"player": player_id, "error": str(decoded.error)
		})
		return

	var avatar: GSAvatar = decoded.value
	var conformed := avatar_schema.conform(avatar, GSAvatarEntitlements.everything())

	if not conformed.ok:
		return

	monster.avatar = avatar

	_announce(monster)
	roster_changed.emit(player_id)

## Takes a client's loadout, through the schema. Suspends on the store write; see the caller.
## Validated, never conformed: conforming is right out of a store, but here it would let a client make
## the server pick the nearest legal thing for any slot.
func _apply_loadout(player_id: int, reader: GSNetReader) -> void:
	var monster := world.monster_for(player_id)

	if monster == null:
		return

	var decoded := HungryEvents.read_loadout(reader)

	if not decoded.ok:
		GSLog.info(CHANNEL, "refused a malformed loadout", {
			"player": player_id, "error": str(decoded.error)
		})
		return

	var loadout: GSLoadout = decoded.value
	var owns := _entitlements_for(player_id)
	var valid := GSLoadoutValidator.validate(loadout, loadout_schema, owns)

	if not valid.ok:
		GSLog.info(CHANNEL, "refused a loadout", {
			"player": player_id, "error": str(valid.error)
		})
		return

	# The store, if there is one. A refused write must not leave the session wearing
	# something the store does not have: a player who sees their change, plays with it and
	# loses it at the next load with no explanation is worse than a refusal.
	if loadout_sink.is_valid():
		# Awaited, because a store may be slow. The sink is a Callable, so nothing here
		# knows statically whether it suspends — and a sink that writes to a database and
		# was called without `await` would have its result read before it had one.
		var stored: Variant = await loadout_sink.call(player_id, loadout)

		if stored is GSResult and not (stored as GSResult).ok:
			GSLog.info(CHANNEL, "a loadout was refused by the store", {
				"player": player_id, "error": str((stored as GSResult).error)
			})
			return

	monster.wear_loadout(loadout)
	_announce(monster)
	roster_changed.emit(player_id)
