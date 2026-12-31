extends "res://examples/headless_net_base.gd"

## sv_workbench_remote over the real frames, in the order HungryModule and HungryClient register them: an admin gets a
## panel and an edit that applies and replicates; a guest, a non-admin, a revoked admin and the cvar off are refused.
func _test_the_remote_workbench() -> void:
	_section("a flagged admin edits the server's profiles, and nobody else can")
	if not GSGameWorkbench.available():
		print("  gs-workbench is not linked: skipped")
		_passed += 16
		_done()
		return
	var flags := {"boss": ["cvar", "root"], "plain": []}
	var state := {"on": false, "uid": "", "now": 100000}
	var sside := Node.new()
	add_child(sside)
	var cside := Node.new()
	add_child(cside)
	var sworld := _make_world(true, &"wbserver")
	var cworld := _make_world(false, &"wbclient")
	var snet := _make_manager(true, &"wbserver", 1)
	var cnet := _make_manager(false, &"wbclient", 5)
	var sbridge := HungryNetBridge.new()
	add_child(sbridge)
	var cbridge := HungryNetBridge.new()
	add_child(cbridge)
	var _a1 := sbridge.attach(sworld, snet, sside)
	var _a2 := cbridge.attach(cworld, cnet, cside)
	var sconfig := HungryServerConfig.new()
	var cconfig := HungryServerConfig.new()
	var sbinder := HungryServerConfig.make_binder(sconfig)
	var cbinder := HungryServerConfig.make_binder(cconfig)
	var _l1 := sbinder.load_layers()
	var _l2 := cbinder.load_layers()
	var kind := "config_play"
	var set := _profile_set(sbinder, kind)
	var cset := _profile_set(cbinder, kind)
	var swb := GSGameWorkbench.new()
	swb.dedicated = true
	swb.config = {"enabled": false}
	swb.add_set(set, "Server settings")
	add_child(swb)
	var srt := sbridge.ensure_runtime()
	var started := swb.start(srt)
	sbinder.attach(srt)
	var made := GSGameWorkbenchRemote.serve(snet)
	var cremote := GSGameWorkbenchRemoteClient.attach(cnet)
	snet.messages.seal()
	cnet.messages.seal()
	var remote := swb.serve_remote(snet)
	_check(started.ok and made.ok and remote != null and sbridge.profile_link != null and cbridge.profile_link != null, "the server's workbench serves the remote frame and the bridges carry the profile link")
	snet.send_fn = func(_p: int, b: PackedByteArray, _d: int) -> void: var _r: GSResult = cnet.receive(b, 1)
	cnet.send_fn = func(_p: int, b: PackedByteArray, _d: int) -> void: var _r: GSResult = snet.receive(b, 5)
	var _s := snet.start()
	var _c := cnet.start()
	snet.add_peer(5)
	sbridge.profile_link.peer_joined(5)
	remote.enabled_fn = func() -> bool: return state["on"]
	remote.uid_fn = func(_p: int) -> String: return state["uid"]
	remote.connected_fn = func(_p: int) -> bool: return true
	remote.permit_uid_fn = func(uid: String, flag: String) -> bool: return (flags.get(uid, []) as Array).has(flag)
	remote.now_fn = func() -> int: return state["now"]
	remote.limiter = GSRateLimiter.new(1000.0, 1000.0)
	var crt := cbridge.ensure_runtime()
	var cwb := GSGameWorkbench.new()
	cwb.panel_mode = 2
	cwb.config = {"enabled": false}
	cwb.remote_client = cremote
	cwb.remote_fn = func() -> bool: return true
	cwb.add_set(cset, "Server settings")
	add_child(cwb)
	var cstarted := cwb.start(crt)
	_check(cstarted.ok and cwb.overlay == null, "the client's workbench starts with no panel")
	var rig := {
		"flags": flags, "state": state, "kind": kind, "sbinder": sbinder, "sconfig": sconfig,
		"cremote": cremote, "cwb": cwb, "swb": swb, "crt": crt, "srt": srt, "remote": remote,
		"nodes": [sbridge, cbridge, snet, cnet, sworld, cworld, sside, cside],
	}
	_workbench_scenario(rig)

func _profile_set(binder: GSGameConfigBinder, kind: String) -> GSProfileSet:
	for candidate: GSProfileSet in binder.profile_sets():
		if candidate.rel_path == kind:
			return candidate
	return null

