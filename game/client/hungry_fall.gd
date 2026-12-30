extends Node2D

## One eaten monster going down, in 2D: the last piece and its rider doing what the server's
## death reaction says (gs-player-char's [GSPlayerDeath] and [GSPlayerDeathReaction]),
## drawn the way the renderer draws a living piece. Built by [HungryFalls]; client only.
##
## [b]The 3D ragdoll does not apply, and its rule does.[/b] gs-player-char's bodies are rigid
## bodies under gravity, and this arena is seen from above with nothing to fall onto. What
## carries over is everything a viewer reads: which reaction (the server's pick, the same
## ids), which way (the push), how hard (the damage), the sounds and when they play, and that
## no frame of it calls [code]randf()[/code] (the seed is the death's, so every client draws
## the same fall). What does not carry over is the physics: each pose is a short scripted
## motion, sized by the piece's own radius because a crumb-sized monster and one that fills
## the screen must both read.
##
## By pose, so a reaction a game adds with a stock pose draws too:
##
## - [b]LIMP[/b]: the cell deflates and slides on along the push; the rider rolls off it.
## - [b]CRUMPLE[/b]: the cell folds in on itself where it was; the rider sinks into it.
## - [b]FACE_PLANT[/b]: the cell slams flat along the push, the smack on the slam; the rider
##   goes flat with it.
## - [b]LAUNCH[/b]: the cell bursts into pieces and the rider is thrown, rising toward the
##   viewer (drawn bigger, its shadow left behind) and coming down [member
##   GSPlayerDeathReaction.launch_along] further on: a headshot launch goes high and short,
##   a power launch long and flat, scattering the pieces along with it.
##
## The styles map the same way: STIFF moves the cell and rider as one disc (no folding, no
## pieces); TOPPLE, the `sv_ragdoll 0` fallback, shrinks it where it was with no motion at
## all; HIDE never builds one ([HungryFalls] hides the rider instead).

const HungryFallNative := preload("hungry_fall_native.gd")

const CHANNEL := "hungry.fall"

## A dead body's sound: [code](id, where, volume)[/code].
signal sound(id: StringName, at: Vector2, volume: float)

## How long the motion itself takes. Short: an eaten cell is gone into its eater a tick
## later, and the arena has moved on.
const MOTION_SEC := 1.1

## How long the remains lie at most, whatever `sv_ragdoll_time` says. A 3D body lies on a
## floor nobody needs; a splat on this floor is under the next fight within seconds.
const REMAINS_MAX_SEC := 4.0

## The smallest radius a fall is sized from, so a crumb's death is still visible.
const MIN_RADIUS := 26.0

var reaction: GSPlayerDeathReaction = null
var death: GSPlayerDeath = null
var style: int = GSPlayerRagdollRules.Style.RAGDOLL
var player_id: int = 0

## Where the piece was, how big, and its colour.
var at: Vector2 = Vector2.ZERO
var radius: float = MIN_RADIUS
var colour: Color = Color.WHITE

## The rider the renderer drew on that piece, moved by this fall until the player is back.
var rider: Node2D = null

## The [HungryWorld] the player may come back into: the rider is the renderer's again then. Set by [HungryFalls].
var world: Object = null

var force: float = 1.0
var lifetime: float = 3.0
var fade: float = 1.0

## Seconds since the death.
var age: float = 0.0

## Fading out: evicted, or past its time.
var expiring: bool = false

var _dir: Vector2 = Vector2.RIGHT
var _rng := RandomNumberGenerator.new()
var _bits: Array[Dictionary] = []
var _folds: PackedFloat32Array = PackedFloat32Array()
var _rider_spin: float = 0.0
var _rider_base: Vector2 = Vector2.ONE
var _landed: bool = false
var _fade_from: float = -1.0
var _fade_sec: float = 1.0
var _released: bool = false


