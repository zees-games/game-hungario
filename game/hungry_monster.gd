extends GSSimHungryMonster

const HungryContent := preload("hungry_content.gd")
const HungryMonster := preload("hungry_monster.gd")
const HungryPiece := preload("hungry_piece.gd")
const HungryPredicted := preload("hungry_predicted.gd")

## One player: the pieces they control, what they are carrying, and what is currently
## happening to them.
##
## [b]Almost everything interesting about this game is a property of the set rather than
## of a piece.[/b] Your mass is the sum, your position is the mass-weighted centroid,
## your rider sits on the biggest piece, and you are dead when the last one is eaten.
##
## The avatar is here rather than on the piece for the same reason: a player has one
## avatar however many pieces they are in, and a burst that scattered five copies of
## somebody's hat across the map would be a different game.

## Stable id. The scoreboard key, the interest key, the colour seed.
##
## [b]The session id, never the peer id.[/b] A peer id is reassigned on reconnect and
## the next player to join would inherit this monster.
var id: int = 0

var display_name: String = "Monster"

var colour: Color = Color.WHITE

## What the rider looks like. Never null after [method make] — an unresolved player is
## given a deterministic guest rather than nothing, because "no avatar" is a player
## nobody can see.
var avatar: GSAvatar = null

## The pieces, in creation order. Never empty while alive.
var pieces: Array[HungryPiece] = []

## Throwable ids being carried, oldest first. Bounded by
## [constant HungryContent.MAX_CARRIED].
var carried: Array[StringName] = []

## What this player brought in: a starting throwable and a trait.
##
## Validated on the authority against [method HungryContent.loadout_schema] and an
## entitlement set, and then replicated as two ids in the join — not because a client
## could not be trusted with the document, but because a client [i]predicts[/i] its own
## movement and the trait changes how fast it moves. Two ends computing speed from
## different loadouts is a permanent mispredict.
var loadout: GSLoadout = null


## Which trait is in force. Read on both ends; see [member loadout].
var trait_id: StringName = HungryContent.TRAIT_NIMBLE


## Tick this player may split again on.
var split_ready_tick: int = 0

## The numbers a client predicts with, shared with the world that owns this monster. See [HungryPredicted].
var predicted: HungryPredicted = HungryPredicted.new()

## Tick this player may throw again on.
var throw_ready_tick: int = 0

## Tick this player may eject again on.
var eject_ready_tick: int = 0

## Blobs ejected this life, for the scoreboard and for `hungry_status`.
var ejected: int = 0

## flag bit -> tick the effect expires on. See [constant HungryContent.FLAG_RUSH].
##
## [b]Authority-only.[/b] An expiry tick is never sent: a client is told which effects are
## in force through the replicated piece flags and nothing about when they end, because
## when they end is not something a client needs and is one more thing that can disagree.
var effects: Dictionary = {}

## The effect bits currently in force, as replicated.
##
## Written on the authority from [member effects] once a tick, and on a receiving peer
## from the flags that arrived with a piece. [b]It is the single source both ends compute
## speed from[/b], which is what keeps a rushing or frosted monster predictable — see
## [method HungryWorld._sync_flags].
var flags: int = 0

## An administrator's noclip, freeze and speed step, as [GS2DAdminModifiers] bits.
##
## [b]Authority-only, like [member effects].[/b] The world writes it into every piece's
## [member GS2DState.admin] each tick, and that per-piece copy is what replicates and what
## a client's prediction reads. One value per monster because an admin acts on a player,
## and a player who has split is still one player: a freeze that held one half would not
## be a freeze.
var admin: int = 0

## An administrator's `blind`: this player's own screen is blacked out.
##
## [b]Set on the authority and replicated to the OWNER ONLY[/b] (`HungryPieceNet.net_blind`).
## Nobody else's screen changes, so nobody else needs to know — and an opponent who could
## read it would know exactly when somebody could not see them coming, which in a game
## about being eaten is the moment to go and eat them. `HungryHud` draws it.
##
## On the monster rather than on a piece for the reason [member admin] is: an admin acts on
## a player, and a player who has split is still one pair of eyes.
var blinded: bool = false

## An administrator's `beacon`: a pulsing ring round this monster that every client draws,
## and a ping every client hears, until it is turned off.
##
## Set on the authority and replicated to everybody (`HungryPieceNet.net_beacon`), and it
## makes every piece of this monster always relevant, so the beacon reaches a client
## however far across the arena it is. `HungryRenderer` draws it.
var beacon: bool = false

## Peak mass this life, for the scoreboard.
var best_mass: float = 0.0

## Whether they are in the world at all.
var alive: bool = false

## How their last piece went down when they were eaten: the server's pick
## ([method HungryWorld.decide_death]), carried on DIED. Null before a death.
var death: GSPlayerDeath = null

## Their last command, repeated when none arrives.
##
## A dropped input packet should read as "still holding the mouse there", which is what
## actually happened — not as "let go", which stops the monster dead and is unplayable
## at any latency.
var last_command: GS2DCommand = null

## Lifetime counters, for the scoreboard and for `hungry_status`.
var food_eaten: int = 0
var fruit_eaten: int = 0
var players_eaten: int = 0
var times_burst: int = 0


static func make(p_id: int, p_name: String) -> HungryMonster:
	var monster := HungryMonster.new()
	monster.id = p_id
	monster.display_name = p_name
	monster.colour = HungryContent.colour_for(p_id)
	monster.avatar = HungryContent.default_avatar(p_id)
	return monster


func describe() -> Dictionary:
	return {
		"id": id,
		"name": display_name,
		"alive": alive,
		"pieces": pieces.size(),
		"mass": mass(),
		"best": best_mass,
		"centre": centre(),
		"carried": carried_names(),
		"effects": effects.size(),
		"flags": flags,
		"admin": GS2DAdminModifiers.words(admin),
		"blinded": blinded,
		"beacon": beacon,
		"trait": String(trait_id),
		"starter": String(starter_item()),
		"food": food_eaten,
		"fruit": fruit_eaten,
		"kills": players_eaten,
		"burst": times_burst,
		"avatar": avatar.digest() if avatar != null else "",
	}


func _to_string() -> String:
	return "HungryMonster(%s, %.0f in %d)" % [display_name, mass(), pieces.size()]
