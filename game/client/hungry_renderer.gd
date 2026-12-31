@tool
extends GSSimHungryRenderer

const HungryContent := preload("../hungry_content.gd")
const HungryContentSource := preload("hungry_content_source.gd")
const HungryFallNative := preload("hungry_fall_native.gd")
const HungryFalls := preload("hungry_falls.gd")
const HungryField := preload("../hungry_field.gd")
const HungryHazards := preload("../hungry_hazards.gd")
const HungryHunters := preload("../hungry_hunters.gd")
const HungryMonster := preload("../hungry_monster.gd")
const HungryPiece := preload("../hungry_piece.gd")
const HungryRider := preload("hungry_rider.gd")
const HungryWorld := preload("../hungry_world.gd")

## Draws the world. The only file in this project that knows what anything looks like.
##
## [b]Drawn, not composed.[/b] A world with eleven hundred pieces of food in it is eleven
## hundred nodes if each one is a sprite, created and freed as the field refills — and on
## a browser client that is most of a frame. A `_draw` call per visible thing is one node
## and no allocation, which is the same choice game-blob's minimap made for the same
## reason.
##
## [b]Everything is culled to the camera.[/b] The rectangle comes from the camera rig, and
## the food inside it comes out of the same [GS2DGrid] the eat checks use — which is what
## that grid is for. Drawing the whole field and letting the renderer clip it would draw a
## thousand circles to show fifty.
##
## No art. gs-2d ships none, gs-ui ships none, and neither does this: shapes, colours
## and a font. What a real deployment adds is content, through gs-cloud, and the seam for
## that is [HungryRider].

# No CHANNEL: a drawer. It reads the world every frame and has nothing to report that a frame does not show.

## A beacon on [param player_id] sent out a ripple from [param at]: once a second while it
## is on, and once the moment it comes on. The client plays the ping here.
signal beacon_pulsed(player_id: int, at: Vector2)

## Extra world units drawn beyond the camera rectangle, so nothing pops in at the edge.
const CULL_MARGIN := 120.0

@export var world: HungryWorld = null

## Whose monster this is, for the highlight and the name.
@export var local_player_id: int = 0

## The camera, for the cull rectangle. Any [Camera2D] will do.
@export var camera: Camera2D = null

## The clock this machine's own monster is predicted on (gs-net's `GSNetClock`), for its
## render alpha; null offline. See [method HungryPiece.frame_alpha].
var render_clock: Object = null

## Whether every monster is simulated on this machine (offline: the bots too), so every one
## is drawn between its ticks. Connected, only your own is: everybody else's pieces are moved
## once a frame by gs-net's interpolator.
var all_simulated_here: bool = false

## This frame's alpha through the tick, read once in [method _draw].
var _alpha: float = 1.0


## Draw everybody's name above their monster. A player's setting; off is quieter and, in
## a crowd, considerably more readable.
@export var show_names: bool = true

## Ring every monster by whether you could eat it, or it you.
##
## [b]The affordance this genre cannot do without.[/b] Eating needs a ratio — a quarter
## bigger — and a quarter of a difference in area is about 12% of a difference in width,
## which nobody judges reliably by eye and certainly not while being chased. The ring says
## what the rule says.
@export var show_threat: bool = true

var prey_colour := Color(0.12, 0.70, 0.36, 0.90)
var threat_colour := Color(0.92, 0.20, 0.24, 0.90)

## Riders, one per player. Nodes rather than drawings, because an avatar may resolve to
## real content and content is a scene.
var _riders: Dictionary[Variant, Variant] = {}

## Each kind of hunter's mass by its id.
var _hunter_masses: Dictionary[StringName, float] = {}

## Where eaten monsters go down ([HungryFalls]): this node's first child, so a fall draws over
## the arena and under every rider. Built in [method _ready].
var falls: HungryFalls = null

## What is in the arena besides the players. Read, never written — a renderer that nudged
## one would be a renderer fighting the simulation, and the symptom is a stutter nobody
## can locate.
## An administrator's beacons: seconds into the current ripple, by player id. Built and
## dropped by [method present_beacons] as the replicated flag comes and goes.
var _beacons: Dictionary[Variant, Variant] = {}

var hunters: HungryHunters = null
var hazards: HungryHazards = null

## The look: a bright pastel sky, the family's sunny look (game-fatal-contact's built-in maps) in
## 2D. It was deep space (a near-black floor, a starfield, faint nebulae), which read as
## dark and heavy beside every other game; the saturated things on screen are now the food,
## the fruit and the monsters, on a pale ground that never competes with them.
##
## The arena floor: a sky blue, one clear step lighter than the void so the boundary reads
## without the wall having to do all the work. A mid sky blue rather than a near-white one:
## the floor is most of every frame, and at (0.86, 0.92, 1.00) the whole frame sat at 0.91
## luminance with the grid, the rocks and the paler food barely off it (the first play
## test's "washed out", in 2D).
var background := Color(0.74, 0.82, 0.96)

## Outside the walls. A deeper periwinkle, and the only thing that says "you cannot go there".
var void_colour := Color(0.46, 0.52, 0.78)

var grid_line := Color(0.30, 0.40, 0.72, 0.30)
var wall := Color(0.38, 0.46, 0.92)

