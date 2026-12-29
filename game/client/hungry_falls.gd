extends Node2D

const HungryFall := preload("hungry_fall.gd")
const HungryFallNative := preload("hungry_fall_native.gd")
const HungryPiece := preload("../hungry_piece.gd")

## Where this client's eaten monsters go down: the 2D counterpart of gs-player-char's
## [GSPlayerRagdolls]. It remembers the last piece each player lost (the eaten one is gone
## from the world before the death is announced), builds a [HungryFall] from it when the death
## arrives, keeps no more than the cap, and passes the sounds on.
##
## The renderer's first child, so a fall draws over the arena and under every rider.
##
## [b]The server picks, every client draws[/b], exactly as in 3D: the reaction and its seed
## come with the death (`HungryWorld.decide_death`, on DIED), and nothing here calls
## [code]randf()[/code]. A client that never saw the piece (out of its interest range) draws
## nothing, which is right: it was off this client's screen.

const CHANNEL := "hungry.fall"

## How long a lost piece is remembered for a death that has not arrived yet. DESPAWN and DIED
## leave the server in the same tick, in that order, on one reliable channel.
const REMEMBER_MSEC := 2000

## How long an evicted fall takes to fade.
const EVICT_FADE := 0.3

## A body's sound: [code](id, where, volume)[/code].
signal sound(id: StringName, at: Vector2, volume: float)

var rules: GSPlayerRagdollRules = GSPlayerRagdollRules.new()

## The reactions a death's id is looked up in; only the poses and sounds matter here.
var reactions: GSPlayerDeathReactions = GSPlayerDeathReactions.stock()

## This machine's own limit: -1 for gs-player-char's default, 0 = unlimited.
var local_cap: int = -1

## [code]rider_fn.call(player_id) -> Node2D[/code]: the rider the renderer drew for them.
var rider_fn: Callable = Callable()

## The [HungryWorld] the dead come back into; null is nobody coming back.
var world: Object = null

## [code]colour_fn.call(player_id) -> Color[/code]: their monster's colour.
var colour_fn: Callable = Callable()

## player id -> {at, radius, msec}
var _lost: Dictionary = {}
var _live: Array = []


## Every fall's step and picture in one gs-sim call each, on this node: under the riders, as the falls are.
func _process(delta: float) -> void:
	if _live.is_empty():
		return
	var canvas := HungryFallNative.canvas()
	# perf-lint: allow dynamic_call (gs-sim is asked by name; one call a frame)
	if canvas != null and canvas.call(&"falls_advance", _live, world, delta) == 0:
		_live.clear()
	queue_redraw()


func _draw() -> void:
	var canvas := HungryFallNative.canvas()
	if canvas != null and not _live.is_empty():
		# perf-lint: allow dynamic_call (gs-sim is asked by name; one call a frame)
		canvas.call(&"falls_draw", self, _live)


## A piece left the world: remember where it was, in case it was somebody's last.
func note_piece(piece: HungryPiece) -> void:
	if piece == null:
		return
	_lost[piece.owner_id] = {
		"at": piece.position(), "radius": piece.radius(), "msec": Time.get_ticks_msec(),
	}


## The cap in force: the server's and this machine's, the lower; 0 on either side is no limit
## from that side, and 0 here is no limit at all (gs-player-char's [code]sv_ragdoll_max 0[/code]).
func cap() -> int:
	var server := rules.max_count if rules != null else 8
	var mine := local_cap if local_cap >= 0 else GSPlayerRagdolls.default_local_cap()
	if server <= 0:
		return maxi(mine, 0)
	if mine <= 0:
		return server
	return mini(server, mine)


## [param player_id] was eaten: their last piece goes down the way [param death] says (null
## is a plain limp fall). Returns the fall, or null when the style hides bodies or this client
## never drew that piece.
func fall(player_id: int, death: GSPlayerDeath) -> Node2D:
	var rider: Node2D = rider_fn.call(player_id) if rider_fn.is_valid() else null
	var style := rules.effective_style() if rules != null else GSPlayerRagdollRules.Style.RAGDOLL
	if style == GSPlayerRagdollRules.Style.HIDE:
		if rider != null:
			rider.visible = false
		return null

	var lost: Dictionary = _lost.get(player_id, {})
	_lost.erase(player_id)
	if lost.is_empty() or Time.get_ticks_msec() - int(lost["msec"]) > REMEMBER_MSEC:
		return null

	_reap()
	var standing := _standing()
	var limit := cap()
	while limit > 0 and standing.size() > limit - 1 and not standing.is_empty():
		(standing.pop_front() as HungryFall).expire(EVICT_FADE)

	var made := HungryFall.new()
	made.name = "Fall%d" % player_id
	made.player_id = player_id
	made.death = death if death != null else GSPlayerDeath.new()
	made.reaction = reactions.find(made.death.reaction) if reactions != null else null
	if made.reaction == null:
		made.reaction = GSPlayerDeathReactions.stock().find(GSPlayerDeathReactions.LIMP)
	made.at = lost["at"]
	made.radius = float(lost["radius"])
	made.colour = colour_fn.call(player_id) if colour_fn.is_valid() else Color.WHITE
	made.rider = rider
	made.world = world
	made.sound.connect(_on_sound)
	add_child(made)
	made.start(rules)
	_live.append(made)
	GSLog.debug(CHANNEL, "a player fell apart", {"player": player_id, "live": _live.size()})
	return made


func _standing() -> Array:
	var out: Array = []
	for body: Variant in _live:
		if is_instance_valid(body) and not (body as HungryFall).expiring:
			out.append(body)
	return out


func _reap() -> void:
	var kept: Array = []
	for body: Variant in _live:
		if is_instance_valid(body) and not (body as Node).is_queued_for_deletion():
			kept.append(body)
	_live = kept


## Falls on screen now, fading ones included.
func live() -> Array:
	_reap()
	return _live.duplicate()


## Every fall gone at once: a round reset, a mode change.
func clear() -> void:
	for body: Variant in _live:
		if is_instance_valid(body):
			(body as HungryFall)._release_rider(true)
			(body as Node).queue_free()
	_live.clear()
	_lost.clear()
	queue_redraw()


func _on_sound(id: StringName, at: Vector2, volume: float) -> void:
	sound.emit(id, at, volume)


func describe() -> Dictionary:
	return {"live": live().size(), "remembered": _lost.size(), "cap": cap(),
		"style": GSPlayerRagdollRules.style_name(rules.effective_style()) if rules != null else "-"}
