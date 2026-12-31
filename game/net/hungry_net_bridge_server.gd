extends "./hungry_net_bridge_client.gd"

## Takes a client's loadout, through the schema. Suspends on the store write; see the caller.
## Validated, never conformed: conforming is right out of a store, but here it would let a client make
## the server pick the nearest legal thing for any slot.
func _apply_loadout(player_id: int, reader: GSNetReader) -> void:
	var monster := world.monster_for(player_id)

	if monster == null:
		return

	var loadout: GSLoadout = _read_loadout(reader)
	if loadout == null:
		return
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

	_accept_loadout(monster, loadout)
