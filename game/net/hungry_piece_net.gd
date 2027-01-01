extends GSNetBehaviour

const HungryNetBridge := preload("hungry_net_bridge.gd")
const HungryMonster := preload("../hungry_monster.gd")
var _planar: Variant = GS2DNetSync
const HungryContent := preload("../hungry_content.gd")
const HungryPiece := preload("../hungry_piece.gd")

## The thirty lines [GS2DNetSync] says belong in the game.
##
## [b]gs-2d may not name a gs-net class.[/b] A script that so much as mentions a
## missing [code]class_name[/code] fails to parse and takes every script that references
## it down with it, so gs-2d has to compile with gs-core alone. What it ships instead is
## a description of what to replicate as [i]data[/i] — property names, and type names as
## strings. Resolving those strings against [enum GSNetVar.Type] is this file's job.
##
## One behaviour per piece, and one entity per piece. A monster is a set, and the set is
## what makes interest management work here at all: a player's pieces can be a screen
## apart after a burst, and an entity per player would have to be relevant everywhere any
## of its pieces was.

## The piece this replicates. Set by [HungryNetBridge] before registration.
var piece: HungryPiece = null

## The bridge, so the authority can drive the whole world exactly once per tick.
var bridge: HungryNetBridge = null

# --- From GS2DNetSync.specs() ---
var net_position: Vector2 = Vector2.ZERO
var net_velocity: Vector2 = Vector2.ZERO
var net_mass: int = 0
var net_flags: int = 0
var net_admin: int = 0

# --- An administrator's marks, from HungryModTools ---

## [member HungryMonster.blinded]. Owner only: see [method _register_net_vars].
var net_blind: bool = false

## [member HungryMonster.beacon]. Everybody's.
var net_beacon: bool = false

## Newest tick whose state this behaviour has adopted. Client side, for reconciliation.
var last_state_tick: int = -1


## What copies a piece to and from the wire, one for every behaviour, or null without the library.
static var _seat: RefCounted = _make_seat()
static var _shared_work: RefCounted = _make_player_work()

## The same player work serves input, simulation and replay.
var _work: RefCounted = _shared_work


static func _make_player_work() -> RefCounted:
	var native := GSNativeHooks.make(&"GSSimHungryPieceWork", "players do not tick")
	var work := GSNativeHooks.make(&"GSSimNetPlayerWork", "players take no input and do not tick")

	if native == null or work == null or _seat == null:
		return null

	native.seats(_seat)
	work.input_by(native, &"apply_input", false)
	work.step_by(native, &"simulate", GS2DNetSync)
	return work


static func _make_seat() -> RefCounted:
	var seat := GSNativeHooks.make(&"GSSimHungryPieceSeat", "pieces do not reach the wire")

	if seat != null:
		seat.setup(HungryContent.EFFECT_MASK)

	return seat

func describe() -> Dictionary:
	return {
		"piece": piece.id if piece != null else 0,
		"owner": piece.owner_id if piece != null else 0,
		"position": net_position,
		"mass": net_mass,
		"flags": net_flags,
		"admin": net_admin,
		"blind": net_blind,
		"beacon": net_beacon,
		"state_tick": last_state_tick,
	}
