@tool
extends GS2DSampler

const HungryInput := preload("hungry_input.gd")
const HungryMonster := preload("../hungry_monster.gd")
const HungryNetCommand := preload("../net/hungry_net_command.gd")
const HungryTouch := preload("hungry_touch.gd")

## Turns a mouse, a keyboard, a gamepad or a finger into a [GS2DCommand].
##
## [GS2DSampler] already does almost all of it, including the part that matters: it
## resolves the pointer to a [b]direction and a distance in world units[/b] rather than
## sending a screen position, because a screen position depends on a window size and a
## camera zoom the server does not have.
##
## What this adds is the one thing that is specific to a monster being a set: the pointer
## is measured from the [b]centroid[/b], not from a node. There is no single node to
## measure from — a burst monster is up to sixteen of them — and the server reconstructs
## the pointer by adding the same offset to the same centroid, so the two have to agree
## about what it was measured from. See [method HungryWorld.pointer_of].
##
## [b]Speed comes from how far the cursor is.[/b] Close is slow, far is full speed, and
## the dead zone is what makes it possible to stop. That relationship is
## [member GS2DTunables.full_speed_reach] and it is the whole feel of the genre.


## `func() -> HungryMonster`. Whose centroid the pointer is measured from.
var monster_source: Callable = Callable()

## The camera, for turning a screen position into a world one.
##
## Taken explicitly rather than through a node's canvas transform, because the thing being
## measured from is a centroid and a centroid has no canvas transform.
var camera: Camera2D = null

## Replaces the sampled command with a supplied one.
##
## [code]func() -> GS2DCommand[/code]. This is the same seam [GS2DSampler] exists to be:
## the motor never reads a device, so a bot sitting in a client's seat, a recorded demo
## and a headless run with no pointer all drive the game through exactly the code a player
## does. Unset — which is every real session — the devices are read.
var command_source: Callable = Callable()

## The on-screen buttons, on a device that has no keyboard.
##
## Read rather than routed through [InputMap], because a touch button is a state a
## [Control] holds and an action is a state the input system holds — mapping one onto the
## other means synthesising events, and a synthesised press that is missed leaves an
## action stuck down.
var touch: HungryTouch = null

## The mouse buttons for split and throw, actions of their own beside the keys. A key table
## row puts one input on its action ([HungryBindings]), so a key and a button on one action
## could not both be rebound; read here beside [member split_button] and [member action_button].
var split_click: StringName = &"hungry_split_click"
var action_click: StringName = &"hungry_throw_click"

var _touch_at: Vector2 = Vector2.ZERO
var _touching_screen: bool = false


static func measuring(source: Callable, p_camera: Camera2D) -> HungryInput:
	var sampler := HungryInput.new()
	sampler.name = "Input"
	sampler.monster_source = source
	sampler.camera = p_camera
	sampler.use_pointer = true
	sampler.max_reach = HungryNetCommand.MAX_REACH
	sampler.register_default_actions = true
	sampler.split_button = &"hungry_split"
	sampler.action_button = &"hungry_throw"
	sampler.boost_button = &"hungry_boost"
	sampler.eject_button = &"hungry_eject"
	return sampler


func _ready() -> void:
	super._ready()

	if Engine.is_editor_hint():
		return

	_register_actions()


## The actions this game reads, added only if nothing has made them yet.
##
## A client's are made first by gs-menu's key table ([HungryBindings], applied from the
## player's settings); this is for a suite or a tool with a sampler and no settings. It only
## ever adds; it never rebinds one that exists.
func _register_actions() -> void:
	_ensure_action(&"hungry_split", KEY_SPACE, 0)
	_ensure_action(split_click, KEY_NONE, MOUSE_BUTTON_LEFT)
	_ensure_action(&"hungry_throw", KEY_Q, 0)
	_ensure_action(action_click, KEY_NONE, MOUSE_BUTTON_RIGHT)
	_ensure_action(&"hungry_boost", KEY_SHIFT, 0)
	# W, which is free here because movement is the mouse. It is also where the genre puts
	# it, and muscle memory from the genre is worth more than a tidier layout.
	_ensure_action(&"hungry_eject", KEY_W, 0)


func _ensure_action(action: StringName, key: Key, button: int) -> void:
	if InputMap.has_action(action):
		return

	InputMap.add_action(action)

	if key != KEY_NONE:
		var event := InputEventKey.new()
		event.physical_keycode = key
		InputMap.action_add_event(action, event)

	if button != 0:
		var click := InputEventMouseButton.new()
		click.button_index = button as MouseButton
		InputMap.action_add_event(action, click)


var _client: Node = null
var _command_type: Script = GS2DCommand
var _kernel := GSSimHungrySampler.new()


func sample(delta: float = 0.0) -> GS2DCommand:
	return _kernel.sample(self, delta) as GS2DCommand


func describe() -> Dictionary:
	return {
		"suspended": suspended,
		"touching": _touching_screen,
		"camera": camera.name if camera != null else "<none>",
	}
