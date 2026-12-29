extends RefCounted

## gs-sim's [code]GSSimHungerCanvas[/code] for the falls, which are drawn and stepped by it and by nothing else.

static var _native: Object = null
static var _looked := false


static func canvas() -> Object:
	if not _looked:
		_looked = true
		if GSSim.has(&"hunger_canvas"):
			_native = ClassDB.instantiate(&"GSSimHungerCanvas")
		if _native == null:
			push_error("hungry_fall: gs-sim is not installed, so falls cannot be drawn")
	return _native
