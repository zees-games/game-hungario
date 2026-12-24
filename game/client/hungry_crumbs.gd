extends RefCounted
## The food on screen: where each crumb is and its tier, asked of gs-sim in one call a frame.
## A library with [code]draw_scatter[/code] draws them all in that call; else each is drawn in turn.

const HungryContent := preload("../hungry_content.gd")
const HungryField := preload("../hungry_field.gd")
const LayoutNative := preload("../hungry_layout_native.gd")

const FOOD_HOOKS: PackedStringArray = ["position_of", "tier_of"]

var _cutoffs := PackedFloat64Array(HungryContent.FOOD_TIER_CUTOFF)
var _at := PackedVector2Array()
var _tiers := PackedByteArray()
var _radii := PackedFloat64Array(HungryContent.FOOD_TIER_RADIUS)
var _batched := false
var _next := 0


## Looks up every food slot of [param ids]. Without the library, or with a field that overrides a hook, the script asks.
## True when they are on [param canvas] already, and [method draw_next] is not wanted.
# native-twin: GSSimHungerLevel.draw_scatter
func look(canvas: CanvasItem, field: HungryField, ids: Array[int], colours: Array[Color]) -> bool:
	_next = 0
	var native := LayoutNative.ready(field, HungryField, FOOD_HOOKS)
	_batched = native != null
	if not _batched:
		return false
	var slots := PackedInt64Array()
	for grid_id in ids:
		if grid_id >= HungryField.PIECE_ID_LIMIT and HungryField.kind_of(grid_id) == HungryField.Kind.FOOD:
			slots.push_back(HungryField.index_of(grid_id))
	var food := field.food
	if native.has_method(&"draw_scatter"):  # perf-lint: allow dynamic_call one call a frame
		native.draw_scatter(  # perf-lint: allow dynamic_call one call a frame
			canvas.get_canvas_item(), slots, food.seed_value, food.bounds, food.margin,
			_cutoffs, _radii, PackedColorArray(colours))
		return true
	_at = native.scatter_positions(slots, food.seed_value, food.bounds, food.margin)  # perf-lint: allow dynamic_call one call a frame
	_tiers = native.scatter_tiers(slots, food.seed_value, _cutoffs)  # perf-lint: allow dynamic_call one call a frame
	return false


## Draws the next food slot, in the order [method look] was given them.
func draw_next(canvas: CanvasItem, field: HungryField, grid_id: int, colours: Array[Color]) -> void:
	var at := _at[_next] if _batched else field.position_of(grid_id)
	# One hash gives the tier, the tier gives the radius.
	var tier := _tiers[_next] if _batched else field.tier_of(grid_id)
	_next += 1
	var radius := HungryContent.FOOD_TIER_RADIUS[tier]
	var colour := colours[tier]
	# A halo on the top two tiers ONLY: a glow on every crumb is a thousand extra circles.
	if tier >= 2:
		canvas.draw_circle(at, radius * 2.1, Color(colour.r, colour.g, colour.b, 0.13))
	canvas.draw_circle(at, radius, colour)
