extends RefCounted

## The wire format for everything that is not a snapshot or an input. The bodies themselves are written and read by gs-sim's hungry bridge (gs_net/hungry), never here.

## What the authority sends.
enum Kind {
	## Seed, tick rate, who you are. The first thing a client is told.
	HELLO,
	## A player joined, with their name and their avatar.
	JOIN,
	## A player left.
	LEAVE,
	## A piece came into existence and should be mirrored.
	SPAWN,
	## A piece is gone.
	DESPAWN,
	## Food appeared or was eaten.
	FIELD,
	## A new round: forget the field and expect a full one.
	FIELD_RESET,
	## Somebody threw something.
	THROW,
	## Something landed.
	IMPACT,
	## Somebody was burst.
	BURST,
	## Somebody was devoured: a pair (victim, eater), then how the last piece goes down
	## (gs-player-char's [GSPlayerDeath], the server's pick), last and optional.
	DIED,
	## The leaderboard.
	BOARD,
	## What you are carrying. Sent only to the player it is about.
	CARRY,
	## One chat line, already routed, sanitised and addressed by [GSChatRouter].
	CHAT,
	## A hunter came into existence, or moved, or is gone. See [HungryHunters].
	HUNTER,
	## A hazard was placed in the arena, or cleared.
	HAZARD,
	## A board, a rank or an achievement somebody just earned.
	PROGRESS,
	## The mode vote: a sound cue to play, or a second of the countdown before a ballot.
	## Last, because a kind is its index on the wire.
	VOTE,
}

## What a client asks for.
enum Ask {
	## I have loaded. Tell me about the world.
	READY,
	## Here is my avatar.
	AVATAR,
	## Here is what I want to bring in.
	LOADOUT,
	## I typed a line. The server decides what channel it lands on and who hears it.
	SAY,
	## Rock the vote, nominate, or cast one. The body is a token the vote source resolves.
	VOTE,
}


static func kind_name(kind: int) -> String:
	var names := Kind.keys()
	return String(names[kind]) if kind >= 0 and kind < names.size() else "?"


const CHAT_KIND_BITS := 4


## Whether every [enum GSChatMessage.Kind] fits in [constant CHAT_KIND_BITS]. gs-chat owns
## that enum, so it can grow under this game; headless_net reads this.
static func chat_kinds_fit() -> bool:
	return GSChatMessage.KIND_NAMES.size() <= (1 << CHAT_KIND_BITS)


## Bits for a hunter's kind index, and a hazard's.
const HUNTER_KIND_BITS := 6
const HAZARD_KIND_BITS := 6


## The mode vote's sound cues, as ids, defined once here because the wire is the one file [HungryMaps], the presentation catalogue and [HungrySoundSink] all load;
## a cue the server sends and the client spells differently is silence nobody hears as a bug.
const CUE_VOTE_START := "vote_start"
const CUE_VOTE_END := "vote_end"
const CUE_VOTE_WARNING := "vote_warning"
const CUE_VOTE_COUNT := "vote_count"

## Every vote cue, for a catalogue to define and a suite to check.
const VOTE_CUES: Array[String] = [CUE_VOTE_START, CUE_VOTE_END, CUE_VOTE_WARNING, CUE_VOTE_COUNT]