## Sets the fall up. [param rules] are the ones in force on this client (the server's).
func start(rules: GSPlayerRagdollRules) -> void:
	_rng.seed = death.roll_seed if death != null else 0
	style = rules.effective_style() if rules != null else GSPlayerRagdollRules.Style.RAGDOLL
	force = rules.force_scale if rules != null else 1.0
	lifetime = minf(rules.lifetime if rules != null else REMAINS_MAX_SEC, REMAINS_MAX_SEC)
	fade = rules.fade if rules != null else 1.0
	radius = maxf(radius, MIN_RADIUS)
	position = Vector2.ZERO

	# The push, on the plane: a 2D world is gs-npc's XZ plane, so x is x and z is y. No
	# direction (a hunter's bite) is a direction from the seed, so it is still everybody's.
	var flat := Vector2(death.direction.x, death.direction.z) if death != null else Vector2.ZERO
	_dir = flat.normalized() if flat.length_squared() > 0.0001 else Vector2.RIGHT.rotated(_rng.randf() * TAU)

	_rider_spin = (1.0 if _rng.randf() < 0.5 else -1.0) * _rng.randf_range(0.8, 1.3)
	if rider != null:
		_rider_base = rider.scale

	_folds.resize(16)
	for i in range(_folds.size()):
		_folds[i] = _rng.randf_range(0.0, 1.0)

	if style == GSPlayerRagdollRules.Style.RAGDOLL and reaction != null \
			and reaction.pose == GSPlayerDeathReaction.Pose.LAUNCH:
		# The cell's pieces: thrown along the push, more of them the harder it was.
		var count := 6 + int(clampf(reaction.launch_along, 0.0, 9.0) * 0.45)
		for i in range(count):
			var out := Vector2.RIGHT.rotated(_rng.randf() * TAU)
			var speed := radius * force * _rng.randf_range(1.6, 3.0) * (0.45 + reaction.launch_along * 0.16)
			_bits.append({
				"pos": at + out * radius * 0.55,
				"vel": _dir.rotated(_rng.randf_range(-0.7, 0.7)) * speed + out * radius * force * 0.9,
				"r": radius * _rng.randf_range(0.11, 0.22),
			})

	if reaction != null and reaction.start_sound != &"" and style != GSPlayerRagdollRules.Style.TOPPLE:
		sound.emit.call_deferred(reaction.start_sound, at, 1.0)

	GSLog.debug(CHANNEL, "down", {
		"player": player_id, "reaction": String(reaction.id) if reaction != null else "-",
		"style": GSPlayerRagdollRules.style_name(style),
	})


## Fades out over [param seconds] from now: evicted to make room, or done.
func expire(seconds: float) -> void:
	if expiring:
		return
	expiring = true
	_fade_from = age
	_fade_sec = maxf(seconds, 0.05)


static var _alone: Array[Variant] = [null]


## One step of this fall alone, for a suite to drive without frames. [HungryFalls] steps every fall in one call a frame.
# native-twin: GSSimHungerCanvas.falls_advance
func advance(delta: float) -> void:
	var canvas := HungryFallNative.canvas
	if canvas != null:
		_alone[0] = self
		canvas.falls_advance(_alone, world, delta)
		_alone[0] = null


## Gives the rider back: hidden while the player is still dead, untouched once they are back.
func _release_rider(hide: bool) -> void:
	if _released or rider == null or not is_instance_valid(rider):
		_released = true
		return
	_released = true
	rider.rotation = 0.0
	rider.scale = _rider_base
	rider.modulate = Color.WHITE
	if hide:
		rider.visible = false


func describe() -> Dictionary:
	return {
		"player": player_id,
		"reaction": String(reaction.id) if reaction != null else "-",
		"style": GSPlayerRagdollRules.style_name(style),
		"age": snappedf(age, 0.01),
		"pieces": _bits.size(),
		"landed": _landed,
		"expiring": expiring,
	}
