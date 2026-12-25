extends GSGameNetLink

## This game's link: the shared skeleton in [GSGameNetLink] (the RPCs, channels, loopback seam and counters), plus the names that are its own.
## [member GSGameNetLink.bridge] is a [code]HungryNetBridge[/code]. Chat rides `event` here, so the inherited `send_chat` is unused.

const HungryNetLink := preload("hungry_net_link.gd")

## The node name both ends must use. It is the routing, so it is a constant.
const NODE_NAME := &"Hungry"


func _init() -> void:
	channel = "hungry.link"


static func attached_to(p_bridge: Node, server: bool) -> HungryNetLink:
	var link := HungryNetLink.new()
	link.bridge = p_bridge
	link.is_server = server
	return link
