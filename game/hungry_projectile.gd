extends GSSimHungryProjectile

const HungryContent := preload("hungry_content.gd")

## A thrown item in flight.
##
## [b]It is a straight line and a start tick, not a simulated body.[/b] Everything about
## where it is at any moment follows from (origin, direction, spawn tick), so a client
## that has been told a throw happened can draw the whole flight without another byte —
## which is the same trick the food field uses, applied to something that moves.
##
## The authority still owns the outcome. A client flies the projectile and never decides
## that it hit anybody: it removes one when an impact arrives, or when the flight has run
## past [constant HungryContent.THROW_RANGE] and no impact ever will.

## Unique within the world. Goes on the wire.
var id: int = 0

## Which player threw it, for attribution and so it cannot hit them.
var thrower_id: int = 0

## Which throwable this is. An id from [method HungryContent.item_catalogue].
var item: StringName = &""

var origin: Vector2 = Vector2.ZERO

## Unit length.
var direction: Vector2 = Vector2.RIGHT

var spawn_tick: int = 0

## Set on the authority when it lands, so the same projectile is not resolved twice.
var resolved: bool = false


func describe() -> Dictionary:
	return {
		"id": id,
		"thrower": thrower_id,
		"item": String(item),
		"origin": origin,
		"direction": direction,
		"spawn_tick": spawn_tick,
	}


func _to_string() -> String:
	return "HungryProjectile(#%d %s from %d)" % [id, item, thrower_id]
