extends GSNetInput

const HungryNetCommand := preload("hungry_net_command.gd")

## One tick of a player's intent, on the wire.
##
## [b]This is the only thing a client is allowed to send about itself.[/b] Clients send
## inputs, never state — a client that could send a position could send any position, and
## gs-net's whole security model rests on the distinction.
##
## It is a thin wrapper around [GS2DCommand] rather than a set of fields, because
## [GS2DCommand] already knows how to quantise itself through a duck-typed
## [code]Variant[/code] writer. gs-2d cannot name a gs-net class — a script that
## mentions a missing [code]class_name[/code] fails to parse — so the composition happens
## here, and the quantisation decisions stay in the addon that owns them.
##
## [b]The pointer is a direction and a distance, not a screen position.[/b] A screen
## position depends on a window size and a camera zoom the server does not have, so the
## sampler resolves it before it goes anywhere. That is the whole reason a cell-eating
## game is predictable at all.

## Largest pointer distance accepted, in world units. Also the wire's range, so both
## ends must agree — it is a constant rather than a field for that reason.
const MAX_REACH := 1200.0

var command: GS2DCommand = GS2DCommand.new()


func _write(writer: GSNetWriter) -> void:
	command.write(writer, MAX_REACH)


## [method _read] as rows of kind, bits, min and max ([code]GSNetReader.Field[/code] by number), so gs-sim reads a packet's commands in one call.
## Change it with [method _write]: a debug build says so when the two differ.
func _wire_layout() -> PackedFloat64Array:
	# Empty with an older gs-2d: _read reads.
	return command.call(&"wire_layout", MAX_REACH) if command.has_method(&"wire_layout") else PackedFloat64Array()  # perf-lint: allow dynamic_call once per script, an older addon lacks it


func _wire_names() -> PackedStringArray:
	return command.call(&"wire_names", "command") if command.has_method(&"wire_names") else PackedStringArray()  # perf-lint: allow dynamic_call once per script, an older addon lacks it


func _read(reader: GSNetReader) -> void:
	command = GS2DCommand.new()
	command.read(reader, MAX_REACH)


## Clamps what a client could exaggerate.
##
## [b]Not optional, and not redundant with quantisation.[/b] Quantisation bounds each
## field on its own; it cannot bound the relationship between them. A move vector of
## (1, 1) is two legal components and a length of 1.41, and [member GS2DCommand.reach]
## doubles as the speed multiplier in pointer mode — which makes it the single most
## attractive field in this whole protocol to inflate.
func _sanitise() -> void:
	command.sanitise(MAX_REACH)


## Whether two inputs are identical, so a player holding still costs less.
func _equals(other: GSNetInput) -> bool:
	var them := other as HungryNetCommand
	return them != null and command.equals(them.command)


## Bits one command costs, before gs-net's own framing.
static func estimated_bits() -> int:
	return GS2DCommand.estimated_bits()


func describe() -> Dictionary:
	return {"tick": tick, "command": command.describe()}
