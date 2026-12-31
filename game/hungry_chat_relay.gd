extends GSChatRelay
## Sends the sender's account id as the line's `gameId`, so the site can apply its chat
## restrictions to the right member. The router's key is a session number, and stays one
## everywhere else: it is sent to the other clients, which must not learn account ids.
## A guest, or a server with no account for them, keeps the router's key.

var server: GSServer = null

@warning_ignore("native_method_override")
func _enqueue(row: Dictionary) -> void:  # perf-lint: allow untyped_array the parent's signature
	var player: Variant = row.get("player")
	var key: Variant = player.get("gameId") if player != null else null  # perf-lint: allow dynamic_call once a chat line
	if server != null and router != null and key != null and key != "":
		for session: GSClientSession in server.sessions():
			if router._key_of(session.peer_id) != key:
				continue
			var uid: String = session.uid()
			if uid.begins_with("tmc:") or uid.begins_with("backbone:"):
				player["gameId"] = uid
			break
	super(row)
