extends GSSimGameVoiceClient

const HungryServices := preload("../hungry_services.gd")

## The client half of voice: a microphone, a codec, a jitter buffer per speaker, and a key.
##
## [b]gs-voice does the work; this decides three things[/b] — where a captured frame goes,
## where an arriving one comes from, and what opens the gate. Everything else (resampling,
## encoding, sequencing, concealment, one buffer per speaker) is [GSVoiceManager]'s.
##
## [b]Push to talk, and the microphone closes when a screen takes the keyboard.[/b] A
## key-up delivered into a chat box is a gate that never closes, and the resulting bug is
## reported as "everyone could hear me" rather than as a bug.
##
## [b]It degrades to nothing rather than to an error.[/b] A headless run, a browser that
## refused microphone permission and a machine with no sound card all end here with
## [member available] false and playback still working — which matters, because
## `AudioServer` reports a 44100 Hz mix rate and a "Default" input device in a headless
## run and only `get_driver_name()` says `"Dummy"`. A capability check built on any of the
## others passes on a machine with no audio at all, and the symptom is a capture that
## returns silence for ever with nothing reporting a problem.

const CHANNEL := "hungry.voice"

## Held to talk. `V`, because it is not a movement key and this game's are the mouse.
const KEY_TALK := KEY_V


signal talking_changed(talking: bool)
signal speaker_changed(speaker: int, speaking: bool)


var available: bool = false
var unavailable_reason: String = ""
var manager: GSVoiceManager = null
var send_fn: Callable = Callable()
var _voice_log: Script = GSLog
var bridge: Object = null

## Whether playback goes into a buffer instead of an audio device.
##
## [b]What makes the receiving half checkable at all.[/b] `GSVoiceSinkPlayer` needs an
## `AudioStreamPlayer` and a mixer, neither of which exists in a headless run — so without
## a buffer sink the receiving half is the one part of this game nothing can ever run, and
## a wire that decoded to nothing would look exactly like one that worked. gs-voice put
## [GSVoiceSource] and [GSVoiceSink] behind an interface for precisely this.
var buffered_playback: bool = false

var _talking: bool = false
var _buffers: Dictionary = {}


func setup(enable_capture: bool = true) -> GSResult:
	manager = GSVoiceManager.new()
	manager.name = "Voice"
	# [b]The config comes from the same file the server's does.[/b] A sample rate or a
	# frame length that differs between two peers is a stream of packets the router
	# refuses for being the wrong length — counted, and said to nobody.
	manager.config = HungryServices.voice_config()
	manager.config_file = ""
	manager.register_service = false
	manager.positional_playback = false
	manager.send_fn = _send
	add_child(manager)

	manager.speaker_changed.connect(_on_speaker_changed)

	buffered_playback = not enable_capture

	if buffered_playback:
		manager.sink_factory = _make_buffer_sink

	# [b]Not opened here.[/b] The first press of the talk key opens it ([method set_talking],
	# gs-voice's update_talk): a microphone opened as the client loads is one nobody agreed
	# to, and in a browser it is a permission prompt in front of somebody who has not asked.
	if not InputMap.has_action(GSVoiceManager.TALK_ACTION):
		InputMap.add_action(GSVoiceManager.TALK_ACTION)
		var key := InputEventKey.new()
		key.physical_keycode = KEY_TALK
		InputMap.action_add_event(GSVoiceManager.TALK_ACTION, key)

	# The menu's voice rows bind to it, and the server's sv_voice_enable reaches it, with or
	# without a microphone: a listener must still stop hearing a server that turned voice off.
	manager.publish_as_client()
	var _following := manager.follow_cvars(GSRegistry.get_service(&"gs_client_link"))

	var supported := GSVoiceSourceMicrophone.is_supported()
	available = supported.ok

	if not available:
		unavailable_reason = supported.error.message
		GSLog.info(CHANNEL, "no microphone; listening only", {
			"why": unavailable_reason,
		})
		return GSResult.success(false)

	return GSResult.success(enable_capture)


func _make_buffer_sink(speaker: int) -> GSVoiceSink:
	var sink := GSVoiceSinkBuffer.new()
	_buffers[speaker] = sink
	return sink


## How loud a speaker has been, when playback is buffered. Zero otherwise.
##
## An amplitude rather than a frame count: a count says the packets arrived, this says they
## decoded to something, and the difference is "the wire works" against "you can hear them".
func heard_rms(speaker: int) -> float:
	var sink: Variant = _buffers.get(speaker)
	return (sink as GSVoiceSinkBuffer).rms() if sink is GSVoiceSinkBuffer else 0.0


func describe_lines() -> PackedStringArray:
	var out := PackedStringArray()
	out.append("voice        %s" % (
		"talking" if _talking else ("ready" if available else "no microphone")
	))

	if manager != null:
		out.append_array(manager.describe_lines())

	return out
