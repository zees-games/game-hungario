extends RefCounted
## What gs-sim's hungry tick reads of a world: its [code]GSSimHunger[/code], the trait speeds, and whether a mode moves
## the monsters itself. The tick, and the rules it runs, are Rust ([code]GSSimHungryWorldNode[/code]).

const HungryContent := preload("hungry_content.gd")
const LayoutNative := preload("hungry_layout_native.gd")
const WorldShape := preload("hungry_world_adopt.gd")

const WORLD_SCRIPT := "hungry_world.gd"
## What a mode may still replace: one monster's whole move.
const MOVE_HOOKS: PackedStringArray = ["_roam"]
const SYSTEM := "hungry_world tick"

var _native: Object = GSNativeHooks.make(&"GSSimHunger", "nobody moves")
## Each trait's share of the top speed, by id; the empty name's is the one an unknown trait gets.
var _speeds: Dictionary[Variant, Variant] = _make_speeds()
## Whether a mode's own [code]_roam[/code] moves the monsters.
var roams_itself := false


## Asks once, before a world's first tick, whether its mode replaces the move.
func setup(world: WorldShape) -> void:
	roams_itself = GSNativeHooks.overridden(world, _world_script(world), MOVE_HOOKS, SYSTEM)


## How deep a circle of [param radius] at [param at] stays in the rocks once pushed out of what it can be.
# native-twin: GSSimHungerLevel.wedged_depth
func depth_at(world: WorldShape, at: Vector2, radius: float) -> float:
	var level := LayoutNative.level
	return 0.0 if level == null else level.wedged_depth(at, radius, world.arena.bounds, world.layout.blocks)


static func _make_speeds() -> Dictionary[Variant, Variant]:
	var speeds: Dictionary[Variant, Variant] = {}
	for id: StringName in HungryContent.TRAIT_IDS:
		speeds[id] = HungryContent.trait_speed(id)
	speeds[&""] = HungryContent.trait_speed(&"")
	return speeds


static func _world_script(world: WorldShape) -> Script:
	var script: Script = world.get_script()
	while script.resource_path.get_file() != WORLD_SCRIPT and script.get_base_script() != null:
		script = script.get_base_script()
	return script
