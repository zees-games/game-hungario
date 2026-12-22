extends RefCounted

const HungryClientState := preload("hungry_client_state.gd")

## The site's emotes, poses and gestures on the riders: gs-user-avatar's keys (`,` `;` `/`) and
## gs-game's relay client, which the server's netcode already serves. A 2D rider cannot play an
## uploaded 3D clip, so every action is drawn by [method HungryRider.play_action].


## [param client]'s net is null offline, where the action plays locally only.
static func build(client: HungryClientState) -> GSGameAvatarActionClient:
	GSAvatarActionInput.ensure_actions()
	var input := GSAvatarActionInput.new()
	client.add_child(input)
	var actions := GSGameAvatarActionClient.new()
	if client.platform != null:
		actions.blocked_fn = client.platform.is_input_blocked
	client.add_child(actions)
	var figure_fn := func(peer_id: int) -> Object:
		return figure(client, peer_id)
	actions.attach(client.net, input, figure_fn)
	# Published for the shell, which hangs a player's trail on the figure it finds here.
	GSGameClientAvatars.publish_figures(client, figure_fn)
	actions.follow_account(GSRegistry.get_service(&"gs_auth_client"))
	return actions


## The rider of [param peer_id] (0 is the local player offline), or null when none is drawn.
static func figure(client: HungryClientState, peer_id: int) -> Object:
	var renderer := client.renderer
	if renderer == null:
		return null
	var player: int = renderer.local_player_id
	if client.net != null and peer_id != client.net.local_peer_id:
		player = client.bridge.player_of_peer(peer_id)
	# The renderer's own player-to-rider table; it keeps one node per player.
	return renderer._riders.get(player)