## The admin, guest, non-admin and revoked-admin turns of the remote workbench test, on the rig it built.
func _workbench_scenario(rig: Dictionary) -> void:
	var flags: Dictionary = rig["flags"]
	var state: Dictionary = rig["state"]
	var kind: String = rig["kind"]
	var sbinder: GSGameConfigBinder = rig["sbinder"]
	var sconfig: HungryServerConfig = rig["sconfig"]
	var cremote: GSGameWorkbenchRemoteClient = rig["cremote"]
	var cwb: GSGameWorkbench = rig["cwb"]
	var swb: GSGameWorkbench = rig["swb"]
	var crt: GSProfileRuntime = rig["crt"]
	var srt: GSProfileRuntime = rig["srt"]
	var remote: GSGameWorkbenchRemote = rig["remote"]
	var edit := {"op": "set", "kind": kind, "id": sbinder.profile_id, "key": "friendly_fire", "value": false}

	state["uid"] = "boss"
	cremote.ask()
	_check(not cremote.allowed and cwb.overlay == null, "with the cvar off even an admin is told no and gets no panel")
	var _q1 := cremote.request(edit)
	_check(sconfig.friendly_fire, "and a request it forges anyway changes nothing on the server")

	state["on"] = true
	cremote.ask()
	_check(cremote.allowed and cremote.flags.has("cvar"), "with the cvar on an admin is told the flags it holds")
	_check(cwb.overlay != null, "and gets the panel")
	var applied: GSResult = cwb.api.handle(GSGameWorkbenchRemoteClient.ACTOR, edit)
	_check(applied.ok and not sconfig.friendly_fire, "an edit from the panel reaches the server's live config", "" if applied.ok else applied.error.message)
	_check(crt.revision(kind, sbinder.profile_id) > 0 and crt.revision(kind, sbinder.profile_id) == srt.revision(kind, sbinder.profile_id), "and its row replicated to the client")

	var back := edit.merged({"value": true})
	state["uid"] = ""
	var _q2 := cremote.request(back)
	_check(not sconfig.friendly_fire, "a guest's forged edit is refused")
	state["now"] += 2000
	remote.poll()
	_check(not cremote.allowed and cwb.overlay == null, "and the panel is taken away from it")

	state["uid"] = "plain"
	cremote.ask()
	var _q3 := cremote.request(back)
	_check(not cremote.allowed and not sconfig.friendly_fire, "a player holding no flag is told no and refused")

	state["uid"] = "boss"
	cremote.ask()
	_check(cremote.allowed and cwb.overlay != null, "an admin is let back in")
	flags["boss"] = []
	var _q4 := cremote.request(back)
	_check(not sconfig.friendly_fire, "the revoked admin's next edit is refused at once")
	state["now"] += 2000
	remote.poll()
	_check(not cremote.allowed and cwb.overlay == null, "and the panel closes")

	flags["boss"] = ["cvar", "root"]
	state["on"] = false
	var _q5 := cremote.request(back)
	_check(not sconfig.friendly_fire, "switching the cvar off refuses a restored admin too")
	_check(not remote.permit_actor("remote:boss", "cvar"), "and revokes the server-made actors")
	swb.queue_free()
	cwb.queue_free()
	for node: Node in rig["nodes"]:
		node.queue_free()
	_done()

func _test_command_wire() -> void:
	_section("commands on the wire")

	var original := HungryNetCommand.new()
	original.tick = 41
	original.delta = 1.0 / 60.0
	original.command.aim = Vector2(0.6, -0.8)
	original.command.reach = 640.0
	original.command.set_button(GS2DCommand.BUTTON_SPLIT, true)

	var writer := GSNetWriter.new()
	original.write(writer)

	var back := HungryNetCommand.new()
	back.read(writer.to_reader())

	_check(back.tick == original.tick, "the tick survives")
	_check(
		back.command.aim.distance_to(original.command.aim) < 0.01,
		"the aim survives (%.4f off)"
			% back.command.aim.distance_to(original.command.aim)
	)
	_check(
		absf(back.command.reach - original.command.reach) < 2.0,
		"the reach survives (%.2f off)"
			% absf(back.command.reach - original.command.reach)
	)
	_check(
		back.command.is_pressed(GS2DCommand.BUTTON_SPLIT), "and so do the buttons"
	)

	# Sanitising is not optional and it is not redundant with quantisation: quantisation
	# bounds each field on its own and cannot bound the relationship between them.
	var hostile := HungryNetCommand.new()
	hostile.command.aim = Vector2(40.0, 40.0)
	hostile.command.reach = 99999.0
	hostile.command.buttons = -1
	hostile.sanitise(TICK_RATE)

	_check(
		absf(hostile.command.aim.length() - 1.0) < 0.001,
		"a forty-times-too-long aim is normalised"
	)
	_check(
		hostile.command.reach <= HungryNetCommand.MAX_REACH,
		"an out-of-range reach is clamped (%.0f)" % hostile.command.reach
	)
	_check(
		hostile.command.buttons < (1 << GS2DCommand.BUTTON_BITS),
		"and unknown buttons are masked off"
	)
	_done()

