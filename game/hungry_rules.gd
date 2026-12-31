@tool
extends GSMatchRules

const HungryContent := preload("hungry_content.gd")

## A round ends when someone gets big enough, or when the clock runs out.
##
## [b]gs-match's own score limit counts kills, and this game is not scored in
## kills.[/b] A player who eats six hundred crumbs and never touches anybody is winning;
## a player with four kills and no mass is not. gs-sim's match tick settles the round for
## these rules, from [member mass_fn] and [member mass_to_win].
##
## The mass itself comes from a [Callable] rather than from a lookup, because gs-match
## does not know what a monster is and must not have to.

## Mass that ends the round.
@export_range(10.0, 1000000.0, 10.0) var mass_to_win: float = HungryContent.WIN_MASS

## `func(key: String) -> float`. How much mass that player controls, across every piece.
##
## Left unset the ruleset falls back to its parent's kills-and-clock rule, which is
## wrong for this game but is at least a round that ends — and the warning says so on
## the first round played rather than never.
var mass_fn: Callable = Callable()


func validate() -> GSResult:
	if mass_to_win <= 0.0:
		return GSResult.fail(
			GSError.CODE_INVALID, "A mass target of zero ends the round instantly."
		)

	return super.validate()
