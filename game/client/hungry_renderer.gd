@tool
extends Node2D

const HungryContent := preload("../hungry_content.gd")
const HungryCrumbs := preload("hungry_crumbs.gd")
const HungryContentSource := preload("hungry_content_source.gd")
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
var _riders: Dictionary = {}

## Each kind of hunter's mass by its id, filled at the first drawn frame.
var _hunter_masses: Dictionary[StringName, float] = {}

static var _native_canvas: Object = null
static var _native_asked := false

## Where eaten monsters go down ([HungryFalls]): this node's first child, so a fall draws over
## the arena and under every rider. Built in [method _ready].
var falls: HungryFalls = null

## What is in the arena besides the players. Read, never written — a renderer that nudged
## one would be a renderer fighting the simulation, and the symptom is a stutter nobody
## can locate.
## An administrator's beacons: seconds into the current ripple, by player id. Built and
## dropped by [method present_beacons] as the replicated flag comes and goes.
var _beacons: Dictionary = {}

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


func _ready() -> void:
	if Engine.is_editor_hint():
		return

	_font = ThemeDB.fallback_font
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


func _process(delta: float) -> void:
	if not Engine.is_editor_hint():
		present_beacons(delta)
		queue_redraw()


## Moves every beacon's ripple on, starts one for a monster that has just been beaconed and
## drops one whose monster is not any more — or is not alive: the flag outlives a death
## (gs-moderation re-applies it on the respawn), but a ring round a monster that is not in
## the arena marks nothing, and a pointer at where it died points everybody at empty floor.
##
## Returns how many pinged this frame. Public so a check can step it.
func present_beacons(delta: float) -> int:
	var native := _native()
	if world == null or native == null:
		return 0

	# perf-lint: allow dynamic_call (gs-sim is asked by name; one call a frame)
	var pinged: PackedInt64Array = native.call(&"beacons_advance", world.monsters(), _beacons, delta)
	# perf-lint: allow emit_in_loop (a ripple a second per beacon)
	for id in pinged:
		beacon_pulsed.emit(id, world.monster_for(id).centre())

	return pinged.size()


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


## The world rectangle worth drawing.
func _view() -> Rect2:
	if camera == null:
		return world.arena.bounds if world != null else Rect2()

	# [b]Divided by the zoom, not multiplied by it.[/b] Godot's [member Camera2D.zoom] is
	# a magnification: a zoom of 2 doubles the size of everything on screen and therefore
	# covers HALF the world. This multiplied, which is wrong by the square of the zoom in
	# area — and the zoom here only leaves 1.0 when the player has grown, so the bug was
	# invisible for the first minute of every round and then took most of the screen: a
	# monster at half the winning mass zooms to 0.6, sees 2100 units across and had
	# everything past 400 of them culled. Nothing drawn past that point, on a black
	# background, reads as an empty arena rather than as a rendering fault.
	#
	# Found by rendering a frame of a level and looking at it. gs-2d's own camera rig had
	# the same inversion in `visible_rect` and `_clamp`, which is what interest management
	# is measured against.
	return _visible().grow(CULL_MARGIN)


## The world rectangle actually on screen, with no margin. What a beacon's edge pointer is
## placed against: the margin is for drawing, and a pointer inside it is off the screen.
func _visible() -> Rect2:
	if camera == null:
		return world.arena.bounds if world != null else Rect2()

	var half := get_viewport_rect().size * 0.5 / Vector2(
		maxf(absf(camera.zoom.x), 0.001), maxf(absf(camera.zoom.y), 0.001)
	)
	return Rect2(camera.global_position - half, half * 2.0)


func _draw() -> void:
	if world == null or world.arena == null:
		return
	var native := _native()
	if native == null:
		return
	var view := _view()
	_alpha = HungryPiece.frame_alpha(render_clock)
	_draw_ground(native, view)
	_draw_layout(native, view)
	_draw_field(native, view)
	_draw_hazards(native, view)
	_draw_hunters(native, view)
	_draw_projectiles(native)
	_draw_monsters(native, view)
	_draw_beacons(native, view)


## gs-sim's [code]GSSimHungerCanvas[/code]: one call a layer. There is no script twin; without gs-sim nothing is drawn
## and this says so once.
static func _native() -> Object:
	if not _native_asked:
		_native_asked = true
		if GSSim.has(&"hunger_canvas"):
			_native_canvas = ClassDB.instantiate(GSSim.MODULES[&"hunger_canvas"])
		if _native_canvas == null:
			push_error("hungry_renderer: gs-sim is not installed, so the field cannot be drawn")
	return _native_canvas


## What a mass must be over another's to eat it.
func _eat_ratio() -> float:
	if world.tunables != null and world.tunables.mass_rules != null:
		return world.tunables.mass_rules.eat_ratio
	return 1.25


