extends "res://addons/gs_npc_ai/runtime/gs_npc_ai_brain.gd"

## What a hunter does: wander, chase what it can eat, run from what can eat it.
##
## [b]Extended by PATH, not by `class_name`, and that is not a style choice.[/b] A brain is
## named by [member GSNpcDef.brain_script_path], and a script inside a mounted gs-cloud
## pack cannot resolve a `class_name` — measured, and in game-dev/docs/bugs-found.md. A
## brain that named a class could therefore only ever ship inside a build. This game's
## hunters do ship inside its build; they are written the way a delivered one would have to
## be, because a path that stopped working would stop working here first.
##
## [b]A state machine rather than a tree.[/b] gs-npc-ai ships both and says which is
## which: a tree is for an NPC whose decision is a priority list with reactive conditions,
## and a machine is for the many NPCs a tree is overkill for. A hunter has three states and
## the transitions between them are the whole design — WANDER when there is nobody,
## CHASE when there is somebody smaller, FLEE when there is somebody bigger — so the
## machine is the honest shape and the tree would be three leaves under a selector
## pretending to be a hierarchy.
##
## [b]The eat ratio is the transition, and it is the world's rather than a constant
## here.[/b] `HungryRules.eat_ratio` decides who eats whom and an operator can change it; a
## hunter with its own copy would chase things it cannot eat the moment somebody did, which
## reads as broken pathfinding rather than as a number that drifted. It is asked for
## through [HungryHunters], which is the one thing here that knows what a world is.
##
## [b]This file only builds the machine.[/b] What a state does and when it changes is
## `GSSimHungryHunterBrain` in gs-sim.

const HungryTuning := preload("hungry_tuning.gd")

const STATE_WANDER := &"wander"
const STATE_CHASE := &"chase"
const STATE_FLEE := &"flee"

## What this hunter is worth, as mass. Read off the definition's `meta`.
var mass: float = 40.0

## How fast it moves, in units a second.
var speed: float = 160.0

## What the machine's states run. Held here: a `Callable` does not keep it alive.
var _mind: RefCounted = GSNativeHooks.make(&"GSSimHungryHunterBrain", "a hunter stands still")


func _build() -> void:
	if npc != null and npc.def != null:
		mass = float(npc.def.meta.get("mass", mass))
		speed = float(npc.def.meta.get("speed", speed)) * HungryTuning.settings().hunter_speed_scale

	# Deterministic from the spawn's seed rather than `randf()`: two servers replaying the
	# same director decisions place and steer a wave identically, which is what makes a
	# horde reproducible in a suite. It is also the only reason a hunter that spawned in
	# the same place twice does not walk the same way twice. `npc.seed`, not
	# `npc.instance_id`: the object id moves whenever anything earlier allocates an object.
	if _mind == null:
		return
	_mind.angle = float(npc.seed % 628) / 100.0 if npc != null else 0.0

	machine = GSNpcAiMachine.new()

	machine.add(
		GSNpcAiState.make(STATE_WANDER, _mind.wander)
			.when(_mind.sees_prey, STATE_CHASE)
			.when(_mind.sees_predator, STATE_FLEE)
	)
	machine.add(
		GSNpcAiState.make(STATE_CHASE, _mind.chase)
			.when(_mind.sees_predator, STATE_FLEE)
			.when(_mind.lost_prey, STATE_WANDER)
	)
	machine.add(
		# [b]Fleeing has a floor as well as a condition.[/b] `after` is what stops a
		# hunter that is exactly on the ratio boundary flickering between CHASE and FLEE
		# every tick — which looks like a hunter having a fit and is the classic broken
		# NPC this family already documented in game-playlot's chaser.
		GSNpcAiState.make(STATE_FLEE, _mind.flee)
			.after(1.5, STATE_WANDER)
	)

	initial_state = STATE_WANDER