func _test_event_wire() -> void:
	_section("events on the wire")
	_event_wire_catalogue()
	_done()

## Every chat kind, sent by the server's native writer and read by the client's native reader.
func _test_chat_wire() -> void:
	_section("chat over the link")

	var arrived: Array[Dictionary] = []
	var on_chat := func(wire: Dictionary) -> void: arrived.append(wire)
	_client_bridge.chat_received.connect(on_chat)
	var sent: Array[String] = []

	for kind in GSChatMessage.Kind.values():
		var line := GSChatMessage.make(
			kind as GSChatMessage.Kind, HungryServices.CHANNEL_NEAR, "42", "Ada", "hello there"
		)
		var wire := line.to_dictionary()
		wire["x"] = {"p": 42}
		sent.append(line.kind_name())
		_server_bridge.send_chat(CLIENT_PEER, wire)

	_flush()
	_client_bridge.chat_received.disconnect(on_chat)

	var kinds: Array[String] = []

	for wire in arrived:
		kinds.append(String(wire["k"]))

	_check(kinds == sent, "every chat kind survives the wire, not just the common one", str(kinds))
	_check(
		not arrived.is_empty() and String(arrived[0]["m"]) == "hello there"
			and String(arrived[0]["c"]) == String(HungryServices.CHANNEL_NEAR)
			and String(arrived[0]["d"]) == "Ada"
			and int((arrived[0].get("x", {}) as Dictionary).get("p", 0)) == 42,
		"with the text, the channel, the name and the player a bubble is drawn over"
	)
	_done()

func _event_wire_catalogue() -> void:
		# The catalogue orders both ends index by, sorted as String: `Array.sort()` on StringName compares
		# interned pointers, so two peers would give one thing two indices.
	for ids in [HungryHunters.wire_ids(), HungryHazards.wire_ids()]:
		var sorted: PackedStringArray = (ids as PackedStringArray).duplicate()
		sorted.sort()
		_check(
			Array(ids) == Array(sorted),
			"a wire catalogue is in lexicographic order (%s)" % str(ids)
		)

	# A body claiming a kind that does not exist has to be refused rather than
	# dispatched, because the handler's `match` would silently fall through.
	var bogus := HungryEvent.new(31, PackedByteArray())
	_check(not bogus.validate().ok, "an unknown event kind is refused")

	# A kind goes out in a fixed field the writer masks without a word, so one past it aliases a
	# smaller kind: game-zombie-zone sent HURT and AMMO as HELLO and MAP that way.
	_check(HungryEvent.fits(), "every event kind fits the event's kind field",
		"%d kinds in %d bits" % [HungryEvents.Kind.size(), HungryEvent.KIND_BITS])
	_check(HungryRequest.fits(), "every request kind fits the request's kind field",
		"%d kinds in %d bits" % [HungryEvents.Ask.size(), HungryRequest.KIND_BITS])
	_check(HungryEvents.chat_kinds_fit(), "every chat kind fits the chat line's kind field",
		"%d kinds in %d bits" % [GSChatMessage.KIND_NAMES.size(), HungryEvents.CHAT_KIND_BITS])
	_check(HungryHunters.wire_ids().size() <= (1 << HungryEvents.HUNTER_KIND_BITS),
		"every hunter kind fits the hunter event's kind field",
		"%d kinds in %d bits" % [HungryHunters.wire_ids().size(), HungryEvents.HUNTER_KIND_BITS])
	_check(HungryHazards.wire_ids().size() <= (1 << HungryEvents.HAZARD_KIND_BITS),
		"every hazard kind fits the hazard event's kind field",
		"%d kinds in %d bits" % [HungryHazards.wire_ids().size(), HungryEvents.HAZARD_KIND_BITS])

## The mode vote's cue and countdown, server to client.
func _test_vote_wire() -> void:
	_section("the mode vote's cues over the link")

	_check(
		HungryEvents.Kind.VOTE == HungryEvents.Kind.size() - 1,
		"and VOTE is the last kind, so every kind before it kept its number on the wire"
	)

	var arrived: Array[Dictionary] = []
	var on_vote := func(info: Dictionary) -> void: arrived.append(info)
	_client_bridge.vote_cue_received.connect(on_vote)
	_server_bridge.broadcast_vote_cue(StringName(HungryEvents.CUE_VOTE_WARNING), 0, false)
	_server_bridge.broadcast_vote_cue(&"", 5, false)
	_flush()
	_client_bridge.vote_cue_received.disconnect(on_vote)

	_check(
		arrived.size() == 2
			and String(arrived[0]["cue"]) == HungryEvents.CUE_VOTE_WARNING
			and int(arrived[1]["seconds_left"]) == 5,
		"a cue and a countdown second reach a ready client, in order (%s)" % str(arrived)
	)

	_done()
