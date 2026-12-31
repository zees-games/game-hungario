extends GSNetBehaviour

const HungryNetBridge := preload("hungry_net_bridge.gd")
const HungryMonster := preload("../hungry_monster.gd")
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


func _register_net_vars() -> void:
	use_net_work(_work, "hungry_piece_net.gd")
	for spec in GS2DNetSync.specs():
		var property: StringName = spec["property"]
		var declaration: GSNetVar = null

		if bool(spec["custom"]):
			# Position and velocity are two components, not three. gs-net's quantised vector types are Vector3, and a 2D game paying for a Z
			# that is always zero wastes 40% of its position bandwidth, which on a world with a hundred visible pieces is the difference
			# between fitting in a packet and not.
			if property == &"net_position":
				declaration = replicate_custom(
					property,
					GS2DNetSync.write_position,
					GS2DNetSync.read_position
				)
			else:
				declaration = replicate_custom(
					property,
					GS2DNetSync.write_velocity,
					GS2DNetSync.read_velocity
				)
		else:
			declaration = replicate(property, GSNetVar.Type[spec["type"]])

			if int(spec["bits"]) > 0:
				declaration.bits(int(spec["bits"]))

		if bool(spec["interpolated"]):
			declaration.interpolated()

	# Position is what everything else is judged against: a stale mass looks like a
	# slightly wrong number, a stale position looks like a teleport.
	# Effect bits (spawn protection ending, rush, frost) run on the server's timers; the client
	# only adopts them (HungryMonster.adopt_flags), so a change is not a misprediction.
	var flags_var := find_var(&"net_flags")

	if flags_var != null:
		flags_var.server_driven()

	var position_var := find_var(&"net_position")

	if position_var != null:
		position_var.with_priority(4.0)

	# [b]Per-piece state rather than an event, and that is what makes both of these
	# survive what an event does not.[/b] A client that joins after the admin typed
	# `beacon`, a snapshot lost on the way, a game change: each is a baseline the next
	# snapshot corrects, where an event sent once is simply missed. Two bits, and nothing
	# at all on a tick where neither changed.
	#
	# On every piece of the monster rather than on one of them, because which piece a
	# client is told about is interest management's decision and it can be any of them.
	#
	# The blind goes to its owner alone. Nobody else's screen changes, and an opponent who
	# received it would know the moment somebody could not see them coming.
	# Server-driven: the owner's prediction never changes either, so a change is not a misprediction.
	replicate(&"net_blind", GSNetVar.Type.BOOL).to_owner_only().server_driven()
	replicate(&"net_beacon", GSNetVar.Type.BOOL).server_driven()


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
