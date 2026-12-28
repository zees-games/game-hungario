extends RefCounted

## What an administrator's `beacon` looks like on one monster: a ring round the whole of
## it that sends out a ripple once a second, and — when the monster is off this screen — a
## pointer at the screen's edge saying which way it is.
##
## [b]Drawn on every client, from one replicated flag.[/b] The server decides who is
## beaconed ([member HungryMonster.beacon], carried as `HungryPieceNet.net_beacon`) and
## nothing about the picture travels: the ripple's phase is each client's own, because two
## screens a quarter of a second apart in a ripple is not something anybody can see, and
## sending a phase would be a message a second per beaconed player for nothing.
##
## [b]The edge pointer is this game's version of "through walls".[/b] A top-down arena has
## no wall to hide behind, but it has a screen edge: a beacon exists so everybody can find
## somebody, and a ring nobody can see because it is two screens away fails in exactly the
## case it is used for. The server makes a beaconed monster always relevant, so the
## position to point at is there however far away it is.
##
## [b]Round the whole monster, not one piece.[/b] A split monster is one player, and a ring
## on the biggest piece would leave the rest of them looking like somebody else.
##
## These are its numbers; gs-sim's [code]GSSimHungerCanvas[/code] keeps each ripple's time and draws it, with the same
## ones.

## Seconds between ripples, and between pings.
const PERIOD_SEC := 1.0

## How far a ripple spreads before it has faded, as a multiple of the ring.
const RIPPLE_SCALE := 2.4

## Red-orange: the colour nothing else in this arena is — the food is every colour but
## this, the threat ring is a darker red and the level is blue — so it reads as a mark
## rather than as another monster's rim. The same colour game-fatal-contact's beacon is.
const COLOUR := Color(1.0, 0.28, 0.18)

## Clearance between the monster's outermost edge and the ring, in world units.
const MARGIN := 14.0

## How far in from the screen edge the pointer sits, and how big it is, in SCREEN pixels.
const POINTER_INSET_PX := 34.0
const POINTER_SIZE_PX := 16.0
