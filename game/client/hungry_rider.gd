@tool
extends GSSimHungryRiderNode

const HungryRider := preload("hungry_rider.gd")

## The avatar sitting on top of a monster.
##
## [b]This is the join between gs-user-avatar and gs-cloud, and it is the whole reason
## an avatar is a document of ids.[/b] The server validated this player's rider without
## holding any art; the client turns the same ids into something to look at, through
## [GSAvatarCatalogue], which asks gs-cloud when there is a gs-cloud and falls back to
## the build when there is not.
##
## [b]Two paths, and both are real.[/b] [method GSAvatarBuilder.plan] works out which
## part goes in which slot, in what order, with which colours and which have fallen back —
## pure logic over ids, no scene touched, so it is the same answer on a headless server as
## in a browser. Where that plan names a scene this instantiates it. Where it does not,
## the part is [i]drawn[/i] from its id and its colours: this project ships no art, the
## same way gs-ui ships none, and a dev-textured rider that always appears beats a real
## one that appears only once a CDN is configured.
##
## A player you cannot see is a competitive advantage, so the placeholder is not optional.

const CHANNEL := "hungry.rider"

## The document being worn. Set through [method wear].
var avatar: GSAvatar = null

var schema: GSAvatarSchema = null

## How content ids become scenes. Shared, because it caches.
var catalogue: GSAvatarCatalogue = null

## What [method GSAvatarBuilder.plan] worked out. Kept so [method _draw] can use it.
var _steps: Array[GSAvatarBuilder.Step] = []

## slot -> the [Node2D] built for it, for the slots whose content resolved.
##
## Kept rather than re-derived from the children, because [method resize] runs for every
## player on screen and walking the children to work out which one is the hat is a search
## for something already known.
var _built: Dictionary = {}

## slot -> the [GSAvatarBuilder.Step] it came from, so a resize can re-dress it.
var _step_of: Dictionary = {}

## Radius the rider is drawn at. The monster sets this as it grows.
var scale_radius: float = 18.0

## How long a one-off action and a looping one are drawn for.
const ACTION_SEC := 1.4
const LOOP_SEC := 5.0

## The emote, pose or gesture being played, empty for none.
var action: StringName = &""
var _action_at_msec: int = 0
var _action_sec: float = 0.0


static func make(p_schema: GSAvatarSchema, p_catalogue: GSAvatarCatalogue) -> HungryRider:
	var rider := HungryRider.new()
	rider.name = "Rider"
	rider.schema = p_schema
	rider.catalogue = p_catalogue
	return rider


## Dresses the rider. Safe to call repeatedly with the same document.
func wear(document: GSAvatar) -> void:
	if document == null or schema == null:
		return

	# The digest is sixteen characters over the sorted slots, parts and quantised
	# colours, which is exactly the question being asked here: is this the same avatar?
	# Comparing documents field by field would be the same check written out longer.
	if avatar != null and avatar.digest() == document.digest():
		return

	avatar = document
	_rebuild()


func _rebuild() -> void:
	for child in get_children():
		child.queue_free()

	_built.clear()
	_step_of.clear()
	_steps = GSAvatarBuilder.plan(avatar, schema, catalogue)

	for step in _steps:
		if step.scene_path == "":
			continue

		var packed: Variant = load(step.scene_path)

		# WARN: a content mistake, and the person who has to act is whoever authored the
		# pack — who is not looking at this code and will otherwise see a missing hat.
		# Once per change of avatar, since `wear` returns early on the same digest.
		if not (packed is PackedScene):
			GSLog.warn(CHANNEL, "an avatar part did not load as a scene", {
				"slot": String(step.slot), "path": step.scene_path,
			})
			continue

		var instance: Variant = (packed as PackedScene).instantiate()

		# A 2D game takes 2D content. [method GSAvatarBuilder.apply] builds a Node3D rig
		# and is not usable here — which is why only the *plan* is shared, and why this
		# checks rather than casting: a 3D part in a 2D catalogue is a content mistake and
		# should be a missing hat, not a crash.
		if not (instance is Node2D):
			GSLog.warn(CHANNEL, "an avatar part is not 2D content and was left off", {
				"slot": String(step.slot), "path": step.scene_path,
			})
			(instance as Node).queue_free()
			continue

		var node := instance as Node2D
		# [b]Never below zero.[/b] `z_index` is relative to the rider, and the rider is a
		# child of the renderer, which draws every monster's disc on its own canvas. This
		# was `layer - 50`, which put the body (layer 20) at -20: underneath the disc it
		# was riding, so every rider built from real content was invisible, in every
		# frame, while every check about the plan, the parts and the dressing passed. The
		# drawn fallback never had the problem, which made the downloaded upgrade the one
		# that could not be seen. A fifth of the slot's layer keeps the order between
		# parts — trail, then body, then hat — and all of it above the disc.
		node.z_index = clampi(step.layer / 5, 0, 20)
		add_child(node)
		_built[step.slot] = node
		_step_of[step.slot] = step
		_dress(node, step)

	queue_redraw()


## Hands a built part its colours and its size.
##
## [b]The whole contract between this game and its avatar content[/b], and it is
## duck-typed: a part that does not answer `hungry_dress` is still shown, just untinted
## and at whatever size it was authored. That is a content mistake that should look wrong
## rather than crash, because content is authored by people who are not looking at this
## code — and because the same pack has to keep working when this method grows an
## argument.
func _dress(node: Node2D, step: GSAvatarBuilder.Step) -> void:
	if node.has_method(&"hungry_dress"):
		node.call(&"hungry_dress", step.colours, scale_radius)


## Slots being built from real content rather than drawn.
func built_slots() -> int:
	return _built.size()


## Slots being drawn rather than instantiated. For a diagnostic, and for the self-test.
func drawn_slots() -> int:
	var count := 0

	for step in _steps:
		if not _built.has(step.slot):
			count += 1

	return count


func describe() -> Dictionary:
	return {
		"avatar": avatar.digest() if avatar != null else "",
		"steps": _steps.size(),
		"built": _built.size(),
		"drawn": drawn_slots(),
	}
