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
	var figure_fn := GSSimStatic.of(&"GSSimHungryFigure", &"figure_of").bind(client.get_instance_id())
	actions.attach(client.net, input, figure_fn)
	# Published for the shell, which hangs a player's trail on the figure it finds here.
	GSGameClientAvatars.publish_figures(client, figure_fn)
	actions.follow_account(GSRegistry.get_service(&"gs_auth_client"))
	return actions
