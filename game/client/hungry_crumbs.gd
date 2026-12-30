extends RefCounted
## The food on screen, drawn by gs-sim in one call a frame: a crumb's place, tier and halo all come from its slot.

const HungryContent := preload("../hungry_content.gd")
const HungryField := preload("../hungry_field.gd")
const LayoutNative := preload("../hungry_layout_native.gd")

var _cutoffs := PackedFloat64Array(HungryContent.FOOD_TIER_CUTOFF)
var _radii := PackedFloat64Array(HungryContent.FOOD_TIER_RADIUS)


## Draws every food slot of [param ids] on [param canvas], a tier in its [param colours].
# native-twin: GSSimHungerLevel.draw_scatter
func draw(canvas: CanvasItem, field: HungryField, ids: Array[int], colours: Array[Color]) -> void:
	var native := LayoutNative.level
	if native == null:
		return
	var food := field.food
	native.draw_scatter(  # perf-lint: allow dynamic_call one call a frame
		canvas.get_canvas_item(), PackedInt64Array(ids), food.seed_value, food.bounds, food.margin,
		_cutoffs, _radii, PackedColorArray(colours))
