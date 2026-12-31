extends GSSimHungryCombat

const HungryContent := preload("hungry_content.gd")
const HungryTuning := preload("hungry_tuning.gd")

## What a thrown item does to somebody, through gs-combat's rules rather than a constant.
##
## [b]Eating is deliberately NOT here, and that has not changed.[/b] This project's own
## notes say health and damage are the wrong model for being devoured — it is a mass ratio,
## not a hit-point total — and forcing it through [GSDamageResolver] would be a worse
## version of both. What *is* damage is a **throwable**: somebody aimed something at
## somebody else from a distance, and every question that raises is one gs-combat already
## answers.
##
## - **Self damage.** A pepper thrown at your own feet. Off by default here, because a
##   monster bursting itself is a legitimate move in this genre and a *scaled* self hit is
##   the wrong shape for it — so the rules say no and the world's own eject is how you
##   split on purpose.
## - **Falloff.** A pepper thrown from across the arena scatters somebody less than one
##   thrown at point blank. That is [member GSDamageType.falloff_start] and `falloff_end`,
##   and it turns a throwable from a hitscan into something with a range worth judging.
## - **Clamping**, and a floor. Below the minimum a hit is refused outright rather than
##   applied as nothing, so "it hit and did nothing" and "it missed" are one outcome
##   instead of two that look the same.
## - **A hook.** `GSDamageResolver.adjust` is where the rind fruit could live if a server
##   wanted it to reduce a burst rather than eat one, without touching the world.
##
## [b]The amount becomes a piece count, and that is the whole bridge.[/b] gs-combat's
## output is a number of hit points and this game has none; what it has is "how far this
## scatters you". `pieces_for` (in gs-sim) is the one function that maps the first onto the
## second, and it is here rather than in [HungryWorld] because it is a combat decision rather than a
## simulation one.

const CHANNEL := "hungry.combat"

## The reach beyond which a throwable is doing its least.
const FALLOFF_START := 400.0
const FALLOFF_END := 2200.0


## Something landed on somebody. Server side; carries what the resolver decided.
signal landed(damage: GSDamage, pieces: int)


var resolver: GSDamageResolver = null
var rules: GSDamageRules = null

## item id -> [GSDamageType].
var _types: Dictionary = {}


## The damage types, one per throwable that does something to a person.
##
## [b]A resource per item rather than a `match`.[/b] An operator changing how far a pepper
## reaches edits a number; a `match` on an item id would make the same change a code
## change, and the two throwables that behave differently would drift apart.
static func damage_types() -> Dictionary:
	var out: Dictionary = {}

	var pepper := GSDamageType.make(&"pepper", "Pepper")
	pepper.falloff_start = FALLOFF_START
	pepper.falloff_end = FALLOFF_END
	# A third at maximum range rather than nothing: a throwable that did nothing at range
	# would be one nobody ever throws far, which removes the decision it exists for.
	pepper.falloff_floor = 0.34
	pepper.uses_hit_groups = false
	# There are no teams in this game, so `friendly_scale` is never reached — set
	# explicitly anyway, because a mode that adds teams should get the value somebody
	# chose rather than the one that happened to be the default.
	pepper.friendly_scale = 1.0
	pepper.self_scale = 0.0
	out[HungryContent.ITEM_PEPPER] = pepper

	# Frost does not scatter anybody; what it has is a range. Its damage is used only for
	# the falloff, and the world turns "did it land at all" into an effect.
	var frost := GSDamageType.make(&"frost", "Frost")
	frost.falloff_start = FALLOFF_START
	frost.falloff_end = FALLOFF_END
	frost.falloff_floor = 0.5
	frost.uses_hit_groups = false
	frost.self_scale = 0.0
	out[HungryContent.ITEM_FROST] = frost

	return out


## The server's policy on who may hurt whom.
static func damage_rules() -> GSDamageRules:
	var out := GSDamageRules.new()
	# Free-for-all: everybody is fair game and there are no teams for the resolver to
	# compare. Said explicitly rather than left, because a mode that adds teams changes
	# exactly this line.
	out.friendly_fire = HungryTuning.settings().friendly_fire
	out.friendly_scale = 1.0
	# [b]Off.[/b] A monster bursting itself is a legitimate move and the world's own eject
	# is how you do it on purpose; a scaled self hit would be a second, worse way.
	out.self_damage = false
	out.hit_groups = false
	out.falloff = true
	# Below this, refused rather than applied as nothing — so "it hit and did nothing" and
	# "it missed" are one outcome instead of two that look identical to a player.
	var peak := HungryTuning.settings().pepper_damage
	out.minimum = peak * 0.3
	out.maximum = peak
	return out


func setup() -> GSResult:
	rules = damage_rules()
	_types = damage_types()

	resolver = GSDamageResolver.with_rules(rules)
	# No hit groups: a monster is a circle and has no head. Left null deliberately rather
	# than given an empty table, because an empty table would multiply by whatever its
	# default is and this way the resolver skips the stage.
	resolver.hit_groups = null

	return GSResult.success(null)


func describe_lines() -> PackedStringArray:
	var out := PackedStringArray()
	out.append("combat       %d damage types, %s" % [
		_types.size(), rules.describe() if rules != null else "no rules"
	])
	return out