## The level's own geometry. Opaque and in the wall's family, because the one thing it has
## to say is "you cannot be here" — a translucent rock reads as an area effect, and the
## first thing a player does with an area effect is drive into it.
var rock := Color(0.56, 0.52, 0.86)
var rock_rim := Color(0.32, 0.28, 0.66)

## Food, by tier. Cool through to hot, so size reads at a glance; saturated enough to
## stand off the pale floor (the dark-sky tints washed out against it).
var food_colours: Array[Color] = [
	Color(0.50, 0.60, 0.98),
	Color(0.16, 0.76, 0.66),
	Color(1.00, 0.70, 0.12),
	Color(1.00, 0.42, 0.32),
]

var planted_colour := Color(0.68, 0.36, 1.0)

var _font: Font = null

var _canvas: Object = HungryFallNative.canvas
# The palettes gs-sim's canvas reads, in its order.
var _ground_colours := PackedColorArray([void_colour, background, grid_line, wall])
var _ring_colours := PackedColorArray([prey_colour, threat_colour])
var _no_rings := PackedColorArray()
var _item_colours := PackedColorArray([planted_colour]) + PackedColorArray(HungryContent.FRUIT_COLOURS) + PackedColorArray(HungryContent.ITEM_COLOURS)


func _ready() -> void:
	if Engine.is_editor_hint():
		return

	_font = ThemeDB.fallback_font
	_build_tables()
	z_index = -1

	falls = HungryFalls.new()
	falls.name = "Falls"
	falls.rider_fn = func(id: int) -> Node2D:
		var rider: Node2D = _riders.get(id)
		return rider if rider != null and is_instance_valid(rider) else null
	falls.world = world
	falls.colour_fn = func(id: int) -> Color:
		var monster := world.monster_for(id) if world != null else null
		return monster.colour if monster != null else Color.WHITE
	add_child(falls)
	move_child(falls, 0)


func _build_tables() -> void:
	for def in HungryHunters.shared_catalogue().npcs:
		_hunter_masses[def.id] = HungryHunters.mass_of(def.id)
	for item: StringName in HungryContent.ITEM_IDS:
		_item_tints[item] = HungryContent.item_colour(item)


## How many beacons are being drawn, for a check.
func beacon_count() -> int:
	return _beacons.size()


func bind(p_world: HungryWorld, p_camera: Camera2D, p_player_id: int) -> void:
	if world != null and world.piece_destroyed.is_connected(_on_piece_destroyed):
		world.piece_destroyed.disconnect(_on_piece_destroyed)
	world = p_world
	if falls != null:
		falls.world = p_world
	# Every piece that leaves, remembered for a moment: the eaten one is gone from the world
	# a message before the death that says whose last it was.
	if world != null:
		world.piece_destroyed.connect(_on_piece_destroyed)
	camera = p_camera
	local_player_id = p_player_id


## The radii and colours gs-sim's canvas draws the field's drops with.
var _item_radii := PackedFloat64Array([HungryContent.FRUIT_RADIUS, HungryContent.ITEM_RADIUS]) + PackedFloat64Array(HungryContent.FOOD_TIER_RADIUS)
var _item_tints: Dictionary[Variant, Variant] = {}


## Builds, dresses or resizes one player's rider: only when gs-sim says it is new or its avatar or size changed.
func _on_rider_changed(monster: HungryMonster, at: Vector2, radius: float) -> void:
	var rider: HungryRider = _riders.get(monster.id)

	if rider == null:
		rider = HungryRider.make(_schema(), _catalogue())
		_riders[monster.id] = rider
		add_child(rider)
		rider.position = at

	rider.wear(monster.avatar)
	rider.resize(clampf(radius * 0.55, 10.0, 90.0))


## The rider schema and catalogue, shared across every rider.
var _shared_schema: GSAvatarSchema = null
var _shared_catalogue: GSAvatarCatalogue = null

## Where part scenes come from. Public so a host can hand it a pack it acquired itself.
var content: HungryContentSource = null


func _schema() -> GSAvatarSchema:
	if _shared_schema == null:
		_shared_schema = HungryContent.avatar_schema()

	return _shared_schema


## One catalogue for everybody, because it caches resolutions.
##
## A catalogue per rider would ask gs-cloud for the same hat once per player wearing it,
## and `ResourceLoader.exists` on a path that is not there is not free.
##
## Its resolver is [HungryContentSource], which prefers a mounted pack over the build and
## falls back to nothing so the rider draws itself. That order is what makes downloadable
## cosmetics an upgrade rather than a requirement.
func _catalogue() -> GSAvatarCatalogue:
	if _shared_catalogue == null:
		_shared_catalogue = GSAvatarCatalogue.new()
		_shared_catalogue.builtin_prefix = HungryContentSource.BUILTIN_PREFIX
		content = HungryContentSource.new()
		content.install(_shared_catalogue)

	return _shared_catalogue


func _on_piece_destroyed(piece: HungryPiece) -> void:
	if falls != null:
		falls.note_piece(piece)


## Drops the rider of a player who has left.
func forget(player_id: int) -> void:
	_beacons.erase(player_id)

	var rider: HungryRider = _riders.get(player_id)

	if rider != null and is_instance_valid(rider):
		rider.queue_free()

	_riders.erase(player_id)


func describe() -> Dictionary:
	return {
		"riders": _riders.size(),
		"beacons": _beacons.size(),
		"view": _view(),
		"player": local_player_id,
		"content": content.describe() if content != null else null,
	}