## The level. Read from the same [HungryLayout] the client predicts itself against, which
## is the same one the server resolves against — because both built it from one id.
##
## [b]Opaque, hard-edged and the same colour as the wall.[/b] Everything else in this game
## is a circle too, so the only thing that distinguishes the one circle a player cannot
## enter is how solid it looks: a rim in the wall's own colour says "this is the edge of
## the arena, locally", which is exactly what it is.
func _draw_layout(native: Object, view: Rect2) -> void:
	if world.layout == null:
		return
	# perf-lint: allow dynamic_call (gs-sim is asked by name; one call a frame)
	native.call(&"layout", self, view, world.layout.blocks, rock, rock_rim)


## What people have had put in the arena. Read from the same object the simulation
## resolves against, so a rock a client draws is a rock the server pushes them out of.
func _draw_hazards(native: Object, view: Rect2) -> void:
	if hazards == null:
		return
	# perf-lint: allow dynamic_call (gs-sim is asked by name; one call a frame)
	native.call(&"hazards", self, view, hazards.placements())


## The NPC monsters. Drawn like a piece, because they are one to a player's eye — and the
## comparison a player makes is the same one: is that bigger than me.
func _draw_hunters(native: Object, view: Rect2) -> void:
	if hunters == null:
		return
	if _hunter_masses.is_empty():
		for def in HungryHunters.shared_catalogue().npcs:
			_hunter_masses[def.id] = HungryHunters.mass_of(def.id)
	var mine := world.monster_for(local_player_id)
	var my_mass := mine.mass() if mine != null and mine.alive else 0.0
	# perf-lint: allow dynamic_call (gs-sim is asked by name; one call a frame)
	native.call(
		&"hunters", self, view, hunters.hunters(), _hunter_masses, my_mass, _eat_ratio(),
		PackedColorArray([prey_colour, threat_colour])
	)


func _draw_ground(native: Object, view: Rect2) -> void:
	var anchor := camera.global_position if camera != null else Vector2.ZERO
	var colours := PackedColorArray([void_colour, background, grid_line, wall])
	# perf-lint: allow dynamic_call (gs-sim is asked by name; one call a frame)
	native.call(&"ground", self, view, world.arena.bounds, anchor, colours)


var _crumbs := HungryCrumbs.new()


## The radii and colours gs-sim's canvas draws the field's drops with, built at the first drawn frame.
var _item_radii := PackedFloat64Array()
var _item_tints: Dictionary = {}


func _draw_field(native: Object, view: Rect2) -> void:
	var field := world.field
	var ids := world.arena.grid.query_rect(view)
	_crumbs.draw(self, field, ids, food_colours)
	if _item_radii.is_empty():
		_item_radii = PackedFloat64Array([HungryContent.FRUIT_RADIUS, HungryContent.ITEM_RADIUS])
		_item_radii.append_array(PackedFloat64Array(HungryContent.FOOD_TIER_RADIUS))
		for item: StringName in HungryContent.ITEM_IDS:
			_item_tints[item] = HungryContent.item_colour(item)
	var colours := PackedColorArray([planted_colour])
	colours.append_array(PackedColorArray(HungryContent.FRUIT_COLOURS))
	colours.append_array(PackedColorArray(HungryContent.ITEM_COLOURS))
	# perf-lint: allow dynamic_call (gs-sim is asked by name; one call a frame)
	native.call(&"field_items", self, field, PackedInt64Array(ids), _item_radii, colours)


func _draw_projectiles(native: Object) -> void:
	# perf-lint: allow dynamic_call (gs-sim is asked by name; one call a frame)
	native.call(&"projectiles", self, world, _item_tints, HungryContent.THROW_SPEED, HungryContent.THROW_RADIUS)


func _draw_monsters(native: Object, view: Rect2) -> void:
	var monsters := world.monsters()
	var rings := PackedColorArray([prey_colour, threat_colour]) if show_threat else PackedColorArray()
	# perf-lint: allow dynamic_call (gs-sim is asked by name; one call a frame)
	var riders: PackedFloat64Array = native.call(
		&"monsters", self, view, monsters, local_player_id, _alpha, all_simulated_here, _eat_ratio(), rings,
		_font if show_names else null
	)
	# perf-lint: allow dynamic_call (gs-sim is asked by name; one call a frame)
	var changed: PackedInt64Array = native.call(&"riders", monsters, riders, _riders)
	for i in changed:
		_dress_rider(monsters[int(riders[i])], Vector2(riders[i + 1], riders[i + 2]), riders[i + 3])


## Every beacon: a ring round the monster when it is anywhere near the screen, and a
## pointer at the screen's edge when it is not. See [HungryBeacon].
func _draw_beacons(native: Object, view: Rect2) -> void:
	if _beacons.is_empty():
		return

	var px := 1.0 / maxf(absf(camera.zoom.x), 0.001) if camera != null else 1.0
	# perf-lint: allow dynamic_call (gs-sim is asked by name; one call a frame)
	native.call(&"beacons", self, view, _visible(), _beacons, world.monsters(), local_player_id, px)


## Builds, dresses or resizes one player's rider: only when gs-sim says it is new or its avatar or size changed.
func _dress_rider(monster: HungryMonster, at: Vector2, radius: float) -> void:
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
